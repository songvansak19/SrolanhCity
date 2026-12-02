from __future__ import annotations

import json
import logging
from typing import Any

from fastapi import Request

from app.config import get_settings
from app.services.redis_client import get_redis_client

logger = logging.getLogger("srolanhcity.cache")


class AnalyticsCache:
    """Fail-open Redis JSON cache for authority KPI and heatmap responses."""

    ANALYTICS_PREFIX = "srolanhcity:analytics:"

    def __init__(self, redis_client: Any | None = None) -> None:
        self.redis_client = redis_client

    async def get_json(self, key: str) -> dict[str, Any] | None:
        if self.redis_client is None:
            return None
        try:
            raw = await self.redis_client.get(key)
        except Exception as exc:
            logger.warning("Analytics cache get failed (fail-open): %s", type(exc).__name__)
            return None
        if not raw:
            return None
        try:
            decoded = json.loads(raw)
        except Exception:
            return None
        return decoded if isinstance(decoded, dict) else None

    async def set_json(
        self,
        key: str,
        value: dict[str, Any],
        *,
        ttl_seconds: int = 60,
    ) -> None:
        if self.redis_client is None:
            return
        try:
            payload = json.dumps(value)
            await self.redis_client.set(key, payload, ex=max(1, ttl_seconds))
        except Exception as exc:
            logger.warning("Analytics cache set failed (fail-open): %s", type(exc).__name__)

    async def invalidate_analytics(self) -> None:
        if self.redis_client is None:
            return
        try:
            keys = [
                key
                async for key in self.redis_client.scan_iter(
                    match=f"{self.ANALYTICS_PREFIX}*",
                )
            ]
            if keys:
                await self.redis_client.delete(*keys)
        except Exception as exc:
            logger.warning(
                "Analytics cache invalidation failed (fail-open): %s",
                type(exc).__name__,
            )


def get_analytics_cache(request: Request) -> AnalyticsCache:
    """FastAPI dependency returning the request's `AnalyticsCache`."""
    override = getattr(request.app.state, "analytics_cache", None)
    if isinstance(override, AnalyticsCache):
        return override
    settings = getattr(request.app.state, "settings", None) or get_settings()
    if settings.app_env == "test":
        return AnalyticsCache(None)
    return AnalyticsCache(get_redis_client(settings))


async def invalidate_analytics_cache(request: Request) -> None:
    """Invalidate cached analytics keys after report or authority mutations."""
    cache = get_analytics_cache(request)
    await cache.invalidate_analytics()
