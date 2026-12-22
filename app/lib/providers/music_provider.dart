import '../data/models.dart';

/// What the audio engine needs to start playback.
class PlayableSource {
  const PlayableSource({
    required this.source,
    this.asset,
    this.uri,
    this.headers = const {},
    this.hls = false,
  });

  final SourceId source;
  final String? asset;
  final Uri? uri;
  final Map<String, String> headers;
  final bool hls;
}

class ProviderException implements Exception {
  const ProviderException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class MusicProvider {
  /// Which track sources this adapter handles.
  Set<SourceId> get sources;

  Future<SearchResults> search(String query,
      {SearchKind kind = SearchKind.tracks, Set<SourceId>? only});

  Future<PlayableSource> getTrackStream(Track track);

  /// [ref] is a link for remote services.
  Future<RemotePlaylist> getPlaylist(String ref);

  Future<ArtistPage> getArtist(ArtistInfo artist);
}
