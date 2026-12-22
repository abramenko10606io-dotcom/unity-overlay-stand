import json

import httpx
import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.main import create_app

AUDIO = bytes(range(256)) * 40  # 10240 bytes


def make_settings(**overrides) -> Settings:
    values = dict(
        yandex_token="", spotify_client_id="", spotify_client_secret="",
        soundcloud_client_id="testclientid", soundcloud_token="", proxy_api_key="",
        signing_secret="test-secret", rate_limit_per_minute=1000,
        stream_rate_limit_per_minute=1000,
    )
    values.update(overrides)
    return Settings(**values)


def sc_track(track_id=11, title="Daft Punk - One More Time", duration=320000, **extra):
    return {
        "id": track_id, "title": title, "full_duration": duration,
        "user": {"username": "Daft Punk", "avatar_url": "https://i1.sndcdn.com/a-large.jpg"},
        "artwork_url": "https://i1.sndcdn.com/art-large.jpg",
        "policy": "ALLOW", "streamable": True,
        "media": {"transcodings": [
            {"url": f"https://api-v2.soundcloud.com/media/{track_id}/hls", "snipped": False,
             "format": {"protocol": "hls", "mime_type": "audio/mp4"}},
            {"url": f"https://api-v2.soundcloud.com/media/{track_id}/progressive",
             "snipped": False,
             "format": {"protocol": "progressive", "mime_type": "audio/mpeg"}},
        ]},
        **extra,
    }


def streamed(status: int, body: bytes, headers: dict) -> httpx.Response:
    """Unread streaming response, like a real network one."""
    headers = {"Content-Length": str(len(body)), **headers}
    return httpx.Response(status, stream=httpx.ByteStream(body), headers=headers)


class FakeUpstream:
    """Minimal SoundCloud / Yandex / Spotify / CDN emulation."""

    def __init__(self):
        self.cdn_supports_range = True
        self.fail_yandex = False
        self.sc_tracks = [sc_track()]
        self.requests: list[httpx.Request] = []

    def _cdn(self, request: httpx.Request) -> httpx.Response:
        rng = request.headers.get("range")
        if rng and self.cdn_supports_range:
            start, end = rng.removeprefix("bytes=").split("-")
            start, end = int(start), int(end or len(AUDIO) - 1)
            return streamed(206, AUDIO[start : end + 1], {
                "Content-Range": f"bytes {start}-{end}/{len(AUDIO)}",
                "Content-Type": "audio/mpeg",
            })
        return streamed(200, AUDIO, {"Content-Type": "audio/mpeg"})

    def __call__(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        host, path = request.url.host, request.url.path
        if host == "cdn.test" and not path.endswith(".m3u8"):
            return self._cdn(request)
        if host == "api.music.yandex.net":
            if self.fail_yandex:
                return httpx.Response(429)
            return httpx.Response(200, json={"result": {"tracks": {"results": [{
                "id": 55, "title": "One More Time", "durationMs": 320500,
                "artists": [{"name": "Daft Punk"}], "albums": [{"title": "Discovery"}],
                "coverUri": "avatars.yandex.net/get-music-content/x/%%", "available": True,
            }]}}})
        if host == "api-v2.soundcloud.com":
            if path == "/search/tracks":
                return httpx.Response(200, json={"collection": self.sc_tracks})
            if path.startswith("/tracks/"):
                return httpx.Response(200, json=sc_track(int(path.rsplit("/", 1)[1])))
            if path.startswith("/media/"):
                return httpx.Response(200, json={"url": "https://cdn.test/audio.mp3"})
        if host == "cdn.test":
            if path.endswith(".m3u8"):
                return httpx.Response(200, text=(
                    '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:10,\nseg1.m4s\n'
                ))
        if host == "open.spotify.com":
            data = {"props": {"pageProps": {"state": {"data": {"entity": {
                "name": "My Mix", "subtitle": "someone",
                "coverArt": {"sources": [{"url": "https://i.scdn.co/cover"}]},
                "trackList": [{
                    "uri": "spotify:track:0DiWol3AO6WpXZgp0goxAV", "title": "One More Time",
                    "subtitle": "Daft\xa0Punk", "duration": 320357,
                }],
            }}}}}}
            return httpx.Response(
                200, text=f'<script id="__NEXT_DATA__" type="application/json">{json.dumps(data)}</script>'
            )
        return httpx.Response(404)


@pytest.fixture
def upstream():
    return FakeUpstream()


@pytest.fixture
def client(upstream):
    app = create_app(make_settings(), transport=httpx.MockTransport(upstream))
    with TestClient(app) as test_client:
        yield test_client
