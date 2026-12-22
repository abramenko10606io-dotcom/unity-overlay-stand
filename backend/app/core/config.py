"""Configuration from environment variables and per-request user tokens."""
from __future__ import annotations

import hashlib
import os
import secrets
from dataclasses import dataclass, field

PROVIDERS = ("yandex", "spotify", "soundcloud")


def _env(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


def _env_int(name: str, default: int) -> int:
    try:
        return int(_env(name) or default)
    except ValueError:
        return default


def _env_list(name: str, default: str) -> list[str]:
    return [item.strip() for item in (_env(name) or default).split(",") if item.strip()]


@dataclass
class Settings:
    yandex_token: str = field(default_factory=lambda: _env("YANDEX_TOKEN"))
    spotify_client_id: str = field(default_factory=lambda: _env("SPOTIFY_CLIENT_ID"))
    spotify_client_secret: str = field(default_factory=lambda: _env("SPOTIFY_CLIENT_SECRET"))
    spotify_market: str = field(default_factory=lambda: _env("SPOTIFY_MARKET", "US"))
    soundcloud_client_id: str = field(default_factory=lambda: _env("SOUNDCLOUD_CLIENT_ID"))
    soundcloud_token: str = field(default_factory=lambda: _env("SOUNDCLOUD_TOKEN"))
    enabled_providers: list[str] = field(
        default_factory=lambda: _env_list("ENABLED_PROVIDERS", ",".join(PROVIDERS))
    )
    proxy_api_key: str = field(default_factory=lambda: _env("PROXY_API_KEY"))
    signing_secret: str = field(
        default_factory=lambda: _env("SIGNING_SECRET") or secrets.token_hex(32)
    )
    cors_origins: list[str] = field(default_factory=lambda: _env_list("CORS_ORIGINS", "*"))
    provider_timeout: float = field(
        default_factory=lambda: float(_env_int("PROVIDER_TIMEOUT_SECONDS", 8))
    )
    rate_limit_per_minute: int = field(
        default_factory=lambda: _env_int("RATE_LIMIT_PER_MINUTE", 120)
    )
    stream_rate_limit_per_minute: int = field(
        default_factory=lambda: _env_int("STREAM_RATE_LIMIT_PER_MINUTE", 900)
    )
    search_ttl: int = field(default_factory=lambda: _env_int("SEARCH_CACHE_TTL", 300))
    playlist_ttl: int = field(default_factory=lambda: _env_int("PLAYLIST_CACHE_TTL", 600))
    stream_ttl: int = field(default_factory=lambda: _env_int("STREAM_CACHE_TTL", 90))
    max_playlist_tracks: int = field(
        default_factory=lambda: _env_int("MAX_PLAYLIST_TRACKS", 500)
    )


@dataclass(frozen=True)
class Tokens:
    """Effective credentials of one request: user headers override server env."""

    yandex: str = ""
    spotify: str = ""
    soundcloud: str = ""

    def fingerprint(self) -> str:
        """Short hash used in cache keys so users never share private results."""
        raw = f"{self.yandex}\0{self.spotify}\0{self.soundcloud}".encode()
        return hashlib.sha256(raw).hexdigest()[:16]

    @classmethod
    def from_headers(cls, headers, settings: Settings) -> "Tokens":
        def pick(header: str, fallback: str) -> str:
            return (headers.get(header) or "").strip() or fallback

        return cls(
            yandex=pick("x-yandex-token", settings.yandex_token),
            spotify=pick("x-spotify-token", ""),
            soundcloud=pick("x-soundcloud-token", settings.soundcloud_token),
        )
