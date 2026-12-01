from __future__ import annotations

import argparse
import asyncio

import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models.report import ReportPhoto
from app.db.session import get_session_factory


async def purge_legacy_inline_photos(
    session: AsyncSession,
    *,
    dry_run: bool = True,
) -> dict[str, int]:
    """Replace inline `data:` URI `object_key` values with `storage_key` once clients use URLs."""
    stmt = sa.select(ReportPhoto).where(
        ReportPhoto.storage_key.is_not(None),
        ReportPhoto.object_key.like("data:%"),
    )
    rows = list((await session.execute(stmt)).scalars().all())
    if not dry_run:
        for row in rows:
            if row.storage_key:
                row.object_key = row.storage_key
        if rows:
            await session.commit()
    return {"candidates": len(rows), "purged": 0 if dry_run else len(rows)}


async def _main() -> None:
    parser = argparse.ArgumentParser(
        description="Purge legacy inline data: URIs from report_photos.object_key."
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Apply changes to the database (default is dry-run).",
    )
    args = parser.parse_args()

    factory = get_session_factory()
    async with factory() as session:
        summary = await purge_legacy_inline_photos(session, dry_run=not args.apply)
    print(f"purge_legacy_inline_photos: {summary}")


if __name__ == "__main__":
    asyncio.run(_main())
