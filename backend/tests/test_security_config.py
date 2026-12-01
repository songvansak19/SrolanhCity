from __future__ import annotations

import warnings

import pytest
from pydantic import ValidationError

from app.config import Settings

_VALID_PROD_KWARGS: dict[str, object] = {
    "_env_file": None,
    "app_env": "production",
    "debug": False,
    "database_url": "postgresql+asyncpg://user:pass@db.example.com:5432/srolanhcity",
    "jwt_secret_key": "a-very-strong-production-secret-key-with-at-least-32-chars",
    "s3_access_key": "r2-prod-access-key",
    "s3_secret_key": "r2-prod-secret-key",
    "cors_origins": ["https://songvansak19.github.io"],
    "integrity_mode": "strict",
}


def test_production_valid_settings_succeed() -> None:
    """Valid production settings instantiate cleanly without warnings."""
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        settings = Settings(**_VALID_PROD_KWARGS)
    assert settings.app_env == "production"
    assert settings.debug is False
    assert not caught


@pytest.mark.parametrize(
    ("override", "expected_field"),
    [
        ({"jwt_secret_key": "change-me-in-production-use-32-plus-chars"}, "JWT_SECRET_KEY"),
        ({"jwt_secret_key": "too-short-secret"}, "JWT_SECRET_KEY"),
        ({"debug": True}, "DEBUG"),
        ({"database_url": "sqlite+aiosqlite:///./srolanhcity.db"}, "DATABASE_URL"),
        ({"s3_access_key": "minioadmin"}, "S3_ACCESS_KEY"),
        ({"s3_secret_key": "minioadmin"}, "S3_SECRET_KEY"),
        ({"cors_origins": []}, "CORS_ORIGINS"),
        ({"cors_origins": ["*"]}, "CORS_ORIGINS"),
    ],
)
@pytest.mark.parametrize("env_name", ["staging", "production"])
def test_unsafe_production_and_staging_settings_rejected(
    env_name: str,
    override: dict[str, object],
    expected_field: str,
) -> None:
    """Each unsafe setting fails validation in staging/production without leaking values."""
    kwargs = {**_VALID_PROD_KWARGS, "app_env": env_name, **override}
    with pytest.raises(ValidationError) as exc_info:
        Settings(**kwargs)
    msg = str(exc_info.value)
    assert expected_field in msg
    if "jwt_secret_key" in override:
        assert str(override["jwt_secret_key"]) not in msg
    if "s3_secret_key" in override and override["s3_secret_key"] != "minioadmin":
        assert str(override["s3_secret_key"]) not in msg


def test_non_strict_integrity_mode_warns_in_production() -> None:
    """Relaxed integrity_mode emits a UserWarning in production without failing startup."""
    kwargs = {**_VALID_PROD_KWARGS, "integrity_mode": "development"}
    with pytest.warns(UserWarning, match="INTEGRITY_MODE"):
        settings = Settings(**kwargs)
    assert settings.integrity_mode == "development"


@pytest.mark.parametrize("env_name", ["development", "test"])
def test_development_and_test_environments_remain_permissive(env_name: str) -> None:
    """Local dev and test environments allow SQLite, minioadmin, and default secret."""
    settings = Settings(_env_file=None, app_env=env_name)
    assert settings.app_env == env_name
    assert settings.debug is False
