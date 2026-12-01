from __future__ import annotations

import argparse
import asyncio
from datetime import UTC, datetime, timedelta

import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models.report import Report, ReportPhoto
from app.db.session import get_session_factory
from app.services.storage import ObjectStorage, get_storage


async def sweep_orphan_objects(
    session: AsyncSession,
    storage: ObjectStorage,
    *,
    prefix: str = "reports/",
    min_age_hours: int = 24,
    dry_run: bool = True,
) -> dict[str, int]:
    """Find (and optionally delete) storage objects older than `min_age_hours` with no DB row."""
    photo_keys = set(
        (
            await session.execute(
                sa.select(ReportPhoto.storage_key).where(ReportPhoto.storage_key.is_not(None))
            )
        )
        .scalars()
        .all()
    )
    after_keys = set(
        (
            await session.execute(
                sa.select(Report.resolved_after_object_key).where(
                    Report.resolved_after_object_key.is_not(None)
                )
            )
        )
        .scalars()
        .all()
    )
    referenced = photo_keys | after_keys
    cutoff = datetime.now(UTC) - timedelta(hours=min_age_hours)

    objects = await storage.list_objects(prefix=prefix)
    orphans = 0
    deleted = 0
    for obj in objects:
        if obj.key in referenced:
            continue
        last_mod = (
            obj.last_modified
            if obj.last_modified.tzinfo is not None
            else obj.last_modified.replace(tzinfo=UTC)
        )
        if last_mod > cutoff:
            continue
        orphans += 1
        if not dry_run:
            await storage.delete(obj.key)
            deleted += 1

    return {"scanned": len(objects), "orphans": orphans, "deleted": deleted}


async def _main() -> None:
    parser = argparse.ArgumentParser(
        description="Sweep orphaned report media objects older than --min-age-hours."
    )
    parser.add_argument("--prefix", default="reports/")
    parser.add_argument("--min-age-hours", type=int, default=24)
    parser.add_argument(
        "--delete",
        action="store_true",
        help="Actually delete orphaned objects (default is dry-run).",
    )
    args = parser.parse_args()

    storage = get_storage()
    factory = get_session_factory()
    async with factory() as session:
        summary = await sweep_orphan_objects(
            session,
            storage,
            prefix=args.prefix,
            min_age_hours=args.min_age_hours,
            dry_run=not args.delete,
        )
    print(f"sweep_orphan_objects: {summary}")


if __name__ == "__main__":
    asyncio.run(_main())
