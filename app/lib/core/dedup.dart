/// Fuzzy matching and de-duplication of tracks coming from several sources.
library;

import '../data/models.dart';

final _feat = RegExp(r'(?:^|\s)(?:feat\.?|ft\.?|featuring)\s+[^()\[\]\-–—]+');
final _noise = RegExp(
  r'(official|video|audio|lyrics?|music video|hd|hq|4k|clip|клип|remaster(?:ed)?(?: \d{4})?|'
  r'\d{4} remaster(?:ed)?|explicit|album version|single version|original mix|radio edit|премьера)'
  r'(?![a-zа-я0-9])',
);
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
const _versions = [
  'remix', 'live', 'acoustic', 'instrumental', 'karaoke', 'cover', 'sped up',
  'slowed', 'nightcore', 'demo', 'reverb', 'ремикс', 'минус',
];
const _accents = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', 'é': 'e', 'è': 'e', 'ë': 'e',
  'ê': 'e', 'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o',
  'õ': 'o', 'ø': 'o', 'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n', 'ç': 'c', 'ё': 'е',
};

String normalizeText(String input) {
  var text = input.toLowerCase().split('').map((c) => _accents[c] ?? c).join();
  text = text.replaceAll(_feat, ' ').replaceAll(_noise, ' ');
  return text.split(_separators).where((w) => w.isNotEmpty).join(' ');
}

Set<String> _versionTags(String title) {
  final padded = ' ${title.toLowerCase().split(_separators).join(' ')} ';
  return {for (final v in _versions) if (padded.contains(' $v ')) v};
}

/// Dice coefficient over character bigrams, 0..1.
double similarity(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  if (a.length < 2 || b.length < 2) return 0;
  final grams = <String, int>{};
  for (var i = 0; i < a.length - 1; i++) {
    final g = a.substring(i, i + 2);
    grams[g] = (grams[g] ?? 0) + 1;
  }
  var hits = 0;
  for (var i = 0; i < b.length - 1; i++) {
    final g = b.substring(i, i + 2);
    final left = grams[g] ?? 0;
    if (left > 0) {
      grams[g] = left - 1;
      hits++;
    }
  }
  return 2 * hits / (a.length + b.length - 2);
}

/// "Artist - Title" uploads (typical for SoundCloud) also match as split parts.
List<(String, List<String>)> _variants(Track t) {
  final artists = [for (final a in t.artists) normalizeText(a)];
  final out = [(normalizeText(t.title), artists)];
  final split = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(t.title);
  if (split != null) {
    out.add((normalizeText(split.group(2)!), [normalizeText(split.group(1)!), ...artists]));
  }
  return out;
}

bool _artistsOverlap(List<String> a, List<String> b) {
  if (a.isEmpty || b.isEmpty) return true;
  for (final x in a) {
    for (final y in b) {
      if (x.isEmpty || y.isEmpty) continue;
      if (' $x '.contains(' $y ') || ' $y '.contains(' $x ') || similarity(x, y) >= 0.8) return true;
    }
  }
  return false;
}

/// Whether two entries are the same recording.
bool sameRecording(Track a, Track b, {int toleranceMs = 4000}) {
  if (a.isrc != null && b.isrc != null && a.isrc!.toUpperCase() == b.isrc!.toUpperCase()) {
    return true;
  }
  if (a.durationMs != null && b.durationMs != null) {
    if ((a.durationMs! - b.durationMs!).abs() > toleranceMs) return false;
  }
  final va = _versionTags(a.title), vb = _versionTags(b.title);
  if (va.length != vb.length || !va.containsAll(vb)) return false;
  for (final (titleA, artistsA) in _variants(a)) {
    for (final (titleB, artistsB) in _variants(b)) {
      if (similarity(titleA, titleB) >= 0.86 && _artistsOverlap(artistsA, artistsB)) return true;
    }
  }
  return false;
}

/// Which copy of a recording should be shown and played first.
const _priority = {
  SourceId.local: 0,
  SourceId.demo: 1,
  SourceId.yandex: 2,
  SourceId.soundcloud: 3,
  SourceId.spotify: 4,
};

/// Merges duplicates, keeping the order of first appearance. The best source
/// becomes the primary track, the others become its [Track.alternatives].
List<Track> dedupeTracks(List<Track> tracks) {
  final groups = <List<Track>>[];
  for (final track in tracks) {
    final copies = [track.flat, ...track.alternatives.map((a) => a.flat)];
    final group = groups.where((g) => g.any((other) => sameRecording(other, track))).firstOrNull;
    if (group == null) {
      groups.add(copies);
    } else {
      group.addAll(copies);
    }
  }
  return [for (final group in groups) _merge(group)];
}

Track _merge(List<Track> group) {
  int rank(Track t) => (t.playable ? 0 : 10) + _priority[t.source]!;
  final unique = <String, Track>{for (final t in group) t.key: t}.values.toList();
  var best = unique.first;
  for (final t in unique) {
    if (rank(t) < rank(best)) best = t;
  }
  final others = unique.where((t) => t.key != best.key).toList()
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  final cover = best.coverUrl ?? others.map((t) => t.coverUrl).nonNulls.firstOrNull;
  return best.copyWith(alternatives: others, coverUrl: cover);
}

/// Makes the copy from [source] the one that plays (source filter in search).
Track preferSource(Track track, SourceId? source) {
  if (source == null || track.source == source) return track;
  final copy = track.alternatives.where((a) => a.source == source).firstOrNull;
  if (copy == null) return track;
  return copy.copyWith(
    coverUrl: copy.coverUrl ?? track.coverUrl,
    alternatives: [track.flat, ...track.alternatives.where((a) => a.key != copy.key)],
  );
}
