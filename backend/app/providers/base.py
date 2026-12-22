"""Provider interface and shared HTTP error handling."""
from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass, field

import httpx

from app.cache.ttl import TTLCache
from app.core.config import Settings, Tokens
from app.models import ArtistDetails, ArtistSummary, Playlist, PlaylistSummary, Track
from app.providers.urls import ParsedUrl


class ProviderError(Exception):
    def __init__(self, provider: str, code: str, message: str, status: int = 502):
        super().__init__(message)
        self.provider = provider
        self.code = code
        self.message = message
        self.status = status


@dataclass
class StreamInfo:
    url: str
    kind: str = "progressive"  # progressive | hls
    mime: str = "audio/mpeg"
    headers: dict[str, str] = field(default_factory=dict)


class Provider(ABC):
    name: str

    def __init__(self, client: httpx.AsyncClient, settings: Settings, cache: TTLCache):
        self.client = client
        self.settings = settings
        self.cache = cache

    def fail(self, code: str, message: str, status: int = 502) -> ProviderError:
        return ProviderError(self.name, code, message, status)

    async def request(self, method: str, url: str, **kwargs) -> httpx.Response:
        try:
            response = await self.client.request(method, url, **kwargs)
        except httpx.TimeoutException:
            raise self.fail("timeout", "Источник не ответил вовремя", 504) from None
        except httpx.HTTPError as exc:
            raise self.fail("network", f"Сетевая ошибка: {type(exc).__name__}") from None
        status = response.status_code
        if status == 401:
            raise self.fail("unauthorized", "Токен отсутствует или недействителен", 401)
        if status == 403:
            raise self.fail("forbidden", "Доступ запрещён источником", 403)
        if status == 404:
            raise self.fail("not_found", "Не найдено", 404)
        if status == 429:
            raise self.fail("rate_limited", "Источник ограничил частоту запросов", 429)
        if status == 451:
            raise self.fail("geo_blocked", "Источник недоступен в регионе сервера", 451)
        if status >= 400:
            raise self.fail("upstream_error", f"Источник вернул HTTP {status}")
        return response

    async def get_json(self, url: str, **kwargs):
        response = await self.request("GET", url, **kwargs)
        try:
            return response.json()
        except ValueError:
            raise self.fail("bad_response", "Источник вернул некорректный ответ") from None

    @abstractmethod
    def availability(self, tokens: Tokens) -> tuple[bool, str]:
        """(usable for search, human readable detail)."""

    @abstractmethod
    async def search(self, query: str, limit: int, tokens: Tokens) -> list[Track]: ...

    @abstractmethod
    async def search_playlists(
        self, query: str, limit: int, tokens: Tokens
    ) -> list[PlaylistSummary]: ...

    @abstractmethod
    async def search_artists(
        self, query: str, limit: int, tokens: Tokens
    ) -> list[ArtistSummary]: ...

    @abstractmethod
    async def get_track(self, track_id: str, tokens: Tokens) -> Track: ...

    @abstractmethod
    async def get_playlist(self, parsed: ParsedUrl, tokens: Tokens) -> Playlist: ...

    @abstractmethod
    async def get_artist(self, artist_id: str, tokens: Tokens) -> ArtistDetails: ...

    @abstractmethod
    async def resolve_stream(self, track_id: str, tokens: Tokens) -> StreamInfo: ...

    async def health_probe(self, tokens: Tokens) -> tuple[bool, str]:
        ok, detail = self.availability(tokens)
        if not ok:
            return ok, detail
        try:
            await self.search("love", 1, tokens)
        except ProviderError as exc:
            return False, exc.message
        return True, detail
