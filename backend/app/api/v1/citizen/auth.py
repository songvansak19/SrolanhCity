from __future__ import annotations

import base64
import hashlib
import html
import re
from datetime import UTC, datetime, timedelta
from typing import Annotated
from uuid import uuid4

import sqlalchemy as sa
from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse
from pydantic import BaseModel, Field, field_validator
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.core.auth import (
    TokenClaims,
    UserRole,
    create_access_token,
    generate_refresh_token,
    get_current_user,
    get_current_user_optional,
    hash_refresh_token,
)
from app.core.exif import strip_jpeg_metadata
from app.core.logging import security_event
from app.core.media import (
    MediaInvalidError,
    MediaPayloadTooLargeError,
    decode_base64_image,
)
from app.core.passwords import hash_password, verify_password, verify_totp
from app.db.models.agency import Agency, Province
from app.db.models.user import RefreshToken, User
from app.db.session import get_db
from app.services.google_oauth import (
    GoogleIdentity,
    GoogleOAuthError,
    GoogleOAuthInvalidError,
    GoogleOAuthPendingError,
    GoogleOAuthProvider,
    GoogleOAuthUnconfiguredError,
    get_google_oauth_provider,
)
from app.services.otp import (
    OtpError,
    OtpExpiredError,
    OtpInvalidError,
    OtpProvider,
    OtpProviderUnconfiguredError,
    OtpRateLimitError,
    OtpTooManyAttemptsError,
    get_otp_provider,
    get_otp_provider_for_settings,
)
from app.services.rate_limit import (
    RateLimiterUnavailableError,
    RateLimitExceededError,
    enforce_rate_limit,
    get_rate_limiter_for_settings,
)

router = APIRouter(prefix="/auth", tags=["Citizen Auth"])

DbSession = Annotated[AsyncSession, Depends(get_db)]
CurrentUser = Annotated[TokenClaims, Depends(get_current_user)]
OptionalUser = Annotated[TokenClaims | None, Depends(get_current_user_optional)]

_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_PHONE_STRIP_RE = re.compile(r"[\s\-\(\)\.]")


def normalize_phone_number(raw: str) -> str:
    """Normalize Cambodian and international phone numbers consistently."""
    cleaned = _PHONE_STRIP_RE.sub("", raw.strip())
    if cleaned.startswith("+8550") and cleaned[5:].isdigit():
        cleaned = f"+855{cleaned[5:]}"
    elif cleaned.startswith("8550") and len(cleaned) >= 11 and cleaned[4:].isdigit():
        cleaned = f"+855{cleaned[4:]}"
    elif cleaned.startswith("855") and len(cleaned) >= 11 and cleaned[3:].isdigit():
        cleaned = f"+{cleaned}"
    elif cleaned.startswith("0") and 8 <= len(cleaned) <= 11 and cleaned[1:].isdigit():
        cleaned = f"+855{cleaned[1:]}"
    if len(cleaned) < 6:
        raise ValueError("Phone number must be at least 6 characters.")
    return cleaned


def format_masked_phone(phone: str) -> str:
    """Return a privacy-preserving masked phone tail (`***1234`)."""
    return f"***{phone[-4:]}"


def parse_citizen_identifier(raw: str) -> tuple[str | None, str | None, str | None]:
    """Parse an email or phone identifier into `(email, phone_hash, masked_phone)`."""
    trimmed = raw.strip()
    if "@" in trimmed:
        lowered = trimmed.lower()
        if not _EMAIL_RE.match(lowered) or len(lowered) > 255:
            raise ValueError("Please enter a valid email address.")
        return lowered, None, None
    normalized_phone = normalize_phone_number(trimmed)
    phone_hash = hashlib.sha256(normalized_phone.encode("utf-8")).hexdigest()
    return None, phone_hash, format_masked_phone(normalized_phone)


class GuestAuthRequest(BaseModel):
    """Issue a guest JWT matching `UserProfile` defaults."""

    khmer_name: str = "ភ្ញៀវ"
    english_name: str = "Guest"
    home_province_code: str | None = None


class _PhoneNumberRequest(BaseModel):
    """Shared phone number validator matching `edit_profile_page.dart:589` (`length >= 6`)."""

    phone_number: str = Field(min_length=6, max_length=32)

    @field_validator("phone_number")
    @classmethod
    def validate_trimmed_phone(cls, value: str) -> str:
        return normalize_phone_number(value)


class PhoneOtpRequest(_PhoneNumberRequest):
    """Phone number validation matching `edit_profile_page.dart:589` (`length >= 6`)."""


class PhoneOtpVerifyRequest(_PhoneNumberRequest):
    """Verify SMS OTP code and upgrade guest session to verified citizen."""

    otp_code: str = Field(min_length=4, max_length=8)
    khmer_name: str = "ពលរដ្ឋ"
    english_name: str = "Citizen"
    home_province_code: str | None = None
    avatar_url: str | None = Field(default=None, max_length=1_500_000)


class CitizenRegisterRequest(BaseModel):
    """Register a citizen account (or upgrade a guest account) with phone/email + password."""

    identifier: str = Field(min_length=4, max_length=255)
    password: str = Field(min_length=8, max_length=128)
    khmer_name: str = Field(default="ពលរដ្ឋ", max_length=120)
    english_name: str = Field(default="Citizen", max_length=120)
    home_province_code: str | None = Field(default=None, max_length=40)
    khmer_home_area: str = Field(default="", max_length=200)
    english_home_area: str = Field(default="", max_length=200)
    avatar_url: str | None = Field(default=None, max_length=1_500_000)

    @field_validator("identifier")
    @classmethod
    def validate_identifier(cls, value: str) -> str:
        parse_citizen_identifier(value)
        return value.strip()

    @field_validator("password")
    @classmethod
    def validate_password(cls, value: str) -> str:
        if len(value.strip()) < 8:
            raise ValueError("Password must be at least 8 characters long.")
        return value


class CitizenLoginRequest(BaseModel):
    """Authenticate a citizen using phone number or email + password."""

    identifier: str = Field(min_length=4, max_length=255)
    password: str = Field(min_length=1, max_length=256)


class GoogleAuthRequest(BaseModel):
    """Authenticate or register a citizen using a Google ID token or OAuth2 access token."""

    id_token: str | None = Field(default=None, max_length=8192)
    access_token: str | None = Field(default=None, max_length=4096)
    home_province_code: str | None = Field(default=None, max_length=40)
    avatar_url: str | None = Field(default=None, max_length=1_500_000)


class GoogleTicketExchangeRequest(BaseModel):
    """Exchange a completed browser PKCE OAuth ticket for a SrolanhCity session."""

    ticket_id: str = Field(min_length=16, max_length=128)
    code_verifier: str = Field(min_length=32, max_length=256)


class RefreshTokenRequest(BaseModel):
    """Request body for `/auth/refresh` and `/auth/logout`."""

    refresh_token: str = Field(min_length=16, max_length=256)


class AuthorityLoginRequest(BaseModel):
    """Email + password (+ optional TOTP) login for Agency Staff and Ministry Admins."""

    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=1, max_length=256)
    totp_code: str | None = Field(default=None, max_length=12)


class TokenResponse(BaseModel):
    """JWT access + optional rotating refresh token + hydrated user profile envelope."""

    access_token: str
    refresh_token: str | None = None
    token_type: str = "bearer"
    role: UserRole
    user_id: str
    khmer_name: str = "ភ្ញៀវ"
    english_name: str = "Guest"
    email: str | None = None
    masked_phone: str | None = None
    home_province_code: str | None = None
    khmer_home_area: str = ""
    english_home_area: str = ""
    avatar_url: str | None = None
    agency_code: str | None = None


class UserProfileResponse(BaseModel):
    """Authenticated user profile fields synchronized across devices."""

    user_id: str
    role: UserRole
    khmer_name: str
    english_name: str
    email: str | None = None
    masked_phone: str | None = None
    home_province_code: str | None = None
    khmer_home_area: str = ""
    english_home_area: str = ""
    avatar_url: str | None = None
    agency_code: str | None = None


class UpdateProfileRequest(BaseModel):
    """Partial or full profile update for an authenticated user."""

    khmer_name: str | None = Field(default=None, max_length=120)
    english_name: str | None = Field(default=None, max_length=120)
    phone_number: str | None = Field(default=None, max_length=32)
    home_province_code: str | None = Field(default=None, max_length=40)
    khmer_home_area: str | None = Field(default=None, max_length=200)
    english_home_area: str | None = Field(default=None, max_length=200)
    avatar_url: str | None = Field(default=None, max_length=1_500_000)
    clear_home_province: bool = False
    clear_avatar: bool = False
    clear_phone: bool = False


async def ensure_user_exists(db: AsyncSession, user_id: str | None) -> None:
    """Create a guest `User` row if a cached JWT references a user_id not yet in DB."""
    if not user_id or getattr(db, "is_stub", False):
        return
    existing = await db.scalar(sa.select(User.id).where(User.id == user_id))
    if existing is None:
        db.add(User(id=user_id, role=UserRole.GUEST.value))
        await db.flush()


async def _validate_province_code(db: AsyncSession, province_code: str | None) -> str | None:
    """Return `province_code` if valid (or stub DB), otherwise `None` to avoid FK errors."""
    if not province_code or not province_code.strip():
        return None
    cleaned = province_code.strip()
    if getattr(db, "is_stub", False):
        return cleaned
    exists = await db.scalar(sa.select(Province.code).where(Province.code == cleaned))
    return cleaned if exists else None


async def _issue_refresh_token(
    db: AsyncSession,
    *,
    user_id: str,
    family_id: str | None = None,
    ttl_days: int = 30,
) -> tuple[str | None, RefreshToken | None]:
    if getattr(db, "is_stub", False):
        return None, None
    # Ensure any newly added User row is inserted before RefreshToken references user_id.
    await db.flush()
    raw_token, token_hash = generate_refresh_token()
    row = RefreshToken(
        id=str(uuid4()),
        user_id=user_id,
        family_id=family_id or str(uuid4()),
        token_hash=token_hash,
        expires_at=datetime.now(UTC) + timedelta(days=ttl_days),
    )
    db.add(row)
    return raw_token, row


def _sanitize_avatar_url(raw: str | None) -> str | None:
    """Validate an avatar URL (`https://`) or base64 `data:image/*` URI and strip JPEG EXIF."""
    if raw is None:
        return None
    trimmed = raw.strip()
    if not trimmed:
        return None
    if trimmed.startswith("https://"):
        if len(trimmed) > 2048 or any(ch.isspace() for ch in trimmed):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Avatar https:// URL is invalid or too long.",
            )
        return trimmed
    if trimmed.startswith("data:image/") and ";base64," in trimmed:
        _prefix, b64_part = trimmed.split(";base64,", 1)
        try:
            raw_bytes, detected_mime = decode_base64_image(b64_part, max_bytes=1024 * 1024)
        except MediaPayloadTooLargeError as exc:
            raise HTTPException(
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                detail=str(exc),
            ) from exc
        except MediaInvalidError as exc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(exc),
            ) from exc
        if detected_mime == "image/jpeg":
            raw_bytes = strip_jpeg_metadata(raw_bytes)
        encoded = base64.b64encode(raw_bytes).decode("ascii")
        return f"data:{detected_mime};base64,{encoded}"
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail="Avatar must be an https:// URL or a valid data:image base64 URI.",
    )


def _build_token_response(
    user: User,
    *,
    access_token: str,
    refresh_token: str | None,
    role: UserRole,
    agency_code: str | None = None,
) -> TokenResponse:
    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        role=role,
        user_id=user.id,
        khmer_name=user.khmer_name or "ភ្ញៀវ",
        english_name=user.english_name or "Guest",
        email=user.email,
        masked_phone=user.masked_phone,
        home_province_code=user.home_province_code,
        khmer_home_area=user.khmer_home_area or "",
        english_home_area=user.english_home_area or "",
        avatar_url=user.avatar_url,
        agency_code=agency_code,
    )


def _otp_http_exception(exc: OtpError) -> HTTPException:
    if isinstance(exc, OtpProviderUnconfiguredError):
        return HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail=str(exc))
    if isinstance(exc, (OtpRateLimitError, OtpTooManyAttemptsError)):
        return HTTPException(status_code=status.HTTP_429_TOO_MANY_REQUESTS, detail=str(exc))
    if isinstance(exc, (OtpExpiredError, OtpInvalidError)):
        return HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc))
    return HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc))


def _google_http_exception(exc: GoogleOAuthError) -> HTTPException:
    if isinstance(exc, GoogleOAuthUnconfiguredError):
        return HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail=str(exc))
    if isinstance(exc, GoogleOAuthInvalidError):
        return HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail=str(exc))
    return HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc))


def get_otp_rate_limiter(request: Request) -> object:
    """Dependency returning the active rate limiter."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    return get_rate_limiter_for_settings(settings)


async def _enforce_auth_rate_limit(
    request: Request,
    limiter: object,
    *,
    bucket: str,
    identifier: str | None = None,
) -> None:
    settings = getattr(request.app.state, "settings", None) or get_settings()
    client_ip = request.client.host if request.client else "anonymous"
    max_req = settings.rate_limit_auth_per_10min
    try:
        await enforce_rate_limit(
            limiter,
            f"auth:{bucket}:ip:{client_ip}",
            max_requests=max_req,
            window_seconds=600,
        )
        if identifier:
            id_hash = hashlib.sha256(identifier.strip().lower().encode("utf-8")).hexdigest()
            await enforce_rate_limit(
                limiter,
                f"auth:{bucket}:id:{id_hash}",
                max_requests=max_req,
                window_seconds=600,
            )
    except RateLimitExceededError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=str(exc),
        ) from exc
    except RateLimiterUnavailableError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc


@router.post("/guest", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
async def create_guest_session(
    payload: GuestAuthRequest,
    request: Request,
    db: DbSession,
) -> TokenResponse:
    """Create an anonymous guest session token for citizen reporting."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    province_code = await _validate_province_code(db, payload.home_province_code)
    user_id = str(uuid4())
    user = User(
        id=user_id,
        role=UserRole.GUEST.value,
        khmer_name=payload.khmer_name,
        english_name=payload.english_name,
        home_province_code=province_code,
    )
    db.add(user)
    raw_refresh, _ = await _issue_refresh_token(
        db,
        user_id=user_id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    await db.commit()
    token = create_access_token(
        subject=user_id,
        role=UserRole.GUEST,
        khmer_name=payload.khmer_name,
        english_name=payload.english_name,
        province_code=province_code,
    )
    return _build_token_response(
        user,
        access_token=token,
        refresh_token=raw_refresh,
        role=UserRole.GUEST,
    )


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
async def register_citizen(
    payload: CitizenRegisterRequest,
    request: Request,
    db: DbSession,
    limiter: Annotated[object, Depends(get_otp_rate_limiter)],
    current_user: OptionalUser = None,
) -> TokenResponse:
    """Register a citizen account (or upgrade an active guest session) with password."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    await _enforce_auth_rate_limit(
        request,
        limiter,
        bucket="register",
        identifier=payload.identifier,
    )
    email, phone_hash, masked_phone = parse_citizen_identifier(payload.identifier)
    province_code = await _validate_province_code(db, payload.home_province_code)
    sanitized_avatar = _sanitize_avatar_url(payload.avatar_url)

    khmer_name = payload.khmer_name.strip() or "ពលរដ្ឋ"
    english_name = payload.english_name.strip() or "Citizen"
    pw_hash = hash_password(payload.password)

    existing: User | None = None
    if email is not None:
        existing = await db.scalar(sa.select(User).where(User.email == email))
    elif phone_hash is not None:
        existing = await db.scalar(sa.select(User).where(User.phone_hash == phone_hash))

    if existing is not None:
        is_same_caller = current_user is not None and current_user.sub == existing.id
        if (
            existing.password_hash
            or existing.role in {UserRole.AGENCY_STAFF.value, UserRole.MINISTRY_ADMIN.value}
            or not is_same_caller
        ):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this phone number or email already exists. Please sign in.",
            )
        existing.role = UserRole.CITIZEN.value
        existing.password_hash = pw_hash
        existing.khmer_name = khmer_name
        existing.english_name = english_name
        if province_code is not None:
            existing.home_province_code = province_code
        if payload.khmer_home_area.strip():
            existing.khmer_home_area = payload.khmer_home_area.strip()
        if payload.english_home_area.strip():
            existing.english_home_area = payload.english_home_area.strip()
        if sanitized_avatar is not None:
            existing.avatar_url = sanitized_avatar
        user = existing
    elif current_user is not None and current_user.role == UserRole.GUEST:
        guest_user = await db.scalar(sa.select(User).where(User.id == current_user.sub))
        if (
            guest_user is not None
            and guest_user.role == UserRole.GUEST.value
            and not guest_user.password_hash
        ):
            guest_user.role = UserRole.CITIZEN.value
            guest_user.khmer_name = khmer_name
            guest_user.english_name = english_name
            guest_user.password_hash = pw_hash
            if email is not None:
                guest_user.email = email
            if phone_hash is not None:
                guest_user.phone_hash = phone_hash
                guest_user.masked_phone = masked_phone
            if province_code is not None:
                guest_user.home_province_code = province_code
            if payload.khmer_home_area.strip():
                guest_user.khmer_home_area = payload.khmer_home_area.strip()
            if payload.english_home_area.strip():
                guest_user.english_home_area = payload.english_home_area.strip()
            if sanitized_avatar is not None:
                guest_user.avatar_url = sanitized_avatar
            user = guest_user
        else:
            user = User(
                id=str(uuid4()),
                role=UserRole.CITIZEN.value,
                khmer_name=khmer_name,
                english_name=english_name,
                email=email,
                phone_hash=phone_hash,
                masked_phone=masked_phone,
                password_hash=pw_hash,
                home_province_code=province_code,
                khmer_home_area=payload.khmer_home_area.strip(),
                english_home_area=payload.english_home_area.strip(),
                avatar_url=sanitized_avatar,
            )
            db.add(user)
    else:
        user = User(
            id=str(uuid4()),
            role=UserRole.CITIZEN.value,
            khmer_name=khmer_name,
            english_name=english_name,
            email=email,
            phone_hash=phone_hash,
            masked_phone=masked_phone,
            password_hash=pw_hash,
            home_province_code=province_code,
            khmer_home_area=payload.khmer_home_area.strip(),
            english_home_area=payload.english_home_area.strip(),
            avatar_url=sanitized_avatar,
        )
        db.add(user)

    raw_refresh, _ = await _issue_refresh_token(
        db,
        user_id=user.id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    await db.commit()
    token = create_access_token(
        subject=user.id,
        role=UserRole.CITIZEN,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
    )
    return _build_token_response(
        user,
        access_token=token,
        refresh_token=raw_refresh,
        role=UserRole.CITIZEN,
    )


@router.post("/login", response_model=TokenResponse)
async def login_citizen(
    payload: CitizenLoginRequest,
    request: Request,
    db: DbSession,
    limiter: Annotated[object, Depends(get_otp_rate_limiter)],
) -> TokenResponse:
    """Authenticate a citizen with phone number or email + password."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    await _enforce_auth_rate_limit(
        request,
        limiter,
        bucket="login",
        identifier=payload.identifier,
    )
    try:
        email, phone_hash, _ = parse_citizen_identifier(payload.identifier)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid phone/email or password.",
        ) from exc

    user: User | None = None
    if email is not None:
        user = await db.scalar(sa.select(User).where(User.email == email))
    elif phone_hash is not None:
        user = await db.scalar(sa.select(User).where(User.phone_hash == phone_hash))
        if user is None:
            raw_hash = hashlib.sha256(payload.identifier.strip().encode("utf-8")).hexdigest()
            if raw_hash != phone_hash:
                user = await db.scalar(sa.select(User).where(User.phone_hash == raw_hash))

    if (
        user is None
        or not user.is_active
        or not user.password_hash
        or not verify_password(payload.password, user.password_hash)
    ):
        security_event(
            "citizen_login_failed",
            path=request.url.path,
            reason="invalid_credentials",
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid phone/email or password.",
        )

    if user.role in {UserRole.AGENCY_STAFF.value, UserRole.MINISTRY_ADMIN.value}:
        if settings.authority_require_totp or user.totp_enabled:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Authority account requires Staff Login with 2FA (TOTP) code.",
            )

    agency_code: str | None = None
    if user.agency_id:
        agency_code = await db.scalar(sa.select(Agency.code).where(Agency.id == user.agency_id))

    role_enum = UserRole(user.role)
    raw_refresh, _ = await _issue_refresh_token(
        db,
        user_id=user.id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    await db.commit()
    token = create_access_token(
        subject=user.id,
        role=role_enum,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
        agency_code=agency_code,
    )
    return _build_token_response(
        user,
        access_token=token,
        refresh_token=raw_refresh,
        role=role_enum,
        agency_code=agency_code,
    )


@router.post("/phone/request-otp")
async def request_phone_otp(
    payload: PhoneOtpRequest,
    request: Request,
    otp_provider: Annotated[OtpProvider, Depends(get_otp_provider)],
    otp_limiter: Annotated[object, Depends(get_otp_rate_limiter)],
) -> dict[str, str]:
    """Initiate phone OTP challenge via configured OtpProvider."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    phone_hash = hashlib.sha256(payload.phone_number.encode("utf-8")).hexdigest()
    client_ip = request.client.host if request.client else "anonymous"
    try:
        await enforce_rate_limit(
            otp_limiter,
            f"otp:phone:{phone_hash}",
            max_requests=settings.rate_limit_otp_per_10min,
            window_seconds=600,
        )
        await enforce_rate_limit(
            otp_limiter,
            f"otp:ip:{client_ip}",
            max_requests=settings.rate_limit_otp_per_10min,
            window_seconds=600,
        )
    except RateLimitExceededError as exc:
        raise HTTPException(status_code=status.HTTP_429_TOO_MANY_REQUESTS, detail=str(exc)) from exc
    except RateLimiterUnavailableError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc

    try:
        await otp_provider.send_otp(payload.phone_number)
    except OtpError as exc:
        raise _otp_http_exception(exc) from exc

    masked = format_masked_phone(payload.phone_number)
    return {
        "status": "otp_sent",
        "masked_phone": masked,
        "detail": "OTP challenge dispatched.",
    }


@router.post("/phone/verify", response_model=TokenResponse)
async def verify_phone_otp(
    payload: PhoneOtpVerifyRequest,
    db: DbSession,
    current_user: OptionalUser = None,
    otp_provider: Annotated[OtpProvider | None, Depends(get_otp_provider)] = None,
) -> TokenResponse:
    """Verify phone OTP and issue a citizen JWT (reusing existing phone user on repeat login)."""
    settings = get_settings()
    if otp_provider is None or not hasattr(otp_provider, "verify_otp"):
        otp_provider = get_otp_provider_for_settings(settings)

    try:
        await otp_provider.verify_otp(payload.phone_number, payload.otp_code)
    except OtpError as exc:
        security_event("otp_verify_failed", reason=type(exc).__name__)
        raise _otp_http_exception(exc) from exc

    normalized_phone = payload.phone_number
    phone_hash = hashlib.sha256(normalized_phone.encode("utf-8")).hexdigest()
    masked_phone = format_masked_phone(normalized_phone)
    province_code = await _validate_province_code(db, payload.home_province_code)
    sanitized_avatar = _sanitize_avatar_url(payload.avatar_url)

    existing_user = await db.scalar(sa.select(User).where(User.phone_hash == phone_hash))
    if existing_user is not None:
        if existing_user.role == UserRole.GUEST.value:
            existing_user.role = UserRole.CITIZEN.value
        if payload.khmer_name and payload.khmer_name != "ពលរដ្ឋ":
            existing_user.khmer_name = payload.khmer_name
        elif not existing_user.khmer_name or existing_user.khmer_name == "ភ្ញៀវ":
            existing_user.khmer_name = payload.khmer_name
        if payload.english_name and payload.english_name != "Citizen":
            existing_user.english_name = payload.english_name
        elif not existing_user.english_name or existing_user.english_name == "Guest":
            existing_user.english_name = payload.english_name
        existing_user.masked_phone = masked_phone
        if province_code is not None:
            existing_user.home_province_code = province_code
        if sanitized_avatar is not None and not existing_user.avatar_url:
            existing_user.avatar_url = sanitized_avatar
        user = existing_user
        user_id = existing_user.id
    elif current_user is not None and current_user.role == UserRole.GUEST:
        guest_user = await db.scalar(sa.select(User).where(User.id == current_user.sub))
        if guest_user is not None:
            guest_user.role = UserRole.CITIZEN.value
            guest_user.khmer_name = payload.khmer_name
            guest_user.english_name = payload.english_name
            guest_user.phone_hash = phone_hash
            guest_user.masked_phone = masked_phone
            if province_code is not None:
                guest_user.home_province_code = province_code
            if sanitized_avatar is not None:
                guest_user.avatar_url = sanitized_avatar
            user = guest_user
            user_id = guest_user.id
        else:
            user_id = str(uuid4())
            user = User(
                id=user_id,
                role=UserRole.CITIZEN.value,
                khmer_name=payload.khmer_name,
                english_name=payload.english_name,
                phone_hash=phone_hash,
                masked_phone=masked_phone,
                home_province_code=province_code,
                avatar_url=sanitized_avatar,
            )
            db.add(user)
    else:
        user_id = str(uuid4())
        user = User(
            id=user_id,
            role=UserRole.CITIZEN.value,
            khmer_name=payload.khmer_name,
            english_name=payload.english_name,
            phone_hash=phone_hash,
            masked_phone=masked_phone,
            home_province_code=province_code,
            avatar_url=sanitized_avatar,
        )
        db.add(user)

    raw_refresh, _ = await _issue_refresh_token(
        db,
        user_id=user_id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    await db.commit()
    role_enum = UserRole(user.role)
    token = create_access_token(
        subject=user_id,
        role=role_enum,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
    )
    return _build_token_response(
        user,
        access_token=token,
        refresh_token=raw_refresh,
        role=role_enum,
    )


async def _upsert_google_user(
    db: AsyncSession,
    *,
    identity: GoogleIdentity,
    guest_user_id: str | None,
    home_province_code: str | None = None,
    guest_avatar_url: str | None = None,
    ttl_days: int = 30,
) -> TokenResponse:
    province_code = await _validate_province_code(db, home_province_code)
    initial_avatar = _sanitize_avatar_url(guest_avatar_url) or identity.picture
    display_name = (identity.name or "").strip()
    if not display_name and identity.email:
        display_name = identity.email.split("@", 1)[0]
    english_name = display_name or "Citizen"
    khmer_name = display_name or "ពលរដ្ឋ"

    user = await db.scalar(sa.select(User).where(User.google_sub == identity.sub))
    if user is None and identity.email:
        email_match = await db.scalar(sa.select(User).where(User.email == identity.email))
        if email_match is not None:
            if email_match.role in {
                UserRole.AGENCY_STAFF.value,
                UserRole.MINISTRY_ADMIN.value,
            }:
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail=(
                        "Official authority accounts must sign in using Staff Login "
                        "(email, password, and 2FA)."
                    ),
                )
            email_match.google_sub = identity.sub
            if email_match.role == UserRole.GUEST.value:
                email_match.role = UserRole.CITIZEN.value
            if email_match.english_name in {"", "Guest"}:
                email_match.english_name = english_name
            if email_match.khmer_name in {"", "ភ្ញៀវ"}:
                email_match.khmer_name = khmer_name
            if not email_match.avatar_url and initial_avatar:
                email_match.avatar_url = initial_avatar
            user = email_match

    if user is None and guest_user_id:
        guest_user = await db.scalar(sa.select(User).where(User.id == guest_user_id))
        if (
            guest_user is not None
            and guest_user.role == UserRole.GUEST.value
            and guest_user.google_sub is None
        ):
            guest_user.role = UserRole.CITIZEN.value
            guest_user.google_sub = identity.sub
            if identity.email and guest_user.email is None:
                guest_user.email = identity.email
            if guest_user.english_name in {"", "Guest"}:
                guest_user.english_name = english_name
            if guest_user.khmer_name in {"", "ភ្ញៀវ"}:
                guest_user.khmer_name = khmer_name
            if province_code is not None and guest_user.home_province_code is None:
                guest_user.home_province_code = province_code
            if not guest_user.avatar_url and initial_avatar:
                guest_user.avatar_url = initial_avatar
            user = guest_user

    if user is None:
        user = User(
            id=str(uuid4()),
            role=UserRole.CITIZEN.value,
            khmer_name=khmer_name,
            english_name=english_name,
            email=identity.email,
            google_sub=identity.sub,
            home_province_code=province_code,
            avatar_url=initial_avatar,
        )
        db.add(user)
    elif not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User account is inactive.",
        )
    elif not user.avatar_url and initial_avatar:
        user.avatar_url = initial_avatar

    agency_code: str | None = None
    if user.agency_id:
        agency_code = await db.scalar(sa.select(Agency.code).where(Agency.id == user.agency_id))

    role_enum = UserRole(user.role)
    raw_refresh, _ = await _issue_refresh_token(
        db,
        user_id=user.id,
        ttl_days=ttl_days,
    )
    await db.commit()
    token = create_access_token(
        subject=user.id,
        role=role_enum,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
        agency_code=agency_code,
    )
    return _build_token_response(
        user,
        access_token=token,
        refresh_token=raw_refresh,
        role=role_enum,
        agency_code=agency_code,
    )


@router.post("/google", response_model=TokenResponse)
async def login_with_google(
    payload: GoogleAuthRequest,
    request: Request,
    db: DbSession,
    google_provider: Annotated[GoogleOAuthProvider, Depends(get_google_oauth_provider)],
    limiter: Annotated[object, Depends(get_otp_rate_limiter)],
    current_user: OptionalUser = None,
) -> TokenResponse:
    """Verify a Google ID token or OAuth2 access token and issue a citizen session."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    await _enforce_auth_rate_limit(request, limiter, bucket="google")

    if not payload.id_token and not payload.access_token:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Either id_token or access_token is required.",
        )

    try:
        if payload.id_token:
            identity = await google_provider.verify_id_token(payload.id_token)
        else:
            identity = await google_provider.verify_access_token(payload.access_token or "")
    except GoogleOAuthError as exc:
        security_event("google_login_failed", path=request.url.path, reason=type(exc).__name__)
        raise _google_http_exception(exc) from exc

    guest_id = (
        current_user.sub
        if current_user is not None and current_user.role == UserRole.GUEST
        else None
    )
    return await _upsert_google_user(
        db,
        identity=identity,
        guest_user_id=guest_id,
        home_province_code=payload.home_province_code,
        guest_avatar_url=payload.avatar_url,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )


def _resolve_google_redirect_uri(request: Request) -> str:
    settings = getattr(request.app.state, "settings", None) or get_settings()
    if settings.google_redirect_uri.strip():
        return settings.google_redirect_uri.strip()
    return str(request.url_for("google_oauth_callback"))


class GoogleTicketCreateResponse(BaseModel):
    """Issued browser OAuth ticket + Google consent URL for Mobile/Desktop clients."""

    ticket_id: str
    code_verifier: str
    authorize_url: str


@router.post("/google/ticket", response_model=GoogleTicketCreateResponse)
async def create_google_browser_ticket(
    request: Request,
    google_provider: Annotated[GoogleOAuthProvider, Depends(get_google_oauth_provider)],
    limiter: Annotated[object, Depends(get_otp_rate_limiter)],
    current_user: OptionalUser = None,
) -> GoogleTicketCreateResponse:
    """Issue a short-lived single-use browser OAuth ticket and consent URL."""
    import secrets

    from app.services.google_oauth import compute_pkce_s256

    await _enforce_auth_rate_limit(request, limiter, bucket="google_start")
    ticket_id = f"gtkt-{uuid4().hex}"
    code_verifier = secrets.token_urlsafe(48)
    code_challenge = compute_pkce_s256(code_verifier)
    guest_id = (
        current_user.sub
        if current_user is not None and current_user.role == UserRole.GUEST
        else None
    )
    redirect_uri = _resolve_google_redirect_uri(request)
    try:
        auth_url = google_provider.start_browser_flow(
            ticket_id=ticket_id,
            code_challenge=code_challenge,
            redirect_uri=redirect_uri,
            guest_user_id=guest_id,
        )
    except GoogleOAuthError as exc:
        raise _google_http_exception(exc) from exc

    return GoogleTicketCreateResponse(
        ticket_id=ticket_id,
        code_verifier=code_verifier,
        authorize_url=auth_url,
    )


@router.get("/google/start")
async def start_google_browser_flow(
    request: Request,
    google_provider: Annotated[GoogleOAuthProvider, Depends(get_google_oauth_provider)],
    limiter: Annotated[object, Depends(get_otp_rate_limiter)],
    ticket_id: Annotated[str, Query(min_length=16, max_length=128)],
    code_challenge: Annotated[str, Query(min_length=32, max_length=256)],
    guest_user_id: Annotated[str | None, Query(max_length=64)] = None,
) -> RedirectResponse:
    """Start a system-browser PKCE Google OAuth 2.0 consent flow."""
    await _enforce_auth_rate_limit(request, limiter, bucket="google_start")
    redirect_uri = _resolve_google_redirect_uri(request)
    try:
        auth_url = google_provider.start_browser_flow(
            ticket_id=ticket_id,
            code_challenge=code_challenge,
            redirect_uri=redirect_uri,
            guest_user_id=guest_user_id,
        )
    except GoogleOAuthError as exc:
        raise _google_http_exception(exc) from exc
    return RedirectResponse(url=auth_url, status_code=status.HTTP_302_FOUND)


@router.get("/google/callback", name="google_oauth_callback", response_class=HTMLResponse)
async def google_oauth_callback(
    google_provider: Annotated[GoogleOAuthProvider, Depends(get_google_oauth_provider)],
    state: Annotated[str, Query(min_length=8, max_length=256)],
    code: Annotated[str | None, Query(max_length=2048)] = None,
    error: Annotated[str | None, Query(max_length=256)] = None,
) -> HTMLResponse:
    """Handle Google OAuth 2.0 redirect callback and record identity on the PKCE ticket."""
    status_code = status.HTTP_200_OK
    title_km = "បានចូលគណនីជោគជ័យ!"
    title_en = "Signed in to SrolanhCity!"
    body_en = "You may now close this browser tab and return to the SrolanhCity app."

    try:
        await google_provider.complete_browser_callback(state=state, code=code, error=error)
        if error:
            status_code = status.HTTP_400_BAD_REQUEST
            title_km = "បានបោះបង់ការចូលគណនី"
            title_en = "Google Sign-In Cancelled"
            body_en = "You cancelled Google Sign-In. Return to SrolanhCity to try again."
    except GoogleOAuthError as exc:
        status_code = status.HTTP_400_BAD_REQUEST
        title_km = "មិនអាចចូលគណនីបានទេ"
        title_en = "Google Sign-In Failed"
        body_en = html.escape(str(exc))

    page = (
        "<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width,initial-scale=1'>"
        f"<title>{title_en}</title>"
        "<style>body{font-family:system-ui,-apple-system,sans-serif;background:#F6F8F7;"
        "color:#102A26;display:flex;align-items:center;justify-content:center;"
        "min-height:100vh;margin:0;padding:24px;text-align:center}"
        ".card{background:#fff;padding:32px 28px;border-radius:24px;max-width:420px;"
        "box-shadow:0 8px 28px rgba(0,102,87,0.10);border:1px solid #DCE5E2}"
        "h1{font-size:20px;margin:0 0 6px;color:#006657}h2{font-size:17px;margin:0 0 12px}"
        "p{font-size:14px;color:#556B66;line-height:1.5;margin:0}</style></head>"
        f"<body><div class='card'><h1>{title_km}</h1><h2>{title_en}</h2>"
        f"<p>{body_en}</p></div></body></html>"
    )
    return HTMLResponse(content=page, status_code=status_code)


@router.post("/google/exchange", response_model=TokenResponse)
async def exchange_google_browser_ticket(
    payload: GoogleTicketExchangeRequest,
    request: Request,
    db: DbSession,
    google_provider: Annotated[GoogleOAuthProvider, Depends(get_google_oauth_provider)],
) -> Response:
    """Consume a completed PKCE browser OAuth ticket (`202` while pending, `200` when ready)."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    try:
        identity, ticket_guest_id = google_provider.consume_browser_ticket(
            ticket_id=payload.ticket_id,
            code_verifier=payload.code_verifier,
        )
    except GoogleOAuthPendingError:
        return JSONResponse(
            status_code=status.HTTP_202_ACCEPTED,
            content={"status": "pending"},
        )
    except GoogleOAuthError as exc:
        raise _google_http_exception(exc) from exc

    token_resp = await _upsert_google_user(
        db,
        identity=identity,
        guest_user_id=ticket_guest_id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    return JSONResponse(status_code=status.HTTP_200_OK, content=token_resp.model_dump(mode="json"))


@router.post("/authority/login", response_model=TokenResponse)
async def authority_login(
    payload: AuthorityLoginRequest,
    request: Request,
    db: DbSession,
    limiter: Annotated[object, Depends(get_otp_rate_limiter)],
) -> TokenResponse:
    """Authenticate an Agency Staff or Ministry Admin user (email, password, optional TOTP)."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    normalized_email = payload.email.strip().lower()
    await _enforce_auth_rate_limit(
        request,
        limiter,
        bucket="authority_login",
        identifier=normalized_email,
    )
    user = await db.scalar(sa.select(User).where(User.email == normalized_email))

    if (
        user is None
        or not user.is_active
        or user.role not in {UserRole.AGENCY_STAFF.value, UserRole.MINISTRY_ADMIN.value}
        or not user.password_hash
        or not verify_password(payload.password, user.password_hash)
    ):
        security_event(
            "authority_login_failed",
            path=request.url.path,
            reason="invalid_credentials",
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid authority credentials.",
        )

    require_totp = settings.authority_require_totp or user.totp_enabled
    if require_totp:
        if not user.totp_secret or not payload.totp_code:
            security_event(
                "authority_login_failed",
                path=request.url.path,
                user_id=user.id,
                reason="totp_required",
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="TOTP verification code is required.",
            )
        if not verify_totp(user.totp_secret, payload.totp_code):
            security_event(
                "authority_login_failed",
                path=request.url.path,
                user_id=user.id,
                reason="invalid_totp",
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid TOTP verification code.",
            )

    agency_code: str | None = None
    if user.agency_id:
        agency_code = await db.scalar(sa.select(Agency.code).where(Agency.id == user.agency_id))

    role_enum = UserRole(user.role)
    raw_refresh, _ = await _issue_refresh_token(
        db,
        user_id=user.id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    await db.commit()
    token = create_access_token(
        subject=user.id,
        role=role_enum,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
        agency_code=agency_code,
    )
    return _build_token_response(
        user,
        access_token=token,
        refresh_token=raw_refresh,
        role=role_enum,
        agency_code=agency_code,
    )


@router.post("/refresh", response_model=TokenResponse)
async def refresh_access_token(
    payload: RefreshTokenRequest,
    request: Request,
    db: DbSession,
) -> TokenResponse:
    """Rotate a refresh token and issue a fresh access token; revokes family on reuse."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    token_hash = hash_refresh_token(payload.refresh_token)
    rt = await db.scalar(sa.select(RefreshToken).where(RefreshToken.token_hash == token_hash))
    now = datetime.now(UTC)

    if rt is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid refresh token.",
        )

    if rt.revoked_at is not None:
        # Reuse detected: revoke the entire token family immediately.
        await db.execute(
            sa.update(RefreshToken)
            .where(RefreshToken.family_id == rt.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        await db.commit()
        security_event(
            "refresh_token_reuse_detected",
            path=request.url.path,
            user_id=rt.user_id,
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token has been revoked.",
        )

    expires_at = rt.expires_at if rt.expires_at.tzinfo else rt.expires_at.replace(tzinfo=UTC)
    if expires_at <= now:
        rt.revoked_at = now
        await db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token has expired.",
        )

    user = await db.scalar(sa.select(User).where(User.id == rt.user_id))
    if user is None or not user.is_active:
        rt.revoked_at = now
        await db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User account is inactive or missing.",
        )

    new_raw, new_row = await _issue_refresh_token(
        db,
        user_id=user.id,
        family_id=rt.family_id,
        ttl_days=settings.jwt_refresh_token_expire_days,
    )
    rt.revoked_at = now
    rt.replaced_by_id = new_row.id if new_row is not None else None

    agency_code: str | None = None
    if user.agency_id:
        agency_code = await db.scalar(sa.select(Agency.code).where(Agency.id == user.agency_id))

    await db.commit()
    role_enum = UserRole(user.role)
    access_token = create_access_token(
        subject=user.id,
        role=role_enum,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
        agency_code=agency_code,
    )
    return _build_token_response(
        user,
        access_token=access_token,
        refresh_token=new_raw,
        role=role_enum,
        agency_code=agency_code,
    )


@router.post("/logout")
async def logout_session(
    payload: RefreshTokenRequest,
    db: DbSession,
) -> dict[str, str]:
    """Revoke the refresh token family so it can no longer be renewed."""
    token_hash = hash_refresh_token(payload.refresh_token)
    rt = await db.scalar(sa.select(RefreshToken).where(RefreshToken.token_hash == token_hash))
    if rt is not None:
        now = datetime.now(UTC)
        await db.execute(
            sa.update(RefreshToken)
            .where(RefreshToken.family_id == rt.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        await db.commit()
    return {"status": "logged_out"}


@router.get("/me", response_model=TokenClaims)
async def read_current_identity(
    current_user: CurrentUser,
) -> TokenClaims:
    """Return the authenticated caller's JWT identity claims."""
    return current_user


@router.get("/profile", response_model=UserProfileResponse)
async def read_current_profile(
    current_user: CurrentUser,
    db: DbSession,
) -> UserProfileResponse:
    """Return the authenticated user's stored database profile."""
    if getattr(db, "is_stub", False):
        return UserProfileResponse(
            user_id=current_user.sub,
            role=current_user.role,
            khmer_name=current_user.khmer_name,
            english_name=current_user.english_name,
            home_province_code=current_user.province_code,
            agency_code=current_user.agency_code,
        )
    user = await db.scalar(sa.select(User).where(User.id == current_user.sub))
    if user is None:
        return UserProfileResponse(
            user_id=current_user.sub,
            role=current_user.role,
            khmer_name=current_user.khmer_name,
            english_name=current_user.english_name,
            home_province_code=current_user.province_code,
            agency_code=current_user.agency_code,
        )
    agency_code: str | None = current_user.agency_code
    if user.agency_id and not agency_code:
        agency_code = await db.scalar(sa.select(Agency.code).where(Agency.id == user.agency_id))
    return UserProfileResponse(
        user_id=user.id,
        role=UserRole(user.role),
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        email=user.email,
        masked_phone=user.masked_phone,
        home_province_code=user.home_province_code,
        khmer_home_area=user.khmer_home_area or "",
        english_home_area=user.english_home_area or "",
        avatar_url=user.avatar_url,
        agency_code=agency_code,
    )


@router.patch("/profile", response_model=UserProfileResponse)
async def update_current_profile(
    payload: UpdateProfileRequest,
    current_user: CurrentUser,
    db: DbSession,
) -> UserProfileResponse:
    """Update the authenticated user's profile names, phone, home area, and avatar."""
    sanitized_avatar: str | None = None
    if not payload.clear_avatar and payload.avatar_url is not None:
        sanitized_avatar = _sanitize_avatar_url(payload.avatar_url)

    normalized_phone: str | None = None
    if not payload.clear_phone and payload.phone_number is not None:
        raw_phone = payload.phone_number.strip()
        if raw_phone and "*" not in raw_phone:
            try:
                normalized_phone = normalize_phone_number(raw_phone)
            except ValueError as exc:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail=str(exc),
                ) from exc

    if getattr(db, "is_stub", False):
        return UserProfileResponse(
            user_id=current_user.sub,
            role=current_user.role,
            khmer_name=(payload.khmer_name or current_user.khmer_name).strip() or "ភ្ញៀវ",
            english_name=(payload.english_name or current_user.english_name).strip() or "Guest",
            masked_phone=(
                None
                if payload.clear_phone
                else (format_masked_phone(normalized_phone) if normalized_phone else None)
            ),
            home_province_code=(
                None
                if payload.clear_home_province
                else (payload.home_province_code or current_user.province_code)
            ),
            khmer_home_area=(payload.khmer_home_area or "").strip(),
            english_home_area=(payload.english_home_area or "").strip(),
            avatar_url=None if payload.clear_avatar else sanitized_avatar,
            agency_code=current_user.agency_code,
        )

    await ensure_user_exists(db, current_user.sub)
    user = await db.scalar(sa.select(User).where(User.id == current_user.sub))
    if user is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found.")

    if payload.khmer_name is not None and payload.khmer_name.strip():
        user.khmer_name = payload.khmer_name.strip()
    if payload.english_name is not None and payload.english_name.strip():
        user.english_name = payload.english_name.strip()
    if payload.clear_phone:
        if user.email is not None or user.google_sub is not None:
            user.phone_hash = None
            user.masked_phone = None
    elif normalized_phone is not None:
        new_hash = hashlib.sha256(normalized_phone.encode("utf-8")).hexdigest()
        conflict = await db.scalar(
            sa.select(User.id).where(User.phone_hash == new_hash, User.id != user.id)
        )
        if conflict is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This phone number is already linked to another account.",
            )
        user.phone_hash = new_hash
        user.masked_phone = format_masked_phone(normalized_phone)
    if payload.clear_home_province:
        user.home_province_code = None
    elif payload.home_province_code is not None:
        user.home_province_code = await _validate_province_code(db, payload.home_province_code)
    if payload.khmer_home_area is not None:
        user.khmer_home_area = payload.khmer_home_area.strip()
    if payload.english_home_area is not None:
        user.english_home_area = payload.english_home_area.strip()
    if payload.clear_avatar:
        user.avatar_url = None
    elif sanitized_avatar is not None:
        user.avatar_url = sanitized_avatar

    await db.commit()
    return UserProfileResponse(
        user_id=user.id,
        role=UserRole(user.role),
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        email=user.email,
        masked_phone=user.masked_phone,
        home_province_code=user.home_province_code,
        khmer_home_area=user.khmer_home_area or "",
        english_home_area=user.english_home_area or "",
        avatar_url=user.avatar_url,
        agency_code=current_user.agency_code,
    )
