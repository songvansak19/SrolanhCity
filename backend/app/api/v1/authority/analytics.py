from __future__ import annotations

from datetime import UTC, datetime
from typing import Annotated

import sqlalchemy as sa
from fastapi import APIRouter, Depends, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.core.auth import TokenClaims, UserRole, require_roles
from app.core.permissions import (
    agency_scope_clause,
    effective_staff_province,
    resolve_staff_agency,
)
from app.core.priority import PriorityCalculator
from app.db.models.report import Report
from app.db.session import get_db
from app.schemas.authority import (
    AuthorityKpisOut,
    HeatmapFeature,
    HeatmapFeatureProperties,
    ProvinceHeatmapFeatureCollection,
)
from app.schemas.report import ReportStatusEnum
from app.services.analytics import _PROVINCE_COORDS
from app.services.cache import AnalyticsCache, get_analytics_cache

router = APIRouter(prefix="/authority/analytics", tags=["Authority Analytics"])

_STAFF_GUARD = require_roles(UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN)
DbSession = Annotated[AsyncSession, Depends(get_db)]
StaffUser = Annotated[TokenClaims, Depends(_STAFF_GUARD)]


def _as_utc(dt: datetime) -> datetime:
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=UTC)


async def _scope_filters(
    request: Request,
    db: AsyncSession,
    staff: TokenClaims,
    province_code: str | None,
) -> tuple[list[sa.ColumnElement[bool]], str]:
    scoped_province = effective_staff_province(staff, province_code, path=request.url.path)
    staff_agency = await resolve_staff_agency(db, staff)
    agency_filter = agency_scope_clause(staff, staff_agency=staff_agency)
    filters: list[sa.ColumnElement[bool]] = []
    if scoped_province:
        filters.append(Report.province_code == scoped_province)
    if agency_filter is not None:
        filters.append(agency_filter)
    agency_key = (
        staff.agency_code.strip()
        if staff.role == UserRole.AGENCY_STAFF and staff.agency_code
        else "all"
    )
    scope_key = f"{scoped_province or 'all'}:{agency_key}"
    return filters, scope_key


@router.get("/kpis", response_model=AuthorityKpisOut)
async def get_authority_kpis(
    request: Request,
    db: DbSession,
    staff: StaffUser,
    cache: Annotated[AnalyticsCache, Depends(get_analytics_cache)],
    province_code: str | None = None,
) -> AuthorityKpisOut:
    """Compute Ministry MTTR, open P5 criticals, and SLA breach metrics via SQL."""
    filters, scope_key = await _scope_filters(request, db, staff, province_code)
    cache_key = f"{AnalyticsCache.ANALYTICS_PREFIX}kpis:{scope_key}"
    cached = await cache.get_json(cache_key)
    if cached is not None:
        return AuthorityKpisOut.model_validate(cached)

    resolved_status = ReportStatusEnum.RESOLVED.value

    summary_stmt = sa.select(
        sa.func.count(Report.id),
        sa.func.count(sa.case((Report.status != resolved_status, 1))),
        sa.func.count(
            sa.case(
                (
                    sa.and_(Report.status != resolved_status, Report.priority_level == 5),
                    1,
                )
            )
        ),
        sa.func.count(sa.case((Report.status == resolved_status, 1))),
    ).where(*filters)
    summary_row = (await db.execute(summary_stmt)).first()
    total_reports = int(summary_row[0] or 0) if summary_row is not None else 0
    open_reports = int(summary_row[1] or 0) if summary_row is not None else 0
    critical_p5_count = int(summary_row[2] or 0) if summary_row is not None else 0
    resolved_count = int(summary_row[3] or 0) if summary_row is not None else 0

    prov_stmt = (
        sa.select(Report.province_code, sa.func.count(Report.id))
        .where(*filters)
        .group_by(Report.province_code)
    )
    by_province = {str(p): int(c) for p, c in (await db.execute(prov_stmt)).all()}

    agency_stmt = (
        sa.select(Report.english_agency, sa.func.count(Report.id))
        .where(*filters, Report.english_agency != "")
        .group_by(Report.english_agency)
    )
    by_agency = {str(a): int(c) for a, c in (await db.execute(agency_stmt)).all()}

    sla_stmt = sa.select(
        Report.status,
        Report.priority_level,
        Report.created_at,
        Report.resolved_at,
    ).where(*filters)
    sla_rows = (await db.execute(sla_stmt)).all()

    now = datetime.now(UTC)
    sla_breach_count = 0
    mttr_hours_samples: list[float] = []
    for row_status, priority_level, created_at, resolved_at in sla_rows:
        level = int(priority_level or 2)
        sla_hours = PriorityCalculator.tier_for_level(level).sla_hours
        created_utc = _as_utc(created_at)
        if row_status == resolved_status:
            if resolved_at is not None:
                elapsed_h = max(0.0, (_as_utc(resolved_at) - created_utc).total_seconds() / 3600.0)
                mttr_hours_samples.append(elapsed_h)
                if elapsed_h > sla_hours:
                    sla_breach_count += 1
        else:
            age_h = max(0.0, (now - created_utc).total_seconds() / 3600.0)
            if age_h > sla_hours:
                sla_breach_count += 1

    avg_mttr = (
        round(sum(mttr_hours_samples) / len(mttr_hours_samples), 2) if mttr_hours_samples else None
    )

    result = AuthorityKpisOut(
        total_reports=total_reports,
        open_reports=open_reports,
        critical_p5_count=critical_p5_count,
        resolved_count=resolved_count,
        avg_mttr_hours=avg_mttr,
        sla_breach_count=sla_breach_count,
        by_province=by_province,
        by_agency=by_agency,
    )
    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    await cache.set_json(
        cache_key,
        result.model_dump(mode="json"),
        ttl_seconds=app_settings.analytics_cache_ttl_seconds,
    )
    return result


@router.get("/heatmap", response_model=ProvinceHeatmapFeatureCollection)
async def get_province_heatmap(
    request: Request,
    db: DbSession,
    staff: StaffUser,
    cache: Annotated[AnalyticsCache, Depends(get_analytics_cache)],
    province_code: str | None = None,
) -> ProvinceHeatmapFeatureCollection:
    """Build GeoJSON FeatureCollection of provincial report density & priority via SQL."""
    filters, scope_key = await _scope_filters(request, db, staff, province_code)
    cache_key = f"{AnalyticsCache.ANALYTICS_PREFIX}heatmap:{scope_key}"
    cached = await cache.get_json(cache_key)
    if cached is not None:
        return ProvinceHeatmapFeatureCollection.model_validate(cached)
    stmt = (
        sa.select(
            Report.province_code,
            sa.func.min(Report.english_province),
            sa.func.count(Report.id),
            sa.func.count(sa.case((Report.priority_level == 5, 1))),
            sa.func.avg(Report.priority_raw),
            sa.func.avg(Report.lat),
            sa.func.avg(Report.lng),
        )
        .where(*filters)
        .group_by(Report.province_code)
    )
    rows = (await db.execute(stmt)).all()

    features: list[HeatmapFeature] = []
    for p_code, min_en_name, count_val, p5_count, avg_raw, avg_lat, avg_lng in rows:
        coords = _PROVINCE_COORDS.get(p_code)
        if coords is not None:
            center_lat, center_lng, en_name = coords
        else:
            center_lat = float(avg_lat or 0.0)
            center_lng = float(avg_lng or 0.0)
            en_name = str(min_en_name or p_code)

        features.append(
            HeatmapFeature(
                geometry={
                    "type": "Point",
                    "coordinates": [center_lng, center_lat],
                },
                properties=HeatmapFeatureProperties(
                    province_code=str(p_code),
                    english_province=en_name,
                    report_count=int(count_val or 0),
                    critical_p5_count=int(p5_count or 0),
                    avg_priority_raw=round(float(avg_raw or 2.0), 2),
                ),
            )
        )
    result = ProvinceHeatmapFeatureCollection(features=features)
    app_settings = getattr(request.app.state, "settings", None) or get_settings()
    await cache.set_json(
        cache_key,
        result.model_dump(mode="json"),
        ttl_seconds=app_settings.analytics_cache_ttl_seconds,
    )
    return result
