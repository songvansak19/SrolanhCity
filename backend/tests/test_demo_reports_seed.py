from __future__ import annotations

import httpx
import pytest
import sqlalchemy as sa
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.db.models.report import Report, ReportComment, ReportPhoto, ReportTimelineEntry
from app.db.seeds.demo_reports import seed_demo_reports
from app.services.storage import get_storage_for_settings, reset_storage_state


@pytest.mark.asyncio
async def test_seed_demo_reports_is_idempotent_and_uploads_assets(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """All 18 Flutter demo reports seed idempotently and are served via viewport & markers."""
    reset_storage_state()
    storage = get_storage_for_settings(sqlite_app.state.settings)

    async with sqlite_session_factory() as session:
        first = await seed_demo_reports(session, storage=storage)
        assert first["reports_inserted"] == 18
        assert first["total_demo_reports"] == 18
        assert first["photos_uploaded"] > 0

        second = await seed_demo_reports(session, storage=storage)
        assert second == {
            "reports_inserted": 0,
            "photos_uploaded": 0,
            "total_demo_reports": 18,
        }

        report_count = await session.scalar(sa.select(sa.func.count()).select_from(Report))
        photo_count = await session.scalar(sa.select(sa.func.count()).select_from(ReportPhoto))
        comment_count = await session.scalar(sa.select(sa.func.count()).select_from(ReportComment))
        timeline_count = await session.scalar(
            sa.select(sa.func.count()).select_from(ReportTimelineEntry)
        )
        assert report_count == 18
        assert photo_count == 18
        assert comment_count == 12
        assert timeline_count == 72

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        vp = await client.get(
            "/api/v1/reports",
            params={
                "min_lat": 9.9,
                "min_lng": 102.3,
                "max_lat": 14.7,
                "max_lng": 107.7,
                "zoom": 15.0,
            },
        )
        assert vp.status_code == 200
        vp_body = vp.json()
        assert vp_body["total_matching"] == 18
        sample_pin = next(p["report"] for p in vp_body["pins"] if p["report"]["id"] == "#SC-20481")
        assert sample_pin["photoAssetPath"] == "assets/pothole-before.jpg"
        assert sample_pin["photoUrl"].startswith("https://storage.local/reports/SC-20481/")

        resolved_pin = next(
            p["report"] for p in vp_body["pins"] if p["report"]["id"] == "#SC-20290"
        )
        assert resolved_pin["status"] == "resolved"
        assert resolved_pin["resolvedAfterPhotoUrl"].startswith(
            "https://storage.local/reports/SC-20290/after/"
        )

        markers = await client.get(
            "/api/v1/reports/markers",
            params={
                "min_lat": 9.9,
                "min_lng": 102.3,
                "max_lat": 14.7,
                "max_lng": 107.7,
                "zoom": 15.0,
            },
        )
        assert markers.status_code == 200
        assert markers.json()["total_in_viewport"] == 18

    reset_storage_state()
