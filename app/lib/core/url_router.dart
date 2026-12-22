/// Detects which service a pasted link belongs to (regex router).
library;

import '../data/models.dart';

enum LinkKind {
  playlist('плейлист'),
  album('альбом'),
  track('трек'),
  artist('артист'),
  short('короткая ссылка');

  const LinkKind(this.label);
  final String label;
}

class MusicLink {
  const MusicLink(this.source, this.kind, this.url);

  final SourceId source;
  final LinkKind kind;
  final String url;
}

const _ya = r'^https?://music\.yandex\.(?:ru|com|by|kz|uz)/';
const _sp = r'^https?://open\.spotify\.com/(?:intl-[a-z-]+/|embed/)?(?:user/[^/]+/)?';
const _sc = r'^https?://(?:www\.|m\.)?soundcloud\.com/'
    r'(?!(?:discover|search|stream|you|upload|settings|charts|pages)(?:[/?#]|$))';
const _end = r'/?(?:[?#].*)?$';

final _rules = <(RegExp, SourceId, LinkKind)>[
  (RegExp('${_ya}users/[^/]+/playlists/\\d+$_end'), SourceId.yandex, LinkKind.playlist),
  (RegExp('${_ya}playlists/(?:[a-z]{2}\\.)?[0-9a-fA-F-]{16,40}$_end'), SourceId.yandex, LinkKind.playlist),
  (RegExp('${_ya}album/\\d+/track/\\d+$_end'), SourceId.yandex, LinkKind.track),
  (RegExp('${_ya}track/\\d+$_end'), SourceId.yandex, LinkKind.track),
  (RegExp('${_ya}album/\\d+$_end'), SourceId.yandex, LinkKind.album),
  (RegExp('${_ya}artist/\\d+(?:/[a-z-]+)?$_end'), SourceId.yandex, LinkKind.artist),
  (RegExp('${_sp}playlist/[A-Za-z0-9]{22}$_end'), SourceId.spotify, LinkKind.playlist),
  (RegExp('${_sp}album/[A-Za-z0-9]{22}$_end'), SourceId.spotify, LinkKind.album),
  (RegExp('${_sp}track/[A-Za-z0-9]{22}$_end'), SourceId.spotify, LinkKind.track),
  (RegExp('${_sp}artist/[A-Za-z0-9]{22}$_end'), SourceId.spotify, LinkKind.artist),
  (RegExp(r'^spotify:playlist:[A-Za-z0-9]{22}$'), SourceId.spotify, LinkKind.playlist),
  (RegExp(r'^spotify:album:[A-Za-z0-9]{22}$'), SourceId.spotify, LinkKind.album),
  (RegExp(r'^spotify:track:[A-Za-z0-9]{22}$'), SourceId.spotify, LinkKind.track),
  (RegExp(r'^spotify:artist:[A-Za-z0-9]{22}$'), SourceId.spotify, LinkKind.artist),
  (RegExp(r'^https?://on\.soundcloud\.com/[A-Za-z0-9]+/?(?:\?.*)?$'), SourceId.soundcloud, LinkKind.short),
  (RegExp('$_sc[^/?#]+/sets/[^/?#]+(?:/s-[A-Za-z0-9]+)?$_end'), SourceId.soundcloud, LinkKind.playlist),
  (
    RegExp('$_sc[^/?#]+/(?!(?:tracks|albums|sets|likes|reposts)(?:[/?#]|\$))[^/?#]+(?:/s-[A-Za-z0-9]+)?$_end'),
    SourceId.soundcloud,
    LinkKind.track
  ),
  (RegExp('$_sc[^/?#]+$_end'), SourceId.soundcloud, LinkKind.artist),
];

/// Returns null when the text holds no supported link.
MusicLink? detectLink(String input) {
  var text = input.trim();
  final found = RegExp(r'https?://[^\s<>"]+').firstMatch(text);
  if (found != null) {
    text = found.group(0)!;
  } else if (!text.startsWith('spotify:') && text.contains('/') && !text.contains(' ')) {
    text = 'https://$text';
  }
  for (final (pattern, source, kind) in _rules) {
    if (pattern.hasMatch(text)) return MusicLink(source, kind, text);
  }
  return null;
}
