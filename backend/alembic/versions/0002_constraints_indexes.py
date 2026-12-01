"""Add CHECK constraints, composite indexes, and PostGIS GiST index + backfill.

Revision ID: 0002_constraints_indexes
Revises: 0001_baseline
Create Date: 2026-12-01 23:52:00.000000
"""

from __future__ import annotations

from alembic import op
from app.db.base import NAMING_CONVENTION

revision = "0002_constraints_indexes"
down_revision = "0001_baseline"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("reports", naming_convention=NAMING_CONVENTION) as batch_op:
        batch_op.create_check_constraint("severity_range", "severity >= 1 AND severity <= 5")
        batch_op.create_check_constraint(
            "priority_level_range", "priority_level >= 1 AND priority_level <= 5"
        )
        batch_op.create_check_constraint(
            "citizen_rating_range",
            "citizen_rating IS NULL OR (citizen_rating >= 1 AND citizen_rating <= 5)",
        )
        batch_op.create_check_constraint("affected_citizens_min", "affected_citizens >= 1")
        batch_op.create_check_constraint("lat_range", "lat >= -90.0 AND lat <= 90.0")
        batch_op.create_check_constraint("lng_range", "lng >= -180.0 AND lng <= 180.0")
        batch_op.create_check_constraint(
            "status_valid",
            "status IN ('submitted', 'scheduled', 'crewDispatched', 'resolved')",
        )
        batch_op.create_check_constraint(
            "category_valid",
            "category IN ('pothole', 'streetlight', 'drain', 'trash', 'other')",
        )

    with op.batch_alter_table("report_supports", naming_convention=NAMING_CONVENTION) as batch_op:
        batch_op.create_check_constraint(
            "distance_nonneg", "distance_meters IS NULL OR distance_meters >= 0"
        )

    op.create_index(
        "ix_reports_status_created_at", "reports", ["status", "created_at"], unique=False
    )
    op.create_index(
        "ix_reports_province_status", "reports", ["province_code", "status"], unique=False
    )
    op.create_index("ix_reports_category_status", "reports", ["category", "status"], unique=False)
    op.create_index(
        "ix_report_comments_report_created",
        "report_comments",
        ["report_id", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_report_timeline_entries_report_ts",
        "report_timeline_entries",
        ["report_id", "timestamp"],
        unique=False,
    )

    bind = op.get_bind()
    if bind.dialect.name == "postgresql":
        op.execute("CREATE INDEX IF NOT EXISTS ix_reports_geom ON reports USING GIST (geom)")
        op.execute(
            "UPDATE reports SET geom = ST_SetSRID(ST_MakePoint(lng, lat), 4326) WHERE geom IS NULL"
        )


def downgrade() -> None:
    bind = op.get_bind()
    if bind.dialect.name == "postgresql":
        op.execute("DROP INDEX IF EXISTS ix_reports_geom")

    op.drop_index("ix_report_timeline_entries_report_ts", table_name="report_timeline_entries")
    op.drop_index("ix_report_comments_report_created", table_name="report_comments")
    op.drop_index("ix_reports_category_status", table_name="reports")
    op.drop_index("ix_reports_province_status", table_name="reports")
    op.drop_index("ix_reports_status_created_at", table_name="reports")

    with op.batch_alter_table("report_supports", naming_convention=NAMING_CONVENTION) as batch_op:
        batch_op.drop_constraint("distance_nonneg", type_="check")

    with op.batch_alter_table("reports", naming_convention=NAMING_CONVENTION) as batch_op:
        batch_op.drop_constraint("category_valid", type_="check")
        batch_op.drop_constraint("status_valid", type_="check")
        batch_op.drop_constraint("lng_range", type_="check")
        batch_op.drop_constraint("lat_range", type_="check")
        batch_op.drop_constraint("affected_citizens_min", type_="check")
        batch_op.drop_constraint("citizen_rating_range", type_="check")
        batch_op.drop_constraint("priority_level_range", type_="check")
        batch_op.drop_constraint("severity_range", type_="check")
