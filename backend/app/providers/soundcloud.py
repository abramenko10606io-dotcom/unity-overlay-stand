"""SoundCloud public api-v2 (client_id from env or discovered from the website)."""
from __future__ import annotations

import re
from urllib.parse import quote, urlsplit

from app.core.config import Tokens
from app.models import ArtistDetails, ArtistSummary, Playlist, PlaylistSummary, Track
from app.providers.base import Provider, ProviderError, StreamInfo
from app.providers.urls import ParsedUrl, UnsupportedUrl, parse_url

API = "https://api-v2.soundcloud.com"
_UA = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"}


def artwork(url: str | None) -> str | None:
    return url.replace("-large.", "-t500x500.") if url else None


def normalize_track(raw: dict) -> Track:
    user = raw.get("user") or {}
    publisher = raw.get("publisher_metadata") or {}
    artist = publisher.get("artist") or user.get("username")
    blocked = raw.get("policy") in ("BLOCK", "SNIP")
    return Track(
        id=str(raw["id"]),
        provider="soundcloud",
        title=raw.get("title") or "Без названия",
        artists=[artist] if artist else [],
        album=publisher.get("album_title"),
        duration_ms=raw.get("full_duration") or raw.get("duration"),
        cover_url=artwork(raw.get("artwork_url") or user.get("avatar_url")),
        isrc=publisher.get("isrc") or None,
        playable=not blocked and raw.get("streamable", True) is not False,
    )


def pick_transcoding(transcodings: list[dict]) -> dict | None:
    """Prefer progressive files (native Range), then plain HLS; skip previews and DRM."""
    usable = [
        t for t in transcodings
        if not t.get("snipped")
        and (t.get("format") or {}).get("protocol") in ("progressive", "hls")
    ]

    def rank(t: dict):
        fmt = t["format"]
        return (
            fmt["protocol"] == "progressive",
            "mpeg" in fmt.get("mime_type", "") or "mp4" in fmt.get("mime_type", ""),
            t.get("quality") == "hq",
        )

    return max(usable, key=rank, default=None)


class SoundCloudProvider(Provider):
    name = "soundcloud"

    def availability(self, tokens: Tokens) -> tuple[bool, str]:
        if tokens.soundcloud:
            return True, "OAuth-токен задан"
        if self.settings.soundcloud_client_id:
            return True, "client_id из окружения"
        return True, "client_id определяется автоматически"

    async def _discover_client_id(self) -> str:
        page = await self.request("GET", "https://soundcloud.com/", headers=_UA)
        scripts = re.findall(r'src="(https://a-v2\.sndcdn\.com/assets/[^"]+\.js)"', page.text)
        for src in reversed(scripts):
            body = (await self.request("GET", src, headers=_UA)).text
            found = re.search(r'client_id\s*[:=]\s*"([A-Za-z0-9]{32})"', body)
            if found:
                return found[1]
        raise self.fail("no_client_id", "Не удалось получить client_id SoundCloud")

    async def client_id(self) -> str:
        if self.settings.soundcloud_client_id:
            return self.settings.soundcloud_client_id
        return await self.cache.get_or_load("sc-client-id", 6 * 3600, self._discover_client_id)

    async def _api(self, url: str, tokens: Tokens, retry: bool = True, **params):
        headers = dict(_UA)
        if tokens.soundcloud:
            headers["Authorization"] = f"OAuth {tokens.soundcloud}"
        params["client_id"] = await self.client_id()
        try:
            return await self.get_json(url, headers=headers, params=params)
        except ProviderError as exc:
            stale = exc.status in (401, 403) and not tokens.soundcloud
            if retry and stale and not self.settings.soundcloud_client_id:
                self.cache.delete("sc-client-id")
                params.pop("client_id")
                return await self._api(url, tokens, retry=False, **params)
            raise

    async def _collection(self, path: str, query: str, limit: int, tokens: Tokens) -> list[dict]:
        data = await self._api(f"{API}{path}", tokens, q=query, limit=limit)
        return data.get("collection") or []

    async def search(self, query, limit, tokens) -> list[Track]:
        items = await self._collection("/search/tracks", query, limit, tokens)
        return [normalize_track(t) for t in items if t.get("id")]

    async def search_playlists(self, query, limit, tokens) -> list[PlaylistSummary]:
        return [
            PlaylistSummary(
                id=str(p["id"]), provider="soundcloud", title=p.get("title") or "Плейлист",
                owner=(p.get("user") or {}).get("username"),
                cover_url=artwork(p.get("artwork_url")),
                track_count=p.get("track_count"), url=p["permalink_url"],
            )
            for p in await self._collection("/search/playlists", query, limit, tokens)
            if p.get("permalink_url")
        ]

    async def search_artists(self, query, limit, tokens) -> list[ArtistSummary]:
        return [
            ArtistSummary(
                id=str(u["id"]), provider="soundcloud", name=u.get("username") or "",
                cover_url=artwork(u.get("avatar_url")),
            )
            for u in await self._collection("/search/users", query, limit, tokens)
        ]

    async def _hydrate(self, stubs: list[dict], tokens: Tokens) -> list[dict]:
        """Playlists only embed full data for the first few tracks."""
        missing = [str(t["id"]) for t in stubs if "title" not in t]
        full: dict[str, dict] = {}
        for start in range(0, len(missing), 50):
            batch = await self._api(
                f"{API}/tracks", tokens, ids=",".join(missing[start : start + 50])
            )
            full.update({str(t["id"]): t for t in batch})
        out = [t if "title" in t else full.get(str(t["id"])) for t in stubs]
        return [t for t in out if t]

    async def get_track(self, track_id: str, tokens: Tokens) -> Track:
        if not track_id.isdigit():
            raise self.fail("not_found", "Трек не найден", 404)
        return normalize_track(await self._api(f"{API}/tracks/{track_id}", tokens))

    async def _expand_short(self, url: str) -> ParsedUrl:
        for _ in range(4):
            try:
                response = await self.client.get(url, follow_redirects=False, headers=_UA)
            except Exception:
                raise self.fail("network", "Не удалось раскрыть короткую ссылку") from None
            location = response.headers.get("location", "")
            if (urlsplit(location).hostname or "").removeprefix("www.") not in (
                "soundcloud.com", "m.soundcloud.com", "on.soundcloud.com",
            ):
                break
            try:
                parsed = parse_url(location)
            except UnsupportedUrl:
                break
            if parsed.kind != "short":
                return parsed
            url = location
        raise self.fail("not_found", "Короткая ссылка никуда не ведёт", 404)

    async def get_playlist(self, parsed: ParsedUrl, tokens: Tokens) -> Playlist:
        if parsed.kind == "short":
            parsed = await self._expand_short(parsed.url)
        data = await self._api(f"{API}/resolve", tokens, url=parsed.url)
        cap = self.settings.max_playlist_tracks
        kind = data.get("kind")
        if kind == "track":
            raws, title, total = [data], data.get("title"), 1
        elif kind == "user":
            details = await self.get_artist(str(data["id"]), tokens)
            return Playlist(
                provider="soundcloud", id=str(data["id"]), title=details.artist.name,
                cover_url=details.artist.cover_url, tracks=details.tracks,
                total=len(details.tracks),
            )
        else:
            stubs = data.get("tracks") or []
            total, title = len(stubs), data.get("title")
            raws = await self._hydrate(stubs[:cap], tokens)
        tracks = [normalize_track(t) for t in raws]
        return Playlist(
            provider="soundcloud", id=str(data.get("id")), title=title or "SoundCloud",
            owner=(data.get("user") or {}).get("username"),
            cover_url=artwork(data.get("artwork_url")) or (tracks[0].cover_url if tracks else None),
            tracks=tracks, total=total,
        )

    async def get_artist(self, artist_id: str, tokens: Tokens) -> ArtistDetails:
        if not artist_id.isdigit():
            raise self.fail("not_found", "Артист не найден", 404)
        user = await self._api(f"{API}/users/{artist_id}", tokens)
        data = await self._api(f"{API}/users/{artist_id}/tracks", tokens, limit=30)
        return ArtistDetails(
            artist=ArtistSummary(
                id=artist_id, provider="soundcloud", name=user.get("username") or "",
                cover_url=artwork(user.get("avatar_url")),
            ),
            tracks=[normalize_track(t) for t in data.get("collection") or []],
        )

    async def resolve_stream(self, track_id: str, tokens: Tokens) -> StreamInfo:
        if not track_id.isdigit():
            raise self.fail("not_found", "Трек не найден", 404)
        raw = await self._api(f"{API}/tracks/{quote(track_id)}", tokens)
        if raw.get("policy") in ("BLOCK", "SNIP"):
            raise self.fail("preview_only", "SoundCloud отдаёт только фрагмент трека", 403)
        chosen = pick_transcoding((raw.get("media") or {}).get("transcodings") or [])
        if not chosen:
            raise self.fail("no_audio", "Нет доступного аудиоформата", 404)
        params = {}
        if raw.get("track_authorization"):
            params["track_authorization"] = raw["track_authorization"]
        data = await self._api(chosen["url"], tokens, **params)
        protocol = chosen["format"]["protocol"]
        mime = chosen["format"].get("mime_type", "audio/mpeg").split(";")[0]
        return StreamInfo(
            url=data["url"],
            kind=protocol,
            mime="application/vnd.apple.mpegurl" if protocol == "hls" else mime,
        )
