import '../providers/music_provider.dart';

enum EngineStatus { idle, loading, buffering, ready, completed }

class EngineState {
  const EngineState(this.playing, this.status);

  final bool playing;
  final EngineStatus status;
}

/// The small surface of the audio library that the player needs.
abstract class AudioEngine {
  Future<Duration?> load(PlayableSource source, {Duration start = Duration.zero});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> stop();

  Stream<EngineState> get states;

  /// Errors after a successful load (e.g. the connection dropped).
  Stream<String> get errors;

  EngineState get state;
  Duration get position;
  Duration get buffered;
  Duration? get duration;
}
