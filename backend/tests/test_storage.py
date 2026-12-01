from __future__ import annotations

import base64
from datetime import UTC, datetime, timedelta

import httpx
import pytest
import sqlalchemy as sa
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.auth import UserRole, create_access_token
from app.db.models.report import Report, ReportPhoto
from app.services.storage import (
    InMemoryObjectStorage,
    after_photo_prefix,
    build_report_photo_key,
    get_storage_for_settings,
    reset_storage_state,
)
from scripts.migrate_photos_to_storage import migrate_photos
from scripts.purge_legacy_inline_photos import purge_legacy_inline_photos
from scripts.sweep_orphan_objects import sweep_orphan_objects


def _jpeg_with_app1_exif() -> bytes:
    """Build a minimal valid JPEG containing an APP1 (0xFFE1) EXIF segment."""
    soi = b"\xff\xd8"
    app1_payload = b"Exif\x00\x00FAKE-GPS-DATA"
    app1 = b"\xff\xe1" + (len(app1_payload) + 2).to_bytes(2, "big") + app1_payload
    sos = b"\xff\xda\x00\x08\x01\x01\x00\x00?\x00\xab\xcd"
    eoi = b"\xff\xd9"
    return soi + app1 + sos + eoi


@pytest.fixture(autouse=True)
def _clean_storage() -> None:
    reset_storage_state()
    yield
    reset_storage_state()


@pytest.mark.asyncio
async def test_in_memory_storage_roundtrip() -> None:
    storage = InMemoryObjectStorage()
    assert await storage.head_bucket() is True
    key = build_report_photo_key("#SC-10001", "image/jpeg")
    assert key.startswith("reports/SC-10001/")
    assert key.endswith(".jpg")

    await storage.put(key, b"abc", content_type="image/jpeg")
    assert await storage.exists(key) is True
    url = await storage.presign_get(key, ttl_seconds=300)
    assert key in url
    assert "ttl=300" in url
    objs = await storage.list_objects("reports/SC-10001/")
    assert len(objs) == 1
    assert objs[0].size_bytes == 3

    await storage.delete(key)
    assert await storage.exists(key) is False


@pytest.mark.asyncio
async def test_create_report_uploads_stripped_photo_and_dual_writes(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    raw_jpeg = _jpeg_with_app1_exif()
    b64 = base64.b64encode(raw_jpeg).decode("ascii")
    storage = get_storage_for_settings(sqlite_app.state.settings)
    assert isinstance(storage, InMemoryObjectStorage)

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        guest = await client.post("/api/v1/auth/guest", json={})
        headers = {"Authorization": f"Bearer {guest.json()['access_token']}"}

        resp = await client.post(
            "/api/v1/reports",
            headers=headers,
            json={
                "category": "pothole",
                "khmer_title": "រណ្តៅផ្លូវ",
                "english_title": "Pothole",
                "lat": 11.5564,
                "lng": 104.9282,
                "road_class": "secondary",
                "severity": 3,
                "photo_base64": b64,
            },
        )
        assert resp.status_code == 201
        body = resp.json()
        assert body["localPhotoPath"].startswith("data:image/jpeg;base64,")
        assert body["photoUrl"] is not None
        assert body["photoUrl"].startswith("https://storage.local/reports/")

        keys = storage.keys()
        assert len(keys) == 1
        stored_bytes = storage.get_bytes(keys[0])
        assert stored_bytes is not None
        assert b"FAKE-GPS-DATA" not in stored_bytes

        # Withdraw cleans up stored object
        rid = body["id"].replace("#", "%23")
        del_resp = await client.delete(f"/api/v1/reports/{rid}", headers=headers)
        assert del_resp.status_code == 200
        assert storage.keys() == []


@pytest.mark.asyncio
async def test_create_report_compensating_delete_on_commit_failure(
    sqlite_app: FastAPI,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    raw_jpeg = _jpeg_with_app1_exif()
    b64 = base64.b64encode(raw_jpeg).decode("ascii")
    storage = get_storage_for_settings(sqlite_app.state.settings)
    assert isinstance(storage, InMemoryObjectStorage)

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        guest = await client.post("/api/v1/auth/guest", json={})
        headers = {"Authorization": f"Bearer {guest.json()['access_token']}"}

        async def _fail_commit(self: AsyncSession) -> None:
            raise RuntimeError("simulated DB commit failure")

        monkeypatch.setattr(AsyncSession, "commit", _fail_commit)
        with pytest.raises(RuntimeError, match="simulated DB commit failure"):
            await client.post(
                "/api/v1/reports",
                headers=headers,
                json={
                    "category": "pothole",
                    "lat": 11.5564,
                    "lng": 104.9282,
                    "road_class": "secondary",
                    "severity": 3,
                    "photo_base64": b64,
                },
            )

    assert storage.keys() == []


@pytest.mark.asyncio
async def test_create_report_non_legacy_inline_writes_storage_key_only(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    sqlite_app.state.settings = sqlite_app.state.settings.model_copy(
        update={"photo_legacy_inline": False}
    )
    b64 = base64.b64encode(_jpeg_with_app1_exif()).decode("ascii")

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        guest = await client.post("/api/v1/auth/guest", json={})
        headers = {"Authorization": f"Bearer {guest.json()['access_token']}"}
        resp = await client.post(
            "/api/v1/reports",
            headers=headers,
            json={
                "category": "trash",
                "lat": 11.56,
                "lng": 104.93,
                "road_class": "residential",
                "severity": 2,
                "photo_base64": b64,
            },
        )
        assert resp.status_code == 201
        body = resp.json()
        assert body["localPhotoPath"].startswith("reports/")
        assert body["photoUrl"].startswith("https://storage.local/reports/")


@pytest.mark.asyncio
async def test_authority_resolve_after_photo_upload_and_key_validation(
    sqlite_app: FastAPI,
) -> None:
    storage = get_storage_for_settings(sqlite_app.state.settings)
    assert isinstance(storage, InMemoryObjectStorage)
    b64 = base64.b64encode(_jpeg_with_app1_exif()).decode("ascii")

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        guest = await client.post("/api/v1/auth/guest", json={})
        headers = {"Authorization": f"Bearer {guest.json()['access_token']}"}
        created = await client.post(
            "/api/v1/reports",
            headers=headers,
            json={
                "category": "drain",
                "lat": 11.57,
                "lng": 104.91,
                "road_class": "secondary",
                "severity": 4,
            },
        )
        assert created.status_code == 201
        rid = created.json()["id"]
        enc_rid = rid.replace("#", "%23")

        staff_tok = create_access_token(subject="staff-1", role=UserRole.AGENCY_STAFF)
        staff_headers = {"Authorization": f"Bearer {staff_tok}"}

        # Untrusted reports/... key outside report's after prefix -> 422
        bad_key = await client.post(
            f"/api/v1/authority/reports/{enc_rid}/resolve",
            headers=staff_headers,
            json={"after_photo_object_key": "reports/OTHER/after/fake.jpg"},
        )
        assert bad_key.status_code == 422

        # Missing key under valid prefix -> 422
        missing_key = await client.post(
            f"/api/v1/authority/reports/{enc_rid}/resolve",
            headers=staff_headers,
            json={"after_photo_object_key": f"{after_photo_prefix(rid)}missing.jpg"},
        )
        assert missing_key.status_code == 422

        # Valid after_photo_base64 -> uploads & returns resolvedAfterPhotoUrl
        ok_res = await client.post(
            f"/api/v1/authority/reports/{enc_rid}/resolve",
            headers=staff_headers,
            json={"after_photo_base64": b64},
        )
        assert ok_res.status_code == 200
        body = ok_res.json()
        assert body["status"] == "resolved"
        assert body["resolvedAfterAssetPath"].startswith(after_photo_prefix(rid))
        assert body["resolvedAfterPhotoUrl"].startswith("https://storage.local/")


@pytest.mark.asyncio
async def test_storage_maintenance_scripts(
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    storage = InMemoryObjectStorage()
    raw_jpeg = _jpeg_with_app1_exif()
    data_uri = f"data:image/jpeg;base64,{base64.b64encode(raw_jpeg).decode('ascii')}"

    async with sqlite_session_factory() as session:
        session.add(
            Report(
                id="#SC-MIG01",
                category="pothole",
                khmer_title="តេស្ត",
                english_title="Test",
                khmer_location="PP",
                english_location="PP",
                lat=11.55,
                lng=104.92,
                province_code="phnom_penh",
            )
        )
        session.add(
            ReportPhoto(
                report_id="#SC-MIG01",
                object_key=data_uri,
                is_after_proof=False,
                exif_stripped=True,
            )
        )
        await session.commit()

        mig_summary = await migrate_photos(session, storage, batch_size=10, dry_run=False)
        assert mig_summary == {"scanned": 1, "migrated": 1, "skipped": 0}

        # Idempotent second run finds 0 remaining
        mig_again = await migrate_photos(session, storage, batch_size=10, dry_run=False)
        assert mig_again == {"scanned": 0, "migrated": 0, "skipped": 0}

        # Seed an old orphan object in storage (>24h old)
        orphan_key = "reports/ORPHAN/old.jpg"
        await storage.put(orphan_key, b"orphan", content_type="image/jpeg")
        data, ct, _ts = storage._objects[orphan_key]
        storage._objects[orphan_key] = (data, ct, datetime.now(UTC) - timedelta(hours=30))

        dry_sweep = await sweep_orphan_objects(session, storage, dry_run=True)
        assert dry_sweep["orphans"] == 1
        assert dry_sweep["deleted"] == 0
        assert await storage.exists(orphan_key) is True

        real_sweep = await sweep_orphan_objects(session, storage, dry_run=False)
        assert real_sweep["deleted"] == 1
        assert await storage.exists(orphan_key) is False

        # Purge legacy inline data URIs
        dry_purge = await purge_legacy_inline_photos(session, dry_run=True)
        assert dry_purge == {"candidates": 1, "purged": 0}
        real_purge = await purge_legacy_inline_photos(session, dry_run=False)
        assert real_purge == {"candidates": 1, "purged": 1}

        photo_row = await session.scalar(
            sa.select(ReportPhoto).where(ReportPhoto.report_id == "#SC-MIG01")
        )
        assert photo_row is not None
        assert photo_row.object_key == photo_row.storage_key
