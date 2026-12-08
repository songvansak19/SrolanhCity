from __future__ import annotations

import base64
import hashlib
import logging
from datetime import UTC, datetime, timedelta
from typing import Any
from uuid import uuid4

from fastapi import HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.v1.citizen.auth import ensure_user_exists
from app.config import Settings
from app.core.auth import TokenClaims, UserRole
from app.core.exif import strip_jpeg_metadata
from app.core.integrity import is_inside_cambodia
from app.core.logging import security_event
from app.core.media import (
    MediaInvalidError,
    MediaPayloadTooLargeError,
    decode_base64_image,
)
from app.core.priority import PriorityCalculator, RoadClass
from app.db.models.report import (
    Report,
    ReportComment,
    ReportPhoto,
    ReportSupport,
    ReportTimelineEntry,
)
from app.db.repositories import report_repo
from app.schemas.ai import ClassifyIssueRequest, IssueCategoryEnum
from app.schemas.comment import (
    CitizenCommentOut,
    SupportReasonCategoryEnum,
    SupportVerificationTierEnum,
)
from app.schemas.report import (
    ClusterTierEnum,
    LocationVerificationTierEnum,
    MapViewportResponse,
    PriorityBreakdownSchema,
    ReportCreateRequest,
    ReportMarkerItem,
    ReportMarkersResponse,
    ReportQuickEditRequest,
    ReportRatingRequest,
    ReportResponse,
    ReportStatusEnum,
    RoadClassEnum,
    SingleReportPinItemSchema,
    TimelineEntrySchema,
)
from app.services.ai_proxy import (
    AiProxyService,
    AiRateLimitError,
    AiUpstreamResponseError,
)
from app.services.routing import GisRoutingService
from app.services.spatial import SpatialService
from app.services.storage import ObjectStorage, build_report_photo_key

logger = logging.getLogger("srolanhcity.reports")

_WITHDRAWAL_WINDOW = timedelta(minutes=15)


def as_utc(dt: datetime | None) -> datetime | None:
    """Ensure a naive datetime is tagged as UTC."""
    if dt is None or dt.tzinfo is not None:
        return dt
    return dt.replace(tzinfo=UTC)


async def presign_report_photos(
    storage: ObjectStorage,
    row: Report | Any,
    photos: list[ReportPhoto] | None,
    *,
    ttl_seconds: int,
) -> tuple[list[str], str | None]:
    """Generate short-lived presigned URLs for stored report photos."""
    urls: list[str] = []
    for photo in photos or []:
        if photo.is_after_proof:
            continue
        key = getattr(photo, "storage_key", None)
        if key:
            urls.append(await storage.presign_get(key, ttl_seconds=ttl_seconds))
    after_key = getattr(row, "resolved_after_object_key", None)
    after_url: str | None = None
    if isinstance(after_key, str) and after_key.startswith("reports/"):
        after_url = await storage.presign_get(after_key, ttl_seconds=ttl_seconds)
    return urls, after_url


def row_to_marker_item(row: Any, *, joined: bool) -> ReportMarkerItem:
    """Convert a lightweight marker query row into `ReportMarkerItem`."""
    return ReportMarkerItem(
        id=row.id,
        lat=float(row.lat),
        lng=float(row.lng),
        category=IssueCategoryEnum(row.category),
        status=ReportStatusEnum(row.status),
        severity=int(row.severity),
        priority_level=int(row.priority_level),
        khmer_title=row.khmer_title,
        english_title=row.english_title,
        province_code=row.province_code,
        affected_citizens=int(row.affected_citizens),
        joined_by_current_user=joined,
        photo_asset_path=getattr(row, "photo_asset_path", None),
        photo_url=None,
        created_at=as_utc(row.created_at) or row.created_at,
    )


def report_to_response(
    row: Report | Any,
    *,
    current_user_id: str | None = None,
    comments: list[ReportComment] | None = None,
    timeline: list[ReportTimelineEntry] | None = None,
    supports: list[ReportSupport] | None = None,
    user_support: ReportSupport | None = None,
    photos: list[ReportPhoto] | None = None,
    photo_urls: list[str] | None = None,
    resolved_after_photo_url: str | None = None,
    nearby_duplicate_ids: list[str] | None = None,
) -> ReportResponse:
    """Convert an ORM `Report` or minimal projection row into `ReportResponse`."""
    road_class = RoadClass(row.road_class)
    breakdown = PriorityCalculator.calculate(
        traffic_score=road_class.traffic_score,
        severity_score=row.severity,
        report_count=row.affected_citizens,
    )
    priority_schema = PriorityBreakdownSchema(
        traffic_score=breakdown.traffic_score,
        severity_score=breakdown.severity_score,
        report_count_score=breakdown.report_count_score,
        raw_score=breakdown.raw_score,
        level=breakdown.level,
        khmer_level_name=breakdown.khmer_level_name,
        english_level_name=breakdown.english_level_name,
        khmer_sla=breakdown.khmer_sla,
        english_sla=breakdown.english_sla,
        sla_hours=breakdown.sla_hours,
    )

    comment_items = [
        CitizenCommentOut(
            id=c.id,
            text=c.text,
            created_at=as_utc(c.created_at) or c.created_at,
            is_original_reporter=c.is_original_reporter,
            is_current_user=(current_user_id is not None and c.user_id == current_user_id),
            is_anonymous=c.is_anonymous,
            author_name=c.author_name,
            author_avatar_url=(
                None
                if c.is_anonymous
                else (c.user.avatar_url if getattr(c, "user", None) is not None else None)
            ),
            severity=c.severity,
            voice_transcript=c.voice_transcript,
            verification_tier=(
                SupportVerificationTierEnum(c.verification_tier) if c.verification_tier else None
            ),
            support_area_khmer=c.remote_area_khmer,
            remote_area=c.remote_area_english,
            support_reason_category=(
                SupportReasonCategoryEnum(c.support_reason_category)
                if c.support_reason_category
                else None
            ),
        )
        for c in (comments or [])
    ]

    timeline_items = [
        TimelineEntrySchema(
            stage=ReportStatusEnum(t.stage),
            khmer_title=t.khmer_title,
            english_title=t.english_title,
            khmer_subtitle=t.khmer_subtitle,
            english_subtitle=t.english_subtitle,
            complete=t.complete,
            timestamp=as_utc(t.timestamp),
        )
        for t in (timeline or [])
    ]

    resolved_support: ReportSupport | None = user_support
    if resolved_support is None and current_user_id is not None and supports:
        for sup in supports:
            if sup.user_id == current_user_id:
                resolved_support = sup
                break

    reporter_user_id = getattr(row, "reporter_user_id", None)
    is_creator = current_user_id is not None and reporter_user_id == current_user_id
    joined_by_user = resolved_support is not None
    all_photo_keys = [p.object_key for p in (photos or []) if not p.is_after_proof and p.object_key]
    asset_keys = [k for k in all_photo_keys if k.startswith("assets/")]
    local_keys = [k for k in all_photo_keys if not k.startswith("assets/")]
    primary_asset_photo = asset_keys[0] if asset_keys else None
    primary_photo = local_keys[0] if local_keys else None
    extra_photos = local_keys[1:] if len(local_keys) > 1 else []
    presigned_list = list(photo_urls or [])
    primary_url = presigned_list[0] if presigned_list else None
    extra_urls = presigned_list[1:] if len(presigned_list) > 1 else []
    loc_ver_tier = getattr(row, "location_verification_tier", None)
    return ReportResponse(
        id=row.id,
        client_report_id=getattr(row, "client_report_id", None),
        category=IssueCategoryEnum(row.category),
        khmer_title=row.khmer_title,
        english_title=row.english_title,
        description=getattr(row, "description", "") or "",
        khmer_location=row.khmer_location,
        english_location=row.english_location,
        lat=row.lat,
        lng=row.lng,
        province_code=row.province_code,
        khmer_province=row.khmer_province,
        english_province=row.english_province,
        road_class=RoadClassEnum(row.road_class),
        severity=row.severity,
        affected_citizens=row.affected_citizens,
        status=ReportStatusEnum(row.status),
        khmer_agency=getattr(row, "khmer_agency", "") or "",
        english_agency=getattr(row, "english_agency", "") or "",
        photo_asset_path=primary_asset_photo,
        local_photo_path=primary_photo,
        additional_local_photo_paths=extra_photos,
        resolved_after_asset_path=getattr(row, "resolved_after_object_key", None),
        photo_url=primary_url,
        additional_photo_urls=extra_urls,
        resolved_after_photo_url=resolved_after_photo_url,
        is_anonymous=getattr(row, "is_anonymous", True),
        exif_stripped=getattr(row, "exif_stripped", True),
        is_mine=is_creator or joined_by_user,
        created_by_current_user=is_creator,
        joined_by_current_user=joined_by_user,
        user_support_tier=(
            SupportVerificationTierEnum(resolved_support.verification_tier)
            if resolved_support and resolved_support.verification_tier
            else None
        ),
        user_support_distance_meters=(
            float(resolved_support.distance_meters)
            if resolved_support and resolved_support.distance_meters is not None
            else None
        ),
        user_support_area_khmer=(resolved_support.remote_area_khmer if resolved_support else None),
        user_support_area_english=(
            resolved_support.remote_area_english if resolved_support else None
        ),
        user_support_reason=(
            (resolved_support.support_reason_note or resolved_support.support_reason_category)
            if resolved_support
            else None
        ),
        location_verification_tier=(
            LocationVerificationTierEnum(loc_ver_tier) if loc_ver_tier else None
        ),
        crew_code=getattr(row, "crew_code", None),
        voice_transcript=getattr(row, "voice_transcript", None),
        citizen_rating=getattr(row, "citizen_rating", None),
        before_date_label=getattr(row, "before_date_label", "") or "",
        after_date_label=getattr(row, "after_date_label", "") or "",
        fixed_duration_khmer=getattr(row, "fixed_duration_khmer", "") or "",
        fixed_duration_english=getattr(row, "fixed_duration_english", "") or "",
        created_at=as_utc(row.created_at) or row.created_at,
        priority=priority_schema,
        timeline=timeline_items,
        citizen_comments=comment_items,
        nearby_duplicate_ids=list(nearby_duplicate_ids or []),
    )


async def list_viewport_service(
    db: AsyncSession,
    storage: ObjectStorage,
    *,
    settings: Settings,
    current_user_id: str | None,
    min_lat: float,
    min_lng: float,
    max_lat: float,
    max_lng: float,
    zoom: float,
    province_code: str | None,
    category: IssueCategoryEnum | None,
    include_resolved: bool,
    limit: int | None,
) -> MapViewportResponse:
    """Two-stage viewport bbox + 3-tier zoom clustering."""
    tier = SpatialService.zoom_tier_for(zoom)
    if min_lat > max_lat or min_lng > max_lng:
        return MapViewportResponse(tier=tier, zoom=zoom)

    max_pins = settings.viewport_max_pins
    effective_limit = min(limit, max_pins) if limit is not None else max_pins
    filters = report_repo.build_viewport_filters(
        db,
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        province_code=province_code,
        category=category,
        include_resolved=include_resolved,
    )

    if tier == ClusterTierEnum.PROVINCE:
        agg_rows = await report_repo.fetch_province_aggregates(db, filters)
        provinces, total_matching = SpatialService.build_province_clusters_from_aggregates(agg_rows)
        return MapViewportResponse(
            tier=tier,
            zoom=zoom,
            total_matching=total_matching,
            provinces=provinces,
        )

    if tier == ClusterTierEnum.AREA:
        rows = await report_repo.fetch_area_viewport_rows(db, filters)
        areas, singletons = SpatialService.bucket_area_rows(rows, zoom=zoom)
        truncated = len(singletons) > effective_limit
        if truncated:
            singletons = singletons[:effective_limit]
        user_support_map = await report_repo.fetch_user_supports_map(
            db, current_user_id, [row.id for row in singletons]
        )
        pins = [
            SingleReportPinItemSchema(
                report=report_to_response(
                    row,
                    current_user_id=current_user_id,
                    user_support=user_support_map.get(row.id),
                )
            )
            for row in singletons
        ]
        return MapViewportResponse(
            tier=tier,
            zoom=zoom,
            total_matching=len(rows),
            areas=areas,
            pins=pins,
            truncated=truncated,
        )

    rows, total_matching, truncated = await report_repo.fetch_viewport_reports(
        db, filters, limit=effective_limit
    )
    user_support_map = await report_repo.fetch_user_supports_map(
        db, current_user_id, [row.id for row in rows]
    )
    ttl_seconds = settings.s3_presign_ttl_seconds
    pins: list[SingleReportPinItemSchema] = []
    for row in rows:
        row_photos = list(row.photos)
        urls, after_url = await presign_report_photos(
            storage, row, row_photos, ttl_seconds=ttl_seconds
        )
        pins.append(
            SingleReportPinItemSchema(
                report=report_to_response(
                    row,
                    current_user_id=current_user_id,
                    comments=list(row.comments),
                    timeline=list(row.timeline_entries),
                    user_support=user_support_map.get(row.id),
                    photos=row_photos,
                    photo_urls=urls,
                    resolved_after_photo_url=after_url,
                )
            )
        )
    return MapViewportResponse(
        tier=tier,
        zoom=zoom,
        total_matching=total_matching,
        pins=pins,
        truncated=truncated,
    )


async def list_markers_service(
    db: AsyncSession,
    *,
    settings: Settings,
    current_user_id: str | None,
    min_lat: float,
    min_lng: float,
    max_lat: float,
    max_lng: float,
    zoom: float,
    include_resolved: bool,
    category: IssueCategoryEnum | None,
    report_status: ReportStatusEnum | None,
    province_code: str | None,
    limit: int | None,
) -> ReportMarkersResponse:
    """Lightweight map markers & clusters without comments, timeline, or photo blobs."""
    tier = SpatialService.zoom_tier_for(zoom)
    if min_lat > max_lat or min_lng > max_lng:
        return ReportMarkersResponse(zoom_tier=tier)

    max_pins = settings.viewport_max_pins
    effective_limit = min(limit, max_pins) if limit is not None else max_pins
    filters = report_repo.build_viewport_filters(
        db,
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        province_code=province_code,
        category=category,
        report_status=report_status,
        include_resolved=include_resolved,
    )

    if tier == ClusterTierEnum.PROVINCE:
        agg_rows = await report_repo.fetch_province_aggregates(db, filters)
        provinces, total_matching = SpatialService.build_province_clusters_from_aggregates(agg_rows)
        return ReportMarkersResponse(
            markers=[],
            clusters=list(provinces),
            zoom_tier=tier,
            total_in_viewport=total_matching,
            truncated=False,
        )

    if tier == ClusterTierEnum.AREA:
        rows = await report_repo.fetch_area_marker_rows(db, filters)
        areas, singletons = SpatialService.bucket_area_rows(rows, zoom=zoom)
        truncated = len(singletons) > effective_limit
        if truncated:
            singletons = singletons[:effective_limit]
        joined_ids = await report_repo.fetch_user_joined_report_ids(
            db, current_user_id, [row.id for row in singletons]
        )
        markers = [row_to_marker_item(row, joined=row.id in joined_ids) for row in singletons]
        return ReportMarkersResponse(
            markers=markers,
            clusters=list(areas),
            zoom_tier=tier,
            total_in_viewport=len(rows),
            truncated=truncated,
        )

    rows, total_in_viewport, truncated = await report_repo.fetch_viewport_markers(
        db, filters, limit=effective_limit
    )
    joined_ids = await report_repo.fetch_user_joined_report_ids(
        db, current_user_id, [row.id for row in rows]
    )
    markers = [row_to_marker_item(row, joined=row.id in joined_ids) for row in rows]
    return ReportMarkersResponse(
        markers=markers,
        clusters=[],
        zoom_tier=tier,
        total_in_viewport=total_in_viewport,
        truncated=truncated,
    )


async def find_idempotent_report_service(
    db: AsyncSession,
    storage: ObjectStorage,
    *,
    settings: Settings,
    idempotency_key: str,
    current_user_id: str | None,
) -> ReportResponse | None:
    """Return an existing report when `client_report_id` matches, or raise 409 on cross-user."""
    if getattr(db, "is_stub", False):
        return None
    existing_row = await report_repo.fetch_report_by_client_id(db, idempotency_key)
    if existing_row is None:
        return None
    if (
        existing_row.reporter_user_id is not None
        and current_user_id is not None
        and existing_row.reporter_user_id != current_user_id
    ):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Idempotency key belongs to another user.",
        )
    user_support = await report_repo.fetch_user_support(db, current_user_id, existing_row.id)
    row_photos = list(existing_row.photos)
    urls, after_url = await presign_report_photos(
        storage,
        existing_row,
        row_photos,
        ttl_seconds=settings.s3_presign_ttl_seconds,
    )
    return report_to_response(
        existing_row,
        current_user_id=current_user_id,
        comments=list(existing_row.comments),
        timeline=list(existing_row.timeline_entries),
        user_support=user_support,
        photos=row_photos,
        photo_urls=urls,
        resolved_after_photo_url=after_url,
    )


async def create_report_service(
    db: AsyncSession,
    storage: ObjectStorage,
    ai_service: AiProxyService,
    *,
    settings: Settings,
    payload: ReportCreateRequest,
    current_user_id: str | None,
    idempotency_key: str | None,
    rate_key: str,
    request_path: str,
    request_method: str,
) -> ReportResponse:
    """Validate, strip EXIF, verify AI & duplicates, upload photo, and persist a new report."""
    if not is_inside_cambodia(payload.lat, payload.lng):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Coordinates must be inside Cambodia bounds (lat 9.9..14.7, lng 102.3..107.7).",
        )

    ai_enforcement_active = bool(ai_service.settings.gemini_api_key.strip())
    if ai_enforcement_active and not payload.photo_base64:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail={
                "code": "photo_required",
                "english_reason": "A verified photo of the civic issue is required.",
                "khmer_reason": "តម្រូវឱ្យមានរូបភាពពិតប្រាកដនៃបញ្ហាហេដ្ឋារចនាសម្ព័ន្ធសាធារណៈ។",
            },
        )

    exif_stripped = payload.exif_stripped
    stripped_bytes: bytes | None = None
    detected_mime: str | None = None
    stripped_photo_data_uri: str | None = None
    photo_sha256: str | None = None
    if payload.photo_base64:
        try:
            raw_bytes, detected_mime = decode_base64_image(
                payload.photo_base64,
                max_bytes=AiProxyService.MAX_IMAGE_BYTES,
                min_bytes=AiProxyService.MIN_IMAGE_BYTES if ai_enforcement_active else 0,
            )
        except MediaPayloadTooLargeError as exc:
            security_event(
                "rejected_upload",
                path=request_path,
                method=request_method,
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                reason="photo_too_large",
                user_id=current_user_id,
            )
            raise HTTPException(
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                detail=str(exc),
            ) from exc
        except MediaInvalidError as exc:
            security_event(
                "rejected_upload",
                path=request_path,
                method=request_method,
                status_code=status.HTTP_400_BAD_REQUEST,
                reason="invalid_image_payload",
                user_id=current_user_id,
            )
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(exc),
            ) from exc

        stripped_bytes = (
            strip_jpeg_metadata(raw_bytes) if detected_mime == "image/jpeg" else raw_bytes
        )
        exif_stripped = True
        photo_sha256 = hashlib.sha256(stripped_bytes).hexdigest()
        stripped_photo_data_uri = (
            f"data:{detected_mime};base64,{base64.b64encode(stripped_bytes).decode('ascii')}"
        )

        if await report_repo.find_duplicate_open_photo(db, photo_sha256) is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail={
                    "code": "duplicate_photo",
                    "english_reason": "This exact photo is already attached to an open report.",
                    "khmer_reason": "រូបភាពនេះត្រូវបានប្រើក្នុងរបាយការណ៍ដែលកំពុងបើករួចហើយ។",
                },
            )

        if ai_enforcement_active:
            token_valid = ai_service.verify_photo_verification_token(
                payload.photo_verification_token,
                photo_sha256,
            )
            if not token_valid:
                try:
                    ai_res = await ai_service.classify_issue(
                        ClassifyIssueRequest(
                            image_base64=base64.b64encode(stripped_bytes).decode("ascii"),
                            mime_type=detected_mime,
                            language="en",
                            description_hint=None,
                        ),
                        client_key=rate_key,
                    )
                except AiRateLimitError as exc:
                    raise HTTPException(
                        status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                        detail={"code": "ai_rate_limited", "message": str(exc)},
                    ) from exc
                except AiUpstreamResponseError as exc:
                    raise HTTPException(
                        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                        detail={"code": "ai_unavailable", "message": str(exc)},
                    ) from exc

                if not ai_res.is_civic_issue:
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                        detail={
                            "code": "not_civic_issue",
                            "english_reason": ai_res.english_reason
                            or "Photo does not clearly show a public civic infrastructure issue.",
                            "khmer_reason": ai_res.khmer_reason
                            or "រូបភាពនេះមិនបង្ហាញច្បាស់ពីបញ្ហាហេដ្ឋារចនាសម្ព័ន្ធសាធារណៈទេ។",
                        },
                    )

    await ensure_user_exists(db, current_user_id)
    nearby_duplicate_ids: list[str] = []
    if not payload.force_create_new:
        candidate_rows = await report_repo.fetch_open_reports_for_clustering(
            db,
            category=payload.category,
            lat=payload.lat,
            lng=payload.lng,
            radius_meters=200.0,
        )
        user_support_map = await report_repo.fetch_user_supports_map(
            db, current_user_id, [r.id for r in candidate_rows]
        )
        candidate_responses = [
            report_to_response(
                r,
                current_user_id=current_user_id,
                user_support=user_support_map.get(r.id),
            )
            for r in candidate_rows
        ]
        if current_user_id is not None and SpatialService.has_self_duplicate_within_50m(
            reports=candidate_responses,
            lat=payload.lat,
            lng=payload.lng,
            category=payload.category,
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="You already reported or joined an open issue of this category within 50m.",
            )
        nearby_matches = SpatialService.find_nearby_duplicates(
            reports=candidate_responses,
            lat=payload.lat,
            lng=payload.lng,
            category=payload.category,
        )
        nearby_duplicate_ids = [match.id for match, _dist in nearby_matches]

    road_class = RoadClass(payload.road_class.value)
    routing = GisRoutingService.assign_agency(
        lat=payload.lat,
        lng=payload.lng,
        category=payload.category,
        road_class=road_class,
        province_code=payload.province_code,
    )
    breakdown = PriorityCalculator.calculate(
        traffic_score=road_class.traffic_score,
        severity_score=payload.severity,
        report_count=1,
    )

    now = datetime.now(UTC)
    report_id = f"#SC-{uuid4().hex[:5].upper()}"
    kh_title = payload.khmer_title.strip() or f"របាយការណ៍ {payload.category.value}"
    en_title = payload.english_title.strip() or f"Civic {payload.category.value} report"
    loc_label = f"{payload.lat:.4f}, {payload.lng:.4f}"
    kh_loc = payload.khmer_location.strip() or routing.khmer_province or loc_label
    en_loc = payload.english_location.strip() or routing.english_province or loc_label

    report = Report(
        id=report_id,
        client_report_id=idempotency_key,
        category=payload.category.value,
        khmer_title=kh_title,
        english_title=en_title,
        description=payload.description.strip(),
        khmer_location=kh_loc,
        english_location=en_loc,
        lat=payload.lat,
        lng=payload.lng,
        geom=SpatialService.to_wkt_point(payload.lat, payload.lng),
        province_code=routing.province_code,
        khmer_province=routing.khmer_province,
        english_province=routing.english_province,
        road_class=road_class.value,
        severity=payload.severity,
        affected_citizens=1,
        priority_raw=breakdown.raw_score,
        priority_level=breakdown.level,
        status=ReportStatusEnum.SUBMITTED.value,
        khmer_agency=routing.khmer_agency,
        english_agency=routing.english_agency,
        reporter_user_id=current_user_id,
        is_anonymous=payload.is_anonymous,
        exif_stripped=exif_stripped,
        location_verification_tier=(
            payload.location_verification_tier.value if payload.location_verification_tier else None
        ),
        voice_transcript=payload.voice_transcript,
        before_date_label=now.strftime("%Y-%m-%d"),
        after_date_label="",
        fixed_duration_khmer="",
        fixed_duration_english="",
        created_at=now,
        updated_at=now,
    )
    timeline_entries = [
        ReportTimelineEntry(
            report_id=report_id,
            stage=ReportStatusEnum.SUBMITTED.value,
            khmer_title="បានទទួល",
            english_title="Received",
            khmer_subtitle=routing.khmer_agency,
            english_subtitle=routing.english_agency,
            complete=True,
            timestamp=now,
        ),
        ReportTimelineEntry(
            report_id=report_id,
            stage=ReportStatusEnum.SCHEDULED.value,
            khmer_title="បានផ្ទៀងផ្ទាត់ និងកំណត់អាទិភាព",
            english_title="Verified & prioritised",
            khmer_subtitle=f"P{breakdown.level} · {breakdown.khmer_sla}",
            english_subtitle=f"P{breakdown.level} · {breakdown.english_sla}",
            complete=False,
            timestamp=now,
        ),
        ReportTimelineEntry(
            report_id=report_id,
            stage=ReportStatusEnum.CREW_DISPATCHED.value,
            khmer_title="ក្រុមជួសជុលនៅទីតាំង",
            english_title="Crew on-site",
            khmer_subtitle="រង់ចាំការចាត់តាំងក្រុមជួសជុល",
            english_subtitle="Awaiting crew dispatch",
            complete=False,
            timestamp=now,
        ),
        ReportTimelineEntry(
            report_id=report_id,
            stage=ReportStatusEnum.RESOLVED.value,
            khmer_title="បានដោះស្រាយ",
            english_title="Resolved",
            khmer_subtitle="ប៉ាន់ស្មាន · តម្រូវឲ្យមានរូបភាពបញ្ជាក់ក្រោយជួសជុល",
            english_subtitle="Est. · Before & After photo required to close",
            complete=False,
            timestamp=now,
        ),
    ]

    uploaded_key: str | None = None
    photo_rows: list[ReportPhoto] = []
    if stripped_bytes is not None and detected_mime is not None:
        uploaded_key = build_report_photo_key(report_id, detected_mime, after_proof=False)
        await storage.put(uploaded_key, stripped_bytes, content_type=detected_mime)
        inline_or_key = (
            stripped_photo_data_uri
            if settings.photo_legacy_inline and stripped_photo_data_uri is not None
            else uploaded_key
        )
        photo_rows.append(
            ReportPhoto(
                report_id=report_id,
                object_key=inline_or_key,
                storage_key=uploaded_key,
                content_type=detected_mime,
                size_bytes=len(stripped_bytes),
                photo_sha256=photo_sha256,
                is_after_proof=False,
                exif_stripped=True,
            )
        )

    db.add(report)
    db.add_all(timeline_entries)
    db.add_all(photo_rows)
    try:
        await db.commit()
    except Exception:
        if uploaded_key is not None:
            try:
                await storage.delete(uploaded_key)
            except Exception:
                logger.warning(
                    "Compensating storage delete failed for key=%s",
                    uploaded_key,
                    exc_info=True,
                )
        raise

    urls, after_url = await presign_report_photos(
        storage,
        report,
        photo_rows,
        ttl_seconds=settings.s3_presign_ttl_seconds,
    )
    return report_to_response(
        report,
        current_user_id=current_user_id,
        comments=[],
        timeline=timeline_entries,
        supports=[],
        photos=photo_rows,
        photo_urls=urls,
        resolved_after_photo_url=after_url,
        nearby_duplicate_ids=nearby_duplicate_ids,
    )


async def get_report_detail_service(
    db: AsyncSession,
    storage: ObjectStorage,
    *,
    settings: Settings,
    report_id: str,
    current_user_id: str | None,
) -> ReportResponse:
    """Fetch a single report with timeline & comments."""
    row = await report_repo.fetch_report_by_id(db, report_id, with_children=True)
    if row is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found.")
    user_support = await report_repo.fetch_user_support(db, current_user_id, report_id)
    row_photos = list(row.photos)
    urls, after_url = await presign_report_photos(
        storage, row, row_photos, ttl_seconds=settings.s3_presign_ttl_seconds
    )
    return report_to_response(
        row,
        current_user_id=current_user_id,
        comments=list(row.comments),
        timeline=list(row.timeline_entries),
        user_support=user_support,
        photos=row_photos,
        photo_urls=urls,
        resolved_after_photo_url=after_url,
    )


async def quick_edit_report_service(
    db: AsyncSession,
    storage: ObjectStorage,
    *,
    settings: Settings,
    report_id: str,
    payload: ReportQuickEditRequest,
    current_user: TokenClaims,
) -> ReportResponse:
    """Quick-edit description & severity within the 15-min `submitted` window."""
    row = await report_repo.fetch_report_by_id(db, report_id, with_children=True)
    if row is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found.")
    is_admin = current_user.role in {UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN}
    if row.reporter_user_id != current_user.sub and not is_admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the original reporter or authority staff can edit this report.",
        )
    if row.status != ReportStatusEnum.SUBMITTED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Quick edit is only allowed while status is 'submitted'.",
        )
    created = as_utc(row.created_at) or row.created_at
    if datetime.now(UTC) - created > _WITHDRAWAL_WINDOW:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="15-minute quick-edit window has expired.",
        )

    row.description = payload.description.strip()
    row.severity = payload.severity
    breakdown = PriorityCalculator.calculate(
        traffic_score=RoadClass(row.road_class).traffic_score,
        severity_score=row.severity,
        report_count=row.affected_citizens,
    )
    row.priority_raw = breakdown.raw_score
    row.priority_level = breakdown.level
    await db.commit()

    user_support = await report_repo.fetch_user_support(db, current_user.sub, report_id)
    row_photos = list(row.photos)
    urls, after_url = await presign_report_photos(
        storage, row, row_photos, ttl_seconds=settings.s3_presign_ttl_seconds
    )
    return report_to_response(
        row,
        current_user_id=current_user.sub,
        comments=list(row.comments),
        timeline=list(row.timeline_entries),
        user_support=user_support,
        photos=row_photos,
        photo_urls=urls,
        resolved_after_photo_url=after_url,
    )


async def withdraw_report_service(
    db: AsyncSession,
    storage: ObjectStorage,
    *,
    report_id: str,
    current_user: TokenClaims,
) -> dict[str, str]:
    """Withdraw a report within the 15-min `submitted` window and remove S3 objects."""
    row = await report_repo.fetch_report_by_id(db, report_id, with_children=True)
    if row is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found.")
    is_admin = current_user.role in {UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN}
    if row.reporter_user_id != current_user.sub and not is_admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only the original reporter or authority staff can withdraw this report.",
        )
    if row.status != ReportStatusEnum.SUBMITTED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Report can only be withdrawn while status is 'submitted'.",
        )
    created = as_utc(row.created_at) or row.created_at
    if datetime.now(UTC) - created > _WITHDRAWAL_WINDOW:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="15-minute withdrawal window has expired.",
        )

    keys_to_delete = [p.storage_key for p in row.photos if p.storage_key]
    if row.resolved_after_object_key and row.resolved_after_object_key.startswith("reports/"):
        keys_to_delete.append(row.resolved_after_object_key)

    await db.delete(row)
    await db.commit()

    for key in dict.fromkeys(keys_to_delete):
        try:
            await storage.delete(key)
        except Exception:
            logger.warning("Failed to delete storage object key=%s on withdraw", key, exc_info=True)

    return {"status": "withdrawn", "report_id": report_id}


async def rate_report_service(
    db: AsyncSession,
    storage: ObjectStorage,
    *,
    settings: Settings,
    report_id: str,
    payload: ReportRatingRequest,
    current_user: TokenClaims,
) -> ReportResponse:
    """Record a citizen's 1–5 satisfaction rating on a resolved repair."""
    row = await report_repo.fetch_report_by_id(db, report_id, with_children=True)
    if row is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Report not found.")
    user_support = await report_repo.fetch_user_support(db, current_user.sub, report_id)
    is_creator = row.reporter_user_id is not None and row.reporter_user_id == current_user.sub
    is_supporter = user_support is not None
    is_admin = current_user.role in {UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN}
    if not (is_creator or is_supporter or is_admin):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                "Only the original reporter, a supporter, or authority staff can rate this report."
            ),
        )
    if row.status != ReportStatusEnum.RESOLVED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Only resolved reports can be rated.",
        )
    row.citizen_rating = payload.rating
    await db.commit()

    row_photos = list(row.photos)
    urls, after_url = await presign_report_photos(
        storage, row, row_photos, ttl_seconds=settings.s3_presign_ttl_seconds
    )
    return report_to_response(
        row,
        current_user_id=current_user.sub,
        comments=list(row.comments),
        timeline=list(row.timeline_entries),
        user_support=user_support,
        photos=row_photos,
        photo_urls=urls,
        resolved_after_photo_url=after_url,
    )
