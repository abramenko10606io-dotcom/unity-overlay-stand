"""Secret redaction in logs, rate limiting and URL signing."""
from __future__ import annotations

import hashlib
import hmac
import logging
import re
import time
from collections import defaultdict, deque

_REDACTIONS = [
    re.compile(r"(?i)((?:oauth|bearer|basic)\s+)[A-Za-z0-9._\-+/=]{6,}"),
    re.compile(
        r"(?i)([?&](?:client_id|client_secret|oauth_token|access_token|token|key|sign|s|u|"
        r"policy|signature|track_authorization)=)[^&\s\"']+"
    ),
    re.compile(
        r"(?i)((?:x-(?:yandex|spotify|soundcloud)-token|x-proxy-key|authorization)"
        r"[\"']?\s*[:=]\s*[\"']?)(?!(?:oauth|bearer|basic)\b)[^\s\"',}]+"
    ),
    re.compile(r"(/get-mp3/)[0-9a-f]{32}"),
]


def redact(text: str) -> str:
    for pattern in _REDACTIONS:
        text = pattern.sub(lambda m: m.group(1) + "***", text)
    return text


class RedactingFilter(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        if record.name == "uvicorn.access" and isinstance(record.args, tuple):
            # uvicorn's formatter needs the args tuple intact.
            record.args = tuple(redact(a) if isinstance(a, str) else a for a in record.args)
        else:
            record.msg = redact(record.getMessage())
            record.args = ()
        return True


def install_log_redaction() -> None:
    flt = RedactingFilter()
    for name in ("", "uvicorn", "uvicorn.access", "uvicorn.error", "dotwave"):
        logger = logging.getLogger(name)
        if not any(isinstance(f, RedactingFilter) for f in logger.filters):
            logger.addFilter(flt)
    # httpx logs full URLs (including client_id) at INFO level.
    logging.getLogger("httpx").setLevel(logging.WARNING)
    logging.getLogger("httpcore").setLevel(logging.WARNING)


class RateLimiter:
    """Sliding one-minute window per client key."""

    def __init__(self, window: float = 60.0) -> None:
        self.window = window
        self._hits: dict[str, deque[float]] = defaultdict(deque)

    def allow(self, key: str, limit: int, now: float | None = None) -> bool:
        if limit <= 0:
            return True
        now = time.monotonic() if now is None else now
        if len(self._hits) > 5000:
            self._hits = defaultdict(
                deque,
                {k: v for k, v in self._hits.items() if v and now - v[-1] < self.window},
            )
        hits = self._hits[key]
        while hits and now - hits[0] >= self.window:
            hits.popleft()
        if len(hits) >= limit:
            return False
        hits.append(now)
        return True


def sign(secret: str, value: str) -> str:
    return hmac.new(secret.encode(), value.encode(), hashlib.sha256).hexdigest()[:40]


def verify(secret: str, value: str, signature: str) -> bool:
    return hmac.compare_digest(sign(secret, value), signature)
