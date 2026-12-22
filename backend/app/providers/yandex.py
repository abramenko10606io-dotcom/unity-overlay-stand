"""Yandex Music (unofficial mobile API, same as used by community libraries)."""
from __future__ import annotations

import hashlib
import re
import xml.etree.ElementTree as ElementTree
from urllib.parse import quote

from app.core.config import Tokens
from app.models import ArtistDetails, ArtistSummary, Playlist, PlaylistSummary, Track
from app.providers.base import Provider, StreamInfo
from app.providers.urls import ParsedUrl

API = "https://api.music.yandex.net"
SIGN_SALT = "XGRlBW9FXlekgbPrRHuSiA"


def cover(uri: str | None, size: int = 400) -> str | None:
    if not uri:
        return None
    return "https://" + uri.replace("%%", f"{size}x{size}")


def normalize_track(raw: dict) -> Track:
    title = raw.get("title") or "Без названия"
    if raw.get("version"):
        title = f"{title} ({raw['version']})"
    albums = raw.get("albums") or []
    return Track(
        id=str(raw.get("realId") or raw.get("id")).split(":")[0],
        provider="yandex",
        title=title,
        artists=[a["name"] for a in raw.get("artists") or [] if a.get("name")],
        album=albums[0].get("title") if albums else None,
        duration_ms=raw.get("durationMs"),
        cover_url=cover(raw.get("coverUri") or (albums[0].get("coverUri") if albums else None)),
        playable=raw.get("available", True) is not False,
    )


def build_direct_url(xml_text: str) -> str:
    root = ElementTree.fromstring(xml_text)
    host, path, ts, s = (root.findtext(tag) or "" for tag in ("host", "path", "ts", "s"))
    if not (host and path and ts and s):
        raise ValueError("incomplete download info")
    digest = hashlib.md5((SIGN_SALT + path[1:] + s).encode()).hexdigest()
    return f"https://{host}/get-mp3/{digest}/{ts}{path}"


class YandexProvider(Provider):
    name = "yandex"

    def availability(self, tokens: Tokens) -> tuple[bool, str]:
        if tokens.yandex:
            return True, "Токен задан: поиск и полное воспроизведение"
        return True, "Без токена: только поиск и импорт, аудио берётся из других источников"

    def _headers(self, tokens: Tokens) -> dict[str, str]:
        headers = {
            "X-Yandex-Music-Client": "YandexMusicAndroid/24023621",
            "Accept-Language": "ru",
        }
        if tokens.yandex:
            headers["Authorization"] = f"OAuth {tokens.yandex}"
        return headers

    async def _api(self, path: str, tokens: Tokens, **kwargs):
        data = await self.get_json(f"{API}{path}", headers=self._headers(tokens), **kwargs)
        if "result" not in data:
            raise self.fail("bad_response", "Неожиданный ответ Яндекс Музыки")
        return data["result"]

    async def _search(self, query: str, kind: str, tokens: Tokens) -> list[dict]:
        result = await self._api(
            "/search",
            tokens,
            params={"text": query, "type": kind, "page": 0, "nocorrect": "false"},
        )
        return (result.get(f"{kind}s") or {}).get("results") or []

    async def search(self, query: str, limit: int, tokens: Tokens) -> list[Track]:
        return [normalize_track(t) for t in (await self._search(query, "track", tokens))[:limit]]

    async def search_playlists(self, query, limit, tokens) -> list[PlaylistSummary]:
        out = []
        for item in (await self._search(query, "playlist", tokens))[:limit]:
            owner = item.get("owner") or {}
            login = owner.get("login") or str(owner.get("uid") or item.get("uid"))
            picture = item.get("ogImage") or (item.get("cover") or {}).get("uri")
            out.append(
                PlaylistSummary(
                    id=f"{login}:{item.get('kind')}",
                    provider="yandex",
                    title=item.get("title") or "Плейлист",
                    owner=owner.get("name") or login,
                    cover_url=cover(picture),
                    track_count=item.get("trackCount"),
                    url=f"https://music.yandex.ru/users/{quote(login)}/playlists/{item.get('kind')}",
                )
            )
        return out

    async def search_artists(self, query, limit, tokens) -> list[ArtistSummary]:
        return [
            ArtistSummary(
                id=str(a["id"]),
                provider="yandex",
                name=a.get("name") or "",
                cover_url=cover((a.get("cover") or {}).get("uri") or a.get("ogImage")),
            )
            for a in (await self._search(query, "artist", tokens))[:limit]
        ]

    async def _tracks_by_ids(self, ids: list[str], tokens: Tokens) -> list[dict]:
        out: list[dict] = []
        for start in range(0, len(ids), 150):
            response = await self.request(
                "POST",
                f"{API}/tracks",
                headers=self._headers(tokens),
                data={"track-ids": ",".join(ids[start : start + 150])},
            )
            out.extend(response.json().get("result") or [])
        return out

    async def get_track(self, track_id: str, tokens: Tokens) -> Track:
        found = await self._tracks_by_ids([track_id], tokens)
        if not found:
            raise self.fail("not_found", "Трек не найден", 404)
        return normalize_track(found[0])

    async def get_playlist(self, parsed: ParsedUrl, tokens: Tokens) -> Playlist:
        if parsed.kind == "track":
            track = await self.get_track(parsed.id, tokens)
            return Playlist(
                provider="yandex", id=parsed.id, title=track.title,
                cover_url=track.cover_url, tracks=[track], total=1,
            )
        if parsed.kind == "album":
            data = await self._api(f"/albums/{quote(parsed.id)}/with-tracks", tokens)
            raw = [t for volume in data.get("volumes") or [] for t in volume]
            tracks = [normalize_track(t) for t in raw]
            return Playlist(
                provider="yandex", id=parsed.id, title=data.get("title") or "Альбом",
                owner=", ".join(a.get("name", "") for a in data.get("artists") or []),
                cover_url=cover(data.get("coverUri")),
                tracks=tracks[: self.settings.max_playlist_tracks], total=len(tracks),
            )
        if parsed.kind == "artist":
            details = await self.get_artist(parsed.id, tokens)
            return Playlist(
                provider="yandex", id=parsed.id, title=details.artist.name,
                cover_url=details.artist.cover_url, tracks=details.tracks,
                total=len(details.tracks),
            )

        if parsed.owner:
            path = f"/users/{quote(parsed.owner, safe='')}/playlists/{quote(parsed.id)}"
        else:
            path = f"/playlist/{quote(parsed.id, safe='.-')}"
        data = await self._api(path, tokens)
        items = data.get("tracks") or []
        total = len(items)
        items = items[: self.settings.max_playlist_tracks]
        missing = [str(i["id"]) for i in items if not i.get("track") and i.get("id")]
        fetched = {
            str(t.get("id")): t for t in await self._tracks_by_ids(missing, tokens)
        } if missing else {}
        tracks = []
        for item in items:
            raw = item.get("track") or fetched.get(str(item.get("id")))
            if raw:
                tracks.append(normalize_track(raw))
        owner = data.get("owner") or {}
        return Playlist(
            provider="yandex", id=parsed.id, title=data.get("title") or "Плейлист",
            owner=owner.get("name") or owner.get("login"),
            cover_url=cover(data.get("ogImage") or (data.get("cover") or {}).get("uri")),
            tracks=tracks, total=total,
        )

    async def get_artist(self, artist_id: str, tokens: Tokens) -> ArtistDetails:
        if not re.fullmatch(r"\d+", artist_id):
            raise self.fail("not_found", "Артист не найден", 404)
        data = await self._api(f"/artists/{artist_id}/brief-info", tokens)
        artist = data.get("artist") or {}
        return ArtistDetails(
            artist=ArtistSummary(
                id=artist_id, provider="yandex", name=artist.get("name") or "",
                cover_url=cover((artist.get("cover") or {}).get("uri")),
            ),
            tracks=[normalize_track(t) for t in data.get("popularTracks") or []],
        )

    async def resolve_stream(self, track_id: str, tokens: Tokens) -> StreamInfo:
        if not tokens.yandex:
            # Anonymous requests only get 30-second previews.
            raise self.fail("unauthorized", "Для воспроизведения нужен токен Яндекс Музыки", 401)
        variants = await self._api(f"/tracks/{quote(track_id)}/download-info", tokens)
        full = [v for v in variants if v.get("codec") == "mp3" and not v.get("preview")]
        if not full:
            raise self.fail("preview_only", "Доступен только 30-секундный фрагмент", 403)
        best = max(full, key=lambda v: v.get("bitrateInKbps") or 0)
        info = await self.request("GET", best["downloadInfoUrl"], headers=self._headers(tokens))
        try:
            url = build_direct_url(info.text)
        except (ValueError, ElementTree.ParseError):
            raise self.fail("bad_response", "Не удалось получить ссылку на файл") from None
        return StreamInfo(url=url, mime="audio/mpeg")
