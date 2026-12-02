from __future__ import annotations

from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field, field_validator

from app.schemas.report import ReportResponse


class StaffQueueResponse(BaseModel):
    """Ministry / Provincial agency dispatch queue (`staff_console_page.dart`)."""

    pending_count: int = 0
    critical_p5_count: int = 0
    resolved_count: int = 0
    items: list[ReportResponse] = Field(default_factory=list)


class DispatchCrewRequest(BaseModel):
    """`POST /api/v1/authority/reports/{report_id}/dispatch` request."""

    crew_code: str = Field(default="B-07", min_length=1, max_length=32)
    note: str | None = None


class ResolveWithProofRequest(BaseModel):
    """`POST /api/v1/authority/reports/{report_id}/resolve` request."""

    after_photo_object_key: str | None = None
    after_photo_base64: str | None = None
    crew_code: str | None = None
    fixed_duration_khmer: str = "ជួសជុលរួចរាល់"
    fixed_duration_english: str = "Fixed & verified"
    resolution_note: str | None = None


class AuthorityKpisOut(BaseModel):
    """Ministry SLA & MTTR analytics KPIs (`AnalyticsService`)."""

    total_reports: int = 0
    open_reports: int = 0
    critical_p5_count: int = 0
    resolved_count: int = 0
    avg_mttr_hours: float | None = None
    sla_breach_count: int = 0
    by_province: dict[str, int] = Field(default_factory=dict)
    by_agency: dict[str, int] = Field(default_factory=dict)


class HeatmapFeatureProperties(BaseModel):
    """GeoJSON Feature properties for Ministry spatial heatmap overlays."""

    province_code: str
    english_province: str
    report_count: int
    critical_p5_count: int
    avg_priority_raw: float


class HeatmapFeature(BaseModel):
    """GeoJSON Point Feature."""

    type: Literal["Feature"] = "Feature"
    geometry: dict[str, Any]
    properties: HeatmapFeatureProperties


class ProvinceHeatmapFeatureCollection(BaseModel):
    """GeoJSON FeatureCollection returned by `GET /api/v1/authority/analytics/heatmap`."""

    type: Literal["FeatureCollection"] = "FeatureCollection"
    features: list[HeatmapFeature] = Field(default_factory=list)


class AuthorityUserCreateRequest(BaseModel):
    """Admin-only request to provision an `agency_staff` or `ministry_admin` account."""

    email: str = Field(min_length=5, max_length=255)
    password: str = Field(min_length=10, max_length=256)
    role: Literal["agency_staff", "ministry_admin"] = "agency_staff"
    khmer_name: str = Field(default="មន្ត្រី", min_length=1, max_length=120)
    english_name: str = Field(default="Authority Staff", min_length=1, max_length=120)
    province_code: str | None = None
    agency_code: str | None = None

    @field_validator("email")
    @classmethod
    def validate_email(cls, value: str) -> str:
        cleaned = value.strip().lower()
        if "@" not in cleaned or len(cleaned) < 5:
            raise ValueError("Valid email address is required.")
        return cleaned


class AuthorityUserUpdateRequest(BaseModel):
    """Admin-only partial update for an existing authority user."""

    is_active: bool | None = None
    role: Literal["agency_staff", "ministry_admin"] | None = None
    khmer_name: str | None = Field(default=None, min_length=1, max_length=120)
    english_name: str | None = Field(default=None, min_length=1, max_length=120)
    province_code: str | None = None
    clear_province: bool = False
    agency_code: str | None = None
    clear_agency: bool = False
    password: str | None = Field(default=None, min_length=10, max_length=256)


class AuthorityUserOut(BaseModel):
    """Authority user summary returned to Ministry Admins."""

    id: str
    email: str | None = None
    role: str
    khmer_name: str
    english_name: str
    province_code: str | None = None
    agency_code: str | None = None
    is_active: bool
    totp_enabled: bool
    created_at: datetime


class TotpSetupResponse(BaseModel):
    """TOTP provisioning secret & otpauth URI."""

    secret: str
    otpauth_uri: str
    totp_enabled: bool


class TotpConfirmRequest(BaseModel):
    """Confirmation TOTP code to activate 2FA."""

    totp_code: str = Field(min_length=6, max_length=12)
