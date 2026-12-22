import logging
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest
from fastapi.testclient import TestClient

from app.api.ranges import Unsatisfiable, parse_range
from app.core.security import RateLimiter, redact
from app.main import create_app

from .conftest import AUDIO, make_settings

SPOTIFY_URL = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"


def test_health(client):
    body = client.get("/health").json()
    assert body["status"] == "ok"
    assert body["providers"]["soundcloud"]["available"] is True
    assert body["providers"]["spotify"]["available"] is False


def test_search_partial_results(client, upstream):
    upstream.fail_yandex = True
    body = client.get("/search", params={"q": "one more time"}).json()
    assert [t["provider"] for t in body["tracks"]] == ["soundcloud"]
    assert {(w["provider"], w["code"]) for w in body["warnings"]} == {
        ("yandex", "rate_limited"), ("spotify", "unauthorized")}


def test_search_merges_and_links_candidates(client):
    body = client.get("/search", params={"q": "x", "providers": "yandex,soundcloud"}).json()
    yandex, cloud = body["tracks"]
    assert yandex["fallback_candidates"][0]["provider"] == "soundcloud"
    assert cloud["proxy_stream_path"].startswith("/stream/soundcloud/11?")
    assert body["warnings"] == []


def test_search_timeout_becomes_warning():
    async def slow(request):
        raise httpx.ReadTimeout("slow", request=request)

    with TestClient(create_app(make_settings(), httpx.MockTransport(slow))) as client:
        response = client.get("/search", params={"q": "a", "providers": "soundcloud"})
    assert response.status_code == 200
    assert response.json()["warnings"][0]["code"] == "timeout"


@pytest.mark.parametrize("upstream_ranges", [True, False])
def test_stream_range(client, upstream, upstream_ranges):
    upstream.cdn_supports_range = upstream_ranges
    response = client.get("/stream/soundcloud/11", headers={"Range": "bytes=100-199"})
    assert response.status_code == 206
    assert response.headers["content-range"] == f"bytes 100-199/{len(AUDIO)}"
    assert response.headers["accept-ranges"] == "bytes"
    assert response.headers["content-type"] == "audio/mpeg"
    assert response.content == AUDIO[100:200]

    full = client.get("/stream/soundcloud/11")
    assert full.status_code == 200 and full.content == AUDIO


def test_spotify_stream_falls_back(client):
    # No Spotify keys: metadata hints from the stream path are enough.
    response = client.get(
        "/stream/spotify/0DiWol3AO6WpXZgp0goxAV",
        params={"title": "One More Time", "artist": "Daft Punk", "duration_ms": 320357},
        headers={"Range": "bytes=0-9"},
    )
    assert response.status_code == 206
    assert response.headers["x-resolved-provider"] == "soundcloud"
    assert response.content == AUDIO[:10]


def test_resolve_endpoint(client):
    body = client.get("/resolve/spotify/0DiWol3AO6WpXZgp0goxAV").json()
    assert body == {"provider": "soundcloud", "track_id": "11", "kind": "progressive",
                    "mime": "audio/mpeg", "path": "/stream/soundcloud/11"}


def test_yandex_without_token_needs_fallback(client):
    response = client.get("/stream/yandex/55", params={"fallback": "false"})
    assert response.status_code == 401 and response.json()["code"] == "unauthorized"


def test_import_spotify_with_fallbacks(client):
    body = client.post("/import/playlist", json={"url": SPOTIFY_URL}).json()
    assert body["title"] == "My Mix" and body["total"] == 1
    assert body["tracks"][0]["artists"] == ["Daft Punk"]
    assert body["tracks"][0]["fallback_candidates"][0]["provider"] == "soundcloud"


def test_import_bad_url(client):
    assert client.post("/import/playlist", json={"url": "https://example.com/x"}).status_code == 400


def test_hls_rewrite_and_signed_segments(client, upstream, monkeypatch):
    registry = client.app.state.registry

    async def hls(track_id, tokens):
        from app.providers.base import StreamInfo
        return StreamInfo("https://cdn.test/path/list.m3u8", "hls", "application/vnd.apple.mpegurl")

    monkeypatch.setattr(registry.providers["soundcloud"], "resolve_stream", hls)
    response = client.get("/stream/soundcloud/11")
    assert response.headers["content-type"] == "application/vnd.apple.mpegurl"
    lines = response.text.splitlines()
    assert 'URI="../../stream-segment?' in lines[1]
    segment = lines[3].removeprefix("../..")
    assert client.get(segment).content == AUDIO
    query = parse_qs(urlsplit(segment).query)
    forged = client.get("/stream-segment", params={"u": "https://evil.test/", "e": query["e"][0], "s": query["s"][0]})
    assert forged.status_code == 403


def test_api_key():
    app = create_app(make_settings(proxy_api_key="k3y"), httpx.MockTransport(lambda r: httpx.Response(404)))
    with TestClient(app) as client:
        assert client.get("/search", params={"q": "a"}).status_code == 401
        assert client.get("/search", params={"q": "a"}, headers={"X-Proxy-Key": "k3y"}).status_code == 200
        assert client.get("/health").json()["auth_required"] is True


def test_rate_limit():
    app = create_app(make_settings(rate_limit_per_minute=2), httpx.MockTransport(lambda r: httpx.Response(404)))
    with TestClient(app) as client:
        assert [client.get("/health").status_code for _ in range(3)] == [200, 200, 429]
    limiter = RateLimiter()
    assert limiter.allow("a", 1, now=0) and not limiter.allow("a", 1, now=30)
    assert limiter.allow("a", 1, now=61)


def test_parse_range():
    assert parse_range("bytes=0-", 10) == (0, 9)
    assert parse_range("bytes=-3", 10) == (7, 9)
    assert parse_range("bytes=2-100", 10) == (2, 9)
    assert parse_range("bytes=1-2,4-5", 10) is None
    with pytest.raises(Unsatisfiable):
        parse_range("bytes=10-", 10)


@pytest.mark.parametrize("text", [
    "Authorization: OAuth y0_secretsecret",
    "x-yandex-token: y0_secretsecret",
    "GET https://api-v2.soundcloud.com/x?client_id=secretsecret&a=1",
    "{'x-spotify-token': 'secretsecret'}",
    'GET /stream/a/1?key=secretsecret HTTP/1.1',
])
def test_redaction(text):
    assert "secretsecret" not in redact(text)


def test_logger_redacts(client, caplog):
    with caplog.at_level(logging.INFO):
        logging.getLogger("dotwave").info("token %s", "Bearer abcdefgh12345")
    assert "abcdefgh12345" not in caplog.text
