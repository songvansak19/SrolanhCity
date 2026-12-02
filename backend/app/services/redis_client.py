from __future__ import annotations

import logging

import redis.asyncio as aioredis

from app.config import Settings

logger = logging.getLogger("srolanhcity.redis")

_redis_clients: dict[str, aioredis.Redis] = {}


def is_redis_enabled(settings: Settings) -> bool:
    """Return True when Redis is configured and not running in offline stub mode."""
    return not settings.offline_stub_db and bool(settings.redis_url.strip())


def get_redis_client(settings: Settings) -> aioredis.Redis | None:
    """Return a lazily initialized shared async Redis client for `settings.redis_url`."""
    if not is_redis_enabled(settings):
        return None
    url = settings.redis_url.strip()
    client = _redis_clients.get(url)
    if client is None:
        client = aioredis.from_url(
            url,
            socket_connect_timeout=1.5,
            socket_timeout=1.5,
            decode_responses=True,
        )
        _redis_clients[url] = client
    return client


async def close_redis_clients() -> None:
    """Close all cached async Redis connection pools."""
    for url, client in list(_redis_clients.items()):
        try:
            await client.aclose()
        except Exception:
            logger.debug("Error closing Redis client for %s", url, exc_info=True)
    _redis_clients.clear()
