"""Detect the provider and resource type of a pasted music URL."""
from __future__ import annotations

import re
from dataclasses import dataclass
from urllib.parse import urlsplit


@dataclass(frozen=True)
class ParsedUrl:
    provider: str  # yandex | spotify | soundcloud
    kind: str  # playlist | album | track | artist | short | resource
    id: str
    owner: str | None = None
    url: str = ""


_YANDEX_HOSTS = {f"music.yandex.{tld}" for tld in ("ru", "com", "by", "kz", "uz")}
_SPOTIFY_URI = re.compile(r"^spotify:(playlist|album|track|artist):([A-Za-z0-9]{22})$")
_SPOTIFY_ID = re.compile(r"^[A-Za-z0-9]{22}$")
_SC_RESERVED = {"discover", "search", "stream", "you", "upload", "settings", "charts", "pages"}


class UnsupportedUrl(ValueError):
    pass


def parse_url(raw: str) -> ParsedUrl:
    text = (raw or "").strip()
    match = _SPOTIFY_URI.match(text)
    if match:
        return ParsedUrl("spotify", match[1], match[2], url=text)

    # Share sheets often paste "Title https://..." – pick the first link.
    link = re.search(r"https?://[^\s<>\"']+", text)
    if link:
        text = link[0]
    elif "://" not in text:
        text = "https://" + text

    parts = urlsplit(text)
    if parts.scheme not in ("http", "https"):
        raise UnsupportedUrl("Поддерживаются только ссылки http(s)")
    host = (parts.hostname or "").lower().removeprefix("www.")
    segments = [s for s in parts.path.split("/") if s]

    parsed = None
    if host in _YANDEX_HOSTS:
        parsed = _yandex(segments, text)
    elif host == "open.spotify.com":
        parsed = _spotify(segments, text)
    elif host in ("soundcloud.com", "m.soundcloud.com", "on.soundcloud.com"):
        parsed = _soundcloud(host, segments, text)
    if parsed is None:
        raise UnsupportedUrl("Не удалось распознать ссылку Яндекс Музыки, Spotify или SoundCloud")
    return parsed


def _yandex(seg: list[str], url: str) -> ParsedUrl | None:
    match seg:
        case ["users", owner, "playlists", kind] if kind.isdigit():
            return ParsedUrl("yandex", "playlist", kind, owner=owner, url=url)
        case ["playlists", uuid] if re.fullmatch(r"(?:[a-z]{2}\.)?[0-9a-fA-F-]{16,40}", uuid):
            return ParsedUrl("yandex", "playlist", uuid, url=url)
        case ["album", album, "track", track] if album.isdigit() and track.isdigit():
            return ParsedUrl("yandex", "track", track, url=url)
        case ["album", album] if album.isdigit():
            return ParsedUrl("yandex", "album", album, url=url)
        case ["track", track] if track.isdigit():
            return ParsedUrl("yandex", "track", track, url=url)
        case ["artist", artist, *_] if artist.isdigit():
            return ParsedUrl("yandex", "artist", artist, url=url)
    return None


def _spotify(seg: list[str], url: str) -> ParsedUrl | None:
    if seg and (seg[0].startswith("intl-") or seg[0] == "embed"):
        seg = seg[1:]
    if len(seg) == 4 and seg[0] == "user":  # legacy /user/{u}/playlist/{id}
        seg = seg[2:]
    if len(seg) == 2 and seg[0] in ("playlist", "album", "track", "artist"):
        if _SPOTIFY_ID.match(seg[1]):
            return ParsedUrl("spotify", seg[0], seg[1], url=url)
    return None


def _soundcloud(host: str, seg: list[str], url: str) -> ParsedUrl | None:
    if host == "on.soundcloud.com":
        return ParsedUrl("soundcloud", "short", seg[0], url=url) if len(seg) == 1 else None
    if not seg or seg[0] in _SC_RESERVED:
        return None
    clean = f"https://soundcloud.com/{'/'.join(seg)}"
    if len(seg) >= 3 and seg[1] == "sets":
        return ParsedUrl("soundcloud", "playlist", seg[2], owner=seg[0], url=clean)
    if len(seg) == 1:
        return ParsedUrl("soundcloud", "artist", seg[0], url=clean)
    if len(seg) in (2, 3):
        if seg[1] in ("tracks", "albums", "sets", "likes", "reposts"):
            return None
        return ParsedUrl("soundcloud", "track", seg[1], owner=seg[0], url=clean)
    return None
