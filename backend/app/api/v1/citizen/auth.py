from __future__ import annotations

import hashlib
from datetime import UTC, datetime, timedelta
from typing import Annotated
from uuid import uuid4

import sqlalchemy as sa
from fastapi import APIRouter, Depends, HTTPException, Request, status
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
from app.core.logging import security_event
from app.core.passwords import verify_password, verify_totp
from app.db.models.agency import Agency
from app.db.models.user import RefreshToken, User
from app.db.session import get_db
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
        trimmed = value.strip()
        if len(trimmed) < 6:
            raise ValueError("Phone number must be at least 6 characters.")
        return trimmed


class PhoneOtpRequest(_PhoneNumberRequest):
    """Phone number validation matching `edit_profile_page.dart:589` (`length >= 6`)."""


class PhoneOtpVerifyRequest(_PhoneNumberRequest):
    """Verify SMS OTP code and upgrade guest session to verified citizen."""

    otp_code: str = Field(min_length=4, max_length=8)
    khmer_name: str = "ពលរដ្ឋ"
    english_name: str = "Citizen"
    home_province_code: str | None = None


class RefreshTokenRequest(BaseModel):
    """Request body for `/auth/refresh` and `/auth/logout`."""

    refresh_token: str = Field(min_length=16, max_length=256)


class AuthorityLoginRequest(BaseModel):
    """Email + password (+ optional TOTP) login for Agency Staff and Ministry Admins."""

    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=1, max_length=256)
    totp_code: str | None = Field(default=None, max_length=12)


class TokenResponse(BaseModel):
    """JWT access + optional rotating refresh token envelope."""

    access_token: str
    refresh_token: str | None = None
    token_type: str = "bearer"
    role: UserRole
    user_id: str


async def ensure_user_exists(db: AsyncSession, user_id: str | None) -> None:
    """Create a guest `User` row if a cached JWT references a user_id not yet in DB."""
    if not user_id or getattr(db, "is_stub", False):
        return
    existing = await db.scalar(sa.select(User.id).where(User.id == user_id))
    if existing is None:
        db.add(User(id=user_id, role=UserRole.GUEST.value))
        await db.flush()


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


def _otp_http_exception(exc: OtpError) -> HTTPException:
    if isinstance(exc, OtpProviderUnconfiguredError):
        return HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail=str(exc))
    if isinstance(exc, (OtpRateLimitError, OtpTooManyAttemptsError)):
        return HTTPException(status_code=status.HTTP_429_TOO_MANY_REQUESTS, detail=str(exc))
    if isinstance(exc, (OtpExpiredError, OtpInvalidError)):
        return HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc))
    return HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc))


@router.post("/guest", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
async def create_guest_session(
    payload: GuestAuthRequest,
    request: Request,
    db: DbSession,
) -> TokenResponse:
    """Create an anonymous guest session token for citizen reporting."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    user_id = str(uuid4())
    user = User(
        id=user_id,
        role=UserRole.GUEST.value,
        khmer_name=payload.khmer_name,
        english_name=payload.english_name,
        home_province_code=payload.home_province_code,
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
        province_code=payload.home_province_code,
    )
    return TokenResponse(
        access_token=token,
        refresh_token=raw_refresh,
        role=UserRole.GUEST,
        user_id=user_id,
    )


def get_otp_rate_limiter(request: Request) -> object:
    """Dependency returning the OTP rate limiter."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    return get_rate_limiter_for_settings(settings)


@router.post("/phone/request-otp")
async def request_phone_otp(
    payload: PhoneOtpRequest,
    request: Request,
    otp_provider: Annotated[OtpProvider, Depends(get_otp_provider)],
    otp_limiter: Annotated[object, Depends(get_otp_rate_limiter)],
) -> dict[str, str]:
    """Initiate phone OTP challenge via configured OtpProvider."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    phone_hash = hashlib.sha256(payload.phone_number.strip().encode("utf-8")).hexdigest()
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

    masked = f"***{payload.phone_number[-4:]}"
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

    trimmed_phone = payload.phone_number.strip()
    phone_hash = hashlib.sha256(trimmed_phone.encode("utf-8")).hexdigest()
    masked_phone = f"***{trimmed_phone[-4:]}"

    existing_user = await db.scalar(sa.select(User).where(User.phone_hash == phone_hash))
    if existing_user is not None:
        existing_user.role = UserRole.CITIZEN.value
        existing_user.khmer_name = payload.khmer_name
        existing_user.english_name = payload.english_name
        existing_user.masked_phone = masked_phone
        if payload.home_province_code is not None:
            existing_user.home_province_code = payload.home_province_code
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
            if payload.home_province_code is not None:
                guest_user.home_province_code = payload.home_province_code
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
                home_province_code=payload.home_province_code,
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
            home_province_code=payload.home_province_code,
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
        role=UserRole.CITIZEN,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
    )
    return TokenResponse(
        access_token=token,
        refresh_token=raw_refresh,
        role=UserRole.CITIZEN,
        user_id=user_id,
    )


@router.post("/authority/login", response_model=TokenResponse)
async def authority_login(
    payload: AuthorityLoginRequest,
    request: Request,
    db: DbSession,
) -> TokenResponse:
    """Authenticate an Agency Staff or Ministry Admin user (email, password, optional TOTP)."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    normalized_email = payload.email.strip().lower()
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
    return TokenResponse(
        access_token=token,
        refresh_token=raw_refresh,
        role=role_enum,
        user_id=user.id,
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
    return TokenResponse(
        access_token=access_token,
        refresh_token=new_raw,
        role=role_enum,
        user_id=user.id,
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
