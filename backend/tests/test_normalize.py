from app.providers import soundcloud, spotify, yandex

from .conftest import sc_track


def test_yandex_track():
    track = yandex.normalize_track({
        "id": "55:99", "title": "Song", "version": "Remix", "durationMs": 1000,
        "artists": [{"name": "A"}, {"name": "B"}], "albums": [{"title": "Al"}],
        "coverUri": "avatars.yandex.net/x/%%", "available": False,
    })
    assert (track.id, track.title, track.artists, track.album) == ("55", "Song (Remix)", ["A", "B"], "Al")
    assert track.cover_url == "https://avatars.yandex.net/x/400x400"
    assert track.playable is False
    assert track.proxy_stream_path.startswith("/stream/yandex/55?title=Song")


def test_spotify_track():
    track = spotify.normalize_track({
        "id": "x" * 22, "name": "S", "duration_ms": 5, "artists": [{"name": "A"}],
        "album": {"name": "Al", "images": [{"url": "u"}]}, "external_ids": {"isrc": "GB1"},
    })
    assert (track.provider, track.isrc, track.cover_url, track.playable) == ("spotify", "GB1", "u", False)


def test_soundcloud_track_and_transcoding():
    track = soundcloud.normalize_track(sc_track(publisher_metadata={"isrc": "FR1"}))
    assert (track.id, track.isrc, track.duration_ms) == ("11", "FR1", 320000)
    assert track.cover_url.endswith("art-t500x500.jpg")
    assert soundcloud.normalize_track(sc_track(policy="SNIP")).playable is False
    chosen = soundcloud.pick_transcoding(sc_track()["media"]["transcodings"])
    assert chosen["format"]["protocol"] == "progressive"
    assert soundcloud.pick_transcoding([{"format": {"protocol": "ctr-encrypted-hls"}}]) is None


def test_yandex_direct_url():
    xml = "<download-info><host>h</host><path>/p/q</path><ts>t1</ts><s>salt</s></download-info>"
    url = yandex.build_direct_url(xml)
    assert url.startswith("https://h/get-mp3/") and url.endswith("/t1/p/q")
    assert len(url.split("/")[4]) == 32
