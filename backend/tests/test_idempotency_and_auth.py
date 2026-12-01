from __future__ import annotations

import httpx
import pytest
import sqlalchemy as sa
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.config import Settings
from app.core.auth import UserRole
from app.core.passwords import compute_totp, generate_totp_secret, hash_password
from app.db.models.report import Report
from app.db.models.user import User
from app.services.otp import (
    DevOtpProvider,
    OtpExpiredError,
    OtpInvalidError,
    OtpProviderUnconfiguredError,
    OtpRateLimitError,
    OtpTooManyAttemptsError,
    TwilioVerifyOtpProvider,
    reset_otp_state,
)


@pytest.fixture(autouse=True)
def _clean_otp() -> None:
    reset_otp_state()
    yield
    reset_otp_state()


@pytest.mark.asyncio
async def test_idempotent_report_create_by_client_id_and_header(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """Retrying POST /reports with clientReportId or Idempotency-Key returns same report."""
    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        guest_a = await client.post("/api/v1/auth/guest", json={})
        headers_a = {"Authorization": f"Bearer {guest_a.json()['access_token']}"}
        guest_b = await client.post("/api/v1/auth/guest", json={})
        headers_b = {"Authorization": f"Bearer {guest_b.json()['access_token']}"}

        payload = {
            "category": "pothole",
            "khmer_title": "រណ្តៅផ្លូវ",
            "english_title": "Pothole",
            "lat": 11.5564,
            "lng": 104.9282,
            "road_class": "secondary",
            "severity": 3,
            "client_report_id": "offline-uuid-1111",
        }
        first = await client.post("/api/v1/reports", headers=headers_a, json=payload)
        assert first.status_code == 201
        first_id = first.json()["id"]
        assert first.json()["clientReportId"] == "offline-uuid-1111"

        # Retry with same client_report_id -> no duplicate row created
        retry = await client.post("/api/v1/reports", headers=headers_a, json=payload)
        assert retry.status_code == 201
        assert retry.json()["id"] == first_id

        # Different user attempting to reuse same idempotency key -> 409
        conflict = await client.post("/api/v1/reports", headers=headers_b, json=payload)
        assert conflict.status_code == 409

        # Idempotency-Key header also works
        hdr_first = await client.post(
            "/api/v1/reports",
            headers={**headers_a, "Idempotency-Key": "hdr-uuid-2222"},
            json={
                "category": "drain",
                "lat": 11.57,
                "lng": 104.90,
                "road_class": "residential",
                "severity": 2,
            },
        )
        assert hdr_first.status_code == 201
        hdr_retry = await client.post(
            "/api/v1/reports",
            headers={**headers_a, "Idempotency-Key": "hdr-uuid-2222"},
            json={
                "category": "drain",
                "lat": 11.57,
                "lng": 104.90,
                "road_class": "residential",
                "severity": 2,
            },
        )
        assert hdr_retry.status_code == 201
        assert hdr_retry.json()["id"] == hdr_first.json()["id"]

    async with sqlite_session_factory() as session:
        count = await session.scalar(sa.select(sa.func.count()).select_from(Report))
    assert count == 2


@pytest.mark.asyncio
async def test_refresh_token_rotation_reuse_detection_and_logout(
    sqlite_app: FastAPI,
) -> None:
    """Refresh tokens rotate on use, revoke entire family on reuse, and revoke on logout."""
    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        guest = await client.post("/api/v1/auth/guest", json={})
        assert guest.status_code == 201
        rt1 = guest.json()["refresh_token"]
        assert rt1

        # Rotate rt1 -> rt2
        ref1 = await client.post("/api/v1/auth/refresh", json={"refresh_token": rt1})
        assert ref1.status_code == 200
        rt2 = ref1.json()["refresh_token"]
        assert rt2 and rt2 != rt1

        # Reusing rt1 triggers reuse detection and revokes the family (so rt2 also fails)
        reuse = await client.post("/api/v1/auth/refresh", json={"refresh_token": rt1})
        assert reuse.status_code == 401
        after_reuse = await client.post("/api/v1/auth/refresh", json={"refresh_token": rt2})
        assert after_reuse.status_code == 401

        # New session + logout revokes refresh token
        guest2 = await client.post("/api/v1/auth/guest", json={})
        rt3 = guest2.json()["refresh_token"]
        out = await client.post("/api/v1/auth/logout", json={"refresh_token": rt3})
        assert out.status_code == 200
        assert (
            await client.post("/api/v1/auth/refresh", json={"refresh_token": rt3})
        ).status_code == 401


@pytest.mark.asyncio
async def test_otp_provider_lifecycle_and_twilio_unconfigured() -> None:
    """DevOtpProvider enforces cooldown, expiry, attempt cap, and single-use replay."""
    provider = DevOtpProvider(
        expire_seconds=60,
        max_attempts=2,
        resend_cooldown_seconds=30,
        allow_unrequested_in_dev=False,
    )
    code = await provider.send_otp("+85512345678", now=1000.0)
    assert len(code) == 6

    with pytest.raises(OtpRateLimitError):
        await provider.send_otp("+85512345678", now=1010.0)

    with pytest.raises(OtpInvalidError):
        await provider.verify_otp("+85512345678", "000000", now=1010.0)
    with pytest.raises(OtpTooManyAttemptsError):
        await provider.verify_otp("+85512345678", "000000", now=1011.0)

    # Fresh challenge after cooldown -> expiry check
    code2 = await provider.send_otp("+85512345678", now=1040.0)
    with pytest.raises(OtpExpiredError):
        await provider.verify_otp("+85512345678", code2, now=1200.0)

    # Fresh challenge -> valid verify + replay blocked
    code3 = await provider.send_otp("+85512345678", now=1300.0)
    await provider.verify_otp("+85512345678", code3, now=1310.0)
    with pytest.raises(OtpInvalidError):
        await provider.verify_otp("+85512345678", code3, now=1311.0)

    # Twilio Verify raises 503-mapped error when credentials are missing
    twilio = TwilioVerifyOtpProvider(Settings(_env_file=None, app_env="test"))
    with pytest.raises(OtpProviderUnconfiguredError):
        await twilio.send_otp("+85512345678")


@pytest.mark.asyncio
async def test_authority_login_with_optional_and_required_totp(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """Authority email/password login works with TOTP optional and enforced when enabled."""
    secret = generate_totp_secret()
    async with sqlite_session_factory() as session:
        session.add(
            User(
                id="staff-auth-1",
                role=UserRole.AGENCY_STAFF.value,
                khmer_name="មន្ត្រី",
                english_name="Staff Officer",
                email="staff@mpwt.gov.kh",
                password_hash=hash_password("StrongPass!2026"),
                totp_secret=secret,
                totp_enabled=False,
                home_province_code="phnom_penh",
            )
        )
        await session.commit()

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        # Wrong password -> 401
        bad_pw = await client.post(
            "/api/v1/auth/authority/login",
            json={"email": "staff@mpwt.gov.kh", "password": "wrong"},
        )
        assert bad_pw.status_code == 401

        # AUTHORITY_REQUIRE_TOTP=false -> succeeds without TOTP
        ok_no_totp = await client.post(
            "/api/v1/auth/authority/login",
            json={"email": "staff@mpwt.gov.kh", "password": "StrongPass!2026"},
        )
        assert ok_no_totp.status_code == 200
        assert ok_no_totp.json()["role"] == "agency_staff"
        assert ok_no_totp.json()["refresh_token"]

        # Enable global AUTHORITY_REQUIRE_TOTP=true
        sqlite_app.state.settings = sqlite_app.state.settings.model_copy(
            update={"authority_require_totp": True}
        )
        missing_totp = await client.post(
            "/api/v1/auth/authority/login",
            json={"email": "staff@mpwt.gov.kh", "password": "StrongPass!2026"},
        )
        assert missing_totp.status_code == 401

        bad_totp = await client.post(
            "/api/v1/auth/authority/login",
            json={
                "email": "staff@mpwt.gov.kh",
                "password": "StrongPass!2026",
                "totp_code": "000000",
            },
        )
        assert bad_totp.status_code == 401

        valid_totp = await client.post(
            "/api/v1/auth/authority/login",
            json={
                "email": "staff@mpwt.gov.kh",
                "password": "StrongPass!2026",
                "totp_code": compute_totp(secret),
            },
        )
        assert valid_totp.status_code == 200
        assert valid_totp.json()["role"] == "agency_staff"
