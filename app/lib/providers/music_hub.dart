/// Facade over all adapters: parallel search, de-duplication and routing.
library;

import '../core/app_settings.dart';
import '../core/dedup.dart';
import '../data/models.dart';
import 'local_provider.dart';
import 'music_provider.dart';
import 'proxy_api_provider.dart';

class MusicHub {
  MusicHub({
    required this.settings,
    required this.proxy,
    required this.local,
    required this.demo,
  });

  final AppSettings Function() settings;
  final ProxyApiProvider proxy;
  final LocalProvider local;
  final DemoProvider demo;

  /// Without a backend URL the built-in demo catalogue stands in.
  bool get demoMode => !settings().hasBackend;

  List<MusicProvider> get _active => [
        if (!demoMode) proxy,
        if (settings().sources.contains(SourceId.local)) local,
        if (demoMode) demo,
      ];

  MusicProvider providerFor(SourceId source) => switch (source) {
        SourceId.local => local,
        SourceId.demo => demo,
        _ => proxy,
      };

  /// Queries every enabled source at once; one failure never hides the others.
  Future<SearchResults> search(String query, {SearchKind kind = SearchKind.tracks}) async {
    final enabled = {...settings().sources, SourceId.demo};
    final warnings = <ProviderWarning>[];
    final results = await Future.wait([
      for (final provider in _active)
        provider.search(query, kind: kind, only: enabled).catchError((Object e) {
          warnings.add(ProviderWarning(provider == proxy ? 'Прокси' : 'Устройство', '$e'));
          return const SearchResults();
        }),
    ]);
    return SearchResults(
      tracks: dedupeTracks([for (final r in results) ...r.tracks]),
      playlists: [for (final r in results) ...r.playlists],
      artists: [for (final r in results) ...r.artists],
      warnings: [for (final r in results) ...r.warnings, ...warnings],
    );
  }

  Future<PlayableSource> getTrackStream(Track track) =>
      providerFor(track.source).getTrackStream(track);

  /// Finds the same recording elsewhere (used when a source fails).
  Future<List<Track>> findAlternatives(Track track) async {
    if (demoMode || track.source == SourceId.demo) return const [];
    final found = await proxy.search(
      '${track.artists.firstOrNull ?? ''} ${track.title}'.trim(),
      only: settings().sources.difference({track.source, SourceId.spotify}),
    );
    return found.tracks.where((t) => t.playable && sameRecording(t, track, toleranceMs: 10000)).toList();
  }
}
