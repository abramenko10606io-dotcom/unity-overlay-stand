import pytest

from app.providers.urls import UnsupportedUrl, parse_url

SPOTIFY_ID = "37i9dQZF1DXcBWIGoYBM5M"


@pytest.mark.parametrize(
    "url,provider,kind,ident,owner",
    [
        ("https://music.yandex.ru/users/yamusic-top/playlists/1076", "yandex", "playlist", "1076", "yamusic-top"),
        ("music.yandex.com/users/a.b/playlists/3?utm=1", "yandex", "playlist", "3", "a.b"),
        ("https://music.yandex.ru/playlists/lk.3f5a0c7e-1111-2222-3333-444455556666", "yandex", "playlist", "lk.3f5a0c7e-1111-2222-3333-444455556666", None),
        ("https://music.yandex.ru/album/123/track/456", "yandex", "track", "456", None),
        ("https://music.yandex.by/album/123", "yandex", "album", "123", None),
        ("https://music.yandex.kz/artist/79215", "yandex", "artist", "79215", None),
        (f"https://open.spotify.com/playlist/{SPOTIFY_ID}?si=abc", "spotify", "playlist", SPOTIFY_ID, None),
        (f"https://open.spotify.com/intl-de/album/{SPOTIFY_ID}", "spotify", "album", SPOTIFY_ID, None),
        (f"spotify:track:{SPOTIFY_ID}", "spotify", "track", SPOTIFY_ID, None),
        (f"https://open.spotify.com/user/bob/playlist/{SPOTIFY_ID}", "spotify", "playlist", SPOTIFY_ID, None),
        ("https://soundcloud.com/artist/sets/best-of", "soundcloud", "playlist", "best-of", "artist"),
        ("https://m.soundcloud.com/artist/song", "soundcloud", "track", "song", "artist"),
        ("https://soundcloud.com/artist", "soundcloud", "artist", "artist", None),
        ("https://on.soundcloud.com/AbC12", "soundcloud", "short", "AbC12", None),
        ("Слушай! https://soundcloud.com/a/sets/b", "soundcloud", "playlist", "b", "a"),
    ],
)
def test_parse(url, provider, kind, ident, owner):
    parsed = parse_url(url)
    assert (parsed.provider, parsed.kind, parsed.id, parsed.owner) == (provider, kind, ident, owner)


@pytest.mark.parametrize(
    "url",
    ["", "https://youtube.com/watch?v=1", "https://music.yandex.ru.evil.com/album/1",
     "https://open.spotify.com/playlist/short", "ftp://soundcloud.com/a/b",
     "https://soundcloud.com/discover", "https://music.yandex.ru/users/x/playlists/abc"],
)
def test_rejects(url):
    with pytest.raises(UnsupportedUrl):
        parse_url(url)
