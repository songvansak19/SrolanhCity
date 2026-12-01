from __future__ import annotations

import argparse
import asyncio
import json
import sys
from pathlib import Path
from typing import Any

_BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(_BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(_BACKEND_ROOT))

import sqlalchemy as sa  # noqa: E402
from sqlalchemy.dialects import postgresql, sqlite  # noqa: E402
from sqlalchemy.ext.asyncio import create_async_engine  # noqa: E402

from app.config import get_settings  # noqa: E402
from app.db.base import Base  # noqa: E402
from app.db.models.report import Report, ReportSupport  # noqa: E402
from app.schemas.report import ReportStatusEnum  # noqa: E402
from app.services.spatial import SpatialService  # noqa: E402


def _build_statements(
    *,
    use_postgis: bool,
    zoom: float,
    province: str | None,
    user_id: str,
    max_pins: int,
) -> list[dict[str, Any]]:
    min_lat, min_lng, max_lat, max_lng = 11.45, 104.80, 11.65, 105.05
    bbox_clause = SpatialService.build_bbox_clause(
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        use_postgis=use_postgis,
    )
    resolved_value = ReportStatusEnum.RESOLVED.value

    base_filters = [bbox_clause]
    if province:
        base_filters.append(Report.province_code == province)

    viewport_province_stmt = (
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
            sa.func.sum(sa.case((Report.status != resolved_value, 1), else_=0)).label("open_count"),
        )
        .where(*base_filters)
        .group_by(Report.province_code)
    )

    viewport_area_stmt = (
        sa.select(
            Report.id,
            Report.lat,
            Report.lng,
            Report.category,
            Report.status,
            Report.priority_raw,
            Report.priority_level,
        )
        .where(*base_filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
    )

    viewport_pin_stmt = (
        sa.select(Report)
        .where(*base_filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
        .limit(max_pins)
    )

    markers_pin_stmt = (
        sa.select(
            Report.id,
            Report.lat,
            Report.lng,
            Report.category,
            Report.status,
            Report.severity,
            Report.priority_level,
            Report.khmer_title,
            Report.english_title,
            Report.province_code,
            Report.affected_citizens,
            Report.created_at,
        )
        .where(*base_filters)
        .order_by(Report.priority_raw.desc(), Report.created_at.desc(), Report.id.asc())
        .limit(max_pins)
    )

    sample_ids = ["#SC-LOAD-00001", "#SC-LOAD-00002", "#SC-LOAD-00003"]
    current_user_supports_stmt = sa.select(ReportSupport).where(
        ReportSupport.user_id == user_id,
        ReportSupport.report_id.in_(sample_ids),
    )

    queue_filters = [Report.province_code == province] if province else []
    authority_queue_counts_stmt = sa.select(
        sa.func.count(sa.case((Report.status != resolved_value, 1))).label("pending_count"),
        sa.func.count(
            sa.case(
                (
                    sa.and_(Report.status != resolved_value, Report.priority_level == 5),
                    1,
                )
            )
        ).label("critical_p5_count"),
        sa.func.count(sa.case((Report.status == resolved_value, 1))).label("resolved_count"),
    )
    if queue_filters:
        authority_queue_counts_stmt = authority_queue_counts_stmt.where(*queue_filters)

    authority_queue_items_stmt = (
        sa.select(Report)
        .where(Report.status != resolved_value, *queue_filters)
        .order_by(Report.priority_raw.desc(), Report.affected_citizens.desc())
    )

    return [
        {
            "name": "viewport_province_tier",
            "zoom": 8.5,
            "stmt": viewport_province_stmt,
            "expected_indexes": ["ix_reports_geom", "ix_reports_province_status"],
        },
        {
            "name": "viewport_area_tier",
            "zoom": 12.0,
            "stmt": viewport_area_stmt,
            "expected_indexes": ["ix_reports_geom", "ix_reports_priority_raw"],
        },
        {
            "name": "viewport_pin_tier",
            "zoom": zoom,
            "stmt": viewport_pin_stmt,
            "expected_indexes": ["ix_reports_geom", "ix_reports_priority_raw"],
        },
        {
            "name": "markers_pin_tier",
            "zoom": zoom,
            "stmt": markers_pin_stmt,
            "expected_indexes": ["ix_reports_geom", "ix_reports_priority_raw"],
        },
        {
            "name": "current_user_supports",
            "zoom": None,
            "stmt": current_user_supports_stmt,
            "expected_indexes": ["ix_report_supports_user_id", "uq_report_supports_report_user"],
        },
        {
            "name": "authority_queue_counts",
            "zoom": None,
            "stmt": authority_queue_counts_stmt,
            "expected_indexes": ["ix_reports_province_status", "ix_reports_status_created_at"],
        },
        {
            "name": "authority_queue_items",
            "zoom": None,
            "stmt": authority_queue_items_stmt,
            "expected_indexes": ["ix_reports_status_created_at", "ix_reports_province_status"],
        },
    ]


async def run_explain(
    *,
    database_url: str | None = None,
    dry_run: bool = False,
    json_output: bool = False,
    zoom: float = 14.0,
    province: str | None = None,
    user_id: str = "explain-user",
) -> list[dict[str, Any]]:
    settings = get_settings()
    target_url = database_url or settings.database_url
    is_postgres = target_url.strip().lower().startswith("postgresql")
    dialect = postgresql.dialect() if is_postgres else sqlite.dialect()

    items = _build_statements(
        use_postgis=is_postgres,
        zoom=zoom,
        province=province,
        user_id=user_id,
        max_pins=settings.viewport_max_pins,
    )

    compiled_entries: list[dict[str, Any]] = []
    for item in items:
        sql_text = str(
            item["stmt"].compile(dialect=dialect, compile_kwargs={"literal_binds": True})
        )
        compiled_entries.append(
            {
                "name": item["name"],
                "dialect": "postgresql" if is_postgres else "sqlite",
                "zoom": item["zoom"],
                "sql": sql_text,
                "expected_indexes": item["expected_indexes"],
                "plan": None,
            }
        )

    if dry_run:
        for entry in compiled_entries:
            entry["plan"] = (
                "DRY-RUN: compiled without database execution; expected indexes: "
                + ", ".join(entry["expected_indexes"])
            )
        return compiled_entries

    engine = create_async_engine(target_url, echo=False)
    try:
        if not is_postgres and ":memory:" in target_url:
            async with engine.begin() as conn:
                await conn.run_sync(Base.metadata.create_all)

        async with engine.connect() as conn:
            for entry in compiled_entries:
                if is_postgres:
                    fmt = "JSON" if json_output else "TEXT"
                    res = await conn.execute(
                        sa.text(f"EXPLAIN (ANALYZE, BUFFERS, FORMAT {fmt}) {entry['sql']}")
                    )
                    if json_output:
                        entry["plan"] = res.scalar()
                    else:
                        entry["plan"] = [row[0] for row in res.all()]
                else:
                    res = await conn.execute(sa.text(f"EXPLAIN QUERY PLAN {entry['sql']}"))
                    entry["plan"] = [
                        {
                            "id": row[0],
                            "parent": row[1],
                            "notused": row[2],
                            "detail": row[3],
                        }
                        for row in res.all()
                    ]
            await conn.rollback()
    finally:
        await engine.dispose()

    return compiled_entries


def _parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Run EXPLAIN / EXPLAIN QUERY PLAN for M3 SrolanhCity queries."
    )
    parser.add_argument("--database-url", default=None, help="Override SQLAlchemy database URL.")
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Compile SQL for target dialect without connecting to a database.",
    )
    parser.add_argument("--json", action="store_true", help="Print output as JSON.")
    parser.add_argument("--zoom", type=float, default=14.0, help="Viewport zoom level.")
    parser.add_argument("--province", default=None, help="Optional province_code filter.")
    parser.add_argument("--user-id", default="explain-user", help="Current user ID for supports.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = _parse_args(argv)
    results = asyncio.run(
        run_explain(
            database_url=args.database_url,
            dry_run=args.dry_run,
            json_output=args.json,
            zoom=args.zoom,
            province=args.province,
            user_id=args.user_id,
        )
    )
    if args.json:
        print(json.dumps(results, indent=2, default=str))
    else:
        for item in results:
            print(f"=== {item['name']} ({item['dialect']}) ===")
            print(item["sql"])
            print(f"Plan: {item['plan']}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
