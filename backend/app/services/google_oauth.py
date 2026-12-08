from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import time
from dataclasses import dataclass
from typing import Protocol
from urllib.parse import urlencode

import httpx
from fastapi import Request

from app.config import Settings, get_settings


class GoogleOAuthError(Exception):
    """Base error for Google OAuth verification and code exchange."""


class GoogleOAuthUnconfiguredError(GoogleOAuthError):
    """Raised when Google OAuth client credentials are not configured."""


class GoogleOAuthInvalidError(GoogleOAuthError):
    """Raised when a Google OAuth token, code, or PKCE verifier is invalid."""


class GoogleOAuthPendingError(GoogleOAuthError):
    """Raised when a browser OAuth ticket has not yet completed."""


@dataclass(frozen=True)
class GoogleIdentity:
    """Verified Google user claims."""

    sub: str
    email: str | None
    email_verified: bool
    name: str | None = None
    picture: str | None = None


@dataclass
class _BrowserOAuthTicket:
    ticket_id: str
    state: str
    code_challenge: str
    redirect_uri: str
    guest_user_id: str | None
    expires_at: float
    identity: GoogleIdentity | None = None
    error: str | None = None


class GoogleOAuthProvider(Protocol):
    """Pluggable Google OAuth 2.0 verifier & PKCE ticket coordinator."""

    def parse_client_ids(self) -> tuple[str, ...]: ...

    async def verify_id_token(self, id_token: str) -> GoogleIdentity: ...

    async def verify_access_token(self, access_token: str) -> GoogleIdentity: ...

    def start_browser_flow(
        self,
        *,
        ticket_id: str,
        code_challenge: str,
        redirect_uri: str,
        guest_user_id: str | None = None,
        now: float | None = None,
    ) -> str: ...

    async def complete_browser_callback(
        self,
        *,
        state: str,
        code: str | None = None,
        error: str | None = None,
        now: float | None = None,
    ) -> None: ...

    def consume_browser_ticket(
        self,
        *,
        ticket_id: str,
        code_verifier: str,
        now: float | None = None,
    ) -> tuple[GoogleIdentity, str | None]: ...


def compute_pkce_s256(code_verifier: str) -> str:
    """Compute RFC 7636 S256 `code_challenge` from `code_verifier`."""
    digest = hashlib.sha256(code_verifier.encode("ascii")).digest()
    return base64.urlsafe_b64encode(digest).decode("ascii").rstrip("=")


class HttpGoogleOAuthProvider:
    """Production Google OAuth 2.0 token verifier & PKCE browser flow handler."""

    _AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
    _TOKEN_URL = "https://oauth2.googleapis.com/token"
    _TOKENINFO_URL = "https://oauth2.googleapis.com/tokeninfo"
    _USERINFO_URL = "https://www.googleapis.com/oauth2/v3/userinfo"
    _TICKET_TTL_SECONDS = 180
    _MAX_PENDING_TICKETS = 512

    def __init__(
        self,
        settings: Settings,
        *,
        http_transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._settings = settings
        self._transport = http_transport
        self._tickets_by_id: dict[str, _BrowserOAuthTicket] = {}
        self._tickets_by_state: dict[str, str] = {}

    def parse_client_ids(self) -> tuple[str, ...]:
        raw = self._settings.google_client_id.strip()
        if not raw:
            return ()
        return tuple(part.strip() for part in raw.split(",") if part.strip())

    def _require_client_ids(self) -> tuple[str, ...]:
        ids = self.parse_client_ids()
        if not ids:
            raise GoogleOAuthUnconfiguredError(
                "Google Sign-In is not configured for this environment."
            )
        return ids

    def _prune_expired(self, ts: float) -> None:
        expired_ids = [tid for tid, ticket in self._tickets_by_id.items() if ts > ticket.expires_at]
        for tid in expired_ids:
            popped = self._tickets_by_id.pop(tid, None)
            if popped is not None:
                self._tickets_by_state.pop(popped.state, None)

    def _client(self) -> httpx.AsyncClient:
        return httpx.AsyncClient(timeout=10.0, transport=self._transport)

    async def verify_id_token(self, id_token: str) -> GoogleIdentity:
        allowed_ids = self._require_client_ids()
        cleaned = id_token.strip()
        if not cleaned:
            raise GoogleOAuthInvalidError("Missing Google ID token.")

        async with self._client() as client:
            resp = await client.get(self._TOKENINFO_URL, params={"id_token": cleaned})
        if resp.status_code != 200:
            raise GoogleOAuthInvalidError("Invalid or expired Google ID token.")

        data = resp.json()
        iss = str(data.get("iss") or "")
        if iss not in {"accounts.google.com", "https://accounts.google.com"}:
            raise GoogleOAuthInvalidError("Invalid Google token issuer.")

        aud = str(data.get("aud") or "")
        if aud not in allowed_ids:
            raise GoogleOAuthInvalidError("Google ID token audience mismatch.")

        sub = str(data.get("sub") or "").strip()
        if not sub:
            raise GoogleOAuthInvalidError("Google ID token is missing subject claim.")

        email_raw = str(data.get("email") or "").strip().lower() or None
        email_verified = str(data.get("email_verified") or "").lower() in {"true", "1"}
        if email_raw and not email_verified:
            raise GoogleOAuthInvalidError("Google account email is not verified.")

        name = str(data.get("name") or "").strip() or None
        raw_pic = str(data.get("picture") or "").strip()
        picture = raw_pic if raw_pic.startswith("https://") and len(raw_pic) <= 2048 else None
        return GoogleIdentity(
            sub=sub,
            email=email_raw,
            email_verified=email_verified,
            name=name,
            picture=picture,
        )

    async def verify_access_token(self, access_token: str) -> GoogleIdentity:
        allowed_ids = self._require_client_ids()
        cleaned = access_token.strip()
        if not cleaned:
            raise GoogleOAuthInvalidError("Missing Google access token.")

        async with self._client() as client:
            info_resp = await client.get(
                self._TOKENINFO_URL,
                params={"access_token": cleaned},
            )
            if info_resp.status_code != 200:
                raise GoogleOAuthInvalidError("Invalid or expired Google access token.")
            info = info_resp.json()
            aud = str(info.get("aud") or info.get("azp") or "")
            if aud not in allowed_ids:
                raise GoogleOAuthInvalidError("Google access token audience mismatch.")

            user_resp = await client.get(
                self._USERINFO_URL,
                headers={"Authorization": f"Bearer {cleaned}"},
            )
            if user_resp.status_code != 200:
                raise GoogleOAuthInvalidError("Failed to fetch Google user profile.")
            profile = user_resp.json()

        sub = str(profile.get("sub") or info.get("sub") or "").strip()
        if not sub:
            raise GoogleOAuthInvalidError("Google profile is missing subject identifier.")

        email_raw = str(profile.get("email") or info.get("email") or "").strip().lower() or None
        verified_val = profile.get("email_verified", info.get("email_verified"))
        email_verified = verified_val is True or str(verified_val).lower() in {"true", "1"}
        if email_raw and not email_verified:
            raise GoogleOAuthInvalidError("Google account email is not verified.")

        name = str(profile.get("name") or "").strip() or None
        raw_pic = str(profile.get("picture") or info.get("picture") or "").strip()
        picture = raw_pic if raw_pic.startswith("https://") and len(raw_pic) <= 2048 else None
        return GoogleIdentity(
            sub=sub,
            email=email_raw,
            email_verified=email_verified,
            name=name,
            picture=picture,
        )

    def start_browser_flow(
        self,
        *,
        ticket_id: str,
        code_challenge: str,
        redirect_uri: str,
        guest_user_id: str | None = None,
        now: float | None = None,
    ) -> str:
        client_ids = self._require_client_ids()
        secret = self._settings.google_client_secret.strip()
        if not secret:
            raise GoogleOAuthUnconfiguredError(
                "Google browser OAuth requires GOOGLE_CLIENT_SECRET on the server."
            )
        cleaned_ticket = ticket_id.strip()
        cleaned_challenge = code_challenge.strip()
        if len(cleaned_ticket) < 16 or len(cleaned_challenge) < 32:
            raise GoogleOAuthInvalidError("Invalid OAuth ticket or PKCE challenge.")

        ts = time.time() if now is None else now
        self._prune_expired(ts)
        if len(self._tickets_by_id) >= self._MAX_PENDING_TICKETS:
            oldest_key = next(iter(self._tickets_by_id))
            popped = self._tickets_by_id.pop(oldest_key, None)
            if popped is not None:
                self._tickets_by_state.pop(popped.state, None)

        state = secrets.token_urlsafe(32)
        ticket = _BrowserOAuthTicket(
            ticket_id=cleaned_ticket,
            state=state,
            code_challenge=cleaned_challenge,
            redirect_uri=redirect_uri,
            guest_user_id=guest_user_id,
            expires_at=ts + self._TICKET_TTL_SECONDS,
        )
        self._tickets_by_id[cleaned_ticket] = ticket
        self._tickets_by_state[state] = cleaned_ticket

        query = urlencode(
            {
                "client_id": client_ids[0],
                "redirect_uri": redirect_uri,
                "response_type": "code",
                "scope": "openid email profile",
                "state": state,
                "prompt": "select_account",
            }
        )
        return f"{self._AUTH_URL}?{query}"

    async def complete_browser_callback(
        self,
        *,
        state: str,
        code: str | None = None,
        error: str | None = None,
        now: float | None = None,
    ) -> None:
        ts = time.time() if now is None else now
        self._prune_expired(ts)
        ticket_id = self._tickets_by_state.pop(state.strip(), None)
        if ticket_id is None:
            raise GoogleOAuthInvalidError("OAuth session expired or invalid state.")
        ticket = self._tickets_by_id.get(ticket_id)
        if ticket is None or ts > ticket.expires_at:
            self._tickets_by_id.pop(ticket_id, None)
            raise GoogleOAuthInvalidError("OAuth session has expired.")

        if error:
            ticket.error = "Google sign-in was cancelled or denied."
            return
        if not code or not code.strip():
            ticket.error = "Missing authorization code from Google."
            return

        client_ids = self._require_client_ids()
        secret = self._settings.google_client_secret.strip()
        async with self._client() as client:
            token_resp = await client.post(
                self._TOKEN_URL,
                data={
                    "code": code.strip(),
                    "client_id": client_ids[0],
                    "client_secret": secret,
                    "redirect_uri": ticket.redirect_uri,
                    "grant_type": "authorization_code",
                },
            )
        if token_resp.status_code != 200:
            ticket.error = "Failed to exchange Google authorization code."
            raise GoogleOAuthInvalidError(ticket.error)

        payload = token_resp.json()
        raw_id_token = str(payload.get("id_token") or "").strip()
        raw_access = str(payload.get("access_token") or "").strip()
        if raw_id_token:
            ticket.identity = await self.verify_id_token(raw_id_token)
        elif raw_access:
            ticket.identity = await self.verify_access_token(raw_access)
        else:
            ticket.error = "Google token response did not include identity credentials."
            raise GoogleOAuthInvalidError(ticket.error)

    def consume_browser_ticket(
        self,
        *,
        ticket_id: str,
        code_verifier: str,
        now: float | None = None,
    ) -> tuple[GoogleIdentity, str | None]:
        ts = time.time() if now is None else now
        self._prune_expired(ts)
        cleaned_id = ticket_id.strip()
        ticket = self._tickets_by_id.get(cleaned_id)
        if ticket is None:
            raise GoogleOAuthInvalidError("Unknown or expired Google sign-in ticket.")

        expected_challenge = ticket.code_challenge
        actual_challenge = compute_pkce_s256(code_verifier.strip())
        if not hmac.compare_digest(actual_challenge, expected_challenge):
            self._tickets_by_id.pop(cleaned_id, None)
            self._tickets_by_state.pop(ticket.state, None)
            raise GoogleOAuthInvalidError("PKCE code verifier mismatch.")

        if ticket.error:
            err = ticket.error
            self._tickets_by_id.pop(cleaned_id, None)
            raise GoogleOAuthInvalidError(err)

        if ticket.identity is None:
            raise GoogleOAuthPendingError("Waiting for Google sign-in completion in browser.")

        self._tickets_by_id.pop(cleaned_id, None)
        return ticket.identity, ticket.guest_user_id


_google_provider: HttpGoogleOAuthProvider | None = None
_google_provider_key: tuple[str, str] | None = None


def get_google_oauth_provider_for_settings(
    settings: Settings | None = None,
) -> GoogleOAuthProvider:
    """Return cached `HttpGoogleOAuthProvider` matching active `Settings`."""
    global _google_provider, _google_provider_key
    cfg = settings or get_settings()
    key = (cfg.google_client_id, cfg.google_client_secret)
    if _google_provider is None or _google_provider_key != key:
        _google_provider = HttpGoogleOAuthProvider(cfg)
        _google_provider_key = key
    return _google_provider


def get_google_oauth_provider(request: Request) -> GoogleOAuthProvider:
    """FastAPI dependency resolving the active `GoogleOAuthProvider`."""
    cfg = getattr(request.app.state, "settings", None) or get_settings()
    return get_google_oauth_provider_for_settings(cfg)


def reset_google_oauth_state() -> None:
    """Reset cached Google OAuth provider (for tests)."""
    global _google_provider, _google_provider_key
    _google_provider = None
    _google_provider_key = None
