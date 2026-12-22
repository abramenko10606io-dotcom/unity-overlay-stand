/// MP3/FLAC files on the device (MediaStore) and the built-in demo catalogue.
library;

import '../core/dedup.dart';
import '../data/demo_catalog.dart';
import '../data/device_bridge.dart';
import '../data/models.dart';
import 'music_provider.dart';

/// Shared behaviour of providers whose whole catalogue is in memory.
abstract class CatalogProvider implements MusicProvider {
  SourceId get source;
  Future<List<Track>> catalog();

  @override
  Set<SourceId> get sources => {source};

  @override
  Future<SearchResults> search(String query,
      {SearchKind kind = SearchKind.tracks, Set<SourceId>? only}) async {
    if (only != null && !only.contains(source)) return const SearchResults();
    final words = normalizeText(query).split(' ');
    bool matches(String text) {
      final hay = normalizeText(text);
      return words.every(hay.contains);
    }

    final all = await catalog();
    switch (kind) {
      case SearchKind.tracks:
        return SearchResults(
          tracks: all.where((t) => matches('${t.title} ${t.artistLine} ${t.album ?? ''}')).toList(),
        );
      case SearchKind.artists:
        final names = {for (final t in all) ...t.artists}.where(matches);
        return SearchResults(
          artists: [for (final n in names) ArtistInfo(id: n, source: source, name: n)],
        );
      case SearchKind.playlists:
        // Albums play the role of playlists for on-device catalogues.
        final albums = <String, int>{};
        for (final t in all) {
          if (t.album != null) albums[t.album!] = (albums[t.album!] ?? 0) + 1;
        }
        return SearchResults(
          playlists: [
            for (final e in albums.entries)
              if (matches(e.key))
                PlaylistInfo(
                  id: e.key,
                  source: source,
                  title: e.key,
                  url: e.key,
                  owner: source.label,
                  trackCount: e.value,
                ),
          ],
        );
    }
  }

  @override
  Future<RemotePlaylist> getPlaylist(String ref) async {
    final tracks = (await catalog()).where((t) => t.album == ref).toList();
    return RemotePlaylist(title: ref, tracks: tracks, total: tracks.length);
  }

  @override
  Future<ArtistPage> getArtist(ArtistInfo artist) async {
    final tracks = (await catalog()).where((t) => t.artists.contains(artist.name)).toList();
    return ArtistPage(artist, tracks);
  }
}

class LocalProvider extends CatalogProvider {
  LocalProvider(this.bridge);

  final DeviceBridge bridge;
  List<Track>? _cache;

  @override
  SourceId get source => SourceId.local;

  List<Track> get cached => _cache ?? const [];
  bool get scanned => _cache != null;

  /// Asks for permission and re-reads MediaStore.
  Future<List<Track>> scan() async {
    if (!await bridge.requestAudioPermission()) {
      throw const ProviderException('Нет доступа к аудиофайлам');
    }
    return _cache = await bridge.queryAudio();
  }

  @override
  Future<List<Track>> catalog() async => cached;

  @override
  Future<PlayableSource> getTrackStream(Track track) async {
    if (track.uri == null) throw const ProviderException('Файл не найден');
    return PlayableSource(source: source, uri: Uri.parse(track.uri!));
  }
}

class DemoProvider extends CatalogProvider {
  @override
  SourceId get source => SourceId.demo;

  @override
  Future<List<Track>> catalog() async => demoTracks;

  @override
  Future<PlayableSource> getTrackStream(Track track) async {
    if (track.uri == null) throw const ProviderException('Демо-трек не найден');
    return PlayableSource(source: source, asset: track.uri);
  }
}
