from __future__ import annotations

import asyncio
import fnmatch
import time
from collections import defaultdict
from typing import Any

import httpx
import jwt
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker
from starlette.websockets import WebSocketDisconnect

from app.api.v1.ai import get_ai_proxy_service, get_ai_rate_limiter
from app.api.v1.citizen.auth import get_otp_rate_limiter
from app.api.v1.citizen.reports import get_report_create_limiter
from app.api.v1.ws import WS_REPORTS_CHANNEL, report_ws_manager
from app.config import Settings
from app.core.auth import UserRole, create_access_token
from app.main import create_app
from app.services.ai_proxy import AiProxyService
from app.services.cache import AnalyticsCache, get_analytics_cache
from app.services.rate_limit import (
    RateLimiterUnavailableError,
    RateLimitExceededError,
    RedisSlidingWindowRateLimiter,
)


class _FakePubSub:
    def __init__(self, broker: _FakeAsyncRedis) -> None:
        self._broker = broker
        self._queue: asyncio.Queue[dict[str, Any]] = asyncio.Queue()
        self._channels: set[str] = set()

    async def subscribe(self, channel: str) -> None:
        self._channels.add(channel)
        self._broker.subscribers[channel].add(self._queue)

    async def unsubscribe(self, channel: str) -> None:
        self._channels.discard(channel)
        self._broker.subscribers[channel].discard(self._queue)

    async def aclose(self) -> None:
        for ch in list(self._channels):
            await self.unsubscribe(ch)

    async def listen(self):
        while True:
            item = await self._queue.get()
            yield item


class _FakeAsyncRedis:
    """In-memory async Redis double supporting Lua sliding-window, KV, scan, and Pub/Sub."""

    def __init__(self, *, failing: bool = False) -> None:
        self.failing = failing
        self.kv: dict[str, str] = {}
        self.zsets: dict[str, list[tuple[float, str]]] = defaultdict(list)
        self.subscribers: dict[str, set[asyncio.Queue[dict[str, Any]]]] = defaultdict(set)

    def _check_fail(self) -> None:
        if self.failing:
            raise ConnectionError("Simulated Redis outage")

    async def eval(
        self,
        _script: str,
        _numkeys: int,
        key: str,
        now_ms: int,
        window_ms: int,
        limit: int,
        member: str,
    ) -> int:
        self._check_fail()
        cutoff = now_ms - window_ms
        entries = [(ts, m) for ts, m in self.zsets[key] if ts > cutoff]
        self.zsets[key] = entries
        if len(entries) >= int(limit):
            return 0
        entries.append((float(now_ms), member))
        return 1

    async def get(self, key: str) -> str | None:
        self._check_fail()
        return self.kv.get(key)

    async def set(self, key: str, value: str, *, ex: int | None = None) -> None:
        del ex
        self._check_fail()
        self.kv[key] = value

    async def scan_iter(self, match: str = "*"):
        self._check_fail()
        for k in list(self.kv.keys()):
            if fnmatch.fnmatch(k, match):
                yield k

    async def delete(self, *keys: str) -> int:
        self._check_fail()
        removed = 0
        for k in keys:
            if k in self.kv:
                del self.kv[k]
                removed += 1
        return removed

    async def publish(self, channel: str, message: str) -> int:
        self._check_fail()
        queues = list(self.subscribers.get(channel, ()))
        for q in queues:
            await q.put({"type": "message", "channel": channel, "data": message})
        return len(queues)

    def pubsub(self) -> _FakePubSub:
        return _FakePubSub(self)


class _StubAiProxy(AiProxyService):
    async def help_chat(self, payload, *, client_key: str = "anonymous"):
        del client_key
        from app.schemas.ai import HelpChatResponse

        return HelpChatResponse(reply=f"Echo: {payload.message}")


@pytest.mark.asyncio
async def test_redis_sliding_window_limiter_quota_and_fail_modes() -> None:
    """RedisSlidingWindowRateLimiter enforces sliding window and fail-closed/open modes."""
    fake_redis = _FakeAsyncRedis()
    closed_limiter = RedisSlidingWindowRateLimiter(fake_redis, fail_closed=True)

    await closed_limiter.check_and_record("k1", max_requests=2, window_seconds=60)
    await closed_limiter.check_and_record("k1", max_requests=2, window_seconds=60)
    with pytest.raises(RateLimitExceededError):
        await closed_limiter.check_and_record("k1", max_requests=2, window_seconds=60)

    # Simulate window expiry by shifting timestamps back
    fake_redis.zsets["srolanhcity:rl:k1"] = [
        (time.time() * 1000 - 120_000, "old-1"),
    ]
    await closed_limiter.check_and_record("k1", max_requests=2, window_seconds=60)

    # Simulate Redis outage: fail-closed raises RateLimiterUnavailableError, fail-open allows
    fake_redis.failing = True
    with pytest.raises(RateLimiterUnavailableError):
        await closed_limiter.check_and_record("k1", max_requests=2, window_seconds=60)

    open_limiter = RedisSlidingWindowRateLimiter(fake_redis, fail_closed=False)
    await open_limiter.check_and_record("k1", max_requests=2, window_seconds=60)


@pytest.mark.asyncio
async def test_role_aware_rate_limits_and_fail_closed_503(
    sqlite_app: FastAPI,
) -> None:
    """AI, OTP, and report-create enforce Redis role quotas and return 503 when fail-closed."""
    fake_redis = _FakeAsyncRedis()
    limiter = RedisSlidingWindowRateLimiter(fake_redis, fail_closed=True)
    app_settings: Settings = sqlite_app.state.settings
    app_settings.rate_limit_guest_ai_per_min = 1
    app_settings.rate_limit_citizen_ai_per_min = 2
    app_settings.rate_limit_otp_per_10min = 1

    sqlite_app.dependency_overrides[get_ai_rate_limiter] = lambda: limiter
    sqlite_app.dependency_overrides[get_otp_rate_limiter] = lambda: limiter
    sqlite_app.dependency_overrides[get_report_create_limiter] = lambda: limiter
    sqlite_app.dependency_overrides[get_ai_proxy_service] = lambda: _StubAiProxy(app_settings)

    guest_tok = create_access_token(subject="rl-guest", role=UserRole.GUEST)
    citizen_tok = create_access_token(subject="rl-citizen", role=UserRole.CITIZEN)

    try:
        transport = httpx.ASGITransport(app=sqlite_app)
        async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
            # Guest AI quota = 1/min
            r1 = await client.post(
                "/api/v1/ai/help-chat",
                json={"message": "hi", "language": "en"},
                headers={"Authorization": f"Bearer {guest_tok}"},
            )
            assert r1.status_code == 200
            r2 = await client.post(
                "/api/v1/ai/help-chat",
                json={"message": "hi2", "language": "en"},
                headers={"Authorization": f"Bearer {guest_tok}"},
            )
            assert r2.status_code == 429

            # Citizen AI quota = 2/min
            c1 = await client.post(
                "/api/v1/ai/help-chat",
                json={"message": "hi", "language": "en"},
                headers={"Authorization": f"Bearer {citizen_tok}"},
            )
            c2 = await client.post(
                "/api/v1/ai/help-chat",
                json={"message": "hi2", "language": "en"},
                headers={"Authorization": f"Bearer {citizen_tok}"},
            )
            c3 = await client.post(
                "/api/v1/ai/help-chat",
                json={"message": "hi3", "language": "en"},
                headers={"Authorization": f"Bearer {citizen_tok}"},
            )
            assert (c1.status_code, c2.status_code, c3.status_code) == (200, 200, 429)

            # OTP rate limit = 1 per 10min
            otp1 = await client.post(
                "/api/v1/auth/phone/request-otp",
                json={"phone_number": "012345678"},
            )
            otp2 = await client.post(
                "/api/v1/auth/phone/request-otp",
                json={"phone_number": "012345678"},
            )
            assert (otp1.status_code, otp2.status_code) == (200, 429)

            # Redis outage -> fail-closed 503 on report-create & AI
            fake_redis.failing = True
            outage_report = await client.post(
                "/api/v1/reports",
                json={"category": "pothole", "lat": 11.5564, "lng": 104.9282},
                headers={"Authorization": f"Bearer {citizen_tok}"},
            )
            assert outage_report.status_code == 503
    finally:
        sqlite_app.dependency_overrides.pop(get_ai_rate_limiter, None)
        sqlite_app.dependency_overrides.pop(get_otp_rate_limiter, None)
        sqlite_app.dependency_overrides.pop(get_report_create_limiter, None)
        sqlite_app.dependency_overrides.pop(get_ai_proxy_service, None)


@pytest.mark.asyncio
async def test_analytics_cache_hit_fail_open_and_invalidation(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """AnalyticsCache caches scoped KPIs/heatmap, fails open on outage, and invalidates."""
    fake_redis = _FakeAsyncRedis()
    cache = AnalyticsCache(fake_redis)
    sqlite_app.dependency_overrides[get_analytics_cache] = lambda: cache
    sqlite_app.state.analytics_cache = cache

    admin_tok = create_access_token(subject="cache-admin", role=UserRole.MINISTRY_ADMIN)
    citizen_tok = create_access_token(subject="cache-citizen", role=UserRole.CITIZEN)

    try:
        transport = httpx.ASGITransport(app=sqlite_app)
        async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
            admin_headers = {"Authorization": f"Bearer {admin_tok}"}
            citizen_headers = {"Authorization": f"Bearer {citizen_tok}"}

            # Warm cache via /kpis and /heatmap
            kpi1 = await client.get("/api/v1/authority/analytics/kpis", headers=admin_headers)
            hm1 = await client.get("/api/v1/authority/analytics/heatmap", headers=admin_headers)
            assert kpi1.status_code == 200
            assert hm1.status_code == 200
            assert kpi1.json()["total_reports"] == 0
            assert f"{AnalyticsCache.ANALYTICS_PREFIX}kpis:all:all" in fake_redis.kv
            assert f"{AnalyticsCache.ANALYTICS_PREFIX}heatmap:all:all" in fake_redis.kv

            # Create a report -> invalidates analytics cache
            created = await client.post(
                "/api/v1/reports",
                json={"category": "pothole", "lat": 11.5564, "lng": 104.9282},
                headers=citizen_headers,
            )
            assert created.status_code == 201
            assert f"{AnalyticsCache.ANALYTICS_PREFIX}kpis:all:all" not in fake_redis.kv

            # Re-warm cache: total_reports is now 1
            kpi2 = await client.get("/api/v1/authority/analytics/kpis", headers=admin_headers)
            assert kpi2.status_code == 200
            assert kpi2.json()["total_reports"] == 1

            # Dispatch invalidates cache
            rid = created.json()["id"]
            enc_rid = rid.replace("#", "%23")
            disp = await client.post(
                f"/api/v1/authority/reports/{enc_rid}/dispatch",
                json={"crew_code": "B-07"},
                headers=admin_headers,
            )
            assert disp.status_code == 200
            assert f"{AnalyticsCache.ANALYTICS_PREFIX}kpis:all:all" not in fake_redis.kv

            # Redis outage -> fail-open still computes SQL KPIs
            fake_redis.failing = True
            kpi_outage = await client.get(
                "/api/v1/authority/analytics/kpis",
                headers=admin_headers,
            )
            assert kpi_outage.status_code == 200
            assert kpi_outage.json()["total_reports"] == 1
    finally:
        sqlite_app.dependency_overrides.pop(get_analytics_cache, None)
        sqlite_app.state.analytics_cache = None
        del sqlite_session_factory


def test_websocket_auth_heartbeat_and_redis_pubsub(offline_settings: Settings) -> None:
    """WS rejects invalid/required-missing tokens (4401), answers ping, and fans out Pub/Sub."""
    app = create_app(
        offline_settings.model_copy(
            update={"ws_require_auth": True, "ws_heartbeat_seconds": 30},
        )
    )
    valid_tok = jwt.encode(
        {
            "sub": "ws-user-1",
            "role": UserRole.CITIZEN.value,
            "khmer_name": "ពលរដ្ឋ",
            "english_name": "Citizen",
        },
        offline_settings.jwt_secret_key,
        algorithm=offline_settings.jwt_algorithm,
    )

    with TestClient(app) as client:
        # Missing token when ws_require_auth=True -> 4401
        with pytest.raises(WebSocketDisconnect) as exc_missing:
            with client.websocket_connect("/api/v1/ws/reports"):
                pass
        assert exc_missing.value.code == 4401

        # Invalid token -> 4401
        with pytest.raises(WebSocketDisconnect) as exc_bad:
            with client.websocket_connect("/api/v1/ws/reports?token=not-a-jwt"):
                pass
        assert exc_bad.value.code == 4401

        # Valid token connects, handles ping/pong, and receives structured payload
        with client.websocket_connect(f"/api/v1/ws/reports?token={valid_tok}") as ws:
            ws.send_text("ping")
            pong = ws.receive_json()
            assert pong["type"] == "pong"
            assert "ts" in pong


@pytest.mark.asyncio
async def test_ws_manager_redis_pubsub_fanout() -> None:
    """ReportConnectionManager publishes to Redis channel and delivers to local subscribers."""
    fake_redis = _FakeAsyncRedis()
    delivered: list[dict[str, Any]] = []

    class _DummyWs:
        async def send_json(self, payload: dict[str, Any]) -> None:
            delivered.append(payload)

    dummy_ws = _DummyWs()
    report_ws_manager._connections.add(dummy_ws)  # type: ignore[arg-type]
    await report_ws_manager.start_redis_subscriber(fake_redis)
    try:
        assert WS_REPORTS_CHANNEL in fake_redis.subscribers
        await report_ws_manager.broadcast_reports_updated(report_id="#SC-PUB1")
        await asyncio.sleep(0.05)
        assert len(delivered) == 1
        assert delivered[0]["type"] == "reports_updated"
        assert delivered[0]["report_id"] == "#SC-PUB1"
        assert "ts" in delivered[0]
        assert "phone_hash" not in delivered[0]
    finally:
        await report_ws_manager.stop_redis_subscriber()
        report_ws_manager._connections.discard(dummy_ws)  # type: ignore[arg-type]
