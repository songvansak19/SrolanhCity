from __future__ import annotations

import warnings
from functools import lru_cache
from typing import Literal

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_PLACEHOLDER_SECRETS = frozenset(
    {"", "change-me-in-production-use-32-plus-chars", "secret", "changeme"}
)


class Settings(BaseSettings):
    """Application settings loaded from environment variables or `.env`."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "SrolanhCity API"
    app_env: Literal["development", "staging", "production", "test"] = "development"
    debug: bool = False
    api_v1_prefix: str = "/api/v1"

    @field_validator("debug", mode="before")
    @classmethod
    def coerce_debug_bool(cls, value: object) -> object:
        if isinstance(value, str):
            lowered = value.strip().lower()
            if lowered in {"release", "prod", "production", "0", "false", "no", "off"}:
                return False
            if lowered in {"debug", "dev", "development", "1", "true", "yes", "on"}:
                return True
        return value

    # PostgreSQL 16 / PostGIS 3.4
    database_url: str = "postgresql+asyncpg://srolanhcity:srolanhcity@localhost:5432/srolanhcity"

    # Redis 7 (empty = unconfigured; set REDIS_URL in docker-compose / Render / Upstash)
    redis_url: str = ""
    redis_fail_closed: bool = True
    analytics_cache_ttl_seconds: int = 60
    rate_limit_guest_reports_per_hour: int = 10
    rate_limit_citizen_reports_per_hour: int = 30
    rate_limit_authority_reports_per_hour: int = 120
    rate_limit_guest_ai_per_min: int = 15
    rate_limit_citizen_ai_per_min: int = 30
    rate_limit_authority_ai_per_min: int = 120
    rate_limit_otp_per_10min: int = 5
    rate_limit_auth_per_10min: int = 15
    ws_require_auth: bool = False
    ws_heartbeat_seconds: int = 30

    # MinIO / Cloudflare R2 (S3-compatible)
    s3_endpoint_url: str = "http://localhost:9000"
    s3_access_key: str = "minioadmin"
    s3_secret_key: str = "minioadmin"
    s3_bucket_name: str = "srolanhcity-media"
    s3_region: str = "auto"

    # Gemini AI Proxy (kept server-side only)
    gemini_api_key: str = ""
    gemini_model: str = "gemini-3.5-flash-lite"
    gemini_audio_model: str = ""
    gemini_fallback_models: str = ""

    # Auth (PyJWT, Refresh Tokens, OTP & Authority)
    jwt_secret_key: str = "change-me-in-production-use-32-plus-chars"
    jwt_algorithm: str = "HS256"
    jwt_access_token_expire_minutes: int = 1440
    jwt_refresh_token_expire_days: int = 30
    authority_require_totp: bool = False
    otp_provider: Literal["dev", "twilio"] = "dev"
    otp_expire_seconds: int = 300
    otp_max_attempts: int = 5
    otp_resend_cooldown_seconds: int = 60
    twilio_account_sid: str = ""
    twilio_auth_token: str = ""
    twilio_verify_service_sid: str = ""
    google_client_id: str = ""
    google_client_secret: str = ""
    google_redirect_uri: str = ""

    # CORS — includes live GitHub Pages PWA origin + local dev servers
    cors_origins: list[str] = Field(
        default_factory=lambda: [
            "https://songvansak19.github.io",
            "http://localhost:3000",
            "http://localhost:8080",
            "http://127.0.0.1:8080",
        ]
    )
    cors_origin_regex: str = r"^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2)(:\d+)?$"

    # Anti-spoof & offline safety
    integrity_mode: Literal["development", "strict"] = "development"
    offline_stub_db: bool = False

    # Request limits, migrations, storage & observability
    max_request_body_bytes: int = 16 * 1024 * 1024  # 16 MiB (10 MiB photo ~ 13.4 MiB base64)
    max_photo_bytes: int = 10 * 1024 * 1024
    run_migrations_on_start: bool = False
    seed_demo_reports: bool = True
    photo_legacy_inline: bool = True
    s3_presign_ttl_seconds: int = 900
    viewport_max_pins: int = 2000
    log_json: bool = False

    @model_validator(mode="after")
    def validate_for_environment(self) -> Settings:
        """Fail fast on unsafe configuration when running in staging or production."""
        if self.app_env in {"staging", "production"}:
            errors: list[str] = []
            secret = self.jwt_secret_key.strip()
            if secret in _PLACEHOLDER_SECRETS or len(secret) < 32:
                errors.append("JWT_SECRET_KEY (must be >= 32 chars and non-placeholder)")
            if self.debug:
                errors.append("DEBUG (must be false)")
            if self.database_url.strip().lower().startswith("sqlite"):
                errors.append("DATABASE_URL (SQLite is not allowed; use PostgreSQL)")
            if self.s3_access_key == "minioadmin" or self.s3_secret_key == "minioadmin":
                errors.append(
                    "S3_ACCESS_KEY/S3_SECRET_KEY (default minioadmin credentials not allowed)"
                )
            if not self.cors_origins or any(o.strip() == "*" for o in self.cors_origins):
                errors.append("CORS_ORIGINS (must be explicit non-wildcard origins)")
            if errors:
                raise ValueError("Unsafe production configuration: " + ", ".join(errors))
            if self.integrity_mode != "strict":
                warnings.warn(
                    "INTEGRITY_MODE is not 'strict' in production/staging.",
                    UserWarning,
                    stacklevel=2,
                )
        return self


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings."""
    return Settings()
