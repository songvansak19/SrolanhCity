from __future__ import annotations

import asyncio
import os
from uuid import uuid4

import pytest
import redis.asyncio as aioredis

from app.api.v1.ws import ReportConnectionManager
from app.config import Settings
from app.services.cache import AnalyticsCache
from app.services.rate_limit import (
    RateLimitExceededError,
    RedisSlidingWindowRateLimiter,
)
from app.services.storage import S3ObjectStorage


@pytest.mark.integration
@pytest.mark.asyncio
async def test_redis_rate_limiter_cache_and_pubsub_integration() -> None:
    """Verify Redis Lua rate limiter, analytics cache, and Pub/Sub against live Redis."""
    redis_url = os.environ.get("REDIS_URL", "").strip()
    if not redis_url:
        pytest.skip("REDIS_URL not configured; skipping live Redis integration test.")

    client = aioredis.from_url(redis_url, decode_responses=True)
    key = f"it-{uuid4().hex[:8]}"
    try:
        limiter = RedisSlidingWindowRateLimiter(client, fail_closed=True)
        await limiter.check_and_record(key, max_requests=2, window_seconds=30)
        await limiter.check_and_record(key, max_requests=2, window_seconds=30)
        with pytest.raises(RateLimitExceededError):
            await limiter.check_and_record(key, max_requests=2, window_seconds=30)

        cache = AnalyticsCache(client)
        cache_key = f"{AnalyticsCache.ANALYTICS_PREFIX}it:{key}"
        await cache.set_json(cache_key, {"total_reports": 42}, ttl_seconds=30)
        assert await cache.get_json(cache_key) == {"total_reports": 42}
        await cache.invalidate_analytics()
        assert await cache.get_json(cache_key) is None

        manager = ReportConnectionManager()
        received: list[dict[str, object]] = []

        class _Ws:
            async def send_json(self, payload: dict[str, object]) -> None:
                received.append(payload)

        ws = _Ws()
        manager._connections.add(ws)  # type: ignore[arg-type]
        await manager.start_redis_subscriber(client)
        try:
            await manager.broadcast_reports_updated(report_id="#SC-IT1")
            await asyncio.sleep(0.1)
            assert any(item.get("report_id") == "#SC-IT1" for item in received)
        finally:
            await manager.stop_redis_subscriber()
    finally:
        await client.aclose()


@pytest.mark.integration
@pytest.mark.asyncio
async def test_s3_minio_storage_roundtrip_integration() -> None:
    """Verify S3ObjectStorage put/exists/presign/list/delete against live MinIO."""
    if os.environ.get("RUN_S3_INTEGRATION") != "1":
        pytest.skip("RUN_S3_INTEGRATION!=1; skipping live S3/MinIO integration test.")

    endpoint = os.environ.get("S3_ENDPOINT_URL", "http://localhost:9000")
    access_key = os.environ.get("S3_ACCESS_KEY", "minioadmin")
    secret_key = os.environ.get("S3_SECRET_KEY", "minioadmin")
    bucket = os.environ.get("S3_BUCKET_NAME", "srolanhcity-media")
    region = os.environ.get("S3_REGION", "us-east-1")

    storage = S3ObjectStorage(
        Settings(
            app_env="test",
            s3_endpoint_url=endpoint,
            s3_access_key=access_key,
            s3_secret_key=secret_key,
            s3_bucket_name=bucket,
            s3_region=region,
        )
    )
    object_key = f"reports/IT-{uuid4().hex[:8]}/sample.jpg"
    await storage.put(object_key, b"\xff\xd8\xff\xe0test-jpeg", content_type="image/jpeg")
    try:
        assert await storage.exists(object_key) is True
        url = await storage.presign_get(object_key, ttl_seconds=60)
        assert bucket in url
        listed = await storage.list_objects(prefix="reports/IT-")
        assert any(obj.key == object_key for obj in listed)
    finally:
        await storage.delete(object_key)
        assert await storage.exists(object_key) is False
