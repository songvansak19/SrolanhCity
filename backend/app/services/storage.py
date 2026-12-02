from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any, Protocol
from uuid import uuid4

import anyio
import boto3
from botocore.client import Config as BotoConfig
from botocore.exceptions import ClientError
from fastapi import Request

from app.config import Settings, get_settings

_MIME_TO_EXT: dict[str, str] = {
    "image/jpeg": "jpg",
    "image/png": "png",
    "image/webp": "webp",
}

_SAFE_SEGMENT_RE = re.compile(r"[^A-Za-z0-9_-]+")


@dataclass(frozen=True, slots=True)
class StoredObjectInfo:
    """Metadata for an object stored in S3/R2/MinIO or in-memory test storage."""

    key: str
    size_bytes: int
    last_modified: datetime


def sanitize_report_key_segment(report_id: str) -> str:
    """Convert a report ID (e.g. `#SC-20481`) into a safe object-key path segment."""
    stripped = report_id.strip().lstrip("#")
    cleaned = _SAFE_SEGMENT_RE.sub("_", stripped).strip("_")
    return cleaned or "report"


def after_photo_prefix(report_id: str) -> str:
    """Return the canonical S3 key prefix for a report's after-repair proof photos."""
    return f"reports/{sanitize_report_key_segment(report_id)}/after/"


def build_report_photo_key(
    report_id: str,
    mime_type: str,
    *,
    after_proof: bool = False,
) -> str:
    """Generate a unique, server-controlled object key for a report photo."""
    ext = _MIME_TO_EXT.get(mime_type.lower(), "jpg")
    segment = sanitize_report_key_segment(report_id)
    folder = f"reports/{segment}/after" if after_proof else f"reports/{segment}"
    return f"{folder}/{uuid4().hex}.{ext}"


class ObjectStorage(Protocol):
    """Protocol for S3-compatible object storage and offline in-memory test doubles."""

    async def put(self, key: str, data: bytes, *, content_type: str) -> None: ...

    async def delete(self, key: str) -> None: ...

    async def exists(self, key: str) -> bool: ...

    async def presign_get(self, key: str, *, ttl_seconds: int = 900) -> str: ...

    async def list_objects(self, prefix: str = "") -> list[StoredObjectInfo]: ...

    async def head_bucket(self) -> bool: ...


class InMemoryObjectStorage:
    """Thread-safe in-memory object storage for unit tests and offline stub mode."""

    def __init__(self) -> None:
        self._objects: dict[str, tuple[bytes, str, datetime]] = {}

    async def put(self, key: str, data: bytes, *, content_type: str) -> None:
        self._objects[key] = (bytes(data), content_type, datetime.now(UTC))

    async def delete(self, key: str) -> None:
        self._objects.pop(key, None)

    async def exists(self, key: str) -> bool:
        return key in self._objects

    async def presign_get(self, key: str, *, ttl_seconds: int = 900) -> str:
        return f"https://storage.local/{key}?ttl={ttl_seconds}"

    async def list_objects(self, prefix: str = "") -> list[StoredObjectInfo]:
        return [
            StoredObjectInfo(key=k, size_bytes=len(data), last_modified=ts)
            for k, (data, _ct, ts) in sorted(self._objects.items())
            if not prefix or k.startswith(prefix)
        ]

    async def head_bucket(self) -> bool:
        return True

    def get_bytes(self, key: str) -> bytes | None:
        entry = self._objects.get(key)
        return entry[0] if entry is not None else None

    def keys(self) -> list[str]:
        return sorted(self._objects.keys())

    def clear(self) -> None:
        self._objects.clear()


class S3ObjectStorage:
    """S3-compatible object storage (MinIO dev / Cloudflare R2 prod) using boto3."""

    def __init__(self, settings: Settings) -> None:
        self.bucket = settings.s3_bucket_name
        self._client: Any = boto3.client(
            "s3",
            endpoint_url=settings.s3_endpoint_url,
            aws_access_key_id=settings.s3_access_key,
            aws_secret_access_key=settings.s3_secret_key,
            region_name=settings.s3_region,
            config=BotoConfig(
                signature_version="s3v4",
                s3={"addressing_style": "path"},
            ),
        )

    async def put(self, key: str, data: bytes, *, content_type: str) -> None:
        def _put() -> None:
            self._client.put_object(
                Bucket=self.bucket,
                Key=key,
                Body=data,
                ContentType=content_type,
                ContentDisposition="inline",
            )

        await anyio.to_thread.run_sync(_put)

    async def delete(self, key: str) -> None:
        def _delete() -> None:
            self._client.delete_object(Bucket=self.bucket, Key=key)

        await anyio.to_thread.run_sync(_delete)

    async def exists(self, key: str) -> bool:
        def _head() -> bool:
            try:
                self._client.head_object(Bucket=self.bucket, Key=key)
                return True
            except ClientError as exc:
                code = str(exc.response.get("Error", {}).get("Code", ""))
                if code in {"404", "NoSuchKey", "NotFound"}:
                    return False
                raise

        return await anyio.to_thread.run_sync(_head)

    async def presign_get(self, key: str, *, ttl_seconds: int = 900) -> str:
        def _presign() -> str:
            return str(
                self._client.generate_presigned_url(
                    "get_object",
                    Params={"Bucket": self.bucket, "Key": key},
                    ExpiresIn=ttl_seconds,
                )
            )

        return await anyio.to_thread.run_sync(_presign)

    async def list_objects(self, prefix: str = "") -> list[StoredObjectInfo]:
        def _list() -> list[StoredObjectInfo]:
            paginator = self._client.get_paginator("list_objects_v2")
            items: list[StoredObjectInfo] = []
            for page in paginator.paginate(Bucket=self.bucket, Prefix=prefix):
                for obj in page.get("Contents", []):
                    last_mod = obj.get("LastModified") or datetime.now(UTC)
                    if last_mod.tzinfo is None:
                        last_mod = last_mod.replace(tzinfo=UTC)
                    items.append(
                        StoredObjectInfo(
                            key=str(obj["Key"]),
                            size_bytes=int(obj.get("Size", 0)),
                            last_modified=last_mod,
                        )
                    )
            return items

        return await anyio.to_thread.run_sync(_list)

    async def head_bucket(self) -> bool:
        def _head() -> bool:
            try:
                self._client.head_bucket(Bucket=self.bucket)
                return True
            except Exception:
                return False

        return await anyio.to_thread.run_sync(_head)


_memory_storage: InMemoryObjectStorage | None = None
_s3_storage: S3ObjectStorage | None = None


def get_storage_for_settings(settings: Settings | None = None) -> ObjectStorage:
    """Return InMemoryObjectStorage (test/stub) or S3ObjectStorage for the given settings."""
    global _memory_storage, _s3_storage
    cfg = settings or get_settings()
    if cfg.offline_stub_db or cfg.app_env == "test":
        if _memory_storage is None:
            _memory_storage = InMemoryObjectStorage()
        return _memory_storage
    if _s3_storage is None:
        _s3_storage = S3ObjectStorage(cfg)
    return _s3_storage


def get_storage(request: Request) -> ObjectStorage:
    """FastAPI dependency returning InMemoryObjectStorage (test/stub) or S3ObjectStorage."""
    cfg = getattr(request.app.state, "settings", None) or get_settings()
    return get_storage_for_settings(cfg)


def reset_storage_state() -> None:
    """Reset cached storage instances (for unit/integration tests)."""
    global _memory_storage, _s3_storage
    if _memory_storage is not None:
        _memory_storage.clear()
    _memory_storage = None
    _s3_storage = None
