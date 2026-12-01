"""Add storage_key, content_type, and size_bytes columns to report_photos.

Revision ID: 0003_photo_storage_key
Revises: 0002_constraints_indexes
Create Date: 2026-12-02 00:35:00.000000
"""

from __future__ import annotations

import sqlalchemy as sa

from alembic import op

revision = "0003_photo_storage_key"
down_revision = "0002_constraints_indexes"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("report_photos") as batch_op:
        batch_op.add_column(sa.Column("storage_key", sa.Text(), nullable=True))
        batch_op.add_column(sa.Column("content_type", sa.String(length=64), nullable=True))
        batch_op.add_column(sa.Column("size_bytes", sa.Integer(), nullable=True))

    op.create_index(
        op.f("ix_report_photos_storage_key"),
        "report_photos",
        ["storage_key"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index(op.f("ix_report_photos_storage_key"), table_name="report_photos")

    with op.batch_alter_table("report_photos") as batch_op:
        batch_op.drop_column("size_bytes")
        batch_op.drop_column("content_type")
        batch_op.drop_column("storage_key")
