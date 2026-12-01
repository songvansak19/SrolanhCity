from __future__ import annotations

import json
import re
from uuid import uuid4

from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.logging import request_id_ctx, security_event

_VALID_REQUEST_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,64}$")


class _RequestBodyTooLarge(Exception):
    """Internal sentinel raised when streamed request bytes exceed the configured limit."""


def _get_header(scope: Scope, name: bytes) -> str | None:
    for header_name, header_value in scope.get("headers", ()):
        if header_name.lower() == name:
            return header_value.decode("latin-1")
    return None


def _client_ip(scope: Scope) -> str | None:
    client = scope.get("client")
    if isinstance(client, tuple | list) and client:
        return str(client[0])
    return None


async def _send_json_response(
    send: Send,
    *,
    status_code: int,
    content: dict[str, object],
    request_id: str | None = None,
) -> None:
    body = json.dumps(content).encode("utf-8")
    headers: list[tuple[bytes, bytes]] = [
        (b"content-type", b"application/json"),
        (b"content-length", str(len(body)).encode("ascii")),
    ]
    if request_id is not None:
        headers.append((b"x-request-id", request_id.encode("latin-1")))
    await send({"type": "http.response.start", "status": status_code, "headers": headers})
    await send({"type": "http.response.body", "body": body})


class RequestIdMiddleware:
    """Pure ASGI middleware propagating or generating `X-Request-ID`."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        incoming = _get_header(scope, b"x-request-id")
        if incoming and _VALID_REQUEST_ID_RE.fullmatch(incoming.strip()):
            req_id = incoming.strip()
        else:
            req_id = str(uuid4())

        scope.setdefault("state", {})["request_id"] = req_id
        token = request_id_ctx.set(req_id)

        async def send_with_request_id(message: Message) -> None:
            if message["type"] == "http.response.start":
                headers = [
                    (k, v) for k, v in message.get("headers", ()) if k.lower() != b"x-request-id"
                ]
                headers.append((b"x-request-id", req_id.encode("latin-1")))
                message = {**message, "headers": headers}
            await send(message)

        try:
            await self.app(scope, receive, send_with_request_id)
        finally:
            request_id_ctx.reset(token)


class BodySizeLimitMiddleware:
    """Pure ASGI middleware enforcing a maximum HTTP request body size (413 on excess)."""

    def __init__(self, app: ASGIApp, *, max_body_bytes: int) -> None:
        self.app = app
        self.max_body_bytes = max_body_bytes

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        content_length_raw = _get_header(scope, b"content-length")
        if content_length_raw is not None:
            try:
                content_length = int(content_length_raw.strip())
            except ValueError:
                content_length = None
            if content_length is not None and content_length > self.max_body_bytes:
                security_event(
                    "request_body_too_large",
                    path=scope.get("path"),
                    method=scope.get("method"),
                    status_code=413,
                    content_length=content_length,
                    client_ip=_client_ip(scope),
                )
                await _send_json_response(
                    send,
                    status_code=413,
                    content={"detail": "Request body too large."},
                    request_id=request_id_ctx.get(),
                )
                return

        total_bytes = 0
        response_started = False

        async def limited_receive() -> Message:
            nonlocal total_bytes
            message = await receive()
            if message["type"] == "http.request":
                total_bytes += len(message.get("body", b""))
                if total_bytes > self.max_body_bytes:
                    raise _RequestBodyTooLarge()
            return message

        async def tracking_send(message: Message) -> None:
            nonlocal response_started
            if message["type"] == "http.response.start":
                response_started = True
            await send(message)

        try:
            await self.app(scope, limited_receive, tracking_send)
        except _RequestBodyTooLarge:
            security_event(
                "request_body_too_large",
                path=scope.get("path"),
                method=scope.get("method"),
                status_code=413,
                content_length=total_bytes,
                client_ip=_client_ip(scope),
            )
            if not response_started:
                await _send_json_response(
                    send,
                    status_code=413,
                    content={"detail": "Request body too large."},
                    request_id=request_id_ctx.get(),
                )
