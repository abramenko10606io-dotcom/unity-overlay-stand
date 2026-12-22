import 'package:dotwave/core/dedup.dart';
import 'package:dotwave/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Track track(
  String id,
  SourceId source,
  String title,
  String artist, {
  int ms = 200000,
  String? isrc,
  bool playable = true,
}) =>
    Track(
      id: id,
      source: source,
      title: title,
      artists: [artist],
      durationMs: ms,
      isrc: isrc,
      playable: playable,
    );

void main() {
  test('normalizes decorations, accents and ё', () {
    expect(normalizeText('Beyoncé – Halo (Official Video)'), 'beyonce halo');
    expect(normalizeText('Ёлка feat. Somebody'), 'елка');
  });

  test('merges the same recording and keeps the best playable source first', () {
    final result = dedupeTracks([
      track('s', SourceId.spotify, 'One More Time', 'Daft Punk', ms: 320357, playable: false),
      track('c', SourceId.soundcloud, 'Daft Punk - One More Time (Official Audio)', 'uploader',
          ms: 321000),
      track('y', SourceId.yandex, 'One More Time', 'Daft Punk', ms: 320500),
    ]);
    expect(result, hasLength(1));
    expect(result.single.source, SourceId.yandex);
    expect(result.single.alternatives.map((t) => t.source),
        [SourceId.soundcloud, SourceId.spotify]);
    expect(result.single.sources, hasLength(3));
  });

  test('keeps different versions, artists and lengths apart', () {
    final result = dedupeTracks([
      track('1', SourceId.yandex, 'Song', 'Band'),
      track('2', SourceId.soundcloud, 'Song (Remix)', 'Band'),
      track('3', SourceId.soundcloud, 'Song', 'Somebody Else'),
      track('4', SourceId.soundcloud, 'Song', 'Band', ms: 260000),
    ]);
    expect(result, hasLength(4));
  });

  test('ISRC matches even when titles differ, order is preserved', () {
    final result = dedupeTracks([
      track('a', SourceId.yandex, 'Первая', 'А', isrc: 'RU1'),
      track('b', SourceId.yandex, 'Вторая', 'Б'),
      track('c', SourceId.soundcloud, 'First', 'A', isrc: 'ru1', ms: 1),
    ]);
    expect(result.map((t) => t.id), ['a', 'b']);
    expect(result.first.alternatives.single.id, 'c');
  });

  test('source filter promotes that copy', () {
    final merged = dedupeTracks([
      track('y', SourceId.yandex, 'Song', 'Band'),
      track('c', SourceId.soundcloud, 'Song', 'Band'),
    ]).single;
    final preferred = preferSource(merged, SourceId.soundcloud);
    expect(preferred.id, 'c');
    expect(preferred.alternatives.single.id, 'y');
    expect(preferSource(merged, null), same(merged));
  });
}
