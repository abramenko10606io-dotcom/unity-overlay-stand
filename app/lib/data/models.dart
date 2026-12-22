/// Domain models shared by all layers. Pure Dart: no Flutter imports.
library;

enum SourceId {
  yandex('Яндекс', 'Я'),
  spotify('Spotify', 'S'),
  soundcloud('SoundCloud', 'SC'),
  local('Локальные', 'L'),
  demo('Демо', 'D');

  const SourceId(this.label, this.short);

  final String label;
  final String short;

  /// Sources served by the proxy backend.
  bool get isRemote => this == yandex || this == spotify || this == soundcloud;

  static SourceId? parse(Object? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

class Track {
  const Track({
    required this.id,
    required this.source,
    required this.title,
    this.artists = const [],
    this.album,
    this.durationMs,
    this.coverUrl,
    this.isrc,
    this.uri,
    this.playable = true,
    this.alternatives = const [],
  });

  final String id;
  final SourceId source;
  final String title;
  final List<String> artists;
  final String? album;
  final int? durationMs;
  final String? coverUrl;
  final String? isrc;

  /// Asset path (demo) or content URI (local files).
  final String? uri;

  /// False when the source itself cannot deliver the audio (e.g. Spotify).
  final bool playable;

  /// The same recording in other sources.
  final List<Track> alternatives;

  String get key => '${source.name}:$id';
  String get artistLine => artists.isEmpty ? 'Неизвестный артист' : artists.join(', ');
  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);

  /// All sources offering this recording, the track itself first.
  List<SourceId> get sources => {source, for (final a in alternatives) a.source}.toList();

  Track copyWith({List<Track>? alternatives, String? coverUrl}) => Track(
        id: id,
        source: source,
        title: title,
        artists: artists,
        album: album,
        durationMs: durationMs,
        coverUrl: coverUrl ?? this.coverUrl,
        isrc: isrc,
        uri: uri,
        playable: playable,
        alternatives: alternatives ?? this.alternatives,
      );

  /// This track without nested alternatives.
  Track get flat => alternatives.isEmpty ? this : copyWith(alternatives: const []);

  Map<String, Object?> toJson() => {
        'id': id,
        'provider': source.name,
        'title': title,
        'artists': artists,
        if (album != null) 'album': album,
        if (durationMs != null) 'duration_ms': durationMs,
        if (coverUrl != null) 'cover_url': coverUrl,
        if (isrc != null) 'isrc': isrc,
        if (uri != null) 'uri': uri,
        if (!playable) 'playable': false,
        if (alternatives.isNotEmpty)
          'fallback_candidates': [for (final a in alternatives) a.toJson()],
      };

  /// Reads both the backend schema and the library file; null if malformed.
  static Track? fromJson(Object? json) {
    if (json is! Map) return null;
    final source = SourceId.parse(json['provider']);
    final id = json['id'];
    if (source == null || id == null) return null;
    return Track(
      id: '$id',
      source: source,
      title: '${json['title'] ?? 'Без названия'}',
      artists: [for (final a in (json['artists'] as List? ?? const [])) '$a'],
      album: json['album'] as String?,
      durationMs: (json['duration_ms'] as num?)?.toInt(),
      coverUrl: json['cover_url'] as String?,
      isrc: json['isrc'] as String?,
      uri: json['uri'] as String?,
      playable: json['playable'] != false,
      alternatives: listFromJson(json['fallback_candidates']),
    );
  }

  static List<Track> listFromJson(Object? json) =>
      [if (json is List) for (final item in json) ?fromJson(item)];

  @override
  bool operator ==(Object other) => other is Track && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

enum SearchKind { tracks, playlists, artists }

class PlaylistInfo {
  const PlaylistInfo({
    required this.id,
    required this.source,
    required this.title,
    required this.url,
    this.owner,
    this.coverUrl,
    this.trackCount,
  });

  final String id;
  final SourceId source;
  final String title;
  final String url;
  final String? owner;
  final String? coverUrl;
  final int? trackCount;

  static PlaylistInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final source = SourceId.parse(json['provider']);
    if (source == null) return null;
    return PlaylistInfo(
      id: '${json['id']}',
      source: source,
      title: '${json['title'] ?? 'Плейлист'}',
      url: '${json['url'] ?? ''}',
      owner: json['owner'] as String?,
      coverUrl: json['cover_url'] as String?,
      trackCount: (json['track_count'] as num?)?.toInt(),
    );
  }
}

class ArtistInfo {
  const ArtistInfo({required this.id, required this.source, required this.name, this.coverUrl});

  final String id;
  final SourceId source;
  final String name;
  final String? coverUrl;

  static ArtistInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final source = SourceId.parse(json['provider']);
    if (source == null) return null;
    return ArtistInfo(
      id: '${json['id']}',
      source: source,
      name: '${json['name'] ?? ''}',
      coverUrl: json['cover_url'] as String?,
    );
  }
}

class ProviderWarning {
  const ProviderWarning(this.provider, this.message);

  final String provider;
  final String message;

  String get text => '${SourceId.parse(provider)?.label ?? provider}: $message';

  static List<ProviderWarning> listFromJson(Object? json) => [
        if (json is List)
          for (final w in json)
            if (w is Map) ProviderWarning('${w['provider']}', '${w['message']}'),
      ];
}

class SearchResults {
  const SearchResults({
    this.tracks = const [],
    this.playlists = const [],
    this.artists = const [],
    this.warnings = const [],
  });

  final List<Track> tracks;
  final List<PlaylistInfo> playlists;
  final List<ArtistInfo> artists;
  final List<ProviderWarning> warnings;
}

class RemotePlaylist {
  const RemotePlaylist({
    required this.title,
    required this.tracks,
    this.owner,
    this.coverUrl,
    this.total = 0,
    this.warnings = const [],
  });

  final String title;
  final String? owner;
  final String? coverUrl;
  final List<Track> tracks;
  final int total;
  final List<ProviderWarning> warnings;
}

class ArtistPage {
  const ArtistPage(this.artist, this.tracks);

  final ArtistInfo artist;
  final List<Track> tracks;
}

class SavedPlaylist {
  const SavedPlaylist({required this.id, required this.name, this.tracks = const [], this.sourceUrl});

  final String id;
  final String name;
  final List<Track> tracks;
  final String? sourceUrl;

  SavedPlaylist copyWith({String? name, List<Track>? tracks}) => SavedPlaylist(
        id: id,
        name: name ?? this.name,
        tracks: tracks ?? this.tracks,
        sourceUrl: sourceUrl,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        if (sourceUrl != null) 'source_url': sourceUrl,
        'tracks': [for (final t in tracks) t.toJson()],
      };

  static SavedPlaylist? fromJson(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    return SavedPlaylist(
      id: '${json['id']}',
      name: '${json['name'] ?? 'Плейлист'}',
      sourceUrl: json['source_url'] as String?,
      tracks: Track.listFromJson(json['tracks']),
    );
  }
}
