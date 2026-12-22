"""Aggregation across providers: search, playlist import and stream fallback."""
from __future__ import annotations

import asyncio
import logging
from dataclasses import dataclass

import httpx

from app.cache.ttl import TTLCache
from app.core.config import PROVIDERS, Settings, Tokens
from app.models import Playlist, SearchResponse, Track, Warning_
from app.providers.base import Provider, ProviderError, StreamInfo
from app.providers.matcher import attach_cross_candidates, best_matches
from app.providers.soundcloud import SoundCloudProvider
from app.providers.spotify import SpotifyProvider
from app.providers.urls import ParsedUrl
from app.providers.yandex import YandexProvider

log = logging.getLogger("dotwave")

MAX_FALLBACK_LOOKUPS = 200


@dataclass
class Resolved:
    info: StreamInfo
    provider: str
    track_id: str


def warning_from(provider: str, exc: BaseException) -> Warning_:
    if isinstance(exc, ProviderError):
        return Warning_(provider=provider, code=exc.code, message=exc.message)
    if isinstance(exc, (asyncio.TimeoutError, TimeoutError)):
        return Warning_(provider=provider, code="timeout", message="Источник не ответил вовремя")
    log.warning("provider %s failed: %r", provider, exc)
    return Warning_(provider=provider, code="error", message="Внутренняя ошибка источника")


class Registry:
    def __init__(self, client: httpx.AsyncClient, settings: Settings):
        self.settings = settings
        self.client = client
        self.cache = TTLCache(maxsize=2048)
        classes = (YandexProvider, SpotifyProvider, SoundCloudProvider)
        self.providers: dict[str, Provider] = {
            cls.name: cls(client, settings, self.cache)
            for cls in classes
            if cls.name in settings.enabled_providers
        }

    def get(self, name: str) -> Provider:
        provider = self.providers.get(name)
        if provider is None:
            raise ProviderError(name, "disabled", "Источник отключён или неизвестен", 404)
        return provider

    async def _timed(self, coro):
        return await asyncio.wait_for(coro, self.settings.provider_timeout)

    async def search(
        self, query: str, names: list[str], limit: int, tokens: Tokens, kind: str = "tracks"
    ) -> SearchResponse:
        response = SearchResponse(query=query)
        selected = []
        for name in dict.fromkeys(names):
            if name in self.providers:
                selected.append(name)
            elif name in PROVIDERS:
                response.warnings.append(
                    Warning_(provider=name, code="disabled", message="Источник отключён на сервере")
                )
            else:
                response.warnings.append(
                    Warning_(provider=name, code="unknown", message="Неизвестный источник")
                )

        method = {"tracks": "search", "playlists": "search_playlists", "artists": "search_artists"}

        async def one(name: str):
            key = ("search", kind, name, query.casefold(), limit, tokens.fingerprint())
            call = getattr(self.providers[name], method[kind])
            return await self.cache.get_or_load(
                key, self.settings.search_ttl,
                lambda: self._timed(call(query, limit, tokens)),
            )

        results = await asyncio.gather(*(one(n) for n in selected), return_exceptions=True)
        buckets = []
        for name, result in zip(selected, results):
            if isinstance(result, BaseException):
                response.warnings.append(warning_from(name, result))
            else:
                buckets.append([item.model_copy() for item in result])

        # Interleave so no provider dominates the top of the list.
        merged = [
            bucket[i]
            for i in range(max(map(len, buckets), default=0))
            for bucket in buckets
            if i < len(bucket)
        ]
        setattr(response, kind, merged)
        if kind == "tracks":
            attach_cross_candidates(response.tracks)
        return response

    def _audio_order(self, tokens: Tokens) -> list[str]:
        """Providers able to deliver audio, best quality first."""
        order = ["yandex", "soundcloud"] if tokens.yandex else ["soundcloud"]
        return [name for name in order if name in self.providers]

    async def find_alternatives(
        self, target: Track, tokens: Tokens, exclude: str | None = None
    ) -> list[tuple[Track, float]]:
        names = [n for n in self._audio_order(tokens) if n != (exclude or target.provider)]
        if not names or not target.title:
            return []
        query = f"{target.artists[0] if target.artists else ''} {target.title}".strip()
        found = await self.search(query, names, 10, tokens)
        matches = best_matches(target, [t for t in found.tracks if t.playable])
        # Keep provider quality order among playable matches.
        return sorted(matches, key=lambda m: names.index(m[0].provider))

    async def resolve_stream(
        self, name: str, track_id: str, tokens: Tokens, hints: Track | None = None,
        fallback: bool = True,
    ) -> Resolved:
        key = ("stream", name, track_id, fallback, tokens.fingerprint())

        async def load() -> Resolved:
            provider = self.get(name)
            try:
                info = await self._timed(provider.resolve_stream(track_id, tokens))
                return Resolved(info, name, track_id)
            except (ProviderError, asyncio.TimeoutError) as exc:
                if not fallback:
                    raise
                failure = exc

            target = hints
            try:
                target = await self._timed(provider.get_track(track_id, tokens))
            except (ProviderError, asyncio.TimeoutError):
                pass
            if target is not None:
                for match, _ in (await self.find_alternatives(target, tokens, exclude=name))[:4]:
                    try:
                        info = await self._timed(
                            self.get(match.provider).resolve_stream(match.id, tokens)
                        )
                        return Resolved(info, match.provider, match.id)
                    except (ProviderError, asyncio.TimeoutError):
                        continue
            if isinstance(failure, ProviderError) and failure.code != "no_audio":
                raise failure
            raise ProviderError(
                name, "no_alternative", "Не найден другой источник для этого трека", 404
            )

        return await self.cache.get_or_load(key, self.settings.stream_ttl, load)

    def forget_stream(self, name: str, track_id: str, tokens: Tokens) -> None:
        for fallback in (True, False):
            self.cache.delete(("stream", name, track_id, fallback, tokens.fingerprint()))

    async def import_playlist(
        self, parsed: ParsedUrl, tokens: Tokens, resolve_fallbacks: bool
    ) -> Playlist:
        provider = self.get(parsed.provider)
        key = ("playlist", parsed.url, resolve_fallbacks, tokens.fingerprint())

        async def load() -> Playlist:
            playlist = await asyncio.wait_for(
                provider.get_playlist(parsed, tokens), self.settings.provider_timeout * 5
            )
            playlist.warnings = [Warning_.model_validate(w) for w in playlist.warnings]
            if resolve_fallbacks:
                await self._resolve_fallbacks(playlist, tokens)
            return playlist

        return await self.cache.get_or_load(key, self.settings.playlist_ttl, load)

    async def _resolve_fallbacks(self, playlist: Playlist, tokens: Tokens) -> None:
        needs_all = playlist.provider == "yandex" and not tokens.yandex
        pending = [t for t in playlist.tracks if needs_all or not t.playable]
        if len(pending) > MAX_FALLBACK_LOOKUPS:
            playlist.warnings.append(
                Warning_(
                    provider=playlist.provider, code="partial_fallbacks",
                    message=f"Замены подобраны для первых {MAX_FALLBACK_LOOKUPS} треков, "
                    "для остальных они найдутся при воспроизведении",
                )
            )
        gate = asyncio.Semaphore(5)
        missing = 0

        async def one(track: Track) -> None:
            nonlocal missing
            async with gate:
                matches = await self.find_alternatives(track, tokens)
            track.fallback_candidates = [m.as_candidate(s) for m, s in matches[:3]]
            missing += not matches

        await asyncio.gather(*(one(t) for t in pending[:MAX_FALLBACK_LOOKUPS]))
        if missing:
            playlist.warnings.append(
                Warning_(
                    provider=playlist.provider, code="no_fallback",
                    message=f"Без замены осталось треков: {missing}",
                )
            )
