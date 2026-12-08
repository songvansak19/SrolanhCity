from __future__ import annotations

from urllib.parse import parse_qs, urlparse

import httpx
import pytest
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.auth import UserRole
from app.core.passwords import hash_password
from app.db.models.user import User
from app.services.google_oauth import (
    HttpGoogleOAuthProvider,
    compute_pkce_s256,
    get_google_oauth_provider,
    reset_google_oauth_state,
)


@pytest.fixture(autouse=True)
def _clean_google_oauth() -> None:
    reset_google_oauth_state()
    yield
    reset_google_oauth_state()


@pytest.mark.asyncio
async def test_citizen_register_login_phone_normalization_and_guest_upgrade(
    sqlite_app: FastAPI,
) -> None:
    """Citizen password signup upgrades an active guest user in-place and normalizes phone login."""
    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        # 1. Start as anonymous guest & submit a report
        guest_resp = await client.post("/api/v1/auth/guest", json={})
        assert guest_resp.status_code == 201
        guest_body = guest_resp.json()
        guest_id = guest_body["user_id"]
        guest_headers = {"Authorization": f"Bearer {guest_body['access_token']}"}

        rep = await client.post(
            "/api/v1/reports",
            headers=guest_headers,
            json={
                "category": "pothole",
                "khmer_title": "រណ្តៅផ្លូវ",
                "english_title": "Pothole",
                "lat": 11.5564,
                "lng": 104.9282,
                "road_class": "secondary",
                "severity": 3,
            },
        )
        assert rep.status_code == 201

        # 2. Weak password rejected with 422
        weak = await client.post(
            "/api/v1/auth/register",
            headers=guest_headers,
            json={
                "identifier": "012 888 999",
                "password": "short",
                "khmer_name": "សុខា",
                "english_name": "Sokha",
            },
        )
        assert weak.status_code == 422

        # 3. Upgrade guest -> citizen with phone + password
        reg = await client.post(
            "/api/v1/auth/register",
            headers=guest_headers,
            json={
                "identifier": "012 888 999",
                "password": "StrongCitizen!2026",
                "khmer_name": "សុខា ដារ៉ា",
                "english_name": "Sokha Dara",
                "home_province_code": "phnom_penh",
                "khmer_home_area": "ទួលគោក",
                "english_home_area": "Toul Kork",
            },
        )
        assert reg.status_code == 201
        reg_body = reg.json()
        assert reg_body["user_id"] == guest_id
        assert reg_body["role"] == "citizen"
        assert reg_body["masked_phone"] == "***8999"
        assert reg_body["home_province_code"] == "phnom_penh"
        assert reg_body["refresh_token"]

        # 4. Duplicate phone registration rejected with 409 (across normalized formats)
        dup = await client.post(
            "/api/v1/auth/register",
            json={
                "identifier": "+85512888999",
                "password": "AnotherPassword!99",
            },
        )
        assert dup.status_code == 409

        # 5. Login works with international format +855 and compact local 012 format
        login_intl = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "+855 12 888 999", "password": "StrongCitizen!2026"},
        )
        assert login_intl.status_code == 200
        assert login_intl.json()["user_id"] == guest_id
        assert login_intl.json()["english_name"] == "Sokha Dara"

        login_local = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "012888999", "password": "StrongCitizen!2026"},
        )
        assert login_local.status_code == 200
        assert login_local.json()["user_id"] == guest_id

        # 6. Wrong password rejected with 401
        wrong_pw = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "012888999", "password": "WrongPassword!"},
        )
        assert wrong_pw.status_code == 401

        # 7. Profile GET & PATCH persist properly
        citizen_headers = {"Authorization": f"Bearer {login_local.json()['access_token']}"}
        prof_get = await client.get("/api/v1/auth/profile", headers=citizen_headers)
        assert prof_get.status_code == 200
        assert prof_get.json()["english_home_area"] == "Toul Kork"

        prof_patch = await client.patch(
            "/api/v1/auth/profile",
            headers=citizen_headers,
            json={
                "khmer_name": "សុខា ថ្មី",
                "english_name": "Sokha Updated",
                "home_province_code": "siem_reap",
                "khmer_home_area": "ក្រុងសៀមរាប",
                "english_home_area": "Siem Reap City",
            },
        )
        assert prof_patch.status_code == 200
        assert prof_patch.json()["english_name"] == "Sokha Updated"
        assert prof_patch.json()["home_province_code"] == "siem_reap"

        # 8. Avatar sync via PATCH /profile, login persistence, invalid scheme rejection, & clear
        sample_png_uri = (
            "data:image/png;base64,"
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        )
        bad_avatar = await client.patch(
            "/api/v1/auth/profile",
            headers=citizen_headers,
            json={"avatar_url": "javascript:alert(1)"},
        )
        assert bad_avatar.status_code == 400

        avatar_patch = await client.patch(
            "/api/v1/auth/profile",
            headers=citizen_headers,
            json={"avatar_url": sample_png_uri},
        )
        assert avatar_patch.status_code == 200
        assert avatar_patch.json()["avatar_url"] == sample_png_uri

        relogin = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "012888999", "password": "StrongCitizen!2026"},
        )
        assert relogin.status_code == 200
        assert relogin.json()["avatar_url"] == sample_png_uri

        cleared = await client.patch(
            "/api/v1/auth/profile",
            headers=citizen_headers,
            json={"clear_avatar": True},
        )
        assert cleared.status_code == 200
        assert cleared.json()["avatar_url"] is None


@pytest.mark.asyncio
async def test_profile_phone_linking_and_conflict_guard(sqlite_app: FastAPI) -> None:
    """Email citizen can link a phone via PATCH /profile, login with it, and block conflicts."""
    sample_png_uri = (
        "data:image/png;base64,"
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )
    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        # User A registers by email
        reg_a = await client.post(
            "/api/v1/auth/register",
            json={
                "identifier": "alice@example.com",
                "password": "AlicePassword!1",
                "english_name": "Alice",
            },
        )
        assert reg_a.status_code == 201
        headers_a = {"Authorization": f"Bearer {reg_a.json()['access_token']}"}

        # User B registers by phone
        reg_b = await client.post(
            "/api/v1/auth/register",
            json={
                "identifier": "012 777 888",
                "password": "BobPassword!1",
                "english_name": "Bob",
            },
        )
        assert reg_b.status_code == 201

        # Alice cannot steal Bob's normalized phone number -> 409 Conflict
        conflict = await client.patch(
            "/api/v1/auth/profile",
            headers=headers_a,
            json={"phone_number": "+85512777888"},
        )
        assert conflict.status_code == 409

        # Alice links her own phone + avatar via PATCH /profile
        linked = await client.patch(
            "/api/v1/auth/profile",
            headers=headers_a,
            json={"phone_number": "096 234 5678", "avatar_url": sample_png_uri},
        )
        assert linked.status_code == 200
        assert linked.json()["masked_phone"] == "***5678"

        # Alice logs in using international phone format + password & keeps avatar + masked_phone
        phone_login = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "+855 96 234 5678", "password": "AlicePassword!1"},
        )
        assert phone_login.status_code == 200
        assert phone_login.json()["user_id"] == reg_a.json()["user_id"]
        assert phone_login.json()["masked_phone"] == "***5678"
        assert phone_login.json()["avatar_url"] == sample_png_uri


@pytest.mark.asyncio
async def test_email_registration_and_auth_rate_limiting(sqlite_app: FastAPI) -> None:
    """Email signup/login works case-insensitively and enforces auth rate limits."""
    sqlite_app.state.settings = sqlite_app.state.settings.model_copy(
        update={"rate_limit_auth_per_10min": 3}
    )
    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        reg = await client.post(
            "/api/v1/auth/register",
            json={
                "identifier": "Citizen.One@Example.com",
                "password": "SecureEmailPass!1",
                "english_name": "Channary",
            },
        )
        assert reg.status_code == 201
        assert reg.json()["email"] == "citizen.one@example.com"

        login1 = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "citizen.one@example.com", "password": "SecureEmailPass!1"},
        )
        assert login1.status_code == 200

        # Exceed login rate limit (3 per 10 min)
        await client.post(
            "/api/v1/auth/login",
            json={"identifier": "citizen.one@example.com", "password": "bad"},
        )
        await client.post(
            "/api/v1/auth/login",
            json={"identifier": "citizen.one@example.com", "password": "bad"},
        )
        limited = await client.post(
            "/api/v1/auth/login",
            json={"identifier": "citizen.one@example.com", "password": "bad"},
        )
        assert limited.status_code == 429


def _make_mock_google_provider(sqlite_app: FastAPI) -> HttpGoogleOAuthProvider:
    def _handler(req: httpx.Request) -> httpx.Response:
        if req.url.path == "/tokeninfo":
            id_tok = req.url.params.get("id_token")
            acc_tok = req.url.params.get("access_token")
            if id_tok == "valid-id-token":
                return httpx.Response(
                    200,
                    json={
                        "iss": "https://accounts.google.com",
                        "aud": "test-google-client-id.apps.googleusercontent.com",
                        "sub": "google-sub-1001",
                        "email": "dara.google@example.com",
                        "email_verified": "true",
                        "name": "Dara Google",
                        "picture": "https://lh3.googleusercontent.com/a/dara-pic=s96-c",
                    },
                )
            if id_tok == "wrong-aud-token":
                return httpx.Response(
                    200,
                    json={
                        "iss": "https://accounts.google.com",
                        "aud": "evil-client.apps.googleusercontent.com",
                        "sub": "google-sub-evil",
                        "email": "evil@example.com",
                        "email_verified": "true",
                    },
                )
            if id_tok == "unverified-email-token":
                return httpx.Response(
                    200,
                    json={
                        "iss": "https://accounts.google.com",
                        "aud": "test-google-client-id.apps.googleusercontent.com",
                        "sub": "google-sub-unver",
                        "email": "unver@example.com",
                        "email_verified": "false",
                    },
                )
            if id_tok == "staff-email-token":
                return httpx.Response(
                    200,
                    json={
                        "iss": "https://accounts.google.com",
                        "aud": "test-google-client-id.apps.googleusercontent.com",
                        "sub": "google-sub-staff-attempt",
                        "email": "officer@mpwt.gov.kh",
                        "email_verified": "true",
                        "name": "Officer",
                    },
                )
            if acc_tok == "valid-access-token":
                return httpx.Response(
                    200,
                    json={
                        "aud": "test-google-client-id.apps.googleusercontent.com",
                        "sub": "google-sub-2002",
                    },
                )
            return httpx.Response(400, json={"error": "invalid_token"})

        if req.url.path == "/oauth2/v3/userinfo":
            auth = req.headers.get("Authorization", "")
            if auth == "Bearer valid-access-token":
                return httpx.Response(
                    200,
                    json={
                        "sub": "google-sub-2002",
                        "email": "web.citizen@example.com",
                        "email_verified": True,
                        "name": "Web Citizen",
                    },
                )
            return httpx.Response(401, json={"error": "unauthorized"})

        if req.url.path == "/token":
            return httpx.Response(
                200,
                json={"id_token": "valid-id-token", "access_token": "valid-access-token"},
            )

        return httpx.Response(404)

    cfg = sqlite_app.state.settings.model_copy(
        update={
            "google_client_id": "test-google-client-id.apps.googleusercontent.com",
            "google_client_secret": "test-google-client-secret",
        }
    )
    sqlite_app.state.settings = cfg
    return HttpGoogleOAuthProvider(cfg, http_transport=httpx.MockTransport(_handler))


@pytest.mark.asyncio
async def test_google_oauth_direct_tokens_guest_upgrade_and_staff_protection(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """Google OAuth handles 503 unconfigured, aud/email checks, guest upgrade, & staff guard."""
    async with sqlite_session_factory() as session:
        session.add(
            User(
                id="staff-protected-1",
                role=UserRole.AGENCY_STAFF.value,
                khmer_name="មន្ត្រី",
                english_name="Protected Officer",
                email="officer@mpwt.gov.kh",
                password_hash=hash_password("AdminSecret!2026"),
            )
        )
        await session.commit()

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        # 1. Unconfigured returns 503
        unconf = await client.post("/api/v1/auth/google", json={"id_token": "valid-id-token"})
        assert unconf.status_code == 503

        # Inject mock provider
        mock_provider = _make_mock_google_provider(sqlite_app)
        sqlite_app.dependency_overrides[get_google_oauth_provider] = lambda: mock_provider

        # 2. Wrong audience & unverified email rejected with 401
        bad_aud = await client.post("/api/v1/auth/google", json={"id_token": "wrong-aud-token"})
        assert bad_aud.status_code == 401
        unver = await client.post(
            "/api/v1/auth/google", json={"id_token": "unverified-email-token"}
        )
        assert unver.status_code == 401

        # 3. Attempting to sign in via Google onto an official staff email is blocked with 403
        staff_hijack = await client.post(
            "/api/v1/auth/google", json={"id_token": "staff-email-token"}
        )
        assert staff_hijack.status_code == 403

        # 4. Guest upgrades cleanly in-place on valid Google ID token
        guest = await client.post("/api/v1/auth/guest", json={})
        guest_id = guest.json()["user_id"]
        guest_hdr = {"Authorization": f"Bearer {guest.json()['access_token']}"}

        g_login = await client.post(
            "/api/v1/auth/google",
            headers=guest_hdr,
            json={"id_token": "valid-id-token"},
        )
        assert g_login.status_code == 200
        assert g_login.json()["user_id"] == guest_id
        assert g_login.json()["role"] == "citizen"
        assert g_login.json()["email"] == "dara.google@example.com"
        assert g_login.json()["avatar_url"] == "https://lh3.googleusercontent.com/a/dara-pic=s96-c"

        # Custom avatar uploaded by citizen is NOT overwritten on subsequent Google login
        custom_png = (
            "data:image/png;base64,"
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        )
        g_hdr = {"Authorization": f"Bearer {g_login.json()['access_token']}"}
        custom_patch = await client.patch(
            "/api/v1/auth/profile",
            headers=g_hdr,
            json={"avatar_url": custom_png},
        )
        assert custom_patch.status_code == 200

        # 5. Repeat Google login without guest token resolves same user_id & keeps custom avatar
        g_repeat = await client.post("/api/v1/auth/google", json={"id_token": "valid-id-token"})
        assert g_repeat.status_code == 200
        assert g_repeat.json()["user_id"] == guest_id
        assert g_repeat.json()["avatar_url"] == custom_png

        # 6. Web GIS access_token flow also succeeds
        web_login = await client.post(
            "/api/v1/auth/google",
            json={"access_token": "valid-access-token"},
        )
        assert web_login.status_code == 200
        assert web_login.json()["email"] == "web.citizen@example.com"


@pytest.mark.asyncio
async def test_google_browser_pkce_handshake(sqlite_app: FastAPI) -> None:
    """Browser PKCE flow redirects, returns 202 pending, validates verifier, & stops replay."""
    mock_provider = _make_mock_google_provider(sqlite_app)
    sqlite_app.dependency_overrides[get_google_oauth_provider] = lambda: mock_provider

    verifier = "a-cryptographically-random-pkce-code-verifier-string-12345"
    challenge = compute_pkce_s256(verifier)
    ticket_id = "ticket-uuid-1234567890"

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        start = await client.get(
            "/api/v1/auth/google/start",
            params={"ticket_id": ticket_id, "code_challenge": challenge},
            follow_redirects=False,
        )
        assert start.status_code == 302
        loc = start.headers["location"]
        state = parse_qs(urlparse(loc).query)["state"][0]

        # Poll before callback -> 202 pending
        pending = await client.post(
            "/api/v1/auth/google/exchange",
            json={"ticket_id": ticket_id, "code_verifier": verifier},
        )
        assert pending.status_code == 202
        assert pending.json()["status"] == "pending"

        # Complete Google callback
        cb = await client.get(
            "/api/v1/auth/google/callback",
            params={"state": state, "code": "google-auth-code-xyz"},
        )
        assert cb.status_code == 200
        assert "Signed in to SrolanhCity" in cb.text

        # Exchange with valid PKCE verifier -> 200 TokenResponse
        done = await client.post(
            "/api/v1/auth/google/exchange",
            json={"ticket_id": ticket_id, "code_verifier": verifier},
        )
        assert done.status_code == 200
        assert done.json()["email"] == "dara.google@example.com"
        assert done.json()["access_token"]

        # Replay of consumed ticket rejected with 401
        replay = await client.post(
            "/api/v1/auth/google/exchange",
            json={"ticket_id": ticket_id, "code_verifier": verifier},
        )
        assert replay.status_code == 401
