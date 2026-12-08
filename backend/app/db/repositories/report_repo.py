from __future__ import annotations

from typing import Any

import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import joinedload, selectinload
from sqlalchemy.sql.elements import ColumnElement

from app.db.models.report import Report, ReportComment, ReportPhoto, ReportSupport
from app.db.models.user import User
from app.schemas.ai import IssueCategoryEnum
from app.schemas.report import ReportStatusEnum
from app.services.spatial import SpatialService

_MARKER_COLUMNS = (
    Report.id,
    Report.lat,
    Report.lng,
    Report.category,
    Report.status,
    Report.severity,
    Report.priority_raw,
    Report.priority_level,
    Report.khmer_title,
    Report.english_title,
    Report.province_code,
    Report.affected_citizens,
    Report.created_at,
)


def is_postgresql(db: AsyncSession) -> bool:
    """Return True when the active SQLAlchemy session is connected to PostgreSQL."""
    if getattr(db, "is_stub", False):
        return False
    try:
        bind = db.get_bind()
    except Exception:
        return False
    dialect = getattr(bind, "dialect", None)
    return getattr(dialect, "name", "") == "postgresql"


async def fetch_user_supports_map(
    db: AsyncSession,
    user_id: str | None,
    report_ids: list[str],
) -> dict[str, ReportSupport]:
    """Fetch only the current user's `ReportSupport` rows for `report_ids`."""
    if user_id is None or not report_ids:
        return {}
    stmt = sa.select(ReportSupport).where(
        ReportSupport.user_id == user_id,
        ReportSupport.report_id.in_(report_ids),
    )
    rows = list((await db.execute(stmt)).scalars().all())
    return {row.report_id: row for row in rows}


async def fetch_user_support(
    db: AsyncSession,
    user_id: str | None,
    report_id: str,
) -> ReportSupport | None:
    """Fetch only the current user's `ReportSupport` row for `report_id`, if any."""
    if user_id is None:
        return None
    stmt = sa.select(ReportSupport).where(
        ReportSupport.report_id == report_id,
        ReportSupport.user_id == user_id,
    )
    return (await db.execute(stmt)).scalar_one_or_none()


async def fetch_user_joined_report_ids(
    db: AsyncSession,
    user_id: str | None,
    report_ids: list[str],
) -> set[str]:
    """Fetch the subset of `report_ids` joined by `user_id`."""
    if user_id is None or not report_ids:
        return set()
    stmt = sa.select(ReportSupport.report_id).where(
        ReportSupport.user_id == user_id,
        ReportSupport.report_id.in_(report_ids),
    )
    return set((await db.execute(stmt)).scalars().all())


def build_viewport_filters(
    db: AsyncSession,
    *,
    min_lat: float,
    min_lng: float,
    max_lat: float,
    max_lng: float,
    province_code: str | None = None,
    category: IssueCategoryEnum | None = None,
    report_status: ReportStatusEnum | None = None,
    include_resolved: bool = True,
) -> list[ColumnElement[bool]]:
    """Build bounding-box and attribute predicates for viewport & marker queries."""
    filters: list[ColumnElement[bool]] = [
        SpatialService.build_bbox_clause(
            min_lat=min_lat,
            min_lng=min_lng,
            max_lat=max_lat,
            max_lng=max_lng,
            use_postgis=is_postgresql(db),
        )
    ]
    if province_code:
        filters.append(Report.province_code == province_code)
    if category:
        filters.append(Report.category == category.value)
    if report_status is not None:
        filters.append(Report.status == report_status.value)
    if not include_resolved:
        filters.append(Report.status != ReportStatusEnum.RESOLVED.value)
    return filters


def province_aggregates_stmt(filters: list[ColumnElement[bool]]) -> sa.Select[Any]:
    """Build SQL aggregate query for province-tier map clusters."""
    resolved_value = ReportStatusEnum.RESOLVED.value
    return (
        sa.select(
            Report.province_code,
            sa.func.min(Report.khmer_province).label("khmer_province"),
            sa.func.min(Report.english_province).label("english_province"),
            sa.func.avg(Report.lat).label("avg_lat"),
            sa.func.avg(Report.lng).label("avg_lng"),
            sa.func.count(Report.id).label("report_count"),
            sa.func.coalesce(
                sa.func.max(
                    sa.case(
                        (Report.status != resolved_value, Report.priority_level),
                        else_=None,
                    )
                ),
                1,
            ).label("max_priority_level"),
            sa.func.sum(
                sa.case((Report.status != resolved_value, 1), else_=0),
            ).label("open_count"),
        )
        .where(*filters)
        .group_by(Report.province_code)
    )


async def fetch_province_aggregates(
    db: AsyncSession,
    filters: list[ColumnElement[bool]],
) -> list[Any]:
    """Execute province-tier aggregate query."""
    return list((await db.execute(province_aggregates_stmt(filters))).all())


async def fetch_area_viewport_rows(
    db: AsyncSession,
    filters: list[ColumnElement[bool]],
) -> list[Any]:
    """Fetch projection rows for area-tier viewport clustering."""
    stmt = (
        sa.select(
            Report.id,
            Report.category,
            Report.khmer_title,
            Report.english_title,
            Report.description,
            Report.khmer_location,
            Report.english_location,
            Report.lat,
            Report.lng,
            Report.province_code,
            Report.khmer_province,
            Report.english_province,
            Report.road_class,
            Report.severity,
            Report.affected_citizens,
            Report.priority_raw,
            Report.priority_level,
            Report.status,
            Report.khmer_agency,
            Report.english_agency,
            Report.reporter_user_id,
            Report.is_anonymous,
            Report.exif_stripped,
            Report.location_verification_tier,
            Report.crew_code,
            Report.voice_transcript,
            Report.citizen_rating,
            Report.resolved_after_object_key,
            Report.before_date_label,
            Report.after_date_label,
            Report.fixed_duration_khmer,
            Report.fixed_duration_english,
            Report.created_at,
        )
        .where(*filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
    )
    return list((await db.execute(stmt)).all())


async def fetch_viewport_reports(
    db: AsyncSession,
    filters: list[ColumnElement[bool]],
    *,
    limit: int,
) -> tuple[list[Report], int, bool]:
    """Fetch eager-loaded single-tier viewport reports up to `limit` plus exact total."""
    stmt = (
        sa.select(Report)
        .options(
            selectinload(Report.comments).options(
                joinedload(ReportComment.user).load_only(User.id, User.avatar_url)
            ),
            selectinload(Report.timeline_entries),
            selectinload(Report.photos),
        )
        .where(*filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
        .limit(limit + 1)
    )
    rows = list((await db.execute(stmt)).scalars().all())
    truncated = len(rows) > limit
    if truncated:
        rows = rows[:limit]
        count_stmt = sa.select(sa.func.count(Report.id)).where(*filters)
        total_matching = int((await db.scalar(count_stmt)) or len(rows))
    else:
        total_matching = len(rows)
    return rows, total_matching, truncated


async def fetch_area_marker_rows(
    db: AsyncSession,
    filters: list[ColumnElement[bool]],
) -> list[Any]:
    """Fetch lightweight marker projection rows for area-tier clustering."""
    stmt = (
        sa.select(*_MARKER_COLUMNS)
        .where(*filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
    )
    return list((await db.execute(stmt)).all())


async def fetch_viewport_markers(
    db: AsyncSession,
    filters: list[ColumnElement[bool]],
    *,
    limit: int,
) -> tuple[list[Any], int, bool]:
    """Fetch lightweight single-tier marker projections up to `limit` plus exact total."""
    stmt = (
        sa.select(*_MARKER_COLUMNS)
        .where(*filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
        .limit(limit + 1)
    )
    rows = list((await db.execute(stmt)).all())
    truncated = len(rows) > limit
    if truncated:
        rows = rows[:limit]
        count_stmt = sa.select(sa.func.count(Report.id)).where(*filters)
        total_in_viewport = int((await db.scalar(count_stmt)) or len(rows))
    else:
        total_in_viewport = len(rows)
    return rows, total_in_viewport, truncated


async def fetch_report_by_id(
    db: AsyncSession,
    report_id: str,
    *,
    with_children: bool = True,
) -> Report | None:
    """Fetch a single report by primary key, optionally eager-loading children."""
    stmt = sa.select(Report).where(Report.id == report_id)
    if with_children:
        stmt = stmt.options(
            selectinload(Report.comments).options(
                joinedload(ReportComment.user).load_only(User.id, User.avatar_url)
            ),
            selectinload(Report.timeline_entries),
            selectinload(Report.photos),
        )
    return (await db.execute(stmt)).scalar_one_or_none()


async def fetch_report_by_client_id(
    db: AsyncSession,
    client_report_id: str,
) -> Report | None:
    """Fetch an existing report by idempotency `client_report_id`."""
    stmt = (
        sa.select(Report)
        .options(
            selectinload(Report.comments).options(
                joinedload(ReportComment.user).load_only(User.id, User.avatar_url)
            ),
            selectinload(Report.timeline_entries),
            selectinload(Report.photos),
        )
        .where(Report.client_report_id == client_report_id)
    )
    return (await db.execute(stmt)).scalar_one_or_none()


async def find_duplicate_open_photo(
    db: AsyncSession,
    photo_sha256: str,
) -> str | None:
    """Return a `ReportPhoto.id` if an open report already uses `photo_sha256`."""
    stmt = (
        sa.select(ReportPhoto.id)
        .join(Report, ReportPhoto.report_id == Report.id)
        .where(
            ReportPhoto.photo_sha256 == photo_sha256,
            ReportPhoto.is_after_proof.is_(False),
            Report.status != ReportStatusEnum.RESOLVED.value,
        )
        .limit(1)
    )
    return (await db.execute(stmt)).scalar_one_or_none()


async def fetch_open_reports_for_clustering(
    db: AsyncSession,
    *,
    category: IssueCategoryEnum,
    lat: float,
    lng: float,
    radius_meters: float = 200.0,
) -> list[Report]:
    """Fetch nearby open reports of the same category for duplicate detection."""
    bbox = SpatialService.build_viewport_bbox_bounds(lat, lng, radius_meters=radius_meters)
    stmt = sa.select(Report).where(
        Report.status != ReportStatusEnum.RESOLVED.value,
        Report.category == category.value,
        SpatialService.build_bbox_clause(
            min_lat=bbox["min_lat"],
            min_lng=bbox["min_lng"],
            max_lat=bbox["max_lat"],
            max_lng=bbox["max_lng"],
            use_postgis=is_postgresql(db),
        ),
    )
    return list((await db.execute(stmt)).scalars().all())
