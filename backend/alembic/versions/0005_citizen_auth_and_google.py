"""Add google_sub column to users table for Google OAuth sign-in.

Revision ID: 0005_citizen_auth_and_google
Revises: 0004_idempotency_and_auth
Create Date: 2026-12-08 10:55:00.000000
"""

from __future__ import annotations

import sqlalchemy as sa

from alembic import op

revision = "0005_citizen_auth_and_google"
down_revision = "0004_idempotency_and_auth"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("users") as batch_op:
        batch_op.add_column(sa.Column("google_sub", sa.String(length=128), nullable=True))
    op.create_index(op.f("ix_users_google_sub"), "users", ["google_sub"], unique=True)


def downgrade() -> None:
    op.drop_index(op.f("ix_users_google_sub"), table_name="users")
    with op.batch_alter_table("users") as batch_op:
        batch_op.drop_column("google_sub")
