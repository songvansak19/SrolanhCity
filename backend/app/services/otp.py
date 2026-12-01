from __future__ import annotations

import hashlib
import hmac
import secrets
import time
from dataclasses import dataclass
from typing import Protocol

import httpx
from fastapi import Request

from app.config import Settings, get_settings


class OtpError(Exception):
    """Base error for OTP challenge & verification failures."""


class OtpProviderUnconfiguredError(OtpError):
    """Raised when production SMS OTP provider credentials are missing."""


class OtpRateLimitError(OtpError):
    """Raised when OTP resend cooldown is active."""


class OtpTooManyAttemptsError(OtpError):
    """Raised when maximum OTP verification attempts have been exceeded."""


class OtpExpiredError(OtpError):
    """Raised when an OTP challenge has expired."""


class OtpInvalidError(OtpError):
    """Raised when an OTP code does not match."""


class OtpProvider(Protocol):
    """Pluggable SMS OTP provider interface."""

    async def send_otp(self, phone_number: str) -> str: ...

    async def verify_otp(self, phone_number: str, code: str) -> None: ...


@dataclass
class _DevOtpChallenge:
    code_hash: str
    plain_code: str
    expires_at: float
    sent_at: float
    attempts: int = 0


class DevOtpProvider:
    """In-memory OTP provider for local development and automated tests."""

    def __init__(
        self,
        *,
        expire_seconds: int = 300,
        max_attempts: int = 5,
        resend_cooldown_seconds: int = 60,
        allow_unrequested_in_dev: bool = True,
    ) -> None:
        self.expire_seconds = expire_seconds
        self.max_attempts = max_attempts
        self.resend_cooldown_seconds = resend_cooldown_seconds
        self.allow_unrequested_in_dev = allow_unrequested_in_dev
        self._challenges: dict[str, _DevOtpChallenge] = {}

    @staticmethod
    def _hash_code(phone_number: str, code: str) -> str:
        return hashlib.sha256(f"{phone_number}:{code}".encode()).hexdigest()

    def peek_code(self, phone_number: str) -> str | None:
        """Test helper returning the active plaintext OTP for a phone number."""
        ch = self._challenges.get(phone_number.strip())
        return ch.plain_code if ch else None

    async def send_otp(self, phone_number: str, *, now: float | None = None) -> str:
        ts = time.time() if now is None else now
        key = phone_number.strip()
        existing = self._challenges.get(key)
        if existing is not None and (ts - existing.sent_at) < self.resend_cooldown_seconds:
            raise OtpRateLimitError("Please wait before requesting another OTP code.")

        code = f"{secrets.randbelow(900000) + 100000}"
        self._challenges[key] = _DevOtpChallenge(
            code_hash=self._hash_code(key, code),
            plain_code=code,
            expires_at=ts + self.expire_seconds,
            sent_at=ts,
            attempts=0,
        )
        return code

    async def verify_otp(self, phone_number: str, code: str, *, now: float | None = None) -> None:
        ts = time.time() if now is None else now
        key = phone_number.strip()
        cleaned = code.strip()
        if not cleaned.isdigit():
            raise OtpInvalidError("OTP code must contain digits only.")

        challenge = self._challenges.get(key)
        if challenge is None:
            if self.allow_unrequested_in_dev:
                return
            raise OtpInvalidError("No active OTP challenge found for this phone number.")

        if ts > challenge.expires_at:
            self._challenges.pop(key, None)
            raise OtpExpiredError("OTP code has expired. Please request a new code.")

        if challenge.attempts >= self.max_attempts:
            self._challenges.pop(key, None)
            raise OtpTooManyAttemptsError("Too many failed OTP attempts. Request a new code.")

        expected_hash = challenge.code_hash
        actual_hash = self._hash_code(key, cleaned)
        if not hmac.compare_digest(actual_hash, expected_hash):
            challenge.attempts += 1
            if challenge.attempts >= self.max_attempts:
                self._challenges.pop(key, None)
                raise OtpTooManyAttemptsError("Too many failed OTP attempts. Request a new code.")
            raise OtpInvalidError("Invalid OTP verification code.")

        # Single-use: consume challenge to prevent replay.
        self._challenges.pop(key, None)


class TwilioVerifyOtpProvider:
    """Twilio Verify v2 REST API OTP provider (no extra SDK dependency)."""

    _BASE_URL = "https://verify.twilio.com/v2/Services"

    def __init__(self, settings: Settings) -> None:
        self.account_sid = settings.twilio_account_sid.strip()
        self.auth_token = settings.twilio_auth_token.strip()
        self.service_sid = settings.twilio_verify_service_sid.strip()

    def _require_configured(self) -> None:
        if not (self.account_sid and self.auth_token and self.service_sid):
            raise OtpProviderUnconfiguredError(
                "SMS OTP verification provider is not configured for this environment."
            )

    async def send_otp(self, phone_number: str) -> str:
        self._require_configured()
        url = f"{self._BASE_URL}/{self.service_sid}/Verifications"
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.post(
                url,
                auth=(self.account_sid, self.auth_token),
                data={"To": phone_number.strip(), "Channel": "sms"},
            )
        if resp.status_code == 429:
            raise OtpRateLimitError("Too many OTP requests. Please try again later.")
        if resp.status_code >= 400:
            raise OtpError(f"Twilio Verify dispatch failed ({resp.status_code}).")
        return "sent"

    async def verify_otp(self, phone_number: str, code: str) -> None:
        self._require_configured()
        if not code.strip().isdigit():
            raise OtpInvalidError("OTP code must contain digits only.")
        url = f"{self._BASE_URL}/{self.service_sid}/VerificationCheck"
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.post(
                url,
                auth=(self.account_sid, self.auth_token),
                data={"To": phone_number.strip(), "Code": code.strip()},
            )
        if resp.status_code == 429:
            raise OtpTooManyAttemptsError("Too many failed OTP attempts.")
        if resp.status_code >= 400:
            raise OtpInvalidError("Invalid or expired OTP code.")
        payload = resp.json()
        if payload.get("status") != "approved":
            raise OtpInvalidError("Invalid or expired OTP code.")


_dev_otp_provider: DevOtpProvider | None = None
_twilio_otp_provider: TwilioVerifyOtpProvider | None = None


def get_otp_provider_for_settings(settings: Settings | None = None) -> OtpProvider:
    """Return DevOtpProvider (dev/test) or TwilioVerifyOtpProvider (prod or otp_provider=twilio)."""
    global _dev_otp_provider, _twilio_otp_provider
    cfg = settings or get_settings()
    if cfg.app_env in {"staging", "production"} or cfg.otp_provider == "twilio":
        if _twilio_otp_provider is None:
            _twilio_otp_provider = TwilioVerifyOtpProvider(cfg)
        return _twilio_otp_provider
    if _dev_otp_provider is None:
        _dev_otp_provider = DevOtpProvider(
            expire_seconds=cfg.otp_expire_seconds,
            max_attempts=cfg.otp_max_attempts,
            resend_cooldown_seconds=cfg.otp_resend_cooldown_seconds,
        )
    return _dev_otp_provider


def get_otp_provider(request: Request) -> OtpProvider:
    """FastAPI dependency resolving the active OtpProvider from app settings."""
    cfg = getattr(request.app.state, "settings", None) or get_settings()
    return get_otp_provider_for_settings(cfg)


def reset_otp_state() -> None:
    """Reset cached OTP providers (for tests)."""
    global _dev_otp_provider, _twilio_otp_provider
    _dev_otp_provider = None
    _twilio_otp_provider = None
