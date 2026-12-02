from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.v1.ai import AiServiceDep
from app.api.v1.ws import report_ws_manager
from app.config import get_settings
from app.core.auth import (
    TokenClaims,
    get_current_user,
    get_current_user_optional,
)
from app.db.session import get_db
from app.schemas.ai import IssueCategoryEnum
from app.schemas.report import (
    MapViewportResponse,
    ReportCreateRequest,
    ReportMarkersResponse,
    ReportQuickEditRequest,
    ReportRatingRequest,
    ReportResponse,
    ReportStatusEnum,
)
from app.services import report_service
from app.services.ai_proxy import AiRateLimitError
from app.services.cache import invalidate_analytics_cache
from app.services.rate_limit import (
    RateLimiterUnavailableError,
    enforce_rate_limit,
    get_rate_limiter_for_settings,
    report_create_limit_for_role,
)
from app.services.report_service import presign_report_photos, report_to_response
from app.services.storage import ObjectStorage, get_storage

router = APIRouter(prefix="/reports", tags=["Citizen Reports"])

DbSession = Annotated[AsyncSession, Depends(get_db)]
CurrentUser = Annotated[TokenClaims, Depends(get_current_user)]
OptionalUser = Annotated[TokenClaims | None, Depends(get_current_user_optional)]

_presign_report_photos = presign_report_photos
__all__ = ["get_report_create_limiter", "report_to_response", "router"]


def get_report_create_limiter(request: Request) -> object:
    """Dependency returning the report-creation sliding-window rate limiter."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    return get_rate_limiter_for_settings(settings)


@router.get("", response_model=MapViewportResponse)
async def list_reports_viewport(
    db: DbSession,
    current_user: OptionalUser,
    storage: Annotated[ObjectStorage, Depends(get_storage)],
    min_lat: Annotated[float, Query(ge=-90.0, le=90.0)] = 9.9,
    min_lng: Annotated[float, Query(ge=-180.0, le=180.0)] = 102.3,
    max_lat: Annotated[float, Query(ge=-90.0, le=90.0)] = 14.7,
    max_lng: Annotated[float, Query(ge=-180.0, le=180.0)] = 107.7,
    zoom: Annotated[float, Query(ge=1.0, le=22.0)] = 13.0,
    province_code: Annotated[str | None, Query()] = None,
    category: Annotated[IssueCategoryEnum | None, Query()] = None,
    include_resolved: Annotated[bool, Query()] = True,
    limit: Annotated[int | None, Query(ge=1)] = None,
) -> MapViewportResponse:
    """Two-stage viewport bbox + 3-tier zoom clustering matching `buildMapViewportQuery`."""
    return await report_service.list_viewport_service(
        db,
        storage,
        settings=get_settings(),
        current_user_id=current_user.sub if current_user else None,
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        zoom=zoom,
        province_code=province_code,
        category=category,
        include_resolved=include_resolved,
        limit=limit,
    )


@router.get("/markers", response_model=ReportMarkersResponse)
async def list_report_markers(
    db: DbSession,
    current_user: OptionalUser,
    min_lat: Annotated[float, Query(ge=-90.0, le=90.0)] = 9.9,
    min_lng: Annotated[float, Query(ge=-180.0, le=180.0)] = 102.3,
    max_lat: Annotated[float, Query(ge=-90.0, le=90.0)] = 14.7,
    max_lng: Annotated[float, Query(ge=-180.0, le=180.0)] = 107.7,
    zoom: Annotated[float, Query(ge=1.0, le=22.0)] = 15.0,
    include_resolved: Annotated[bool, Query()] = True,
    category: Annotated[IssueCategoryEnum | None, Query()] = None,
    report_status: Annotated[ReportStatusEnum | None, Query(alias="status")] = None,
    province_code: Annotated[str | None, Query()] = None,
    limit: Annotated[int | None, Query(ge=1)] = None,
) -> ReportMarkersResponse:
    """Lightweight map markers & clusters without comments, timeline, or photo blobs."""
    return await report_service.list_markers_service(
        db,
        settings=get_settings(),
        current_user_id=current_user.sub if current_user else None,
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        zoom=zoom,
        include_resolved=include_resolved,
        category=category,
        report_status=report_status,
        province_code=province_code,
        limit=limit,
    )


@router.post("", response_model=ReportResponse, status_code=status.HTTP_201_CREATED)
async def create_report(
    payload: ReportCreateRequest,
    request: Request,
    db: DbSession,
    current_user: OptionalUser,
    ai_service: AiServiceDep,
    create_limiter: Annotated[object, Depends(get_report_create_limiter)],
    storage: Annotated[ObjectStorage, Depends(get_storage)],
) -> ReportResponse:
    """Create a civic report with bounds, AI photo guard, EXIF stripping, GIS & priority."""
    uid = current_user.sub if current_user else None
    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    idempotency_key = (
        payload.client_report_id or request.headers.get("Idempotency-Key") or ""
    ).strip() or None

    if idempotency_key is not None:
        existing = await report_service.find_idempotent_report_service(
            db,
            storage,
            settings=app_settings,
            idempotency_key=idempotency_key,
            current_user_id=uid,
        )
        if existing is not None:
            return existing

    rate_key = uid or (request.client.host if request.client else "anonymous")
    role = current_user.role if current_user else None
    try:
        await enforce_rate_limit(
            create_limiter,
            f"report_create:{rate_key}",
            max_requests=report_create_limit_for_role(app_settings, role),
            window_seconds=3600,
        )
    except AiRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail={"code": "rate_limited", "message": str(exc)},
        ) from exc
    except RateLimiterUnavailableError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={"code": "rate_limiter_unavailable", "message": str(exc)},
        ) from exc

    created = await report_service.create_report_service(
        db,
        storage,
        ai_service,
        settings=app_settings,
        payload=payload,
        current_user_id=uid,
        idempotency_key=idempotency_key,
        rate_key=rate_key,
        request_path=request.url.path,
        request_method=request.method,
    )
    await invalidate_analytics_cache(request)
    await report_ws_manager.broadcast_reports_updated(report_id=created.id)
    return created


@router.get("/{report_id}", response_model=ReportResponse)
async def get_report_detail(
    report_id: str,
    request: Request,
    db: DbSession,
    current_user: OptionalUser,
    storage: Annotated[ObjectStorage, Depends(get_storage)],
) -> ReportResponse:
    """Fetch a single report with timeline & comments."""
    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    return await report_service.get_report_detail_service(
        db,
        storage,
        settings=app_settings,
        report_id=report_id,
        current_user_id=current_user.sub if current_user else None,
    )


@router.patch("/{report_id}", response_model=ReportResponse)
async def quick_edit_report(
    report_id: str,
    payload: ReportQuickEditRequest,
    request: Request,
    db: DbSession,
    current_user: CurrentUser,
    storage: Annotated[ObjectStorage, Depends(get_storage)],
) -> ReportResponse:
    """Quick-edit description & severity within the 15-min `submitted` window."""
    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    updated = await report_service.quick_edit_report_service(
        db,
        storage,
        settings=app_settings,
        report_id=report_id,
        payload=payload,
        current_user=current_user,
    )
    await invalidate_analytics_cache(request)
    await report_ws_manager.broadcast_reports_updated(report_id=updated.id)
    return updated


@router.delete("/{report_id}", status_code=status.HTTP_200_OK)
async def withdraw_report(
    report_id: str,
    request: Request,
    db: DbSession,
    current_user: CurrentUser,
    storage: Annotated[ObjectStorage, Depends(get_storage)],
) -> dict[str, str]:
    """Withdraw a report within the 15-min `submitted` window."""
    result = await report_service.withdraw_report_service(
        db,
        storage,
        report_id=report_id,
        current_user=current_user,
    )
    await invalidate_analytics_cache(request)
    await report_ws_manager.broadcast_reports_updated(report_id=report_id)
    return result


@router.post("/{report_id}/rating", response_model=ReportResponse)
async def rate_resolved_report(
    report_id: str,
    payload: ReportRatingRequest,
    request: Request,
    db: DbSession,
    current_user: CurrentUser,
    storage: Annotated[ObjectStorage, Depends(get_storage)],
) -> ReportResponse:
    """Record a citizen's 1–5 satisfaction rating on a resolved repair."""
    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    updated = await report_service.rate_report_service(
        db,
        storage,
        settings=app_settings,
        report_id=report_id,
        payload=payload,
        current_user=current_user,
    )
    await invalidate_analytics_cache(request)
    await report_ws_manager.broadcast_reports_updated(report_id=updated.id)
    return updated
