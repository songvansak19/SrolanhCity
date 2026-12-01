from __future__ import annotations

import base64

ALLOWED_IMAGE_MIMES = frozenset({"image/jpeg", "image/png", "image/webp"})


class MediaInvalidError(ValueError):
    """Raised when an uploaded media payload is malformed, too small, or unsupported."""


class MediaPayloadTooLargeError(ValueError):
    """Raised when a decoded media payload exceeds the configured byte cap."""


def detect_image_mime(raw: bytes) -> str | None:
    """Detect image MIME type from magic bytes (JPEG, PNG, or WebP)."""
    if raw.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if raw.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if len(raw) >= 12 and raw[:4] == b"RIFF" and raw[8:12] == b"WEBP":
        return "image/webp"
    return None


def decode_base64_image(
    encoded: str,
    *,
    max_bytes: int = 10 * 1024 * 1024,
    min_bytes: int = 0,
) -> tuple[bytes, str]:
    """Decode base64 image data, enforce byte limits, and validate magic bytes."""
    try:
        raw_bytes = base64.b64decode(encoded, validate=True)
    except Exception as exc:
        raise MediaInvalidError("Invalid base64 image payload.") from exc

    if len(raw_bytes) > max_bytes:
        raise MediaPayloadTooLargeError(
            f"Image payload exceeds maximum allowed size ({max_bytes // (1024 * 1024)} MiB)."
        )
    if min_bytes > 0 and len(raw_bytes) < min_bytes:
        raise MediaInvalidError("Image file is too small or corrupted.")

    detected_mime = detect_image_mime(raw_bytes)
    if detected_mime is None or detected_mime not in ALLOWED_IMAGE_MIMES:
        raise MediaInvalidError(
            "Unsupported or invalid image binary (JPEG, PNG, or WebP required)."
        )
    return raw_bytes, detected_mime
