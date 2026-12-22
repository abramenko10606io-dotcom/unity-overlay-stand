/// The user's media library and its JSON representation.
library;

import '../core/app_settings.dart';
import 'models.dart';

class Library {
  Library({
    List<Track>? likes,
    List<SavedPlaylist>? playlists,
    List<Track>? history,
    List<String>? searches,
    this.settings = const AppSettings(),
  })  : likes = likes ?? [],
        playlists = playlists ?? [],
        history = history ?? [],
        searches = searches ?? [];

  static const maxHistory = 100;
  static const maxSearches = 15;

  final List<Track> likes;
  final List<SavedPlaylist> playlists;
  final List<Track> history;
  final List<String> searches;
  AppSettings settings;

  bool isLiked(Track track) => likes.contains(track);

  void toggleLike(Track track) {
    if (!likes.remove(track)) likes.insert(0, track);
  }

  void addHistory(Track track) {
    history
      ..remove(track)
      ..insert(0, track);
    if (history.length > maxHistory) history.removeRange(maxHistory, history.length);
  }

  void addSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    searches
      ..removeWhere((s) => s.toLowerCase() == q.toLowerCase())
      ..insert(0, q);
    if (searches.length > maxSearches) searches.removeRange(maxSearches, searches.length);
  }

  Map<String, Object?> toJson() => {
        'app': 'dotwave',
        'version': 1,
        'likes': [for (final t in likes) t.toJson()],
        'playlists': [for (final p in playlists) p.toJson()],
        'history': [for (final t in history) t.toJson()],
        'searches': searches,
        'settings': settings.toJson(),
      };

  static Library fromJson(Object? json) {
    if (json is! Map || json['app'] != 'dotwave') {
      throw const FormatException('Это не файл медиатеки Dotwave');
    }
    return Library(
      likes: Track.listFromJson(json['likes']),
      playlists: [
        if (json['playlists'] is List)
          for (final p in json['playlists'] as List) ?SavedPlaylist.fromJson(p),
      ],
      history: Track.listFromJson(json['history']),
      searches: [if (json['searches'] is List) for (final s in json['searches'] as List) '$s'],
      settings: AppSettings.fromJson(json['settings']),
    );
  }

  /// Adds everything from an imported file without deleting local data.
  void merge(Library other) {
    likes.addAll(other.likes.where((t) => !likes.contains(t)));
    for (final incoming in other.playlists) {
      final index = playlists.indexWhere((p) => p.id == incoming.id);
      if (index < 0) {
        playlists.add(incoming);
      } else {
        final mine = playlists[index];
        playlists[index] = mine.copyWith(
          tracks: [...mine.tracks, ...incoming.tracks.where((t) => !mine.tracks.contains(t))],
        );
      }
    }
    history.addAll(other.history.where((t) => !history.contains(t)));
    if (history.length > maxHistory) history.removeRange(maxHistory, history.length);
    for (final s in other.searches.reversed) {
      addSearch(s);
    }
  }
}
