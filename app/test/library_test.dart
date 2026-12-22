import 'dart:convert';

import 'package:dotwave/core/app_settings.dart';
import 'package:dotwave/data/demo_catalog.dart';
import 'package:dotwave/data/library.dart';
import 'package:dotwave/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('JSON round trip and merge', () {
    final library = Library(settings: const AppSettings(backendUrl: 'http://x', blur: 7))
      ..toggleLike(demoTracks[0])
      ..addHistory(demoTracks[1])
      ..addSearch('abc');
    library.playlists.add(SavedPlaylist(id: 'p', name: 'Mix', tracks: [demoTracks[2]]));
    final copy = Library.fromJson(jsonDecode(jsonEncode(library.toJson())));
    expect(copy.likes, library.likes);
    expect(copy.playlists.single.tracks.single.uri, demoTracks[2].uri);
    expect(copy.settings.backendUrl, 'http://x');
    expect(copy.settings.blur, 7);

    final other = Library()..toggleLike(demoTracks[3]);
    other.playlists.add(SavedPlaylist(id: 'p', name: 'Mix', tracks: [demoTracks[4]]));
    copy.merge(other);
    expect(copy.likes, hasLength(2));
    expect(copy.playlists.single.tracks, hasLength(2));
  });

  test('rejects foreign files', () {
    expect(() => Library.fromJson({'likes': []}), throwsFormatException);
  });

  test('reads the backend track schema', () {
    final track = Track.fromJson({
      'id': '1',
      'provider': 'spotify',
      'title': 'T',
      'artists': ['A'],
      'duration_ms': 1000,
      'playable': false,
      'fallback_candidates': [
        {'id': '2', 'provider': 'soundcloud', 'title': 'T', 'score': 0.9},
      ],
    })!;
    expect(track.playable, isFalse);
    expect(track.alternatives.single.source, SourceId.soundcloud);
  });

  test('cleans backend URLs', () {
    expect(AppSettings.cleanUrl(' 192.168.1.10:8000/ '), 'http://192.168.1.10:8000');
    expect(AppSettings.cleanUrl('https://vps.example/music/'), 'https://vps.example/music');
    expect(AppSettings.cleanUrl(''), '');
  });
}
