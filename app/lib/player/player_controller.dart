/// Queue + engine + source fallback. The UI and the media session both use it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../providers/music_provider.dart';
import 'audio_engine.dart';
import 'play_queue.dart';

typedef SourceResolver = Future<PlayableSource> Function(Track track);
typedef AlternativeFinder = Future<List<Track>> Function(Track track);

class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.engine,
    required this.resolve,
    required this.findAlternatives,
    this.onTrackStarted,
    this.loadTimeout = const Duration(seconds: 25),
    PlayQueue<Track>? queue,
  }) : queue = queue ?? PlayQueue<Track>() {
    _subscriptions = [
      engine.states.listen(_onEngineState),
      engine.errors.listen(_onEngineError),
    ];
  }

  final AudioEngine engine;
  final SourceResolver resolve;
  final AlternativeFinder findAlternatives;
  final void Function(Track track)? onTrackStarted;
  final Duration loadTimeout;
  final PlayQueue<Track> queue;
  late final List<StreamSubscription<Object>> _subscriptions;

  int _generation = 0;
  bool _wantPlay = false;
  bool _completionHandled = false;
  bool loading = false;
  String? error;

  /// The copy of the current track that is actually loaded.
  Track? active;

  /// Source that serves the audio (the backend may substitute another one).
  SourceId? servedBy;
  int _failuresInRow = 0;

  Track? get current => queue.current;
  bool get playing => loading ? _wantPlay : engine.state.playing && _wantPlay;
  Duration get duration =>
      (loading ? null : engine.duration) ?? (active ?? current)?.duration ?? Duration.zero;
  Duration get position => loading ? Duration.zero : engine.position;

  /// Copies of the current recording that can be switched between.
  List<Track> get variants {
    final track = current;
    if (track == null) return const [];
    return [track.flat, ..._extra[track.key] ?? track.alternatives];
  }

  final Map<String, List<Track>> _extra = {};

  Future<void> playAll(List<Track> tracks, {int start = 0, bool? shuffle}) async {
    if (tracks.isEmpty) return;
    if (shuffle != null) queue.shuffle = false;
    queue.setItems(tracks, start: start);
    if (shuffle != null) queue.shuffle = shuffle;
    _failuresInRow = 0;
    await _load(autoplay: true);
  }

  Future<void> play() async {
    if (current == null) return;
    _wantPlay = true;
    if (error != null || engine.state.status == EngineStatus.idle && !loading) {
      await _load(autoplay: true);
      return;
    }
    if (engine.state.status == EngineStatus.completed) await seek(Duration.zero);
    if (!loading) await engine.play();
    notifyListeners();
  }

  Future<void> pause() async {
    _wantPlay = false;
    if (!loading) await engine.pause();
    notifyListeners();
  }

  Future<void> togglePlay() => playing ? pause() : play();

  Future<void> stop() async {
    _generation++;
    _wantPlay = false;
    loading = false;
    await engine.stop();
    notifyListeners();
  }

  Future<void> next() async {
    _failuresInRow = 0;
    // A manual skip past the end of the queue wraps around.
    if (!queue.next()) {
      if (queue.isEmpty) return;
      queue.jumpTo(0);
    }
    await _load(autoplay: true);
  }

  Future<void> previous() async {
    _failuresInRow = 0;
    if (position > const Duration(seconds: 3) || !queue.previous()) {
      await seek(Duration.zero);
      return;
    }
    await _load(autoplay: true);
  }

  Future<void> seek(Duration position) async {
    if (loading || current == null) return;
    _completionHandled = false;
    await engine.seek(position);
    notifyListeners();
  }

  Future<void> jumpTo(int index) async {
    if (!queue.jumpTo(index)) return;
    _failuresInRow = 0;
    await _load(autoplay: true);
  }

  void setShuffle(bool value) {
    queue.shuffle = value;
    notifyListeners();
  }

  void setRepeat(QueueRepeat mode) {
    queue.repeat = mode;
    notifyListeners();
  }

  void cycleRepeat() {
    queue.cycleRepeat();
    notifyListeners();
  }

  Future<void> playNext(Track track) => _enqueue(() => queue.playNext(track));

  Future<void> addToQueue(Track track) => _enqueue(() => queue.add(track));

  Future<void> _enqueue(void Function() change) async {
    final wasEmpty = queue.isEmpty;
    change();
    notifyListeners();
    if (wasEmpty) await _load(autoplay: true);
  }

  Future<void> removeFromQueue(int index) async {
    final wasCurrent = queue.removeAt(index);
    if (queue.isEmpty) {
      active = null;
      await stop();
    } else if (wasCurrent) {
      await _load(autoplay: _wantPlay);
    } else {
      notifyListeners();
    }
  }

  void moveInQueue(int from, int to) {
    queue.move(from, to);
    notifyListeners();
  }

  /// Quick switch to the next copy of the current track, keeping the position.
  Future<void> switchSource() async {
    final track = current;
    if (track == null) return;
    final at = error == null ? position : Duration.zero;
    var list = variants;
    if (list.length < 2) {
      final generation = _generation;
      List<Track> found = const [];
      try {
        found = await findAlternatives(track);
      } catch (_) {}
      if (generation != _generation) return;
      _extra[track.key] = [...track.alternatives, ...found.where((t) => t != track)];
      list = variants;
    }
    if (list.length < 2) {
      error = 'Других источников для этого трека не найдено';
      notifyListeners();
      return;
    }
    final index = list.indexOf(active ?? track);
    await _load(autoplay: true, from: (index + 1) % list.length, at: at);
  }

  /// Tries the chosen copy first, then every other one.
  Future<void> _load({required bool autoplay, int from = 0, Duration at = Duration.zero}) async {
    final track = current;
    if (track == null) return;
    final generation = ++_generation;
    _wantPlay = autoplay;
    loading = true;
    error = null;
    active = null;
    servedBy = null;
    _completionHandled = false;
    notifyListeners();

    var candidates = variants;
    String failure = 'Не удалось загрузить трек';
    var searched = candidates.length > 1;
    await engine.pause();
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[(from + i) % candidates.length];
      try {
        final source = await resolve(candidate).timeout(loadTimeout);
        if (generation != _generation) return;
        await engine.load(source, start: at).timeout(loadTimeout);
        if (generation != _generation) return;
        active = candidate;
        servedBy = source.source;
        loading = false;
        _failuresInRow = 0;
        if (_wantPlay) await engine.play();
        onTrackStarted?.call(track);
        notifyListeners();
        return;
      } catch (e) {
        if (generation != _generation) return;
        if (e is ProviderException) failure = e.message;
        if (e is TimeoutException) failure = 'Источник не отвечает';
      }
      if (!searched && i == candidates.length - 1) {
        searched = true;
        try {
          final found = await findAlternatives(track).timeout(loadTimeout);
          if (generation != _generation) return;
          if (found.isNotEmpty) {
            _extra[track.key] = found.where((t) => t != track).toList();
            candidates = variants;
            from = 0;
          }
        } catch (_) {
          if (generation != _generation) return;
        }
      }
    }
    loading = false;
    error = failure;
    notifyListeners();
    // Keep a queue playing in the background, but do not spin through failures.
    if (_wantPlay && ++_failuresInRow < 3 && queue.next()) {
      await _load(autoplay: true);
    } else {
      _wantPlay = false;
      notifyListeners();
    }
  }

  void _onEngineState(EngineState state) {
    if (loading) return;
    if (state.status == EngineStatus.completed && !_completionHandled) {
      _completionHandled = true;
      unawaited(_onCompleted());
    }
    notifyListeners();
  }

  Future<void> _onCompleted() async {
    if (queue.repeat == QueueRepeat.one) {
      _completionHandled = false;
      await engine.seek(Duration.zero);
      await engine.play();
    } else if (queue.next(auto: true)) {
      await _load(autoplay: true);
    } else {
      _wantPlay = false;
      await engine.pause();
      await engine.seek(Duration.zero);
      notifyListeners();
    }
  }

  void _onEngineError(String message) {
    if (loading) return;
    error = message;
    _wantPlay = false;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }
}
