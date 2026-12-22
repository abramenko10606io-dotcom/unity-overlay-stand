import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../providers/music_provider.dart';
import 'audio_engine.dart';

class JustAudioEngine implements AudioEngine {
  JustAudioEngine() {
    _player.playerStateStream.listen((_) => _states.add(state));
    _player.errorStream.listen((e) => _errors.add(e.message ?? 'Ошибка воспроизведения'));
  }

  // Headers go straight to ExoPlayer, which also handles HLS playlists.
  final _player = AudioPlayer(useProxyForRequestHeaders: false);
  final _states = StreamController<EngineState>.broadcast();
  final _errors = StreamController<String>.broadcast();

  @override
  Future<Duration?> load(PlayableSource source, {Duration start = Duration.zero}) {
    final audio = source.asset != null
        ? AudioSource.asset(source.asset!)
        : source.hls
            ? HlsAudioSource(source.uri!, headers: source.headers)
            : AudioSource.uri(source.uri!, headers: source.headers.isEmpty ? null : source.headers);
    return _player.setAudioSource(audio, initialPosition: start);
  }

  /// just_audio's play() future completes only when playback stops.
  @override
  Future<void> play() async => unawaited(_player.play());

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() => _player.stop();

  @override
  Stream<EngineState> get states => _states.stream;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  EngineState get state => EngineState(
        _player.playing,
        switch (_player.processingState) {
          ProcessingState.idle => EngineStatus.idle,
          ProcessingState.loading => EngineStatus.loading,
          ProcessingState.buffering => EngineStatus.buffering,
          ProcessingState.ready => EngineStatus.ready,
          ProcessingState.completed => EngineStatus.completed,
        },
      );

  @override
  Duration get position => _player.position;

  @override
  Duration get buffered => _player.bufferedPosition;

  @override
  Duration? get duration => _player.duration;
}
