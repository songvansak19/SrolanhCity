from __future__ import annotations

from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta
from urllib.parse import quote

import httpx
import pytest
import sqlalchemy as sa
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy.dialects import postgresql
from sqlalchemy.ext.asyncio import AsyncEngine, AsyncSession, async_sessionmaker

from app.config import Settings
from app.core.auth import UserRole, create_access_token
from app.core.priority import PriorityCalculator, RoadClass
from app.db.models.report import (
    Report,
    ReportComment,
    ReportPhoto,
    ReportSupport,
    ReportTimelineEntry,
)
from app.db.models.user import User
from app.schemas.ai import IssueCategoryEnum
from app.schemas.report import ReportStatusEnum
from app.services.routing import GisRoutingService
from app.services.spatial import SpatialService

_TX_PREFIXES = ("BEGIN", "COMMIT", "ROLLBACK", "SAVEPOINT", "RELEASE", "PRAGMA")


@contextmanager
def count_sql_queries(engine: AsyncEngine) -> Iterator[list[str]]:
    """Record every non-transaction SQL statement executed on `engine`."""
    queries: list[str] = []

    def _before_cursor_execute(
        _conn: object,
        _cursor: object,
        statement: str,
        _parameters: object,
        _context: object,
        _executemany: bool,
    ) -> None:
        normalized = statement.strip().upper()
        if normalized.startswith(_TX_PREFIXES):
            return
        queries.append(statement)

    sa.event.listen(engine.sync_engine, "before_cursor_execute", _before_cursor_execute)
    try:
        yield queries
    finally:
        sa.event.remove(engine.sync_engine, "before_cursor_execute", _before_cursor_execute)


async def _seed_reports_with_children(
    factory: async_sessionmaker[AsyncSession],
    *,
    count: int,
    prefix: str,
    current_user_id: str = "perf-user-current",
    creator_user_id: str = "perf-user-creator",
    same_cell: bool = True,
    other_supporters: int = 20,
    include_resolved_p5: bool = False,
) -> list[str]:
    """Seed `count` reports each with comments, timelines, photos, and multi-user supports."""
    now = datetime(2026, 11, 20, 10, 0, tzinfo=UTC)
    report_ids: list[str] = []

    async with factory() as session:
        user_ids = [current_user_id, creator_user_id] + [
            f"{prefix}-other-{idx:02d}" for idx in range(other_supporters)
        ]
        existing_users = set(
            (await session.execute(sa.select(User.id).where(User.id.in_(user_ids)))).scalars().all()
        )
        for uid in user_ids:
            if uid not in existing_users:
                session.add(
                    User(
                        id=uid,
                        role="citizen",
                        khmer_name="ពលរដ្ឋ",
                        english_name=uid,
                    )
                )
        await session.flush()

        for idx in range(count):
            rid = f"#SC-{prefix}-{idx:03d}"
            report_ids.append(rid)

            if same_cell:
                lat = 11.5560 + idx * 0.0001
                lng = 104.9280 + idx * 0.0001
                prov = "phnom_penh"
                prov_kh = "រាជធានីភ្នំពេញ"
                prov_en = "Phnom Penh"
            elif idx % 2 == 0:
                lat = 11.5560 + idx * 0.02
                lng = 104.9280 + idx * 0.02
                prov = "phnom_penh"
                prov_kh = "រាជធានីភ្នំពេញ"
                prov_en = "Phnom Penh"
            else:
                lat = 13.3633 + idx * 0.02
                lng = 103.8564 + idx * 0.02
                prov = "siem_reap"
                prov_kh = "ខេត្តសៀមរាប"
                prov_en = "Siem Reap"

            if include_resolved_p5 and idx == 1:
                status_val = ReportStatusEnum.RESOLVED.value
                road_cls = RoadClass.MAJOR_ARTERY
                severity = 5
                affected = 21
            elif idx == 0:
                status_val = ReportStatusEnum.SUBMITTED.value
                road_cls = RoadClass.MAJOR_ARTERY
                severity = 5
                affected = 21
            elif idx % 3 == 0:
                status_val = ReportStatusEnum.RESOLVED.value
                road_cls = RoadClass.RESIDENTIAL
                severity = 2
                affected = 21
            else:
                status_val = ReportStatusEnum.SCHEDULED.value
                road_cls = RoadClass.SECONDARY
                severity = 3
                affected = 21

            routing = GisRoutingService.assign_agency(
                lat=lat,
                lng=lng,
                category=IssueCategoryEnum.POTHOLE,
                road_class=road_cls,
                province_code=prov,
            )
            breakdown = PriorityCalculator.calculate(
                traffic_score=road_cls.traffic_score,
                severity_score=severity,
                report_count=affected,
            )
            created_at = now + timedelta(minutes=idx)
            resolved_at = (
                created_at + timedelta(hours=10)
                if status_val == ReportStatusEnum.RESOLVED.value
                else None
            )

            session.add(
                Report(
                    id=rid,
                    category=IssueCategoryEnum.POTHOLE.value,
                    khmer_title=f"រន្ធផ្លូវ {idx}",
                    english_title=f"Pothole {idx}",
                    description=f"Perf test report {idx}",
                    khmer_location=prov_kh,
                    english_location=prov_en,
                    lat=lat,
                    lng=lng,
                    geom=SpatialService.to_wkt_point(lat, lng),
                    province_code=prov,
                    khmer_province=prov_kh,
                    english_province=prov_en,
                    road_class=road_cls.value,
                    severity=severity,
                    affected_citizens=affected,
                    priority_raw=breakdown.raw_score,
                    priority_level=breakdown.level,
                    status=status_val,
                    khmer_agency=routing.khmer_agency,
                    english_agency=routing.english_agency,
                    reporter_user_id=creator_user_id,
                    is_anonymous=True,
                    exif_stripped=True,
                    resolved_after_object_key=(
                        "proofs/after.jpg"
                        if status_val == ReportStatusEnum.RESOLVED.value
                        else None
                    ),
                    created_at=created_at,
                    updated_at=created_at,
                    resolved_at=resolved_at,
                )
            )

            for c_idx in range(2):
                session.add(
                    ReportComment(
                        report_id=rid,
                        user_id=creator_user_id if c_idx == 0 else f"{prefix}-other-00",
                        text=f"Comment {c_idx} on {rid}",
                        is_original_reporter=(c_idx == 0),
                    )
                )

            for stage in ReportStatusEnum:
                session.add(
                    ReportTimelineEntry(
                        report_id=rid,
                        stage=stage.value,
                        khmer_title=stage.value,
                        english_title=stage.value,
                        complete=(stage == ReportStatusEnum.SUBMITTED),
                        timestamp=created_at,
                    )
                )

            for p_idx in range(2):
                session.add(
                    ReportPhoto(
                        report_id=rid,
                        object_key=f"data:image/jpeg;base64,FAKE_{idx}_{p_idx}",
                        is_after_proof=False,
                        exif_stripped=True,
                    )
                )

            for s_idx in range(other_supporters):
                session.add(
                    ReportSupport(
                        report_id=rid,
                        user_id=f"{prefix}-other-{s_idx:02d}",
                        verification_tier="verifiedNearby",
                        distance_meters=15 + s_idx,
                    )
                )

            if idx == 0:
                session.add(
                    ReportSupport(
                        report_id=rid,
                        user_id=current_user_id,
                        verification_tier="verifiedNearby",
                        distance_meters=12,
                    )
                )

        await session.commit()
    return report_ids


def test_postgis_bbox_clause_compilation() -> None:
    """Verify PostGIS `ST_Intersects(geom, ST_MakeEnvelope(...))` and SQLite fallback."""
    pg_clause = SpatialService.build_bbox_clause(
        min_lat=11.0,
        min_lng=104.0,
        max_lat=12.0,
        max_lng=105.0,
        use_postgis=True,
    )
    compiled_pg = str(pg_clause.compile(dialect=postgresql.dialect()))
    assert "ST_Intersects" in compiled_pg
    assert "ST_MakeEnvelope" in compiled_pg
    assert "reports.geom" in compiled_pg
    assert "CAST(reports.geom AS TEXT)" not in compiled_pg

    sqlite_clause = SpatialService.build_bbox_clause(
        min_lat=11.0,
        min_lng=104.0,
        max_lat=12.0,
        max_lng=105.0,
        use_postgis=False,
    )
    compiled_sqlite = str(sqlite_clause.compile())
    assert "reports.lat >=" in compiled_sqlite
    assert "reports.lng <=" in compiled_sqlite


@pytest.mark.asyncio
async def test_viewport_loading_scaling_invariance(
    offline_settings: Settings,
) -> None:
    """Verify two-stage viewport loading executes O(1) SQL queries for N=2 vs N=15."""
    from app.db.base import Base
    from app.db.seeds import seed_reference_data
    from app.db.session import get_db
    from app.main import create_app

    async def _run_scenario(n_reports: int) -> dict[str, list[str]]:
        engine = sa.ext.asyncio.create_async_engine("sqlite+aiosqlite:///:memory:", echo=False)
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
        factory = sa.ext.asyncio.async_sessionmaker(
            engine, expire_on_commit=False, class_=sa.ext.asyncio.AsyncSession
        )
        async with factory() as seed_sess:
            await seed_reference_data(seed_sess)

        await _seed_reports_with_children(factory, count=n_reports, prefix=f"vp{n_reports}")

        app = create_app(offline_settings)

        async def _override_db():
            async with factory() as sess:
                yield sess

        app.dependency_overrides[get_db] = _override_db
        token = create_access_token(subject="perf-user-current", role=UserRole.CITIZEN)
        headers = {"Authorization": f"Bearer {token}"}
        bbox_params = {
            "min_lat": 10.0,
            "min_lng": 103.0,
            "max_lat": 14.0,
            "max_lng": 106.0,
        }

        recorded: dict[str, list[str]] = {}
        try:
            transport = httpx.ASGITransport(app=app)
            async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
                with count_sql_queries(engine) as q_prov:
                    r_prov = await client.get(
                        "/api/v1/reports", params={**bbox_params, "zoom": 8.0}, headers=headers
                    )
                assert r_prov.status_code == 200
                assert r_prov.json()["tier"] == "province"
                assert r_prov.json()["total_matching"] == n_reports
                assert r_prov.json()["pins"] == []
                recorded["province"] = q_prov

                with count_sql_queries(engine) as q_area:
                    r_area = await client.get(
                        "/api/v1/reports", params={**bbox_params, "zoom": 12.0}, headers=headers
                    )
                assert r_area.status_code == 200
                assert r_area.json()["tier"] == "area"
                assert r_area.json()["total_matching"] == n_reports
                recorded["area"] = q_area

                with count_sql_queries(engine) as q_single:
                    r_single = await client.get(
                        "/api/v1/reports", params={**bbox_params, "zoom": 14.5}, headers=headers
                    )
                assert r_single.status_code == 200
                body = r_single.json()
                assert body["tier"] == "single"
                assert body["total_matching"] == n_reports
                assert len(body["pins"]) == n_reports
                assert body["pins"][0]["report"]["localPhotoPath"] is not None
                assert len(body["pins"][0]["report"]["citizenComments"]) == 2
                assert len(body["pins"][0]["report"]["timeline"]) == 4
                recorded["single"] = q_single

                # Inverted bbox returns empty cleanly without querying child tables
                inv = await client.get(
                    "/api/v1/reports",
                    params={
                        "min_lat": 14.0,
                        "min_lng": 106.0,
                        "max_lat": 10.0,
                        "max_lng": 103.0,
                        "zoom": 14.5,
                    },
                )
                assert inv.status_code == 200
                assert inv.json()["pins"] == []
                assert inv.json()["total_matching"] == 0
        finally:
            await engine.dispose()
        return recorded

    q2 = await _run_scenario(2)
    q15 = await _run_scenario(15)

    assert len(q2["province"]) == len(q15["province"]) == 1
    assert len(q2["area"]) == len(q15["area"]) <= 2
    assert len(q2["single"]) == len(q15["single"]) <= 5

    for tier_name in ("province", "area"):
        for sql_text in q15[tier_name]:
            lowered = sql_text.lower()
            assert "report_comments" not in lowered
            assert "report_timeline_entries" not in lowered
            assert "report_photos" not in lowered
            assert "report_supports" not in lowered


@pytest.mark.asyncio
async def test_markers_endpoint_route_ordering_and_scaling(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """Verify `/markers` precedes `/{report_id}`, omits heavy blobs, and has O(1) queries."""
    engine: AsyncEngine = sqlite_session_factory.kw["bind"]
    transport = httpx.ASGITransport(app=sqlite_app)
    token = create_access_token(subject="perf-user-current", role=UserRole.CITIZEN)
    headers = {"Authorization": f"Bearer {token}"}
    bbox_params = {
        "min_lat": 10.0,
        "min_lng": 103.0,
        "max_lat": 14.0,
        "max_lng": 106.0,
    }

    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        # Route ordering check
        markers_empty = await client.get("/api/v1/reports/markers", params=bbox_params)
        assert markers_empty.status_code == 200
        assert markers_empty.json()["markers"] == []

        missing_detail = await client.get("/api/v1/reports/nonexistent-id")
        assert missing_detail.status_code == 404

        # Seed N=2
        await _seed_reports_with_children(sqlite_session_factory, count=2, prefix="mk2")
        with count_sql_queries(engine) as q_cluster_2:
            c2 = await client.get(
                "/api/v1/reports/markers", params={**bbox_params, "zoom": 9.0}, headers=headers
            )
        with count_sql_queries(engine) as q_pin_2:
            p2 = await client.get(
                "/api/v1/reports/markers", params={**bbox_params, "zoom": 14.0}, headers=headers
            )
        assert c2.status_code == 200
        assert p2.status_code == 200

        # Seed 13 more (total N=15)
        await _seed_reports_with_children(sqlite_session_factory, count=13, prefix="mk15")
        with count_sql_queries(engine) as q_cluster_15:
            c15 = await client.get(
                "/api/v1/reports/markers", params={**bbox_params, "zoom": 9.0}, headers=headers
            )
        with count_sql_queries(engine) as q_pin_15:
            p15 = await client.get(
                "/api/v1/reports/markers", params={**bbox_params, "zoom": 14.0}, headers=headers
            )
        assert c15.status_code == 200
        assert p15.status_code == 200

        assert len(q_cluster_2) == len(q_cluster_15) == 1
        assert len(q_pin_2) == len(q_pin_15) == 2

        for sql_text in q_pin_15:
            lowered = sql_text.lower()
            assert "report_comments" not in lowered
            assert "report_timeline_entries" not in lowered
            assert "report_photos" not in lowered

        pin_body = p15.json()
        assert pin_body["zoom_tier"] == "single"
        assert pin_body["total_in_viewport"] == 15
        assert len(pin_body["markers"]) == 15
        first_marker = pin_body["markers"][0]
        assert "comments" not in first_marker
        assert "citizenComments" not in first_marker
        assert "timeline" not in first_marker
        assert "localPhotoPath" not in first_marker
        assert "data:image" not in p15.text

        # Status filter works without shadowing fastapi.status
        filtered = await client.get(
            "/api/v1/reports/markers",
            params={**bbox_params, "zoom": 14.0, "status": "submitted"},
            headers=headers,
        )
        assert filtered.status_code == 200
        assert all(m["status"] == "submitted" for m in filtered.json()["markers"])


@pytest.mark.asyncio
async def test_current_user_only_support_queries(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """Verify all `report_supports` queries filter by `user_id` (0 queries when anonymous)."""
    engine: AsyncEngine = sqlite_session_factory.kw["bind"]
    report_ids = await _seed_reports_with_children(
        sqlite_session_factory,
        count=1,
        prefix="sup",
        current_user_id="supporter-user-1",
        creator_user_id="creator-user-1",
        other_supporters=20,
    )
    rid = report_ids[0]
    enc_rid = quote(rid, safe="")

    supporter_tok = create_access_token(subject="supporter-user-1", role=UserRole.CITIZEN)
    supporter_headers = {"Authorization": f"Bearer {supporter_tok}"}
    creator_tok = create_access_token(subject="creator-user-1", role=UserRole.CITIZEN)
    creator_headers = {"Authorization": f"Bearer {creator_tok}"}
    staff_tok = create_access_token(subject="staff-1", role=UserRole.AGENCY_STAFF)
    staff_headers = {"Authorization": f"Bearer {staff_tok}"}
    bbox_params = {
        "min_lat": 11.0,
        "min_lng": 104.0,
        "max_lat": 12.0,
        "max_lng": 105.5,
        "zoom": 14.5,
    }

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        # Anonymous detail query: 0 report_supports queries
        with count_sql_queries(engine) as q_anon:
            anon_detail = await client.get(f"/api/v1/reports/{enc_rid}")
        assert anon_detail.status_code == 200
        assert anon_detail.json()["joinedByCurrentUser"] is False
        assert not any("report_supports" in s.lower() for s in q_anon)

        # Authenticated viewport, markers, detail, quick-edit, and rating
        with count_sql_queries(engine) as q_all:
            vp = await client.get(
                "/api/v1/reports",
                params=bbox_params,
                headers=supporter_headers,
            )
            mk = await client.get(
                "/api/v1/reports/markers",
                params=bbox_params,
                headers=supporter_headers,
            )
            det = await client.get(f"/api/v1/reports/{enc_rid}", headers=supporter_headers)
            # Quick edit by creator (within 15 min)
            async with sqlite_session_factory() as sess:
                rep_row = await sess.scalar(sa.select(Report).where(Report.id == rid))
                assert rep_row is not None
                rep_row.created_at = datetime.now(UTC)
                await sess.commit()
            patch_res = await client.patch(
                f"/api/v1/reports/{enc_rid}",
                headers=creator_headers,
                json={"description": "Edited", "severity": 4},
            )
            # Resolve and rate as supporter
            resolve_res = await client.post(
                f"/api/v1/authority/reports/{enc_rid}/resolve",
                headers=staff_headers,
                json={"after_photo_object_key": "proof.jpg"},
            )
            rate_res = await client.post(
                f"/api/v1/reports/{enc_rid}/rating",
                headers=supporter_headers,
                json={"rating": 5},
            )

        assert vp.status_code == 200
        assert vp.json()["pins"][0]["report"]["joinedByCurrentUser"] is True
        assert mk.status_code == 200
        assert mk.json()["markers"][0]["joined_by_current_user"] is True
        assert det.status_code == 200
        assert det.json()["joinedByCurrentUser"] is True
        assert det.json()["userSupportTier"] == "verifiedNearby"
        assert patch_res.status_code == 200
        assert patch_res.json()["joinedByCurrentUser"] is False
        assert resolve_res.status_code == 200
        assert rate_res.status_code == 200
        assert rate_res.json()["citizenRating"] == 5

        support_queries = [s for s in q_all if "report_supports" in s.lower()]
        assert len(support_queries) >= 5
        for sql_text in support_queries:
            assert "user_id" in sql_text.lower()


@pytest.mark.asyncio
async def test_authority_queue_sql_counts_photos_and_scaling(
    offline_settings: Settings,
    stub_client: TestClient,
) -> None:
    """Verify SQL queue counts, unresolved filter, photo preservation, O(1) queries, and stub."""
    from app.db.base import Base
    from app.db.seeds import seed_reference_data
    from app.db.session import get_db
    from app.main import create_app

    staff_token = create_access_token(subject="staff-q", role=UserRole.AGENCY_STAFF)
    staff_headers = {"Authorization": f"Bearer {staff_token}"}

    # Offline stub client compatibility across queue, viewport, and markers
    stub_queue = stub_client.get("/api/v1/authority/queue", headers=staff_headers)
    assert stub_queue.status_code == 200
    assert stub_queue.json() == {
        "pending_count": 0,
        "critical_p5_count": 0,
        "resolved_count": 0,
        "items": [],
    }
    for z in (8.5, 11.5, 15.0):
        assert stub_client.get("/api/v1/reports", params={"zoom": z}).status_code == 200
        assert stub_client.get("/api/v1/reports/markers", params={"zoom": z}).status_code == 200

    async def _run_queue(n_reports: int) -> tuple[list[str], dict]:
        engine = sa.ext.asyncio.create_async_engine("sqlite+aiosqlite:///:memory:", echo=False)
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
        factory = sa.ext.asyncio.async_sessionmaker(
            engine, expire_on_commit=False, class_=sa.ext.asyncio.AsyncSession
        )
        async with factory() as seed_sess:
            await seed_reference_data(seed_sess)

        await _seed_reports_with_children(
            factory,
            count=n_reports,
            prefix=f"aq{n_reports}",
            same_cell=False,
            include_resolved_p5=True,
        )

        app = create_app(offline_settings)

        async def _override_db():
            async with factory() as sess:
                yield sess

        app.dependency_overrides[get_db] = _override_db
        try:
            transport = httpx.ASGITransport(app=app)
            async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
                with count_sql_queries(engine) as queries:
                    res = await client.get("/api/v1/authority/queue", headers=staff_headers)
                assert res.status_code == 200
                body = res.json()

                # Province filter check
                sr_res = await client.get(
                    "/api/v1/authority/queue",
                    params={"province_code": "siem_reap"},
                    headers=staff_headers,
                )
                assert sr_res.status_code == 200
                sr_body = sr_res.json()
                assert all(i["provinceCode"] == "siem_reap" for i in sr_body["items"])
                assert sr_body["pending_count"] == len(sr_body["items"])
        finally:
            await engine.dispose()
        return queries, body

    q2, body2 = await _run_queue(2)
    q15, body15 = await _run_queue(15)

    assert len(q2) == len(q15) <= 5
    assert not any("report_supports" in s.lower() for s in q15)

    # For N=2 with include_resolved_p5=True: idx 0 is submitted P5, idx 1 is resolved P5
    assert body2["pending_count"] == 1
    assert body2["critical_p5_count"] == 1
    assert body2["resolved_count"] == 1
    assert len(body2["items"]) == 1
    assert body2["items"][0]["localPhotoPath"] is not None
    assert len(body2["items"][0]["additionalLocalPhotoPaths"]) == 1

    # For N=15: idx 0 is submitted P5 (pending); idx 1 is resolved P5;
    # idx 3, 6, 9, 12 are resolved (total resolved = 5, pending = 10, critical_p5 = 1)
    assert body15["pending_count"] == 10
    assert body15["critical_p5_count"] == 1
    assert body15["resolved_count"] == 5
    assert len(body15["items"]) == 10
    assert all(item["status"] != "resolved" for item in body15["items"])


@pytest.mark.asyncio
async def test_viewport_max_pins_limit_and_ordering(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Verify `viewport_max_pins` caps returned pins/markers and computes `total` & `truncated`."""
    import app.api.v1.citizen.reports as reports_mod

    capped_settings = Settings(
        app_env="test",
        database_url="sqlite+aiosqlite:///:memory:",
        offline_stub_db=False,
        viewport_max_pins=3,
        jwt_secret_key="test-secret-key-for-offline-unit-tests-only-32chars",
    )
    monkeypatch.setattr(reports_mod, "get_settings", lambda: capped_settings)

    await _seed_reports_with_children(sqlite_session_factory, count=8, prefix="cap")
    engine: AsyncEngine = sqlite_session_factory.kw["bind"]
    bbox_params = {
        "min_lat": 11.0,
        "min_lng": 104.0,
        "max_lat": 12.0,
        "max_lng": 105.5,
        "zoom": 14.5,
    }

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        with count_sql_queries(engine) as q_vp:
            vp = await client.get("/api/v1/reports", params={**bbox_params, "limit": 999})
        assert vp.status_code == 200
        vp_body = vp.json()
        assert len(vp_body["pins"]) == 3
        assert vp_body["truncated"] is True
        assert vp_body["total_matching"] == 8
        assert any("LIMIT" in s.upper() for s in q_vp)

        mk = await client.get("/api/v1/reports/markers", params=bbox_params)
        assert mk.status_code == 200
        mk_body = mk.json()
        assert len(mk_body["markers"]) == 3
        assert mk_body["truncated"] is True
        assert mk_body["total_in_viewport"] == 8
        assert [p["report"]["id"] for p in vp_body["pins"]] == [m["id"] for m in mk_body["markers"]]

        # Explicit lower limit respected
        mk_small = await client.get("/api/v1/reports/markers", params={**bbox_params, "limit": 2})
        assert mk_small.status_code == 200
        assert len(mk_small.json()["markers"]) == 2
        assert mk_small.json()["truncated"] is True
        assert mk_small.json()["total_in_viewport"] == 8
