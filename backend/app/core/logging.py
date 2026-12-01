from __future__ import annotations

import json
import logging
from contextvars import ContextVar
from datetime import UTC, datetime

request_id_ctx: ContextVar[str | None] = ContextVar("request_id", default=None)

_SECURITY_ALLOWED_FIELDS = frozenset(
    {
        "request_id",
        "path",
        "method",
        "status_code",
        "reason",
        "client_ip",
        "user_id",
        "role",
        "content_type",
        "content_length",
        "mime_type",
        "detail_code",
    }
)

_security_logger = logging.getLogger("srolanhcity.security")


class JsonFormatter(logging.Formatter):
    """Single-line JSON log formatter including request correlation ID."""

    def format(self, record: logging.LogRecord) -> str:
        payload: dict[str, object] = {
            "ts": datetime.fromtimestamp(record.created, tz=UTC).isoformat(),
            "level": record.levelname,
            "logger": record.name,
            "msg": record.getMessage(),
            "request_id": request_id_ctx.get(),
        }
        if record.exc_info:
            payload["exc_info"] = self.formatException(record.exc_info)
        return json.dumps(payload, default=str)


def configure_logging(*, log_json: bool = False, level: int = logging.INFO) -> None:
    """Configure the `srolanhcity` logger namespace idempotently."""
    logger = logging.getLogger("srolanhcity")
    logger.setLevel(level)
    if not logger.handlers:
        handler = logging.StreamHandler()
        logger.addHandler(handler)
    else:
        handler = logger.handlers[0]

    if log_json:
        handler.setFormatter(JsonFormatter())
    else:
        handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s [%(name)s] %(message)s"))


def security_event(event: str, **fields: object) -> None:
    """Emit a structured security audit log entry using an explicit field allow-list."""
    safe_fields = {
        k: v for k, v in fields.items() if k in _SECURITY_ALLOWED_FIELDS and v is not None
    }
    if "request_id" not in safe_fields:
        req_id = request_id_ctx.get()
        if req_id is not None:
            safe_fields["request_id"] = req_id
    _security_logger.warning("security_event=%s %s", event, json.dumps(safe_fields, default=str))
