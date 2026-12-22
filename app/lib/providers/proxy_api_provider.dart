/// Adapter for the FastAPI proxy in `backend/`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/models.dart';
import '../data/storage.dart';
import 'music_provider.dart';

class SourceHealth {
  const SourceHealth(this.available, this.detail);

  final bool available;
  final String detail;
}

class HealthReport {
  const HealthReport({required this.sources, required this.authRequired, required this.version});

  final Map<String, SourceHealth> sources;
  final bool authRequired;
  final String version;
}

class ProxyApiProvider implements MusicProvider {
  ProxyApiProvider({required this.baseUrl, required this.tokens, http.Client? client})
      : _client = client ?? http.Client();

  final String Function() baseUrl;
  final UserTokens Function() tokens;
  final http.Client _client;

  @override
  Set<SourceId> get sources => {SourceId.yandex, SourceId.spotify, SourceId.soundcloud};

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = baseUrl();
    if (base.isEmpty) throw const ProviderException('Укажите адрес прокси-сервера в настройках');
    final uri = Uri.parse('$base$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }

  Future<Map<String, Object?>> _send(Future<http.Response> Function() request,
      {Duration timeout = const Duration(seconds: 20)}) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const ProviderException('Прокси-сервер не отвечает');
    } catch (e) {
      if (e is ProviderException) rethrow;
      throw const ProviderException('Нет связи с прокси-сервером');
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (response.statusCode >= 400 || body is! Map<String, Object?>) {
      final detail = body is Map ? body['detail'] : null;
      throw ProviderException(detail is String ? detail : 'Ошибка сервера ${response.statusCode}');
    }
    return body;
  }

  Future<Map<String, Object?>> _get(String path,
          {Map<String, String>? query, Duration timeout = const Duration(seconds: 20)}) =>
      _send(() => _client.get(_uri(path, query), headers: tokens().headers), timeout: timeout);

  Future<HealthReport> health() async {
    final body = await _get('/health', query: {'probe': 'true'});
    if (body['service'] != 'dotwave-proxy') {
      throw const ProviderException('По этому адресу не прокси Dotwave');
    }
    final providers = body['providers'] as Map? ?? const {};
    return HealthReport(
      version: '${body['version']}',
      authRequired: body['auth_required'] == true,
      sources: {
        for (final e in providers.entries)
          '${e.key}': SourceHealth(e.value['available'] == true, '${e.value['detail']}'),
      },
    );
  }

  @override
  Future<SearchResults> search(String query,
      {SearchKind kind = SearchKind.tracks, Set<SourceId>? only}) async {
    final wanted = sources.where((s) => only == null || only.contains(s)).toList();
    if (wanted.isEmpty) return const SearchResults();
    final body = await _get('/search', query: {
      'q': query,
      'providers': wanted.map((s) => s.name).join(','),
      'limit': '20',
      'type': kind.name,
    });
    return SearchResults(
      tracks: Track.listFromJson(body['tracks']),
      playlists: [for (final p in body['playlists'] as List? ?? const []) ?PlaylistInfo.fromJson(p)],
      artists: [for (final a in body['artists'] as List? ?? const []) ?ArtistInfo.fromJson(a)],
      warnings: ProviderWarning.listFromJson(body['warnings']),
    );
  }

  Map<String, String> _hints(Track t) => {
        'title': t.title,
        if (t.artists.isNotEmpty) 'artist': t.artists.first,
        if (t.durationMs != null) 'duration_ms': '${t.durationMs}',
        if (t.isrc != null) 'isrc': t.isrc!,
      };

  @override
  Future<PlayableSource> getTrackStream(Track track) async {
    final body = await _get(
      '/resolve/${track.source.name}/${Uri.encodeComponent(track.id)}',
      query: _hints(track),
    );
    final path = body['path'] as String?;
    if (path == null) throw const ProviderException('Сервер не вернул поток');
    return PlayableSource(
      source: SourceId.parse(body['provider']) ?? track.source,
      uri: _uri(path),
      headers: tokens().headers,
      hls: body['kind'] == 'hls',
    );
  }

  /// [resolveFallbacks] false lets the UI match tracks itself and show progress.
  @override
  Future<RemotePlaylist> getPlaylist(String ref, {bool resolveFallbacks = false}) async {
    final body = await _send(
      () => _client.post(
        _uri('/import/playlist'),
        headers: {...tokens().headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'url': ref, 'resolve_fallbacks': resolveFallbacks}),
      ),
      timeout: const Duration(seconds: 90),
    );
    return RemotePlaylist(
      title: '${body['title']}',
      owner: body['owner'] as String?,
      coverUrl: body['cover_url'] as String?,
      tracks: Track.listFromJson(body['tracks']),
      total: (body['total'] as num?)?.toInt() ?? 0,
      warnings: ProviderWarning.listFromJson(body['warnings']),
    );
  }

  @override
  Future<ArtistPage> getArtist(ArtistInfo artist) async {
    final body = await _get('/artist/${artist.source.name}/${Uri.encodeComponent(artist.id)}');
    return ArtistPage(
      ArtistInfo.fromJson(body['artist']) ?? artist,
      Track.listFromJson(body['tracks']),
    );
  }
}
