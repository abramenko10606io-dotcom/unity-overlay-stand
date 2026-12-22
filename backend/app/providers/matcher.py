"""Fuzzy matching of the same recording across providers."""
from __future__ import annotations

import re
import unicodedata
from difflib import SequenceMatcher

from app.models import Track

MATCH_THRESHOLD = 0.74

# Words that denote a different recording: both sides must agree on them.
_VERSION_WORDS = (
    "remix", "live", "acoustic", "instrumental", "karaoke", "cover", "sped up",
    "speed up", "slowed", "nightcore", "demo", "reverb", "ремикс", "минус",
)
# Decorations that never change the recording.
_NOISE = re.compile(
    r"\b(official|video|audio|lyrics?|lyric video|music video|hd|hq|4k|clip|клип|"
    r"remaster(?:ed)?(?: \d{4})?|\d{4} remaster(?:ed)?|explicit|album version|"
    r"single version|original mix|radio edit|free download|премьера|official music)\b"
)
_FEAT = re.compile(r"\b(?:feat\.?|ft\.?|featuring|при участии)\s+[^()\[\]\-–—]+")


def normalize(text: str) -> str:
    text = (text or "").casefold().replace("ё", "е")
    # Strip diacritics but keep Cyrillic "й", which NFKD would split apart.
    text = "".join(
        ch if ch == "й" else "".join(
            c for c in unicodedata.normalize("NFKD", ch) if not unicodedata.combining(c)
        )
        for ch in text
    )
    text = _FEAT.sub(" ", text)
    text = _NOISE.sub(" ", text)
    text = re.sub(r"[^\w]+|_", " ", text)
    return " ".join(text.split())


def version_tags(title: str) -> frozenset[str]:
    low = (title or "").casefold()
    return frozenset(w for w in _VERSION_WORDS if re.search(rf"\b{w}\b", low))


def split_artist_title(title: str) -> tuple[str | None, str]:
    """SoundCloud uploads are often named "Artist - Title"."""
    parts = re.split(r"\s+[-–—]\s+", title or "", maxsplit=1)
    if len(parts) == 2 and not _NOISE.fullmatch(parts[1].casefold().strip()):
        return parts[0], parts[1]
    return None, title


def _ratio(a: str, b: str) -> float:
    if not a or not b:
        return 0.0
    plain = SequenceMatcher(None, a, b).ratio()
    ordered = SequenceMatcher(None, " ".join(sorted(a.split())), " ".join(sorted(b.split()))).ratio()
    return max(plain, ordered)


def _variants(track: Track) -> list[tuple[str, list[str]]]:
    artists = [normalize(a) for a in track.artists]
    variants = [(normalize(track.title), artists)]
    prefix, rest = split_artist_title(track.title)
    if prefix:
        extra = [normalize(a) for a in re.split(r",|&| x ", prefix)]
        variants.append((normalize(rest), extra + artists))
    return [(t, [a for a in names if a]) for t, names in variants]


def _artist_score(a: list[str], b: list[str]) -> float:
    if not a or not b:
        return 0.4
    best = max(_ratio(x, y) for x in a for y in b)
    joined_a, joined_b = " ".join(a), " ".join(b)
    if any(f" {x} " in f" {joined_b} " for x in a) or any(f" {y} " in f" {joined_a} " for y in b):
        return 1.0
    return best


def match_score(a: Track, b: Track) -> float:
    """0..1 likelihood that two tracks are the same recording."""
    if a.isrc and b.isrc and a.isrc.upper() == b.isrc.upper():
        return 1.0
    if version_tags(a.title) != version_tags(b.title):
        return 0.0

    duration = 0.6  # neutral when unknown
    if a.duration_ms and b.duration_ms:
        diff = abs(a.duration_ms - b.duration_ms) / 1000
        if diff > 20:
            return 0.0
        duration = 1.0 if diff <= 3 else max(0.0, 1 - (diff - 3) / 12)

    best = 0.0
    for title_a, artists_a in _variants(a):
        for title_b, artists_b in _variants(b):
            title = _ratio(title_a, title_b)
            artist = _artist_score(artists_a, artists_b)
            if title < 0.75 or artist < 0.6:
                continue
            best = max(best, 0.55 * title + 0.3 * artist + 0.15 * duration)
    return best


def best_matches(
    target: Track, candidates: list[Track], threshold: float = MATCH_THRESHOLD
) -> list[tuple[Track, float]]:
    scored = [(c, match_score(target, c)) for c in candidates]
    good = [item for item in scored if item[1] >= threshold]
    # Prefer playable sources among equally good matches.
    return sorted(good, key=lambda item: (item[0].playable, item[1]), reverse=True)


def attach_cross_candidates(tracks: list[Track], limit: int = 3) -> None:
    """Fill fallback_candidates from matches found within one result set."""
    for track in tracks:
        others = [t for t in tracks if t.provider != track.provider and t.playable]
        seen: set[str] = set()
        picked = []
        for match, score in best_matches(track, others):
            if match.provider in seen:
                continue
            seen.add(match.provider)
            picked.append(match.as_candidate(score))
        track.fallback_candidates = picked[:limit]
