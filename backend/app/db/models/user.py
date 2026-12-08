from __future__ import annotations

from datetime import datetime

import sqlalchemy as sa
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, TimestampMixin, UUIDPrimaryKeyMixin


class User(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """Citizen (guest or phone-verified) or Ministry / Agency staff user."""

    __tablename__ = "users"

    role: Mapped[str] = mapped_column(sa.String(32), default="guest", nullable=False, index=True)
    khmer_name: Mapped[str] = mapped_column(sa.String(120), default="ភ្ញៀវ", nullable=False)
    english_name: Mapped[str] = mapped_column(sa.String(120), default="Guest", nullable=False)
    phone_hash: Mapped[str | None] = mapped_column(
        sa.String(128), unique=True, nullable=True, index=True
    )
    masked_phone: Mapped[str | None] = mapped_column(sa.String(32), nullable=True)
    email: Mapped[str | None] = mapped_column(
        sa.String(255), unique=True, nullable=True, index=True
    )
    google_sub: Mapped[str | None] = mapped_column(
        sa.String(128), unique=True, nullable=True, index=True
    )
    password_hash: Mapped[str | None] = mapped_column(sa.String(255), nullable=True)
    totp_secret: Mapped[str | None] = mapped_column(sa.String(64), nullable=True)
    totp_enabled: Mapped[bool] = mapped_column(sa.Boolean, default=False, nullable=False)
    home_province_code: Mapped[str | None] = mapped_column(
        sa.String(40),
        sa.ForeignKey("provinces.code", ondelete="SET NULL"),
        nullable=True,
    )
    khmer_home_area: Mapped[str] = mapped_column(sa.String(200), default="", nullable=False)
    english_home_area: Mapped[str] = mapped_column(sa.String(200), default="", nullable=False)
    avatar_url: Mapped[str | None] = mapped_column(sa.Text, nullable=True)
    agency_id: Mapped[str | None] = mapped_column(
        sa.String(36),
        sa.ForeignKey("agencies.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )
    is_active: Mapped[bool] = mapped_column(sa.Boolean, default=True, nullable=False)


class RefreshToken(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """Rotating refresh token family for session renewal and reuse revocation."""

    __tablename__ = "refresh_tokens"

    user_id: Mapped[str] = mapped_column(
        sa.String(36),
        sa.ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    family_id: Mapped[str] = mapped_column(sa.String(36), nullable=False, index=True)
    token_hash: Mapped[str] = mapped_column(sa.String(128), unique=True, nullable=False, index=True)
    expires_at: Mapped[datetime] = mapped_column(sa.DateTime(timezone=True), nullable=False)
    revoked_at: Mapped[datetime | None] = mapped_column(sa.DateTime(timezone=True), nullable=True)
    replaced_by_id: Mapped[str | None] = mapped_column(sa.String(36), nullable=True)
