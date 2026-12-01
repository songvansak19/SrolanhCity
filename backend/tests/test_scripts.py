from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import pytest
import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.db.base import Base
from app.db.models.agency import Province
from app.db.models.report import (
    Report,
    ReportComment,
    ReportPhoto,
    ReportTimelineEntry,
)

_BACKEND_DIR = Path(__file__).resolve().parents[1]


@pytest.mark.asyncio
async def test_explain_queries_dry_run_and_sqlite_plan(tmp_path: Path) -> None:
    """Verify `explain_queries.py` dry-run (SQLite + PostgreSQL) and live SQLite plan."""
    # 1. Default dry-run JSON + explicit SQLite dry-run JSON
    default_dry = subprocess.run(
        [sys.executable, "scripts/explain_queries.py", "--dry-run", "--json"],
        cwd=_BACKEND_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    assert default_dry.returncode == 0, default_dry.stderr
    default_items = json.loads(default_dry.stdout)
    names = {item["name"] for item in default_items}
    assert {
        "viewport_province_tier",
        "viewport_area_tier",
        "viewport_pin_tier",
        "markers_pin_tier",
        "current_user_supports",
        "authority_queue_counts",
        "authority_queue_items",
    } <= names

    sqlite_dry = subprocess.run(
        [
            sys.executable,
            "scripts/explain_queries.py",
            "--dry-run",
            "--json",
            "--database-url",
            "sqlite+aiosqlite:///:memory:",
        ],
        cwd=_BACKEND_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    assert sqlite_dry.returncode == 0, sqlite_dry.stderr
    sqlite_items = json.loads(sqlite_dry.stdout)
    assert all(item["dialect"] == "sqlite" for item in sqlite_items)

    # 2. PostgreSQL dry-run JSON verifies PostGIS ST_MakeEnvelope & ix_reports_geom
    pg_dry = subprocess.run(
        [
            sys.executable,
            "scripts/explain_queries.py",
            "--dry-run",
            "--json",
            "--database-url",
            "postgresql+asyncpg://u:p@localhost:5432/srolanhcity",
        ],
        cwd=_BACKEND_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    assert pg_dry.returncode == 0, pg_dry.stderr
    pg_items = {item["name"]: item for item in json.loads(pg_dry.stdout)}
    assert pg_items["viewport_pin_tier"]["dialect"] == "postgresql"
    assert "ST_MakeEnvelope" in pg_items["viewport_pin_tier"]["sql"]
    assert "ST_Intersects" in pg_items["markers_pin_tier"]["sql"]
    assert "ix_reports_geom" in pg_items["viewport_pin_tier"]["expected_indexes"]

    # 3. Live SQLite file execution
    db_file = tmp_path / "explain.db"
    db_url = f"sqlite+aiosqlite:///{db_file}"
    engine = create_async_engine(db_url, echo=False)
    try:
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
    finally:
        await engine.dispose()

    live_res = subprocess.run(
        [
            sys.executable,
            "scripts/explain_queries.py",
            "--database-url",
            db_url,
            "--json",
        ],
        cwd=_BACKEND_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    assert live_res.returncode == 0, live_res.stderr
    live_items = json.loads(live_res.stdout)
    assert len(live_items) == 7
    assert all(isinstance(item["plan"], list) and len(item["plan"]) >= 1 for item in live_items)


@pytest.mark.asyncio
async def test_seed_load_test_dry_run_and_idempotency(tmp_path: Path) -> None:
    """Verify `seed_load_test.py` dry-run, deterministic seeding, and re-run idempotency."""
    # 1. Dry-run
    dry_res = subprocess.run(
        [
            sys.executable,
            "scripts/seed_load_test.py",
            "--dry-run",
            "--count",
            "50",
            "--json",
        ],
        cwd=_BACKEND_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    assert dry_res.returncode == 0, dry_res.stderr
    dry_payload = json.loads(dry_res.stdout)
    assert dry_payload["dry_run"] is True
    assert dry_payload["planned_reports"] == 50
    assert dry_payload["inserted_reports"] == 0

    # 2. Single-province seeded twice -> idempotent (12 reports, 0 duplicates)
    db_file = tmp_path / "load.db"
    db_url = f"sqlite+aiosqlite:///{db_file}"
    engine = create_async_engine(db_url, echo=False)
    try:
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
    finally:
        await engine.dispose()

    cmd = [
        sys.executable,
        "scripts/seed_load_test.py",
        "--database-url",
        db_url,
        "--count",
        "12",
        "--province",
        "phnom_penh",
        "--batch-size",
        "5",
        "--json",
    ]
    run1 = subprocess.run(cmd, cwd=_BACKEND_DIR, capture_output=True, text=True, check=False)
    assert run1.returncode == 0, run1.stderr
    summary1 = json.loads(run1.stdout)
    assert summary1["inserted_reports"] == 12
    assert summary1["skipped_reports"] == 0

    run2 = subprocess.run(cmd, cwd=_BACKEND_DIR, capture_output=True, text=True, check=False)
    assert run2.returncode == 0, run2.stderr
    summary2 = json.loads(run2.stdout)
    assert summary2["inserted_reports"] == 0
    assert summary2["skipped_reports"] == 12

    verify_engine = create_async_engine(db_url, echo=False)
    factory = async_sessionmaker(verify_engine, expire_on_commit=False, class_=AsyncSession)
    try:
        async with factory() as sess:
            report_count = await sess.scalar(sa.select(sa.func.count(Report.id)))
            photo_count = await sess.scalar(sa.select(sa.func.count(ReportPhoto.id)))
            comment_count = await sess.scalar(sa.select(sa.func.count(ReportComment.id)))
            timeline_count = await sess.scalar(sa.select(sa.func.count(ReportTimelineEntry.id)))
            province_count = await sess.scalar(sa.select(sa.func.count(Province.code)))
        assert report_count == 12
        assert photo_count == 12
        assert comment_count == 12
        assert timeline_count == 48
        assert province_count == 25
    finally:
        await verify_engine.dispose()

    # 3. Multi-province distribution when --province is omitted
    multi_db = tmp_path / "multi.db"
    multi_url = f"sqlite+aiosqlite:///{multi_db}"
    multi_engine = create_async_engine(multi_url, echo=False)
    try:
        async with multi_engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
    finally:
        await multi_engine.dispose()

    multi_res = subprocess.run(
        [
            sys.executable,
            "scripts/seed_load_test.py",
            "--database-url",
            multi_url,
            "--count",
            "10",
            "--json",
        ],
        cwd=_BACKEND_DIR,
        capture_output=True,
        text=True,
        check=False,
    )
    assert multi_res.returncode == 0, multi_res.stderr
    multi_summary = json.loads(multi_res.stdout)
    assert multi_summary["inserted_reports"] == 10
    assert len(multi_summary["province_distribution"]) == 10
