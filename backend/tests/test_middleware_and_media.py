from __future__ import annotations

import base64
from collections.abc import AsyncGenerator

import pytest
from fastapi import FastAPI, Request
from fastapi.testclient import TestClient

from app.config import Settings
from app.core.media import (
    MediaInvalidError,
    MediaPayloadTooLargeError,
    decode_base64_image,
)
from app.db.session import OfflineStubSession, get_db
from app.main import create_app


def _make_stub_app(settings: Settings) -> FastAPI:
    application = create_app(settings)

    async def _override_stub_db() -> AsyncGenerator[OfflineStubSession]:
        yield OfflineStubSession()

    application.dependency_overrides[get_db] = _override_stub_db
    return application


def test_request_id_generated_propagated_and_sanitized(stub_client: TestClient) -> None:
    """Middleware generates X-Request-ID, echoes valid IDs, and replaces invalid ones."""
    resp_gen = stub_client.get("/health")
    assert resp_gen.status_code == 200
    assert resp_gen.headers.get("x-request-id")

    resp_echo = stub_client.get("/health", headers={"X-Request-ID": "req-abc_123.xyz"})
    assert resp_echo.headers.get("x-request-id") == "req-abc_123.xyz"

    resp_bad = stub_client.get("/health", headers={"X-Request-ID": "bad\nheader value!!"})
    assert resp_bad.headers.get("x-request-id") != "bad\nheader value!!"
    assert resp_bad.headers.get("x-request-id")


def test_body_size_limit_rejects_oversized_content_length_and_stream(
    offline_settings: Settings,
) -> None:
    """Oversized requests return 413 both via Content-Length and chunked/streamed bytes."""
    tight = offline_settings.model_copy(update={"max_request_body_bytes": 64})
    app = _make_stub_app(tight)

    @app.post("/_test/echo")
    async def _echo(request: Request) -> dict[str, int]:
        body = await request.body()
        return {"size": len(body)}

    with TestClient(app) as client:
        resp_cl = client.post(
            "/_test/echo",
            content=b"x" * 128,
            headers={"Content-Type": "application/json"},
        )
        assert resp_cl.status_code == 413
        assert resp_cl.json()["detail"] == "Request body too large."

        def _chunk_gen():
            yield b"a" * 40
            yield b"b" * 40

        resp_stream = client.post(
            "/_test/echo",
            content=_chunk_gen(),
            headers={"Content-Type": "application/octet-stream"},
        )
        assert resp_stream.status_code == 413
        assert resp_stream.json()["detail"] == "Request body too large."


def test_unhandled_exception_returns_generic_500_with_request_id(
    offline_settings: Settings,
) -> None:
    """Unhandled exceptions return generic 500 JSON with request_id and no secret leak."""
    app = _make_stub_app(offline_settings)

    @app.get("/_test/boom")
    async def _boom() -> None:
        raise RuntimeError("sensitive internal db password detail")

    with TestClient(app, raise_server_exceptions=False) as client:
        resp = client.get("/_test/boom", headers={"X-Request-ID": "trace-500-1"})

    assert resp.status_code == 500
    body = resp.json()
    assert body == {"detail": "Internal server error.", "request_id": "trace-500-1"}
    assert "sensitive" not in resp.text


def test_production_hides_docs_and_blocks_untrusted_cors() -> None:
    """Production app disables /docs and /redoc and denies untrusted CORS origins."""
    prod = Settings(
        _env_file=None,
        app_env="production",
        debug=False,
        offline_stub_db=True,
        database_url="postgresql+asyncpg://user:pass@db.example.com:5432/srolanhcity",
        jwt_secret_key="a-very-strong-production-secret-key-with-at-least-32-chars",
        s3_access_key="r2-prod-access-key",
        s3_secret_key="r2-prod-secret-key",
        cors_origins=["https://songvansak19.github.io"],
        integrity_mode="strict",
    )
    app = _make_stub_app(prod)
    with TestClient(app) as client:
        assert client.get("/docs").status_code == 404
        assert client.get("/redoc").status_code == 404

        bad_cors = client.options(
            "/health",
            headers={
                "Origin": "http://localhost:3000",
                "Access-Control-Request-Method": "GET",
            },
        )
        assert "access-control-allow-origin" not in bad_cors.headers

        good_cors = client.get(
            "/health",
            headers={"Origin": "https://songvansak19.github.io"},
        )
        assert (
            good_cors.headers.get("access-control-allow-origin") == "https://songvansak19.github.io"
        )


def test_readiness_probe_returns_200_and_503(
    stub_client: TestClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """`/api/v1/ready` returns 200 when DB is ok/stub and 503 when unavailable."""
    ok_resp = stub_client.get("/api/v1/ready")
    assert ok_resp.status_code == 200
    assert ok_resp.json()["status"] == "ready"

    async def _down(*_args: object, **_kwargs: object) -> dict[str, str]:
        return {"status": "unavailable", "detail": "ConnectionRefusedError"}

    monkeypatch.setattr("app.api.v1.health.check_db_health", _down)
    down_resp = stub_client.get("/api/v1/ready")
    assert down_resp.status_code == 503
    assert down_resp.json()["status"] == "not_ready"


def test_decode_base64_image_validation() -> None:
    """Image decoder accepts JPEG/PNG/WebP and rejects invalid, oversized, or spoofed payloads."""
    jpeg_b64 = base64.b64encode(b"\xff\xd8\xff\xe0\x00\x10JFIF").decode("ascii")
    png_b64 = base64.b64encode(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR").decode("ascii")
    webp_b64 = base64.b64encode(b"RIFF\x24\x00\x00\x00WEBPVP8 ").decode("ascii")

    assert decode_base64_image(jpeg_b64)[1] == "image/jpeg"
    assert decode_base64_image(png_b64)[1] == "image/png"
    assert decode_base64_image(webp_b64)[1] == "image/webp"

    with pytest.raises(MediaInvalidError):
        decode_base64_image("not-valid-base64!!!")

    spoof_b64 = base64.b64encode(b"MZ\x90\x00not-an-image").decode("ascii")
    with pytest.raises(MediaInvalidError):
        decode_base64_image(spoof_b64)

    with pytest.raises(MediaPayloadTooLargeError):
        decode_base64_image(jpeg_b64, max_bytes=4)
