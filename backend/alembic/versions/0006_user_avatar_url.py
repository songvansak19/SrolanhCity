"""Add avatar_url column to users table for cross-device profile photos.

Revision ID: 0006_user_avatar_url
Revises: 0005_citizen_auth_and_google
Create Date: 2026-12-09 00:18:00.000000
"""

from __future__ import annotations

import sqlalchemy as sa

from alembic import op

revision = "0006_user_avatar_url"
down_revision = "0005_citizen_auth_and_google"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("users") as batch_op:
        batch_op.add_column(sa.Column("avatar_url", sa.Text(), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("users") as batch_op:
        batch_op.drop_column("avatar_url")
