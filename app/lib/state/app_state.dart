/// Application state: settings, tokens and library, persisted on every change.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../core/app_settings.dart';
import '../data/device_bridge.dart';
import '../data/library.dart';
import '../data/models.dart';
import '../data/storage.dart';
import '../providers/local_provider.dart';
import '../providers/music_hub.dart';
import '../providers/proxy_api_provider.dart';

class AppState extends ChangeNotifier {
  AppState({
    required this.storage,
    required this.secrets,
    required this.bridge,
    required this.library,
    required this.tokens,
    ProxyApiProvider? proxy,
  }) {
    hub = MusicHub(
      settings: () => settings,
      proxy: proxy ?? ProxyApiProvider(baseUrl: () => settings.backendUrl, tokens: () => this.tokens),
      local: LocalProvider(bridge),
      demo: DemoProvider(),
    );
  }

  static Future<AppState> load(
      LibraryStorage storage, SecretStore secrets, DeviceBridge bridge) async {
    return AppState(
      storage: storage,
      secrets: secrets,
      bridge: bridge,
      library: await storage.load(),
      tokens: await secrets.load(),
    );
  }

  final LibraryStorage storage;
  final SecretStore secrets;
  final DeviceBridge bridge;
  final Library library;
  UserTokens tokens;
  late final MusicHub hub;
  Timer? _saveTimer;

  AppSettings get settings => library.settings;

  /// Coalesces bursts of changes (e.g. dragging a settings slider).
  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), flush);
  }

  Future<void> flush() {
    _saveTimer?.cancel();
    return storage.save(library);
  }

  void updateSettings(AppSettings settings) {
    final refreshChanged = settings.highRefresh != library.settings.highRefresh;
    library.settings = settings;
    if (refreshChanged) bridge.setHighRefreshRate(settings.highRefresh);
    _changed();
  }

  Future<void> saveTokens(UserTokens value) async {
    tokens = value;
    notifyListeners();
    await secrets.save(value);
  }

  void toggleLike(Track track) {
    library.toggleLike(track);
    _changed();
  }

  void addHistory(Track track) {
    library.addHistory(track);
    _changed();
  }

  void clearHistory() {
    library.history.clear();
    _changed();
  }

  void addSearch(String query) {
    library.addSearch(query);
    _changed();
  }

  void removeSearch(String query) {
    library.searches.remove(query);
    _changed();
  }

  void clearSearches() {
    library.searches.clear();
    _changed();
  }

  SavedPlaylist? playlist(String id) => library.playlists.where((p) => p.id == id).firstOrNull;

  SavedPlaylist createPlaylist(String name, {List<Track> tracks = const [], String? sourceUrl}) {
    final playlist = SavedPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: name.trim().isEmpty ? 'Новый плейлист' : name.trim(),
      tracks: List.of(tracks),
      sourceUrl: sourceUrl,
    );
    library.playlists.insert(0, playlist);
    _changed();
    return playlist;
  }

  void _replace(String id, SavedPlaylist Function(SavedPlaylist) change) {
    final index = library.playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    library.playlists[index] = change(library.playlists[index]);
    _changed();
  }

  void addToPlaylist(String id, Track track) => _replace(
      id, (p) => p.tracks.contains(track) ? p : p.copyWith(tracks: [...p.tracks, track]));

  void removeFromPlaylist(String id, Track track) =>
      _replace(id, (p) => p.copyWith(tracks: p.tracks.where((t) => t != track).toList()));

  void renamePlaylist(String id, String name) {
    if (name.trim().isNotEmpty) _replace(id, (p) => p.copyWith(name: name.trim()));
  }

  void deletePlaylist(String id) {
    library.playlists.removeWhere((p) => p.id == id);
    _changed();
  }

  String exportJson() => const JsonEncoder.withIndent('  ').convert(library.toJson());

  /// Merges a previously exported file. Settings are kept as they are.
  void importJson(String text) {
    library.merge(Library.fromJson(jsonDecode(text)));
    _changed();
  }

  Future<List<Track>> scanLocal() async {
    final tracks = await hub.local.scan();
    notifyListeners();
    return tracks;
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For callbacks: no rebuild dependency.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
