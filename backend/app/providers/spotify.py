"""Spotify: official Web API for metadata, public embed page as a fallback.

Spotify never exposes full audio, so tracks are marked unplayable and the
stream endpoint resolves them in another provider.
"""
from __future__ import annotations

import base64
import json
import re

from app.core.config import Tokens
from app.models import ArtistDetails, ArtistSummary, Playlist, PlaylistSummary, Track
from app.providers.base import Provider, ProviderError, StreamInfo
from app.providers.urls import ParsedUrl

API = "https://api.spotify.com/v1"
ACCOUNTS = "https://accounts.spotify.com/api/token"
PAGE = 10  # maximum page size of /search for development-mode apps


def _image(images: list | None) -> str | None:
    return images[0].get("url") if images else None


def normalize_track(raw: dict, album: dict | None = None) -> Track:
    album = raw.get("album") or album or {}
    return Track(
        id=raw["id"],
        provider="spotify",
        title=raw.get("name") or "Без названия",
        artists=[a["name"] for a in raw.get("artists") or [] if a.get("name")],
        album=album.get("name"),
        duration_ms=raw.get("duration_ms"),
        cover_url=_image(album.get("images")),
        isrc=(raw.get("external_ids") or {}).get("isrc"),
        playable=False,
    )


def parse_embed(html: str) -> dict:
    match = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', html, re.S)
    if not match:
        raise ValueError("no embed data")
    entity = json.loads(match[1])["props"]["pageProps"]["state"]["data"]["entity"]
    sources = (entity.get("coverArt") or {}).get("sources") or (
        entity.get("visualIdentity") or {}
    ).get("image") or []
    picture = sources[-1].get("url") if sources else None
    items = entity.get("trackList")
    if items is None:  # single track page
        items = [
            {
                "uri": entity.get("uri"),
                "title": entity.get("name") or entity.get("title"),
                "subtitle": ", ".join(a["name"] for a in entity.get("artists") or []),
                "duration": entity.get("duration"),
            }
        ]
    tracks = []
    for item in items:
        uri = item.get("uri") or ""
        if not uri.startswith("spotify:track:"):
            continue
        artists = [a.strip() for a in re.split(r",\s*", item.get("subtitle") or "") if a.strip()]
        tracks.append(
            Track(
                id=uri.rsplit(":", 1)[1],
                provider="spotify",
                title=item.get("title") or "Без названия",
                artists=[a.replace("\xa0", " ") for a in artists],
                duration_ms=item.get("duration"),
                cover_url=picture,
                playable=False,
            )
        )
    return {
        "title": entity.get("name") or entity.get("title") or "Spotify",
        "owner": entity.get("subtitle"),
        "cover_url": picture,
        "tracks": tracks,
    }


class SpotifyProvider(Provider):
    name = "spotify"

    def _client_credentials(self, tokens: Tokens) -> tuple[str, str] | None:
        if ":" in tokens.spotify:  # user supplied "client_id:client_secret"
            client_id, secret = tokens.spotify.split(":", 1)
            return client_id, secret
        if self.settings.spotify_client_id and self.settings.spotify_client_secret:
            return self.settings.spotify_client_id, self.settings.spotify_client_secret
        return None

    def availability(self, tokens: Tokens) -> tuple[bool, str]:
        if tokens.spotify or self._client_credentials(tokens):
            return True, "Метаданные через Web API, аудио из других источников"
        return False, "Нет ключей Spotify (доступен только импорт по ссылке)"

    async def _access_token(self, tokens: Tokens) -> str:
        if tokens.spotify and ":" not in tokens.spotify:
            return tokens.spotify
        credentials = self._client_credentials(tokens)
        if not credentials:
            raise self.fail("unauthorized", "Не заданы ключи Spotify", 401)

        async def load() -> str:
            basic = base64.b64encode(":".join(credentials).encode()).decode()
            response = await self.request(
                "POST", ACCOUNTS,
                headers={"Authorization": f"Basic {basic}"},
                data={"grant_type": "client_credentials"},
            )
            return response.json()["access_token"]

        return await self.cache.get_or_load(("sp-token", tokens.fingerprint()), 3000, load)

    async def _api(self, path: str, tokens: Tokens, **params):
        token = await self._access_token(tokens)
        return await self.get_json(
            f"{API}{path}",
            headers={"Authorization": f"Bearer {token}"},
            params=params or None,
        )

    async def _search(self, query: str, kind: str, limit: int, tokens: Tokens) -> list[dict]:
        items: list[dict] = []
        for offset in range(0, min(limit, 50), PAGE):
            data = await self._api(
                "/search", tokens, q=query, type=kind, limit=min(PAGE, limit - offset),
                offset=offset, market=self.settings.spotify_market,
            )
            page = (data.get(f"{kind}s") or {}).get("items") or []
            items.extend(i for i in page if i)
            if len(page) < PAGE:
                break
        return items

    async def search(self, query, limit, tokens) -> list[Track]:
        return [normalize_track(t) for t in await self._search(query, "track", limit, tokens)]

    async def search_playlists(self, query, limit, tokens) -> list[PlaylistSummary]:
        return [
            PlaylistSummary(
                id=p["id"], provider="spotify", title=p.get("name") or "Плейлист",
                owner=(p.get("owner") or {}).get("display_name"),
                cover_url=_image(p.get("images")),
                track_count=(p.get("items") or p.get("tracks") or {}).get("total"),
                url=f"https://open.spotify.com/playlist/{p['id']}",
            )
            for p in await self._search(query, "playlist", min(limit, PAGE), tokens)
        ]

    async def search_artists(self, query, limit, tokens) -> list[ArtistSummary]:
        return [
            ArtistSummary(
                id=a["id"], provider="spotify", name=a.get("name") or "",
                cover_url=_image(a.get("images")),
            )
            for a in await self._search(query, "artist", min(limit, PAGE), tokens)
        ]

    async def _embed(self, kind: str, item_id: str) -> dict:
        response = await self.request(
            "GET", f"https://open.spotify.com/embed/{kind}/{item_id}",
            headers={"User-Agent": "Mozilla/5.0"}, follow_redirects=True,
        )
        try:
            return parse_embed(response.text)
        except (ValueError, KeyError, TypeError):
            raise self.fail("bad_response", "Не удалось разобрать страницу Spotify") from None

    async def get_track(self, track_id: str, tokens: Tokens) -> Track:
        if not re.fullmatch(r"[A-Za-z0-9]{22}", track_id):
            raise self.fail("not_found", "Трек не найден", 404)
        if self.availability(tokens)[0]:
            try:
                return normalize_track(await self._api(f"/tracks/{track_id}", tokens))
            except ProviderError:
                pass
        data = await self._embed("track", track_id)
        if not data["tracks"]:
            raise self.fail("not_found", "Трек не найден", 404)
        return data["tracks"][0]

    async def _api_playlist(self, parsed: ParsedUrl, tokens: Tokens) -> Playlist:
        kind, item_id, cap = parsed.kind, parsed.id, self.settings.max_playlist_tracks
        meta = await self._api(f"/{kind}s/{item_id}", tokens)
        suffix = "tracks" if kind == "album" else "items"
        tracks: list[Track] = []
        offset, total = 0, 0
        while offset < cap:
            page = await self._api(
                f"/{kind}s/{item_id}/{suffix}", tokens, limit=50, offset=offset
            )
            total = page.get("total") or total
            for entry in page.get("items") or []:
                raw = entry.get("item") or entry.get("track") if kind == "playlist" else entry
                if isinstance(raw, dict) and raw.get("id") and raw.get("type", "track") == "track":
                    tracks.append(normalize_track(raw, meta if kind == "album" else None))
            if not page.get("next"):
                break
            offset += 50
        return Playlist(
            provider="spotify", id=item_id, title=meta.get("name") or "Spotify",
            owner=(meta.get("owner") or {}).get("display_name"),
            cover_url=_image(meta.get("images")), tracks=tracks[:cap],
            total=max(total, len(tracks)),
        )

    async def get_playlist(self, parsed: ParsedUrl, tokens: Tokens) -> Playlist:
        if parsed.kind == "track":
            track = await self.get_track(parsed.id, tokens)
            return Playlist(
                provider="spotify", id=parsed.id, title=track.title,
                cover_url=track.cover_url, tracks=[track], total=1,
            )
        if parsed.kind == "artist":
            details = await self.get_artist(parsed.id, tokens)
            return Playlist(
                provider="spotify", id=parsed.id, title=details.artist.name,
                cover_url=details.artist.cover_url, tracks=details.tracks,
                total=len(details.tracks),
            )
        if self.availability(tokens)[0]:
            try:
                playlist = await self._api_playlist(parsed, tokens)
                if playlist.tracks:
                    return playlist
            except ProviderError as exc:
                if exc.code == "rate_limited":
                    raise
        # Since 2026 the API only returns items of the user's own playlists.
        data = await self._embed(parsed.kind, parsed.id)
        tracks = data["tracks"][: self.settings.max_playlist_tracks]
        result = Playlist(
            provider="spotify", id=parsed.id, title=data["title"], owner=data["owner"],
            cover_url=data["cover_url"], tracks=tracks, total=len(data["tracks"]),
        )
        if len(data["tracks"]) >= 100:
            result.warnings.append(
                {"provider": "spotify", "code": "truncated",
                 "message": "Публичная страница Spotify отдаёт не более 100 треков"}
            )
        return result

    async def get_artist(self, artist_id: str, tokens: Tokens) -> ArtistDetails:
        if not re.fullmatch(r"[A-Za-z0-9]{22}", artist_id):
            raise self.fail("not_found", "Артист не найден", 404)
        artist = await self._api(f"/artists/{artist_id}", tokens)
        # /top-tracks was removed for new apps; search by artist name instead.
        found = await self._search(f'artist:"{artist.get("name", "")}"', "track", 20, tokens)
        return ArtistDetails(
            artist=ArtistSummary(
                id=artist_id, provider="spotify", name=artist.get("name") or "",
                cover_url=_image(artist.get("images")),
            ),
            tracks=[normalize_track(t) for t in found],
        )

    async def resolve_stream(self, track_id: str, tokens: Tokens) -> StreamInfo:
        raise self.fail("no_audio", "Spotify не отдаёт полный аудиопоток", 404)
