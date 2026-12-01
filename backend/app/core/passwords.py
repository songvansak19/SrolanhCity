from __future__ import annotations

import base64
import hashlib
import hmac
import os
import struct
import time

try:
    from argon2 import PasswordHasher as _Argon2Hasher
    from argon2.exceptions import VerifyMismatchError as _Argon2VerifyMismatchError
except ImportError:  # pragma: no cover - fallback when argon2-cffi is not installed
    _Argon2Hasher = None
    _Argon2VerifyMismatchError = Exception


_SCRYPT_N = 16384
_SCRYPT_R = 8
_SCRYPT_P = 1
_SCRYPT_DKLEN = 32


def hash_password(password: str) -> str:
    """Hash a password using Argon2id (when installed) or stdlib scrypt."""
    if _Argon2Hasher is not None:
        return _Argon2Hasher().hash(password)
    salt = os.urandom(16)
    digest = hashlib.scrypt(
        password.encode("utf-8"),
        salt=salt,
        n=_SCRYPT_N,
        r=_SCRYPT_R,
        p=_SCRYPT_P,
        dklen=_SCRYPT_DKLEN,
    )
    salt_b64 = base64.b64encode(salt).decode("ascii")
    digest_b64 = base64.b64encode(digest).decode("ascii")
    return f"$scrypt$n={_SCRYPT_N},r={_SCRYPT_R},p={_SCRYPT_P}${salt_b64}${digest_b64}"


def verify_password(password: str, encoded: str) -> bool:
    """Verify a plaintext password against a stored Argon2 or scrypt hash."""
    if encoded.startswith("$argon2"):
        if _Argon2Hasher is None:
            return False
        try:
            return bool(_Argon2Hasher().verify(encoded, password))
        except _Argon2VerifyMismatchError:
            return False
        except Exception:
            return False

    if encoded.startswith("$scrypt$"):
        parts = encoded.split("$")
        if len(parts) != 5:
            return False
        _empty, _scheme, params_str, salt_b64, digest_b64 = parts
        try:
            params = dict(item.split("=", 1) for item in params_str.split(","))
            n = int(params["n"])
            r = int(params["r"])
            p = int(params["p"])
            salt = base64.b64decode(salt_b64, validate=True)
            expected = base64.b64decode(digest_b64, validate=True)
        except Exception:
            return False
        actual = hashlib.scrypt(
            password.encode("utf-8"),
            salt=salt,
            n=n,
            r=r,
            p=p,
            dklen=len(expected),
        )
        return hmac.compare_digest(actual, expected)

    return False


def generate_totp_secret() -> str:
    """Generate a random base32-encoded TOTP secret (160-bit)."""
    return base64.b32encode(os.urandom(20)).decode("ascii").rstrip("=")


def compute_totp(
    secret: str,
    *,
    for_time: int | None = None,
    step: int = 30,
    digits: int = 6,
) -> str:
    """Compute an RFC 6238 HMAC-SHA1 TOTP code."""
    padded = secret.strip().upper()
    pad_len = (-len(padded)) % 8
    key = base64.b32decode(padded + ("=" * pad_len))
    ts = int(time.time()) if for_time is None else int(for_time)
    counter = ts // step
    msg = struct.pack(">Q", counter)
    mac = hmac.new(key, msg, hashlib.sha1).digest()
    offset = mac[-1] & 0x0F
    code_int = (struct.unpack(">I", mac[offset : offset + 4])[0] & 0x7FFFFFFF) % (10**digits)
    return f"{code_int:0{digits}d}"


def verify_totp(
    secret: str,
    code: str,
    *,
    window: int = 1,
    step: int = 30,
    digits: int = 6,
    for_time: int | None = None,
) -> bool:
    """Verify a TOTP code within +/- `window` time steps using constant-time comparison."""
    cleaned = code.strip()
    if len(cleaned) != digits or not cleaned.isdigit():
        return False
    ts = int(time.time()) if for_time is None else int(for_time)
    for offset in range(-window, window + 1):
        candidate = compute_totp(secret, for_time=ts + (offset * step), step=step, digits=digits)
        if hmac.compare_digest(cleaned, candidate):
            return True
    return False
