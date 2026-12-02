"""CLI to bootstrap or update an authority (`ministry_admin` or `agency_staff`) user.

Usage:
    python -m scripts.create_admin_user \\
        --email admin@srolanhcity.gov.kh \\
        --password 'strong-passphrase'
"""

from __future__ import annotations

import argparse
import asyncio
import os
import sys
from uuid import uuid4

import sqlalchemy as sa
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.passwords import hash_password
from app.db.models.agency import Agency, Province
from app.db.models.user import User
from app.db.seeds import seed_reference_data
from app.db.session import get_session_factory


async def upsert_authority_user(
    session: AsyncSession,
    *,
    email: str,
    password: str,
    role: str = "ministry_admin",
    english_name: str = "Ministry Admin",
    khmer_name: str = "អ្នកគ្រប់គ្រងក្រសួង",
    province_code: str | None = None,
    agency_code: str | None = None,
    update_if_exists: bool = False,
) -> tuple[User, bool]:
    """Create or optionally update an authority account; returns `(user, created)`."""
    normalized_email = email.strip().lower()
    if "@" not in normalized_email:
        raise ValueError("Valid email address is required.")
    if len(password) < 10:
        raise ValueError("Password must be at least 10 characters.")
    if role not in {"ministry_admin", "agency_staff"}:
        raise ValueError("Role must be 'ministry_admin' or 'agency_staff'.")

    if province_code:
        prov = await session.scalar(sa.select(Province.code).where(Province.code == province_code))
        if prov is None:
            raise ValueError(f"Unknown province_code: {province_code}")

    agency_id: str | None = None
    if agency_code:
        agency_id = await session.scalar(
            sa.select(Agency.id).where(Agency.code == agency_code.strip())
        )
        if agency_id is None:
            raise ValueError(f"Unknown agency_code: {agency_code}")

    existing = await session.scalar(sa.select(User).where(User.email == normalized_email))
    if existing is not None:
        if not update_if_exists:
            return existing, False
        existing.role = role
        existing.password_hash = hash_password(password)
        existing.english_name = english_name.strip()
        existing.khmer_name = khmer_name.strip()
        existing.home_province_code = province_code
        existing.agency_id = agency_id
        existing.is_active = True
        await session.commit()
        return existing, False

    user = User(
        id=str(uuid4()),
        role=role,
        email=normalized_email,
        password_hash=hash_password(password),
        khmer_name=khmer_name.strip(),
        english_name=english_name.strip(),
        home_province_code=province_code,
        agency_id=agency_id,
        is_active=True,
    )
    session.add(user)
    await session.commit()
    return user, True


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Create or update a SrolanhCity authority user.")
    parser.add_argument("--email", required=True, help="Authority account email address.")
    parser.add_argument(
        "--password",
        default=None,
        help="Account password (min 10 chars). Defaults to ADMIN_PASSWORD env var.",
    )
    parser.add_argument(
        "--role",
        default="ministry_admin",
        choices=["ministry_admin", "agency_staff"],
    )
    parser.add_argument("--english-name", default="Ministry Admin")
    parser.add_argument("--khmer-name", default="អ្នកគ្រប់គ្រងក្រសួង")
    parser.add_argument("--province-code", default=None)
    parser.add_argument("--agency-code", default=None)
    parser.add_argument("--update-if-exists", action="store_true")
    return parser


async def _run(args: argparse.Namespace) -> int:
    password = args.password or os.environ.get("ADMIN_PASSWORD", "")
    if not password:
        print("Error: --password or ADMIN_PASSWORD env var is required.", file=sys.stderr)
        return 1

    factory = get_session_factory()
    async with factory() as session:
        await seed_reference_data(session)
        user, created = await upsert_authority_user(
            session,
            email=args.email,
            password=password,
            role=args.role,
            english_name=args.english_name,
            khmer_name=args.khmer_name,
            province_code=args.province_code,
            agency_code=args.agency_code,
            update_if_exists=args.update_if_exists,
        )
        action = (
            "Created" if created else ("Updated" if args.update_if_exists else "Exists (skipped)")
        )
        print(f"{action}: id={user.id} email={user.email} role={user.role}")
    return 0


def main() -> None:
    parser = _build_parser()
    args = parser.parse_args()
    raise SystemExit(asyncio.run(_run(args)))


if __name__ == "__main__":
    main()
