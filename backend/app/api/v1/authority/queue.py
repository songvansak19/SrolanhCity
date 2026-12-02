from __future__ import annotations

import base64
import hashlib
import json
import logging
from datetime import UTC, datetime
from typing import Annotated

import sqlalchemy as sa
from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.api.v1.citizen.reports import _presign_report_photos, report_to_response
from app.api.v1.ws import report_ws_manager
from app.config import get_settings
from app.core.auth import TokenClaims, UserRole, require_roles
from app.core.exif import strip_jpeg_metadata
from app.core.logging import security_event
from app.core.media import (
    MediaInvalidError,
    MediaPayloadTooLargeError,
    decode_base64_image,
)
from app.core.permissions import (
    agency_scope_clause,
    assert_staff_report_scope,
    effective_staff_province,
    resolve_staff_agency,
)
from app.db.models.audit import AuditLog
from app.db.models.report import Report, ReportPhoto, ReportTimelineEntry
from app.db.session import get_db
from app.schemas.authority import (
    DispatchCrewRequest,
    ResolveWithProofRequest,
    StaffQueueResponse,
)
from app.schemas.report import ReportResponse, ReportStatusEnum
from app.services.cache import invalidate_analytics_cache
from app.services.storage import (
    ObjectStorage,
    after_photo_prefix,
    build_report_photo_key,
    get_storage,
)

logger = logging.getLogger("srolanhcity.authority")

router = APIRouter(prefix="/authority", tags=["Authority Queue"])

_STAFF_GUARD = require_roles(UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN)
DbSession = Annotated[AsyncSession, Depends(get_db)]
StaffUser = Annotated[TokenClaims, Depends(_STAFF_GUARD)]


@router.get("/queue", response_model=StaffQueueResponse)
async def get_authority_queue(
    request: Request,
    db: DbSession,
    staff: StaffUser,
    province_code: str | None = None,
) -> StaffQueueResponse:
    """Return open reports sorted by `priority_raw DESC, affected_citizens DESC`."""
    scoped_province = effective_staff_province(staff, province_code, path=request.url.path)
    staff_agency = await resolve_staff_agency(db, staff)
    agency_filter = agency_scope_clause(staff, staff_agency=staff_agency)

    resolved_status = ReportStatusEnum.RESOLVED.value
    counts_stmt = sa.select(
        sa.func.count(sa.case((Report.status != resolved_status, 1))).label("pending_count"),
        sa.func.count(
            sa.case(
                (
                    sa.and_(
                        Report.status != resolved_status,
                        Report.priority_level == 5,
                    ),
                    1,
                )
            )
        ).label("critical_p5_count"),
        sa.func.count(sa.case((Report.status == resolved_status, 1))).label("resolved_count"),
    )
    if scoped_province:
        counts_stmt = counts_stmt.where(Report.province_code == scoped_province)
    if agency_filter is not None:
        counts_stmt = counts_stmt.where(agency_filter)

    counts_row = (await db.execute(counts_stmt)).first()
    pending_count = int(counts_row[0] or 0) if counts_row is not None else 0
    critical_p5_count = int(counts_row[1] or 0) if counts_row is not None else 0
    resolved_count = int(counts_row[2] or 0) if counts_row is not None else 0

    stmt = (
        sa.select(Report)
        .options(
            selectinload(Report.comments),
            selectinload(Report.timeline_entries),
            selectinload(Report.photos),
        )
        .where(Report.status != resolved_status)
        .order_by(Report.priority_raw.desc(), Report.affected_citizens.desc())
    )
    if scoped_province:
        stmt = stmt.where(Report.province_code == scoped_province)
    if agency_filter is not None:
        stmt = stmt.where(agency_filter)

    rows = list((await db.execute(stmt)).scalars().all())
    open_items = [
        report_to_response(
            row,
            comments=list(row.comments),
            timeline=list(row.timeline_entries),
            photos=list(row.photos),
        )
        for row in rows
    ]

    return StaffQueueResponse(
        pending_count=pending_count,
        critical_p5_count=critical_p5_count,
        resolved_count=resolved_count,
        items=open_items,
    )


@router.post("/reports/{report_id}/dispatch", response_model=ReportResponse)
async def dispatch_crew(
    report_id: str,
    payload: DispatchCrewRequest,
    request: Request,
    db: DbSession,
    staff: StaffUser,
) -> ReportResponse:
    """Approve and dispatch a field crew (`crewDispatched`, default `B-07`)."""
    stmt = (
        sa.select(Report)
        .options(
            selectinload(Report.comments),
            selectinload(Report.timeline_entries),
            selectinload(Report.photos),
        )
        .where(Report.id == report_id)
    )
    row = (await db.execute(stmt)).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found.")

    staff_agency = await resolve_staff_agency(db, staff)
    assert_staff_report_scope(staff, row, staff_agency=staff_agency, path=request.url.path)

    now = datetime.now(UTC)
    row.status = ReportStatusEnum.CREW_DISPATCHED.value
    row.crew_code = payload.crew_code
    entry = ReportTimelineEntry(
        report_id=report_id,
        stage=ReportStatusEnum.CREW_DISPATCHED.value,
        khmer_title="ក្រុមជួសជុលនៅទីតាំង",
        english_title="Crew On-Site",
        khmer_subtitle=f"ក្រុម {payload.crew_code} កំពុងចុះដោះស្រាយ",
        english_subtitle=f"Crew {payload.crew_code} dispatched",
        complete=True,
        timestamp=now,
    )
    db.add(entry)
    db.add(
        AuditLog(
            actor_user_id=staff.sub,
            actor_role=staff.role.value,
            action="dispatch_crew",
            target_type="report",
            target_id=report_id,
            details_json=json.dumps({"crew_code": payload.crew_code}),
        )
    )
    await db.commit()
    await invalidate_analytics_cache(request)
    await report_ws_manager.broadcast_reports_updated(report_id=row.id)
    return report_to_response(
        row,
        comments=list(row.comments),
        timeline=[*row.timeline_entries, entry],
        photos=list(row.photos),
    )


@router.post("/reports/{report_id}/resolve", response_model=ReportResponse)
async def resolve_report_with_proof(
    report_id: str,
    payload: ResolveWithProofRequest,
    request: Request,
    db: DbSession,
    staff: StaffUser,
    storage: Annotated[ObjectStorage, Depends(get_storage)],
) -> ReportResponse:
    """Resolve a report with after-repair photo proof & duration labels."""
    stmt = (
        sa.select(Report)
        .options(
            selectinload(Report.comments),
            selectinload(Report.timeline_entries),
            selectinload(Report.photos),
        )
        .where(Report.id == report_id)
    )
    row = (await db.execute(stmt)).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found.")

    staff_agency = await resolve_staff_agency(db, staff)
    assert_staff_report_scope(staff, row, staff_agency=staff_agency, path=request.url.path)

    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    uploaded_after_key: str | None = None
    after_photo_row: ReportPhoto | None = None
    resolved_key = payload.after_photo_object_key

    if payload.after_photo_base64:
        try:
            raw_bytes, detected_mime = decode_base64_image(
                payload.after_photo_base64,
                max_bytes=app_settings.max_photo_bytes,
            )
        except MediaPayloadTooLargeError as exc:
            security_event(
                "rejected_upload",
                path=request.url.path,
                method=request.method,
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                reason="after_photo_too_large",
                user_id=staff.sub,
            )
            raise HTTPException(
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                detail=str(exc),
            ) from exc
        except MediaInvalidError as exc:
            security_event(
                "rejected_upload",
                path=request.url.path,
                method=request.method,
                status_code=status.HTTP_400_BAD_REQUEST,
                reason="invalid_after_photo_payload",
                user_id=staff.sub,
            )
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(exc),
            ) from exc

        stripped_bytes = (
            strip_jpeg_metadata(raw_bytes) if detected_mime == "image/jpeg" else raw_bytes
        )
        photo_sha256 = hashlib.sha256(stripped_bytes).hexdigest()
        uploaded_after_key = build_report_photo_key(report_id, detected_mime, after_proof=True)
        await storage.put(uploaded_after_key, stripped_bytes, content_type=detected_mime)
        inline_or_key = (
            f"data:{detected_mime};base64,{base64.b64encode(stripped_bytes).decode('ascii')}"
            if app_settings.photo_legacy_inline
            else uploaded_after_key
        )
        after_photo_row = ReportPhoto(
            report_id=report_id,
            object_key=inline_or_key,
            storage_key=uploaded_after_key,
            content_type=detected_mime,
            size_bytes=len(stripped_bytes),
            photo_sha256=photo_sha256,
            is_after_proof=True,
            exif_stripped=True,
        )
        resolved_key = uploaded_after_key
    elif resolved_key and resolved_key.startswith("reports/"):
        expected_prefix = after_photo_prefix(report_id)
        if not resolved_key.startswith(expected_prefix) or not await storage.exists(resolved_key):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail=(
                    "after_photo_object_key must belong to this report's after-proof prefix "
                    "and exist in storage."
                ),
            )

    now = datetime.now(UTC)
    row.status = ReportStatusEnum.RESOLVED.value
    if payload.crew_code:
        row.crew_code = payload.crew_code
    row.resolved_after_object_key = resolved_key
    row.after_date_label = now.strftime("%Y-%m-%d")
    row.fixed_duration_khmer = payload.fixed_duration_khmer
    row.fixed_duration_english = payload.fixed_duration_english
    row.resolved_at = now

    entry = ReportTimelineEntry(
        report_id=report_id,
        stage=ReportStatusEnum.RESOLVED.value,
        khmer_title="បានដោះស្រាយ",
        english_title="Resolved",
        khmer_subtitle=payload.fixed_duration_khmer,
        english_subtitle=payload.fixed_duration_english,
        complete=True,
        timestamp=now,
    )
    db.add(entry)
    if after_photo_row is not None:
        db.add(after_photo_row)
    db.add(
        AuditLog(
            actor_user_id=staff.sub,
            actor_role=staff.role.value,
            action="resolve_report",
            target_type="report",
            target_id=report_id,
            details_json=json.dumps({"after_photo_object_key": resolved_key or ""}),
        )
    )
    try:
        await db.commit()
    except Exception:
        if uploaded_after_key is not None:
            try:
                await storage.delete(uploaded_after_key)
            except Exception:
                logger.warning(
                    "Compensating storage delete failed for after-photo key=%s",
                    uploaded_after_key,
                    exc_info=True,
                )
        raise
    await invalidate_analytics_cache(request)
    await report_ws_manager.broadcast_reports_updated(report_id=row.id)

    row_photos = [*row.photos, after_photo_row] if after_photo_row is not None else list(row.photos)
    urls, after_url = await _presign_report_photos(
        storage, row, row_photos, ttl_seconds=app_settings.s3_presign_ttl_seconds
    )
    return report_to_response(
        row,
        comments=list(row.comments),
        timeline=[*row.timeline_entries, entry],
        photos=row_photos,
        photo_urls=urls,
        resolved_after_photo_url=after_url,
    )
