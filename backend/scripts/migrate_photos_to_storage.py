from __future__ import annotations

import argparse
import asyncio
import base64
import hashlib

import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.exif import strip_jpeg_metadata
from app.core.media import detect_image_mime
from app.db.models.report import ReportPhoto
from app.db.session import get_session_factory
from app.services.storage import ObjectStorage, build_report_photo_key, get_storage


def _parse_data_uri(uri: str) -> tuple[bytes, str] | None:
    if not uri.startswith("data:") or "," not in uri:
        return None
    _header, b64_part = uri.split(",", 1)
    try:
        raw = base64.b64decode(b64_part, validate=True)
    except Exception:
        return None
    mime = detect_image_mime(raw)
    if mime is None:
        return None
    stripped = strip_jpeg_metadata(raw) if mime == "image/jpeg" else raw
    return stripped, mime


async def migrate_photos(
    session: AsyncSession,
    storage: ObjectStorage,
    *,
    batch_size: int = 100,
    dry_run: bool = False,
) -> dict[str, int]:
    """Upload inline `data:` URI photos without `storage_key` to ObjectStorage."""
    stmt = (
        sa.select(ReportPhoto)
        .where(
            ReportPhoto.storage_key.is_(None),
            ReportPhoto.object_key.like("data:%"),
        )
        .order_by(ReportPhoto.created_at.asc(), ReportPhoto.id.asc())
        .limit(batch_size)
    )
    rows = list((await session.execute(stmt)).scalars().all())
    migrated = 0
    skipped = 0
    for row in rows:
        parsed = _parse_data_uri(row.object_key)
        if parsed is None:
            skipped += 1
            continue
        data, mime = parsed
        key = build_report_photo_key(row.report_id, mime, after_proof=row.is_after_proof)
        if not dry_run:
            await storage.put(key, data, content_type=mime)
            row.storage_key = key
            row.content_type = mime
            row.size_bytes = len(data)
            if not row.photo_sha256:
                row.photo_sha256 = hashlib.sha256(data).hexdigest()
        migrated += 1

    if not dry_run and migrated > 0:
        await session.commit()

    return {"scanned": len(rows), "migrated": migrated, "skipped": skipped}


async def _main() -> None:
    parser = argparse.ArgumentParser(
        description="Migrate inline data: URI report photos into S3/R2 object storage."
    )
    parser.add_argument("--batch-size", type=int, default=100)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    storage = get_storage()
    factory = get_session_factory()
    async with factory() as session:
        summary = await migrate_photos(
            session, storage, batch_size=args.batch_size, dry_run=args.dry_run
        )
    print(f"migrate_photos_to_storage: {summary}")


if __name__ == "__main__":
    asyncio.run(_main())
