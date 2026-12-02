from __future__ import annotations

import logging
import time
from collections import defaultdict, deque
from typing import Any
from uuid import uuid4

from app.config import Settings
from app.core.auth import UserRole
from app.services.ai_proxy import AiRateLimitError, SlidingWindowRateLimiter
from app.services.redis_client import get_redis_client, is_redis_enabled

logger = logging.getLogger("srolanhcity.rate_limit")

_SLIDING_WINDOW_LUA = """
local key = KEYS[1]
local now = tonumber(ARGV[1])
local window = tonumber(ARGV[2])
local limit = tonumber(ARGV[3])
local member = ARGV[4]
redis.call('ZREMRANGEBYSCORE', key, '-inf', now - window)
local count = redis.call('ZCARD', key)
if count >= limit then
  return 0
end
redis.call('ZADD', key, now, member)
redis.call('PEXPIRE', key, window)
return 1
"""


class RateLimitExceededError(AiRateLimitError):
    """Raised when a caller exceeds the sliding-window quota."""


class RateLimiterUnavailableError(RuntimeError):
    """Raised when Redis is required (fail-closed) and unavailable."""


class InMemoryAsyncRateLimiter:
    """In-memory async sliding-window rate limiter for tests and single-instance fallback."""

    def __init__(self) -> None:
        self._hits: dict[str, deque[float]] = defaultdict(deque)

    async def check_and_record(
        self,
        key: str,
        *,
        max_requests: int,
        window_seconds: int,
    ) -> None:
        now = time.monotonic()
        cutoff = now - window_seconds
        bucket = self._hits[key]
        while bucket and bucket[0] <= cutoff:
            bucket.popleft()
        if len(bucket) >= max_requests:
            raise RateLimitExceededError(
                f"Rate limit exceeded ({max_requests} requests per {window_seconds}s)."
            )
        bucket.append(now)

    def clear(self) -> None:
        self._hits.clear()


class RedisSlidingWindowRateLimiter:
    """Distributed sliding-window rate limiter backed by an atomic Redis Lua script."""

    def __init__(
        self,
        redis_client: Any,
        *,
        fail_closed: bool = True,
        key_prefix: str = "srolanhcity:rl",
    ) -> None:
        self.redis_client = redis_client
        self.fail_closed = fail_closed
        self.key_prefix = key_prefix

    async def check_and_record(
        self,
        key: str,
        *,
        max_requests: int,
        window_seconds: int,
    ) -> None:
        now_ms = int(time.time() * 1000)
        window_ms = max(1, window_seconds) * 1000
        full_key = f"{self.key_prefix}:{key}"
        member = f"{now_ms}-{uuid4().hex[:8]}"
        try:
            allowed = await self.redis_client.eval(
                _SLIDING_WINDOW_LUA,
                1,
                full_key,
                now_ms,
                window_ms,
                max_requests,
                member,
            )
        except Exception as exc:
            if self.fail_closed:
                raise RateLimiterUnavailableError(
                    "Rate limiter backend is temporarily unavailable."
                ) from exc
            logger.warning(
                "Redis rate limiter error (fail-open): %s",
                type(exc).__name__,
            )
            return

        if int(allowed) == 0:
            raise RateLimitExceededError(
                f"Rate limit exceeded ({max_requests} requests per {window_seconds}s)."
            )


_shared_in_memory_limiter = InMemoryAsyncRateLimiter()


def reset_in_memory_rate_limiter() -> None:
    """Clear the shared in-memory async rate limiter (for test isolation)."""
    _shared_in_memory_limiter.clear()


def report_create_limit_for_role(settings: Settings, role: UserRole | None) -> int:
    """Resolve hourly report-creation quota based on caller role."""
    if role in {UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN}:
        return settings.rate_limit_authority_reports_per_hour
    if role == UserRole.CITIZEN:
        return settings.rate_limit_citizen_reports_per_hour
    return settings.rate_limit_guest_reports_per_hour


def ai_limit_for_role(settings: Settings, role: UserRole | None) -> int:
    """Resolve per-minute AI proxy quota based on caller role."""
    if role in {UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN}:
        return settings.rate_limit_authority_ai_per_min
    if role == UserRole.CITIZEN:
        return settings.rate_limit_citizen_ai_per_min
    return settings.rate_limit_guest_ai_per_min


def get_rate_limiter_for_settings(
    settings: Settings,
    *,
    fail_closed: bool | None = None,
) -> InMemoryAsyncRateLimiter | RedisSlidingWindowRateLimiter:
    """Return a Redis-backed limiter when enabled, else the in-memory limiter."""
    if settings.app_env == "test" or not is_redis_enabled(settings):
        return _shared_in_memory_limiter
    client = get_redis_client(settings)
    if client is None:
        return _shared_in_memory_limiter
    effective_fail_closed = (
        settings.redis_fail_closed and settings.app_env in {"production", "staging"}
        if fail_closed is None
        else fail_closed
    )
    return RedisSlidingWindowRateLimiter(client, fail_closed=effective_fail_closed)


async def enforce_rate_limit(
    limiter: Any,
    key: str,
    *,
    max_requests: int,
    window_seconds: int,
) -> None:
    """Check and record a request against either an async or legacy sync limiter."""
    if isinstance(limiter, SlidingWindowRateLimiter):
        limiter.check_and_record(key)
        return
    await limiter.check_and_record(
        key,
        max_requests=max_requests,
        window_seconds=window_seconds,
    )
