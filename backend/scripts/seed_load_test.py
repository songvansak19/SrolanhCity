from __future__ import annotations

import argparse
import asyncio
import json
import random
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

_BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(_BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(_BACKEND_ROOT))

import sqlalchemy as sa  # noqa: E402
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine  # noqa: E402

from app.config import get_settings  # noqa: E402
from app.core.integrity import (  # noqa: E402
    CAMBODIA_MAX_LAT,
    CAMBODIA_MAX_LNG,
    CAMBODIA_MIN_LAT,
    CAMBODIA_MIN_LNG,
)
from app.core.priority import PriorityCalculator, RoadClass  # noqa: E402
from app.db.base import Base  # noqa: E402
from app.db.models.report import (  # noqa: E402
    Report,
    ReportComment,
    ReportPhoto,
    ReportSupport,
    ReportTimelineEntry,
)
from app.db.models.user import User  # noqa: E402
from app.db.seeds import CAMBODIA_PROVINCES, ProvinceSeed, seed_reference_data  # noqa: E402
from app.schemas.ai import IssueCategoryEnum  # noqa: E402
from app.schemas.report import ReportStatusEnum  # noqa: E402
from app.services.routing import GisRoutingService  # noqa: E402
from app.services.spatial import SpatialService  # noqa: E402

_CATEGORIES = tuple(c.value for c in IssueCategoryEnum)
_ROAD_CLASSES = tuple(rc.value for rc in RoadClass)
_STATUSES = tuple(s.value for s in ReportStatusEnum)
_LOAD_USER_COUNT = 20


def _clamp_cambodia(lat: float, lng: float) -> tuple[float, float]:
    clamped_lat = max(CAMBODIA_MIN_LAT + 0.01, min(CAMBODIA_MAX_LAT - 0.01, lat))
    clamped_lng = max(CAMBODIA_MIN_LNG + 0.01, min(CAMBODIA_MAX_LNG - 0.01, lng))
    return round(clamped_lat, 6), round(clamped_lng, 6)


def _resolve_provinces(province_code: str | None) -> list[ProvinceSeed]:
    if province_code is None:
        return list(CAMBODIA_PROVINCES)
    for item in CAMBODIA_PROVINCES:
        if item.code == province_code:
            return [item]
    valid = ", ".join(p.code for p in CAMBODIA_PROVINCES)
    raise ValueError(f"Unknown province '{province_code}'. Valid codes: {valid}")


async def _ensure_load_users(session: AsyncSession) -> int:
    user_ids = [f"load-user-{idx:03d}" for idx in range(_LOAD_USER_COUNT)]
    existing_ids = set(
        (await session.execute(sa.select(User.id).where(User.id.in_(user_ids)))).scalars().all()
    )
    inserted = 0
    for idx, uid in enumerate(user_ids):
        if uid in existing_ids:
            continue
        session.add(
            User(
                id=uid,
                role="citizen",
                khmer_name=f"អ្នកប្រើប្រាស់សាកល្បង {idx + 1}",
                english_name=f"Load Citizen {idx + 1}",
                home_province_code=CAMBODIA_PROVINCES[idx % len(CAMBODIA_PROVINCES)].code,
                is_active=True,
            )
        )
        inserted += 1
    if inserted:
        await session.commit()
    return inserted


async def run_seed(
    *,
    count: int = 500,
    database_url: str | None = None,
    batch_size: int = 200,
    province: str | None = None,
    seed: int = 42,
    dry_run: bool = False,
) -> dict[str, Any]:
    if count < 0:
        raise ValueError("--count must be >= 0")
    if batch_size < 1:
        raise ValueError("--batch-size must be >= 1")

    provinces = _resolve_provinces(province)
    rng = random.Random(seed)

    province_distribution: dict[str, int] = {}
    for idx in range(count):
        prov = provinces[idx % len(provinces)]
        province_distribution[prov.code] = province_distribution.get(prov.code, 0) + 1

    if dry_run:
        return {
            "dry_run": True,
            "planned_reports": count,
            "planned_users": _LOAD_USER_COUNT,
            "batch_size": batch_size,
            "seed": seed,
            "province_distribution": province_distribution,
            "inserted_reports": 0,
            "skipped_reports": 0,
            "inserted_users": 0,
        }

    settings = get_settings()
    target_url = database_url or settings.database_url
    engine = create_async_engine(target_url, echo=False)
    factory = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)

    inserted_users = 0
    inserted_reports = 0
    skipped_reports = 0
    base_now = datetime(2026, 11, 1, 8, 0, tzinfo=UTC)

    try:
        if target_url.strip().lower().startswith("sqlite") and ":memory:" in target_url:
            async with engine.begin() as conn:
                await conn.run_sync(Base.metadata.create_all)

        async with factory() as session:
            await seed_reference_data(session)
            inserted_users = await _ensure_load_users(session)

            for start in range(0, count, batch_size):
                end = min(count, start + batch_size)
                chunk_indices = list(range(start + 1, end + 1))
                chunk_ids = [f"#SC-LOAD-{i:05d}" for i in chunk_indices]
                existing_ids = set(
                    (await session.execute(sa.select(Report.id).where(Report.id.in_(chunk_ids))))
                    .scalars()
                    .all()
                )

                for i in chunk_indices:
                    report_id = f"#SC-LOAD-{i:05d}"
                    # Advance RNG deterministically even if skipped so future batches stay stable
                    prov = provinces[(i - 1) % len(provinces)]
                    dlat = rng.uniform(-0.04, 0.04)
                    dlng = rng.uniform(-0.04, 0.04)
                    category_val = _CATEGORIES[(i + rng.randint(0, 4)) % len(_CATEGORIES)]
                    road_class_val = _ROAD_CLASSES[(i + rng.randint(0, 4)) % len(_ROAD_CLASSES)]
                    severity = 1 + ((i + rng.randint(0, 4)) % 5)
                    status_val = _STATUSES[(i + rng.randint(0, 3)) % len(_STATUSES)]
                    support_count = rng.randint(0, 3)

                    if report_id in existing_ids:
                        skipped_reports += 1
                        continue

                    lat, lng = _clamp_cambodia(prov.center_lat + dlat, prov.center_lng + dlng)
                    reporter_idx = (i - 1) % _LOAD_USER_COUNT
                    reporter_id = f"load-user-{reporter_idx:03d}"

                    road_class = RoadClass(road_class_val)
                    routing = GisRoutingService.assign_agency(
                        lat=lat,
                        lng=lng,
                        category=IssueCategoryEnum(category_val),
                        road_class=road_class,
                        province_code=prov.code,
                    )
                    affected_citizens = 1 + support_count
                    breakdown = PriorityCalculator.calculate(
                        traffic_score=road_class.traffic_score,
                        severity_score=severity,
                        report_count=affected_citizens,
                    )
                    created_at = base_now + timedelta(minutes=i * 7)
                    resolved_at = (
                        created_at + timedelta(hours=18)
                        if status_val == ReportStatusEnum.RESOLVED.value
                        else None
                    )

                    session.add(
                        Report(
                            id=report_id,
                            category=category_val,
                            khmer_title=f"របាយការណ៍សាកល្បង #{i}",
                            english_title=f"Load Test Report #{i} ({prov.english_name})",
                            description=f"Synthetic load-test {category_val} issue #{i}",
                            khmer_location=prov.khmer_name,
                            english_location=prov.english_name,
                            lat=lat,
                            lng=lng,
                            geom=SpatialService.to_wkt_point(lat, lng),
                            province_code=prov.code,
                            khmer_province=prov.khmer_name,
                            english_province=prov.english_name,
                            road_class=road_class_val,
                            severity=severity,
                            affected_citizens=affected_citizens,
                            priority_raw=breakdown.raw_score,
                            priority_level=breakdown.level,
                            status=status_val,
                            khmer_agency=routing.khmer_agency,
                            english_agency=routing.english_agency,
                            reporter_user_id=reporter_id,
                            is_anonymous=True,
                            exif_stripped=True,
                            before_date_label=created_at.strftime("%Y-%m-%d"),
                            after_date_label=(
                                resolved_at.strftime("%Y-%m-%d") if resolved_at else ""
                            ),
                            resolved_at=resolved_at,
                            created_at=created_at,
                            updated_at=resolved_at or created_at,
                        )
                    )

                    stages = (
                        (ReportStatusEnum.SUBMITTED.value, "បានទទួល", "Received", True),
                        (
                            ReportStatusEnum.SCHEDULED.value,
                            "បានកំណត់អាទិភាព",
                            "Prioritised",
                            status_val
                            in {
                                ReportStatusEnum.SCHEDULED.value,
                                ReportStatusEnum.CREW_DISPATCHED.value,
                                ReportStatusEnum.RESOLVED.value,
                            },
                        ),
                        (
                            ReportStatusEnum.CREW_DISPATCHED.value,
                            "ក្រុមជួសជុលនៅទីតាំង",
                            "Crew on-site",
                            status_val
                            in {
                                ReportStatusEnum.CREW_DISPATCHED.value,
                                ReportStatusEnum.RESOLVED.value,
                            },
                        ),
                        (
                            ReportStatusEnum.RESOLVED.value,
                            "បានដោះស្រាយ",
                            "Resolved",
                            status_val == ReportStatusEnum.RESOLVED.value,
                        ),
                    )
                    for step_idx, (stage, kh_title, en_title, complete) in enumerate(stages):
                        session.add(
                            ReportTimelineEntry(
                                report_id=report_id,
                                stage=stage,
                                khmer_title=kh_title,
                                english_title=en_title,
                                khmer_subtitle=routing.khmer_agency,
                                english_subtitle=routing.english_agency,
                                complete=complete,
                                timestamp=created_at + timedelta(hours=step_idx),
                            )
                        )

                    session.add(
                        ReportComment(
                            report_id=report_id,
                            user_id=reporter_id,
                            text=f"Initial observation for load report #{i}",
                            is_original_reporter=True,
                            is_anonymous=True,
                            severity=severity,
                        )
                    )
                    session.add(
                        ReportPhoto(
                            report_id=report_id,
                            object_key=f"load/photo-{i:05d}.jpg",
                            is_after_proof=False,
                            exif_stripped=True,
                        )
                    )

                    for s_idx in range(1, support_count + 1):
                        supporter_uid = f"load-user-{(reporter_idx + s_idx) % _LOAD_USER_COUNT:03d}"
                        session.add(
                            ReportSupport(
                                report_id=report_id,
                                user_id=supporter_uid,
                                verification_tier="verifiedNearby",
                                distance_meters=25 * s_idx,
                            )
                        )

                    inserted_reports += 1

                await session.commit()
    finally:
        await engine.dispose()

    return {
        "dry_run": False,
        "planned_reports": count,
        "inserted_reports": inserted_reports,
        "skipped_reports": skipped_reports,
        "inserted_users": inserted_users,
        "batch_size": batch_size,
        "seed": seed,
        "province_distribution": province_distribution,
    }


def _parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Idempotently seed deterministic synthetic load-test reports."
    )
    parser.add_argument("--count", type=int, default=500, help="Number of reports to seed.")
    parser.add_argument("--database-url", default=None, help="Override SQLAlchemy database URL.")
    parser.add_argument("--batch-size", type=int, default=200, help="Commit batch size.")
    parser.add_argument("--province", default=None, help="Optional single province_code.")
    parser.add_argument("--seed", type=int, default=42, help="PRNG seed.")
    parser.add_argument("--dry-run", action="store_true", help="Plan without DB writes.")
    parser.add_argument("--json", action="store_true", help="Print output as JSON.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = _parse_args(argv)
    summary = asyncio.run(
        run_seed(
            count=args.count,
            database_url=args.database_url,
            batch_size=args.batch_size,
            province=args.province,
            seed=args.seed,
            dry_run=args.dry_run,
        )
    )
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print(json.dumps(summary))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
