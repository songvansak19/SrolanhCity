from __future__ import annotations

import asyncio
import contextlib
import json
import logging
from datetime import UTC, datetime
from typing import Any

import jwt
from fastapi import APIRouter, WebSocket, WebSocketDisconnect

from app.config import Settings, get_settings
from app.core.auth import TokenClaims
from app.core.logging import security_event

logger = logging.getLogger(__name__)

router = APIRouter(tags=["realtime"])

WS_REPORTS_CHANNEL = "srolanhcity:ws:reports"


def _decode_ws_token(token: str, settings: Settings) -> TokenClaims | None:
    try:
        decoded = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm],
        )
        return TokenClaims.model_validate(decoded)
    except Exception:
        return None


class ReportConnectionManager:
    """Tracks active WebSocket clients and broadcasts report-feed updates."""

    def __init__(self) -> None:
        self._connections: set[WebSocket] = set()
        self._redis_client: Any | None = None
        self._pubsub_task: asyncio.Task[None] | None = None

    async def connect(self, websocket: WebSocket) -> None:
        await websocket.accept()
        self._connections.add(websocket)

    def disconnect(self, websocket: WebSocket) -> None:
        self._connections.discard(websocket)

    async def _broadcast_local(self, payload: dict[str, Any]) -> None:
        stale: list[WebSocket] = []
        for conn in list(self._connections):
            try:
                await conn.send_json(payload)
            except Exception:
                stale.append(conn)
        for conn in stale:
            self._connections.discard(conn)

    async def broadcast_reports_updated(
        self,
        event: str = "reports_updated",
        *,
        report_id: str | None = None,
    ) -> None:
        payload: dict[str, Any] = {
            "type": event,
            "report_id": report_id,
            "ts": datetime.now(UTC).isoformat(),
        }
        if self._redis_client is not None and self._pubsub_task is not None:
            try:
                await self._redis_client.publish(
                    WS_REPORTS_CHANNEL,
                    json.dumps(payload),
                )
                return
            except Exception:
                logger.warning(
                    "Redis Pub/Sub publish failed; falling back to local WebSocket broadcast.",
                    exc_info=True,
                )
        await self._broadcast_local(payload)

    async def start_redis_subscriber(self, redis_client: Any) -> None:
        """Start background Redis Pub/Sub listener for cross-worker WS fan-out."""
        await self.stop_redis_subscriber()
        self._redis_client = redis_client
        pubsub = redis_client.pubsub()
        await pubsub.subscribe(WS_REPORTS_CHANNEL)

        async def _listen() -> None:
            try:
                async for message in pubsub.listen():
                    if not isinstance(message, dict) or message.get("type") != "message":
                        continue
                    raw_data = message.get("data")
                    if isinstance(raw_data, bytes):
                        raw_data = raw_data.decode("utf-8", errors="ignore")
                    if isinstance(raw_data, str):
                        try:
                            payload = json.loads(raw_data)
                        except Exception:
                            continue
                        if isinstance(payload, dict):
                            await self._broadcast_local(payload)
            except asyncio.CancelledError:
                raise
            except Exception:
                logger.warning("Redis Pub/Sub listener exited unexpectedly.", exc_info=True)
            finally:
                with contextlib.suppress(Exception):
                    await pubsub.unsubscribe(WS_REPORTS_CHANNEL)
                with contextlib.suppress(Exception):
                    await pubsub.aclose()

        self._pubsub_task = asyncio.create_task(_listen())

    async def stop_redis_subscriber(self) -> None:
        """Stop the background Redis Pub/Sub listener cleanly."""
        if self._pubsub_task is not None:
            self._pubsub_task.cancel()
            with contextlib.suppress(asyncio.CancelledError, Exception):
                await self._pubsub_task
            self._pubsub_task = None
        self._redis_client = None


report_ws_manager = ReportConnectionManager()


@router.websocket("/ws/reports")
async def reports_websocket(websocket: WebSocket) -> None:
    app_settings = getattr(websocket.app.state, "settings", None) or get_settings()
    token = (websocket.query_params.get("token") or "").strip()

    if token:
        claims = _decode_ws_token(token, app_settings)
        if claims is None:
            security_event(
                "ws_auth_rejected",
                path=websocket.url.path,
                reason="invalid_token",
            )
            await websocket.close(code=4401, reason="Invalid or expired token.")
            return
    elif app_settings.ws_require_auth:
        security_event(
            "ws_auth_rejected",
            path=websocket.url.path,
            reason="missing_token",
        )
        await websocket.close(code=4401, reason="Authentication token required.")
        return

    await report_ws_manager.connect(websocket)
    heartbeat_seconds = max(1.0, float(app_settings.ws_heartbeat_seconds))
    try:
        while True:
            try:
                text = await asyncio.wait_for(
                    websocket.receive_text(),
                    timeout=heartbeat_seconds,
                )
            except TimeoutError:
                await websocket.send_json(
                    {
                        "type": "ping",
                        "ts": datetime.now(UTC).isoformat(),
                    }
                )
                continue
            if text.strip().lower() == "ping":
                await websocket.send_json(
                    {
                        "type": "pong",
                        "ts": datetime.now(UTC).isoformat(),
                    }
                )
    except WebSocketDisconnect:
        report_ws_manager.disconnect(websocket)
    except Exception:
        logger.debug("WebSocket closed unexpectedly", exc_info=True)
        report_ws_manager.disconnect(websocket)
