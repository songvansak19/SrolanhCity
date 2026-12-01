from __future__ import annotations

from pathlib import Path

from alembic.config import Config
from alembic.runtime.migration import MigrationContext
from alembic.script import ScriptDirectory
from sqlalchemy.ext.asyncio import AsyncEngine

_BACKEND_ROOT = Path(__file__).resolve().parents[2]


def get_alembic_config(database_url: str | None = None) -> Config:
    """Build an Alembic Config pointing at `backend/alembic.ini`."""
    ini_path = _BACKEND_ROOT / "alembic.ini"
    cfg = Config(str(ini_path))
    cfg.set_main_option("script_location", str(_BACKEND_ROOT / "alembic"))
    cfg.set_main_option("path_separator", "os")
    if database_url is not None:
        cfg.attributes["database_url"] = database_url
    return cfg


def get_head_revision() -> str:
    """Return the current Alembic head revision ID from migration scripts."""
    script = ScriptDirectory.from_config(get_alembic_config())
    head = script.get_current_head()
    if head is None:
        raise RuntimeError("No Alembic head revision found.")
    return head


async def get_current_db_revision(engine: AsyncEngine) -> str | None:
    """Read the applied Alembic revision from the database, or None if uninitialized."""
    async with engine.connect() as conn:
        return await conn.run_sync(
            lambda sync_conn: MigrationContext.configure(sync_conn).get_current_revision()
        )


async def ensure_schema_current(engine: AsyncEngine) -> str:
    """Verify the database is migrated to Alembic head; refuse unsafe startup if behind."""
    head = get_head_revision()
    current = await get_current_db_revision(engine)
    if current != head:
        raise RuntimeError(
            f"Database schema is at revision {current!r}, expected Alembic head {head!r}. "
            "Run `alembic upgrade head` before starting the API."
        )
    return head
