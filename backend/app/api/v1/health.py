from __future__ import annotations

import asyncio
from typing import Any

import redis.asyncio as aioredis
from fastapi import APIRouter, Request, status
from fastapi.responses import JSONResponse

from app.config import Settings, get_settings
from app.db.migrations import get_current_db_revision, get_head_revision
from app.db.session import check_db_health, get_engine

router = APIRouter(tags=["Health"])


def _resolve_settings(request: Request) -> Settings:
    return getattr(request.app.state, "settings", None) or get_settings()


async def _check_redis_health(settings: Settings) -> dict[str, str]:
    if settings.offline_stub_db:
        return {"status": "stub", "mode": "offline"}
    if not settings.redis_url.strip():
        return {"status": "unconfigured"}
    client = aioredis.from_url(
        settings.redis_url,
        socket_connect_timeout=1.5,
        socket_timeout=1.5,
    )
    try:
        pong = await asyncio.wait_for(client.ping(), timeout=1.5)
        return {"status": "ok" if pong else "unavailable"}
    except Exception as exc:
        return {"status": "unavailable", "detail": type(exc).__name__}
    finally:
        await client.aclose()


@router.get("/health", summary="Liveness and dependency health probe")
async def health_check(request: Request) -> dict[str, Any]:
    """Return service health status for Docker, load balancers, and offline tests."""
    settings = _resolve_settings(request)
    db_status, redis_status = await asyncio.gather(
        check_db_health(settings),
        _check_redis_health(settings),
    )
    return {
        "status": "ok",
        "version": "0.1.0",
        "service": settings.app_name,
        "environment": settings.app_env,
        "checks": {
            "database": db_status,
            "redis": redis_status,
            "storage": {"status": "configured" if settings.s3_bucket_name else "unconfigured"},
            "ai_proxy": {
                "status": "configured" if settings.gemini_api_key.strip() else "unconfigured"
            },
        },
    }


@router.get("/ready", summary="Readiness probe")
async def readiness_check(request: Request) -> JSONResponse:
    """Return 200 when database and Alembic schema are ready, or 503 if unavailable/behind."""
    settings = _resolve_settings(request)
    db_status = await check_db_health(settings)
    checks: dict[str, Any] = {"database": db_status}
    ready = db_status.get("status") in {"ok", "stub"}

    if ready and not settings.offline_stub_db:
        try:
            head = get_head_revision()
            current = await get_current_db_revision(get_engine(settings.database_url))
            schema_ok = current == head
            checks["migration"] = {
                "status": "ok" if schema_ok else "behind",
                "current": current,
                "head": head,
            }
            if not schema_ok:
                ready = False
        except Exception as exc:
            checks["migration"] = {"status": "unavailable", "detail": type(exc).__name__}
            ready = False

    code = status.HTTP_200_OK if ready else status.HTTP_503_SERVICE_UNAVAILABLE
    return JSONResponse(
        status_code=code,
        content={
            "status": "ready" if ready else "not_ready",
            "checks": checks,
        },
    )
