"""Normalized API schema shared by all providers."""
from __future__ import annotations

from typing import Literal
from urllib.parse import quote, urlencode

from pydantic import BaseModel, Field

Provider = Literal["yandex", "spotify", "soundcloud"]


def stream_path(
    provider: str,
    track_id: str,
    title: str = "",
    artist: str = "",
    duration_ms: int | None = None,
    isrc: str | None = None,
) -> str:
    """Relative stream URL. The metadata hints let the backend find a fallback
    source even when the original provider cannot describe the track."""
    params = {"title": title, "artist": artist, "duration_ms": duration_ms, "isrc": isrc}
    query = urlencode({k: v for k, v in params.items() if v})
    path = f"/stream/{provider}/{quote(str(track_id), safe='')}"
    return f"{path}?{query}" if query else path


class FallbackCandidate(BaseModel):
    id: str
    provider: Provider
    title: str
    artists: list[str] = Field(default_factory=list)
    duration_ms: int | None = None
    proxy_stream_path: str
    score: float = 0.0


class Track(BaseModel):
    id: str
    provider: Provider
    title: str
    artists: list[str] = Field(default_factory=list)
    album: str | None = None
    duration_ms: int | None = None
    cover_url: str | None = None
    isrc: str | None = None
    stream_url: str | None = None
    proxy_stream_path: str = ""
    fallback_candidates: list[FallbackCandidate] = Field(default_factory=list)
    # False when the provider itself cannot deliver the full audio.
    playable: bool = True

    def model_post_init(self, __context) -> None:
        if not self.proxy_stream_path:
            self.proxy_stream_path = stream_path(
                self.provider,
                self.id,
                self.title,
                self.artists[0] if self.artists else "",
                self.duration_ms,
                self.isrc,
            )

    def as_candidate(self, score: float) -> FallbackCandidate:
        return FallbackCandidate(
            id=self.id,
            provider=self.provider,
            title=self.title,
            artists=self.artists,
            duration_ms=self.duration_ms,
            proxy_stream_path=self.proxy_stream_path,
            score=round(score, 3),
        )


class PlaylistSummary(BaseModel):
    id: str
    provider: Provider
    title: str
    owner: str | None = None
    cover_url: str | None = None
    track_count: int | None = None
    url: str


class ArtistSummary(BaseModel):
    id: str
    provider: Provider
    name: str
    cover_url: str | None = None


class Warning_(BaseModel):
    provider: str
    code: str
    message: str


class SearchResponse(BaseModel):
    query: str
    tracks: list[Track] = Field(default_factory=list)
    playlists: list[PlaylistSummary] = Field(default_factory=list)
    artists: list[ArtistSummary] = Field(default_factory=list)
    warnings: list[Warning_] = Field(default_factory=list)


class ImportRequest(BaseModel):
    url: str = Field(min_length=8, max_length=2048)
    resolve_fallbacks: bool = True


class Playlist(BaseModel):
    provider: Provider
    id: str
    title: str
    owner: str | None = None
    cover_url: str | None = None
    tracks: list[Track] = Field(default_factory=list)
    total: int = 0
    warnings: list[Warning_] = Field(default_factory=list)


class ArtistDetails(BaseModel):
    artist: ArtistSummary
    tracks: list[Track] = Field(default_factory=list)
