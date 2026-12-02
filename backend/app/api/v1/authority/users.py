from __future__ import annotations

import json
from datetime import UTC, datetime
from typing import Annotated
from urllib.parse import quote
from uuid import uuid4

import sqlalchemy as sa
from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import TokenClaims, UserRole, require_roles
from app.core.logging import security_event
from app.core.passwords import generate_totp_secret, hash_password, verify_totp
from app.db.models.agency import Agency, Province
from app.db.models.audit import AuditLog
from app.db.models.user import RefreshToken, User
from app.db.session import get_db
from app.schemas.authority import (
    AuthorityUserCreateRequest,
    AuthorityUserOut,
    AuthorityUserUpdateRequest,
    TotpConfirmRequest,
    TotpSetupResponse,
)

router = APIRouter(tags=["Authority Users & Security"])

_ADMIN_GUARD = require_roles(UserRole.MINISTRY_ADMIN)
_STAFF_GUARD = require_roles(UserRole.AGENCY_STAFF, UserRole.MINISTRY_ADMIN)
_AUTHORITY_ROLES = (UserRole.AGENCY_STAFF.value, UserRole.MINISTRY_ADMIN.value)

DbSession = Annotated[AsyncSession, Depends(get_db)]
AdminUser = Annotated[TokenClaims, Depends(_ADMIN_GUARD)]
StaffUser = Annotated[TokenClaims, Depends(_STAFF_GUARD)]


def _to_authority_user_out(user: User, agency_code: str | None) -> AuthorityUserOut:
    return AuthorityUserOut(
        id=user.id,
        email=user.email,
        role=user.role,
        khmer_name=user.khmer_name,
        english_name=user.english_name,
        province_code=user.home_province_code,
        agency_code=agency_code,
        is_active=user.is_active,
        totp_enabled=user.totp_enabled,
        created_at=user.created_at,
    )


async def _validate_province(db: AsyncSession, province_code: str) -> None:
    exists = await db.scalar(sa.select(Province.code).where(Province.code == province_code))
    if exists is None:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail=f"Unknown province_code: {province_code}",
        )


async def _resolve_agency(db: AsyncSession, agency_code: str) -> Agency:
    agency = await db.scalar(sa.select(Agency).where(Agency.code == agency_code.strip()))
    if agency is None:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail=f"Unknown agency_code: {agency_code}",
        )
    return agency


@router.get("/authority/users", response_model=list[AuthorityUserOut])
async def list_authority_users(
    db: DbSession,
    _admin: AdminUser,
) -> list[AuthorityUserOut]:
    """List all `agency_staff` and `ministry_admin` accounts."""
    stmt = (
        sa.select(User, Agency.code)
        .outerjoin(Agency, User.agency_id == Agency.id)
        .where(User.role.in_(_AUTHORITY_ROLES))
        .order_by(User.created_at.desc())
    )
    rows = (await db.execute(stmt)).all()
    return [_to_authority_user_out(user, agency_code) for user, agency_code in rows]


@router.post(
    "/authority/users",
    response_model=AuthorityUserOut,
    status_code=status.HTTP_201_CREATED,
)
async def create_authority_user(
    payload: AuthorityUserCreateRequest,
    db: DbSession,
    admin: AdminUser,
) -> AuthorityUserOut:
    """Create a new `agency_staff` or `ministry_admin` account (Ministry Admin only)."""
    existing_id = await db.scalar(sa.select(User.id).where(User.email == payload.email))
    if existing_id is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists.",
        )

    if payload.province_code:
        await _validate_province(db, payload.province_code)

    agency: Agency | None = None
    if payload.agency_code:
        agency = await _resolve_agency(db, payload.agency_code)

    user = User(
        id=str(uuid4()),
        role=payload.role,
        email=payload.email,
        password_hash=hash_password(payload.password),
        khmer_name=payload.khmer_name.strip(),
        english_name=payload.english_name.strip(),
        home_province_code=payload.province_code,
        agency_id=agency.id if agency else None,
        is_active=True,
    )
    db.add(user)
    db.add(
        AuditLog(
            actor_user_id=admin.sub,
            actor_role=admin.role.value,
            action="create_authority_user",
            target_type="user",
            target_id=user.id,
            details_json=json.dumps(
                {
                    "email": user.email,
                    "role": user.role,
                    "province_code": user.home_province_code,
                    "agency_code": agency.code if agency else None,
                }
            ),
        )
    )
    await db.commit()
    await db.refresh(user)
    return _to_authority_user_out(user, agency.code if agency else None)


@router.patch("/authority/users/{user_id}", response_model=AuthorityUserOut)
async def update_authority_user(
    user_id: str,
    payload: AuthorityUserUpdateRequest,
    request: Request,
    db: DbSession,
    admin: AdminUser,
) -> AuthorityUserOut:
    """Update an authority user's role, scope, password, or active status."""
    user = await db.scalar(
        sa.select(User).where(User.id == user_id, User.role.in_(_AUTHORITY_ROLES))
    )
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Authority user not found.",
        )

    if payload.role is not None:
        user.role = payload.role
    if payload.khmer_name is not None:
        user.khmer_name = payload.khmer_name.strip()
    if payload.english_name is not None:
        user.english_name = payload.english_name.strip()

    if payload.clear_province:
        user.home_province_code = None
    elif payload.province_code is not None:
        await _validate_province(db, payload.province_code)
        user.home_province_code = payload.province_code

    agency_code: str | None = None
    if payload.clear_agency:
        user.agency_id = None
    elif payload.agency_code is not None:
        agency = await _resolve_agency(db, payload.agency_code)
        user.agency_id = agency.id
        agency_code = agency.code
    elif user.agency_id is not None:
        agency_code = await db.scalar(sa.select(Agency.code).where(Agency.id == user.agency_id))

    revoke_tokens = False
    if payload.is_active is not None:
        user.is_active = payload.is_active
        if not payload.is_active:
            revoke_tokens = True
            security_event(
                "authority_user_disabled",
                path=request.url.path,
                user_id=admin.sub,
                target_user_id=user.id,
            )

    if payload.password is not None:
        user.password_hash = hash_password(payload.password)
        revoke_tokens = True

    if revoke_tokens:
        now = datetime.now(UTC)
        await db.execute(
            sa.update(RefreshToken)
            .where(RefreshToken.user_id == user.id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )

    db.add(
        AuditLog(
            actor_user_id=admin.sub,
            actor_role=admin.role.value,
            action="update_authority_user",
            target_type="user",
            target_id=user.id,
            details_json=json.dumps(
                {
                    "role": user.role,
                    "is_active": user.is_active,
                    "province_code": user.home_province_code,
                    "agency_code": agency_code,
                    "revoked_tokens": revoke_tokens,
                }
            ),
        )
    )
    await db.commit()
    await db.refresh(user)
    return _to_authority_user_out(user, agency_code)


@router.post("/auth/authority/totp/setup", response_model=TotpSetupResponse)
async def setup_authority_totp(
    db: DbSession,
    staff: StaffUser,
) -> TotpSetupResponse:
    """Generate a new TOTP secret and provisioning URI for the signed-in authority user."""
    user = await db.scalar(sa.select(User).where(User.id == staff.sub))
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Authority user not found.",
        )

    secret = generate_totp_secret()
    user.totp_secret = secret
    user.totp_enabled = False
    await db.commit()

    label = user.email or user.id
    otpauth_uri = (
        f"otpauth://totp/SrolanhCity:{quote(label, safe='')}?secret={secret}&issuer=SrolanhCity"
    )
    return TotpSetupResponse(secret=secret, otpauth_uri=otpauth_uri, totp_enabled=False)


@router.post("/auth/authority/totp/confirm")
async def confirm_authority_totp(
    payload: TotpConfirmRequest,
    db: DbSession,
    staff: StaffUser,
) -> dict[str, object]:
    """Verify a TOTP code and enable 2FA on the signed-in authority user."""
    user = await db.scalar(sa.select(User).where(User.id == staff.sub))
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Authority user not found.",
        )
    if not user.totp_secret:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="TOTP setup has not been initiated.",
        )
    if not verify_totp(user.totp_secret, payload.totp_code):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid TOTP verification code.",
        )

    user.totp_enabled = True
    db.add(
        AuditLog(
            actor_user_id=staff.sub,
            actor_role=staff.role.value,
            action="enable_totp",
            target_type="user",
            target_id=user.id,
            details_json=json.dumps({"totp_enabled": True}),
        )
    )
    await db.commit()
    return {"status": "totp_enabled", "totp_enabled": True}
