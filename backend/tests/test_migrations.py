from __future__ import annotations

import os
from pathlib import Path

import pytest
import sqlalchemy as sa
from alembic.autogenerate import compare_metadata
from alembic.runtime.migration import MigrationContext
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import create_async_engine

from alembic import command
from app.config import Settings
from app.db.base import Base
from app.db.migrations import (
    get_alembic_config,
    get_current_db_revision,
    get_head_revision,
    stamp_baseline_if_pre_alembic,
)
from app.db.models.agency import Province
from app.db.models.report import Report
from app.db.session import get_db, reset_db_state
from app.main import create_app


async def _run_alembic_upgrade(db_url: str, revision: str = "head") -> None:
    cfg = get_alembic_config(db_url)
    engine = create_async_engine(db_url)
    try:
        async with engine.connect() as conn:
            cfg.attributes["connection"] = conn
            await conn.run_sync(lambda sync_conn: _exec_upgrade(cfg, sync_conn, revision))
            await conn.commit()
    finally:
        await engine.dispose()


def _exec_upgrade(cfg: object, sync_conn: object, revision: str) -> None:
    cfg.attributes["connection"] = sync_conn  # type: ignore[attr-defined]
    command.upgrade(cfg, revision)  # type: ignore[arg-type]


async def _run_alembic_downgrade(db_url: str, revision: str = "base") -> None:
    cfg = get_alembic_config(db_url)
    engine = create_async_engine(db_url)
    try:
        async with engine.connect() as conn:
            await conn.run_sync(lambda sync_conn: _exec_downgrade(cfg, sync_conn, revision))
            await conn.commit()
    finally:
        await engine.dispose()


def _exec_downgrade(cfg: object, sync_conn: object, revision: str) -> None:
    cfg.attributes["connection"] = sync_conn  # type: ignore[attr-defined]
    command.downgrade(cfg, revision)  # type: ignore[arg-type]


@pytest.mark.asyncio
async def test_alembic_upgrade_downgrade_and_no_drift_sqlite(tmp_path: Path) -> None:
    """Upgrade head, verify zero metadata drift, downgrade base, and re-upgrade on SQLite."""
    db_path = tmp_path / "migrations_test.db"
    db_url = f"sqlite+aiosqlite:///{db_path}"

    await _run_alembic_upgrade(db_url, "head")

    engine = create_async_engine(db_url)
    try:
        async with engine.connect() as conn:

            def _check_drift(sync_conn: sa.Connection) -> list[object]:
                mc = MigrationContext.configure(
                    sync_conn,
                    opts={"compare_type": False, "render_as_batch": True},
                )
                return compare_metadata(mc, Base.metadata)

            diffs = await conn.run_sync(_check_drift)
        assert diffs == [], f"Unexpected Alembic metadata drift: {diffs}"
    finally:
        await engine.dispose()

    await _run_alembic_downgrade(db_url, "base")
    await _run_alembic_upgrade(db_url, "head")


@pytest.mark.asyncio
async def test_check_constraints_reject_invalid_data_sqlite(tmp_path: Path) -> None:
    """Database CHECK constraints reject invalid severity and status values."""
    db_path = tmp_path / "constraints.db"
    db_url = f"sqlite+aiosqlite:///{db_path}"
    await _run_alembic_upgrade(db_url, "head")

    engine = create_async_engine(db_url)
    try:
        async with engine.begin() as conn:
            await conn.execute(
                sa.insert(Province).values(
                    code="phnom_penh",
                    khmer_name="រាជធានីភ្នំពេញ",
                    english_name="Phnom Penh",
                    center_lat=11.5564,
                    center_lng=104.9282,
                    default_zoom=12.5,
                    is_capital=True,
                )
            )

        with pytest.raises(sa.exc.IntegrityError):
            async with engine.begin() as conn:
                await conn.execute(
                    sa.insert(Report).values(
                        id="#SC-BAD1",
                        category="pothole",
                        khmer_title="test",
                        english_title="test",
                        khmer_location="loc",
                        english_location="loc",
                        lat=11.55,
                        lng=104.92,
                        province_code="phnom_penh",
                        severity=9,
                    )
                )

        with pytest.raises(sa.exc.IntegrityError):
            async with engine.begin() as conn:
                await conn.execute(
                    sa.insert(Report).values(
                        id="#SC-BAD2",
                        category="pothole",
                        khmer_title="test",
                        english_title="test",
                        khmer_location="loc",
                        english_location="loc",
                        lat=11.55,
                        lng=104.92,
                        province_code="phnom_penh",
                        status="bogus",
                    )
                )
    finally:
        await engine.dispose()


def test_startup_refuses_outdated_schema(tmp_path: Path) -> None:
    """App lifespan refuses to start when database has not been migrated to head."""
    db_path = tmp_path / "unmigrated.db"
    settings = Settings(
        _env_file=None,
        app_env="test",
        database_url=f"sqlite+aiosqlite:///{db_path}",
        offline_stub_db=False,
        jwt_secret_key="test-secret-key-for-offline-unit-tests-only-32chars",
    )
    app = create_app(settings)
    with pytest.raises(RuntimeError, match="alembic upgrade head"):
        with TestClient(app):
            pass


@pytest.mark.asyncio
async def test_startup_succeeds_when_migrated_and_seeds_reference_data(
    tmp_path: Path,
) -> None:
    """Migrated SQLite DB passes startup schema guard, seeds 25 provinces, and passes /ready."""
    db_path = tmp_path / "migrated.db"
    db_url = f"sqlite+aiosqlite:///{db_path}"
    await _run_alembic_upgrade(db_url, "head")

    settings = Settings(
        _env_file=None,
        app_env="test",
        database_url=db_url,
        offline_stub_db=False,
        jwt_secret_key="test-secret-key-for-offline-unit-tests-only-32chars",
    )
    reset_db_state()
    app = create_app(settings)
    with TestClient(app) as client:
        ready = client.get("/api/v1/ready")
        assert ready.status_code == 200
        body = ready.json()
        assert body["status"] == "ready"
        assert body["checks"]["migration"]["current"] == get_head_revision()

    engine = create_async_engine(db_url)
    try:
        async with engine.connect() as conn:
            count = await conn.scalar(sa.select(sa.func.count()).select_from(Province))
        assert count == 25
    finally:
        await engine.dispose()
        reset_db_state()


@pytest.mark.asyncio
async def test_transaction_rollback_on_exception(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """An exception inside `get_db()` rolls back flushed changes cleanly."""
    db_path = tmp_path / "rollback.db"
    db_url = f"sqlite+aiosqlite:///{db_path}"
    await _run_alembic_upgrade(db_url, "head")

    settings = Settings(
        _env_file=None,
        app_env="test",
        database_url=db_url,
        offline_stub_db=False,
        jwt_secret_key="test-secret-key-for-offline-unit-tests-only-32chars",
    )
    reset_db_state()
    monkeypatch.setattr("app.db.session.get_settings", lambda: settings)

    gen = get_db()
    session = await anext(gen)
    session.add(
        Province(
            code="test_prov",
            khmer_name="តេស្ត",
            english_name="Test Province",
            center_lat=11.5,
            center_lng=104.9,
            default_zoom=12.0,
            is_capital=False,
        )
    )
    await session.flush()

    with pytest.raises(RuntimeError, match="mid-request failure"):
        await gen.athrow(RuntimeError("mid-request failure"))

    engine = create_async_engine(db_url)
    try:
        async with engine.connect() as conn:
            found = await conn.scalar(sa.select(Province.code).where(Province.code == "test_prov"))
        assert found is None
    finally:
        await engine.dispose()
        reset_db_state()


@pytest.mark.integration
@pytest.mark.asyncio
async def test_alembic_postgres_postgis_roundtrip() -> None:
    """Verify full Alembic upgrade/GiST/downgrade/upgrade cycle against live Postgres/PostGIS."""
    db_url = os.environ.get("DATABASE_URL", "")
    if not db_url.startswith("postgresql"):
        pytest.skip("PostgreSQL DATABASE_URL not configured.")

    await _run_alembic_upgrade(db_url, "head")
    engine = create_async_engine(db_url)
    try:
        async with engine.connect() as conn:
            idx = await conn.scalar(
                sa.text(
                    "SELECT indexname FROM pg_indexes "
                    "WHERE tablename = 'reports' AND indexname = 'ix_reports_geom'"
                )
            )
        assert idx == "ix_reports_geom"
    finally:
        await engine.dispose()

    await _run_alembic_downgrade(db_url, "base")
    await _run_alembic_upgrade(db_url, "head")


@pytest.mark.asyncio
async def test_stamp_baseline_if_pre_alembic_and_upgrade(tmp_path: Path) -> None:
    """Pre-Alembic DB with existing `0001` tables stamps baseline and upgrades cleanly."""
    db_path = tmp_path / "pre_alembic.db"
    db_url = f"sqlite+aiosqlite:///{db_path}"

    await _run_alembic_upgrade(db_url, "0001_baseline")
    engine = create_async_engine(db_url)
    try:
        async with engine.begin() as conn:
            await conn.execute(sa.text("DROP TABLE alembic_version"))

        assert await get_current_db_revision(engine) is None
        stamped = await stamp_baseline_if_pre_alembic(engine)
        assert stamped is True
        assert await get_current_db_revision(engine) == "0001_baseline"
    finally:
        await engine.dispose()

    await _run_alembic_upgrade(db_url, "head")
    engine2 = create_async_engine(db_url)
    try:
        assert await get_current_db_revision(engine2) == get_head_revision()
    finally:
        await engine2.dispose()
