"""Baseline schema matching pre-Alembic ORM models.

Revision ID: 0001_baseline
Revises:
Create Date: 2026-12-01 23:50:00.000000
"""

from __future__ import annotations

import sqlalchemy as sa
from geoalchemy2 import Geometry

from alembic import op

revision = "0001_baseline"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    bind = op.get_bind()
    if bind.dialect.name == "postgresql":
        op.execute("CREATE EXTENSION IF NOT EXISTS postgis")

    op.create_table(
        "provinces",
        sa.Column("code", sa.String(length=40), nullable=False),
        sa.Column("khmer_name", sa.String(length=120), nullable=False),
        sa.Column("english_name", sa.String(length=120), nullable=False),
        sa.Column("center_lat", sa.Float(), nullable=False),
        sa.Column("center_lng", sa.Float(), nullable=False),
        sa.Column("default_zoom", sa.Float(), nullable=False),
        sa.Column("is_capital", sa.Boolean(), nullable=False),
        sa.PrimaryKeyConstraint("code", name=op.f("pk_provinces")),
    )

    op.create_table(
        "agencies",
        sa.Column("code", sa.String(length=40), nullable=False),
        sa.Column("khmer_name", sa.String(length=200), nullable=False),
        sa.Column("english_name", sa.String(length=200), nullable=False),
        sa.Column("hotline", sa.String(length=32), nullable=True),
        sa.Column("province_code", sa.String(length=40), nullable=True),
        sa.Column("category_scope", sa.String(length=80), nullable=False),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["province_code"],
            ["provinces.code"],
            name=op.f("fk_agencies_province_code_provinces"),
            ondelete="SET NULL",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_agencies")),
    )
    op.create_index(op.f("ix_agencies_code"), "agencies", ["code"], unique=True)
    op.create_index(op.f("ix_agencies_province_code"), "agencies", ["province_code"], unique=False)

    op.create_table(
        "users",
        sa.Column("role", sa.String(length=32), nullable=False),
        sa.Column("khmer_name", sa.String(length=120), nullable=False),
        sa.Column("english_name", sa.String(length=120), nullable=False),
        sa.Column("phone_hash", sa.String(length=128), nullable=True),
        sa.Column("masked_phone", sa.String(length=32), nullable=True),
        sa.Column("home_province_code", sa.String(length=40), nullable=True),
        sa.Column("khmer_home_area", sa.String(length=200), nullable=False),
        sa.Column("english_home_area", sa.String(length=200), nullable=False),
        sa.Column("agency_id", sa.String(length=36), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["agency_id"],
            ["agencies.id"],
            name=op.f("fk_users_agency_id_agencies"),
            ondelete="SET NULL",
        ),
        sa.ForeignKeyConstraint(
            ["home_province_code"],
            ["provinces.code"],
            name=op.f("fk_users_home_province_code_provinces"),
            ondelete="SET NULL",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_users")),
    )
    op.create_index(op.f("ix_users_agency_id"), "users", ["agency_id"], unique=False)
    op.create_index(op.f("ix_users_phone_hash"), "users", ["phone_hash"], unique=True)
    op.create_index(op.f("ix_users_role"), "users", ["role"], unique=False)

    geom_type = sa.Text().with_variant(
        Geometry("POINT", srid=4326, spatial_index=False),
        "postgresql",
    )
    op.create_table(
        "reports",
        sa.Column("id", sa.String(length=32), nullable=False),
        sa.Column("category", sa.String(length=32), nullable=False),
        sa.Column("khmer_title", sa.String(length=240), nullable=False),
        sa.Column("english_title", sa.String(length=240), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("khmer_location", sa.String(length=240), nullable=False),
        sa.Column("english_location", sa.String(length=240), nullable=False),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("geom", geom_type, nullable=True),
        sa.Column("province_code", sa.String(length=40), nullable=False),
        sa.Column("khmer_province", sa.String(length=120), nullable=False),
        sa.Column("english_province", sa.String(length=120), nullable=False),
        sa.Column("road_class", sa.String(length=32), nullable=False),
        sa.Column("severity", sa.Integer(), nullable=False),
        sa.Column("affected_citizens", sa.Integer(), nullable=False),
        sa.Column("priority_raw", sa.Float(), nullable=False),
        sa.Column("priority_level", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False),
        sa.Column("agency_id", sa.String(length=36), nullable=True),
        sa.Column("khmer_agency", sa.String(length=200), nullable=False),
        sa.Column("english_agency", sa.String(length=200), nullable=False),
        sa.Column("reporter_user_id", sa.String(length=36), nullable=True),
        sa.Column("is_anonymous", sa.Boolean(), nullable=False),
        sa.Column("exif_stripped", sa.Boolean(), nullable=False),
        sa.Column("location_verification_tier", sa.String(length=40), nullable=True),
        sa.Column("crew_code", sa.String(length=32), nullable=True),
        sa.Column("voice_transcript", sa.Text(), nullable=True),
        sa.Column("citizen_rating", sa.Integer(), nullable=True),
        sa.Column("resolved_after_object_key", sa.String(length=255), nullable=True),
        sa.Column("before_date_label", sa.String(length=64), nullable=False),
        sa.Column("after_date_label", sa.String(length=64), nullable=False),
        sa.Column("fixed_duration_khmer", sa.String(length=120), nullable=False),
        sa.Column("fixed_duration_english", sa.String(length=120), nullable=False),
        sa.Column("resolved_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["agency_id"],
            ["agencies.id"],
            name=op.f("fk_reports_agency_id_agencies"),
            ondelete="SET NULL",
        ),
        sa.ForeignKeyConstraint(
            ["province_code"],
            ["provinces.code"],
            name=op.f("fk_reports_province_code_provinces"),
            ondelete="RESTRICT",
        ),
        sa.ForeignKeyConstraint(
            ["reporter_user_id"],
            ["users.id"],
            name=op.f("fk_reports_reporter_user_id_users"),
            ondelete="SET NULL",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_reports")),
    )
    op.create_index(op.f("ix_reports_agency_id"), "reports", ["agency_id"], unique=False)
    op.create_index(op.f("ix_reports_category"), "reports", ["category"], unique=False)
    op.create_index(op.f("ix_reports_lat"), "reports", ["lat"], unique=False)
    op.create_index(op.f("ix_reports_lng"), "reports", ["lng"], unique=False)
    op.create_index(op.f("ix_reports_priority_level"), "reports", ["priority_level"], unique=False)
    op.create_index(op.f("ix_reports_priority_raw"), "reports", ["priority_raw"], unique=False)
    op.create_index(op.f("ix_reports_province_code"), "reports", ["province_code"], unique=False)
    op.create_index(
        op.f("ix_reports_reporter_user_id"), "reports", ["reporter_user_id"], unique=False
    )
    op.create_index(op.f("ix_reports_status"), "reports", ["status"], unique=False)

    op.create_table(
        "report_photos",
        sa.Column("report_id", sa.String(length=32), nullable=False),
        sa.Column("object_key", sa.Text(), nullable=False),
        sa.Column("photo_sha256", sa.String(length=64), nullable=True),
        sa.Column("is_after_proof", sa.Boolean(), nullable=False),
        sa.Column("exif_stripped", sa.Boolean(), nullable=False),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["report_id"],
            ["reports.id"],
            name=op.f("fk_report_photos_report_id_reports"),
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_report_photos")),
    )
    op.create_index(
        op.f("ix_report_photos_photo_sha256"), "report_photos", ["photo_sha256"], unique=False
    )
    op.create_index(
        op.f("ix_report_photos_report_id"), "report_photos", ["report_id"], unique=False
    )

    op.create_table(
        "report_comments",
        sa.Column("report_id", sa.String(length=32), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=True),
        sa.Column("text", sa.Text(), nullable=False),
        sa.Column("is_original_reporter", sa.Boolean(), nullable=False),
        sa.Column("is_anonymous", sa.Boolean(), nullable=False),
        sa.Column("author_name", sa.String(length=120), nullable=True),
        sa.Column("severity", sa.Integer(), nullable=True),
        sa.Column("voice_transcript", sa.Text(), nullable=True),
        sa.Column("verification_tier", sa.String(length=32), nullable=True),
        sa.Column("remote_area_khmer", sa.String(length=200), nullable=True),
        sa.Column("remote_area_english", sa.String(length=200), nullable=True),
        sa.Column("support_reason_category", sa.String(length=40), nullable=True),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["report_id"],
            ["reports.id"],
            name=op.f("fk_report_comments_report_id_reports"),
            ondelete="CASCADE",
        ),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["users.id"],
            name=op.f("fk_report_comments_user_id_users"),
            ondelete="SET NULL",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_report_comments")),
    )
    op.create_index(
        op.f("ix_report_comments_report_id"), "report_comments", ["report_id"], unique=False
    )
    op.create_index(
        op.f("ix_report_comments_user_id"), "report_comments", ["user_id"], unique=False
    )

    op.create_table(
        "report_supports",
        sa.Column("report_id", sa.String(length=32), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("verification_tier", sa.String(length=32), nullable=False),
        sa.Column("distance_meters", sa.Integer(), nullable=True),
        sa.Column("remote_area_khmer", sa.String(length=200), nullable=True),
        sa.Column("remote_area_english", sa.String(length=200), nullable=True),
        sa.Column("support_reason_category", sa.String(length=40), nullable=True),
        sa.Column("support_reason_note", sa.Text(), nullable=True),
        sa.Column("integrity_risk_level", sa.String(length=16), nullable=False),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["report_id"],
            ["reports.id"],
            name=op.f("fk_report_supports_report_id_reports"),
            ondelete="CASCADE",
        ),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["users.id"],
            name=op.f("fk_report_supports_user_id_users"),
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_report_supports")),
        sa.UniqueConstraint("report_id", "user_id", name="uq_report_supports_report_user"),
    )
    op.create_index(
        op.f("ix_report_supports_report_id"), "report_supports", ["report_id"], unique=False
    )
    op.create_index(
        op.f("ix_report_supports_user_id"), "report_supports", ["user_id"], unique=False
    )

    op.create_table(
        "report_timeline_entries",
        sa.Column("report_id", sa.String(length=32), nullable=False),
        sa.Column("stage", sa.String(length=32), nullable=False),
        sa.Column("khmer_title", sa.String(length=200), nullable=False),
        sa.Column("english_title", sa.String(length=200), nullable=False),
        sa.Column("khmer_subtitle", sa.String(length=240), nullable=False),
        sa.Column("english_subtitle", sa.String(length=240), nullable=False),
        sa.Column("complete", sa.Boolean(), nullable=False),
        sa.Column("timestamp", sa.DateTime(timezone=True), nullable=False),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.ForeignKeyConstraint(
            ["report_id"],
            ["reports.id"],
            name=op.f("fk_report_timeline_entries_report_id_reports"),
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_report_timeline_entries")),
    )
    op.create_index(
        op.f("ix_report_timeline_entries_report_id"),
        "report_timeline_entries",
        ["report_id"],
        unique=False,
    )

    op.create_table(
        "alerts",
        sa.Column("user_id", sa.String(length=36), nullable=True),
        sa.Column("report_id", sa.String(length=32), nullable=False),
        sa.Column("khmer_title", sa.String(length=240), nullable=False),
        sa.Column("english_title", sa.String(length=240), nullable=False),
        sa.Column("khmer_subtitle", sa.String(length=300), nullable=False),
        sa.Column("english_subtitle", sa.String(length=300), nullable=False),
        sa.Column("is_read", sa.Boolean(), nullable=False),
        sa.Column("is_deleted", sa.Boolean(), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["report_id"],
            ["reports.id"],
            name=op.f("fk_alerts_report_id_reports"),
            ondelete="CASCADE",
        ),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["users.id"],
            name=op.f("fk_alerts_user_id_users"),
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_alerts")),
    )
    op.create_index(op.f("ix_alerts_is_deleted"), "alerts", ["is_deleted"], unique=False)
    op.create_index(op.f("ix_alerts_is_read"), "alerts", ["is_read"], unique=False)
    op.create_index(op.f("ix_alerts_report_id"), "alerts", ["report_id"], unique=False)
    op.create_index(op.f("ix_alerts_user_id"), "alerts", ["user_id"], unique=False)

    op.create_table(
        "audit_logs",
        sa.Column("actor_user_id", sa.String(length=36), nullable=True),
        sa.Column("actor_role", sa.String(length=32), nullable=False),
        sa.Column("action", sa.String(length=80), nullable=False),
        sa.Column("target_type", sa.String(length=64), nullable=False),
        sa.Column("target_id", sa.String(length=64), nullable=False),
        sa.Column("details_json", sa.Text(), nullable=False),
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_audit_logs")),
    )
    op.create_index(op.f("ix_audit_logs_action"), "audit_logs", ["action"], unique=False)
    op.create_index(
        op.f("ix_audit_logs_actor_user_id"), "audit_logs", ["actor_user_id"], unique=False
    )
    op.create_index(op.f("ix_audit_logs_target_id"), "audit_logs", ["target_id"], unique=False)


def downgrade() -> None:
    op.drop_table("audit_logs")
    op.drop_table("alerts")
    op.drop_table("report_timeline_entries")
    op.drop_table("report_supports")
    op.drop_table("report_comments")
    op.drop_table("report_photos")
    op.drop_table("reports")
    op.drop_table("users")
    op.drop_table("agencies")
    op.drop_table("provinces")
