import 'package:dotwave/core/url_router.dart';
import 'package:dotwave/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '37i9dQZF1DXcBWIGoYBM5M';
  final cases = <String, (SourceId, LinkKind)>{
    'https://music.yandex.ru/users/yamusic-top/playlists/1076': (SourceId.yandex, LinkKind.playlist),
    'music.yandex.com/album/1/track/2?utm=x': (SourceId.yandex, LinkKind.track),
    'https://music.yandex.by/album/123': (SourceId.yandex, LinkKind.album),
    'https://music.yandex.ru/playlists/lk.3f5a0c7e-1111-2222-3333-444455556666':
        (SourceId.yandex, LinkKind.playlist),
    'https://music.yandex.kz/artist/79215': (SourceId.yandex, LinkKind.artist),
    'https://open.spotify.com/playlist/$id?si=1': (SourceId.spotify, LinkKind.playlist),
    'https://open.spotify.com/intl-de/album/$id': (SourceId.spotify, LinkKind.album),
    'spotify:track:$id': (SourceId.spotify, LinkKind.track),
    'https://soundcloud.com/artist/sets/best-of': (SourceId.soundcloud, LinkKind.playlist),
    'https://m.soundcloud.com/artist/song': (SourceId.soundcloud, LinkKind.track),
    'https://soundcloud.com/artist': (SourceId.soundcloud, LinkKind.artist),
    'https://on.soundcloud.com/AbC12': (SourceId.soundcloud, LinkKind.short),
    'Слушай: https://soundcloud.com/a/sets/b': (SourceId.soundcloud, LinkKind.playlist),
  };

  for (final entry in cases.entries) {
    test('routes ${entry.key}', () {
      final link = detectLink(entry.key);
      expect(link, isNotNull);
      expect((link!.source, link.kind), entry.value);
    });
  }

  test('rejects unsupported text', () {
    for (final bad in [
      '',
      'hello',
      'https://youtube.com/watch?v=1',
      'https://music.yandex.ru.evil.com/album/1',
      'https://open.spotify.com/playlist/short',
      'https://soundcloud.com/discover',
      'https://soundcloud.com/artist/likes',
    ]) {
      expect(detectLink(bad), isNull, reason: bad);
    }
  });
}
