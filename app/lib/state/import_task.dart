/// Playlist import: parse on the backend, then match missing sources with
/// visible progress.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../providers/music_hub.dart';

enum ImportStage { idle, parsing, matching, done, failed }

class ImportTask extends ChangeNotifier {
  ImportTask(this.hub, {required this.hasYandexToken});

  final MusicHub hub;
  final bool hasYandexToken;

  ImportStage stage = ImportStage.idle;
  RemotePlaylist? playlist;
  List<Track> tracks = [];
  Set<int> selected = {};
  int matched = 0;
  int toMatch = 0;
  int unavailable = 0;
  String? error;
  bool _disposed = false;
  int _run = 0;

  bool get busy => stage == ImportStage.parsing || stage == ImportStage.matching;

  /// Null means "unknown duration" for the progress bar.
  double? get progress => stage == ImportStage.matching && toMatch > 0 ? matched / toMatch : null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Sources that cannot play on their own need a copy elsewhere.
  bool needsFallback(Track t) =>
      !t.playable || t.source == SourceId.yandex && !hasYandexToken;

  Future<void> run(String url) async {
    final run = ++_run;
    stage = ImportStage.parsing;
    playlist = null;
    tracks = [];
    selected = {};
    error = null;
    matched = toMatch = unavailable = 0;
    _notify();
    try {
      final result = await hub.proxy.getPlaylist(url);
      if (_disposed || run != _run) return;
      playlist = result;
      tracks = List.of(result.tracks);
      selected = Set.of(Iterable.generate(tracks.length));
      final pending = [
        for (var i = 0; i < tracks.length; i++)
          if (needsFallback(tracks[i])) i,
      ];
      toMatch = pending.length;
      stage = ImportStage.matching;
      _notify();
      var next = 0;
      Future<void> worker() async {
        while (next < pending.length && !_disposed && run == _run) {
          final index = pending[next++];
          var found = const <Track>[];
          try {
            found = await hub.findAlternatives(tracks[index]);
          } catch (_) {}
          if (run != _run) return;
          if (found.isEmpty) {
            unavailable++;
          } else {
            tracks[index] = tracks[index].copyWith(alternatives: found.take(3).toList());
          }
          matched++;
          _notify();
        }
      }

      await Future.wait([for (var i = 0; i < min(4, pending.length); i++) worker()]);
      if (_disposed || run != _run) return;
      stage = ImportStage.done;
    } catch (e) {
      if (run != _run) return;
      error = '$e';
      stage = ImportStage.failed;
    }
    _notify();
  }

  void toggle(int index) {
    if (!selected.remove(index)) selected.add(index);
    _notify();
  }

  void toggleAll() {
    selected = selected.length == tracks.length ? {} : Set.of(Iterable.generate(tracks.length));
    _notify();
  }

  List<Track> get chosen => [
        for (var i = 0; i < tracks.length; i++)
          if (selected.contains(i)) tracks[i],
      ];

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
