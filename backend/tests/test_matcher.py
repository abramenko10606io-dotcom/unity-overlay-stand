from app.models import Track
from app.providers.matcher import (
    attach_cross_candidates, best_matches, match_score, normalize,
)


def track(title, artist, ms=200000, provider="soundcloud", isrc=None, ident="1", playable=True):
    return Track(id=ident, provider=provider, title=title, artists=[artist], duration_ms=ms,
                 isrc=isrc, playable=playable)


def test_normalize():
    assert normalize("Ёлка (Official Video) feat. Somebody") == "елка"
    assert normalize("Beyoncé – Halo!") == "beyonce halo"
    assert normalize("Мой Рай") == "мой рай"


def test_isrc_wins():
    a = track("A", "x", isrc="us1", provider="spotify")
    b = track("completely different", "y", ms=1, isrc="US1")
    assert match_score(a, b) == 1.0


def test_title_artist_duration():
    a = track("One More Time", "Daft Punk", 320357, "spotify")
    assert match_score(a, track("Daft Punk - One More Time (Official Video)", "SomeUploader", 321000)) > 0.9
    assert match_score(a, track("One More Time", "Daft Punk", 30000)) == 0
    assert match_score(a, track("One More Time (Remix)", "Daft Punk", 320000)) == 0
    assert match_score(a, track("Harder Better", "Daft Punk", 320000)) == 0
    assert match_score(a, track("One More Time", "Britney Spears", 320000)) == 0


def test_best_matches_prefers_playable():
    target = track("Song", "Band", provider="spotify")
    result = best_matches(target, [track("Song", "Band", ident="a", playable=False),
                                   track("Song", "Band", 205000, ident="b")])
    assert [t.id for t, _ in result] == ["b", "a"]


def test_cross_candidates():
    items = [track("Song", "Band", provider="spotify", ident="s", playable=False),
             track("Song", "Band", ident="c"),
             track("Other", "Band", ident="o", provider="yandex")]
    attach_cross_candidates(items)
    assert [c.id for c in items[0].fallback_candidates] == ["c"]
    assert items[1].fallback_candidates == []  # spotify cannot play audio
