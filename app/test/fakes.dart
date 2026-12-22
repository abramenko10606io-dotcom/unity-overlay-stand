import 'dart:async';

import 'package:dotwave/data/library.dart';
import 'package:dotwave/data/storage.dart';
import 'package:dotwave/player/audio_engine.dart';
import 'package:dotwave/providers/music_provider.dart';

class FakeEngine implements AudioEngine {
  final _states = StreamController<EngineState>.broadcast(sync: true);
  final _errors = StreamController<String>.broadcast(sync: true);
  final loaded = <PlayableSource>[];
  bool playing = false;
  EngineStatus status = EngineStatus.idle;
  @override
  Duration position = Duration.zero;

  void _emit() => _states.add(state);

  void complete() {
    status = EngineStatus.completed;
    _emit();
  }

  @override
  Future<Duration?> load(PlayableSource source, {Duration start = Duration.zero}) async {
    loaded.add(source);
    position = start;
    status = EngineStatus.ready;
    return duration;
  }

  @override
  Future<void> play() async {
    playing = true;
    _emit();
  }

  @override
  Future<void> pause() async {
    playing = false;
    _emit();
  }

  @override
  Future<void> seek(Duration to) async {
    position = to;
    status = EngineStatus.ready;
  }

  @override
  Future<void> stop() async {
    playing = false;
    status = EngineStatus.idle;
  }

  @override
  Stream<EngineState> get states => _states.stream;
  @override
  Stream<String> get errors => _errors.stream;
  @override
  EngineState get state => EngineState(playing, status);
  @override
  Duration get buffered => Duration.zero;
  @override
  Duration? get duration => const Duration(seconds: 42);
}

class MemoryStorage implements LibraryStorage {
  Library saved = Library();

  @override
  Future<Library> load() async => saved;

  @override
  Future<void> save(Library library) async => saved = library;
}

class MemorySecrets implements SecretStore {
  UserTokens tokens = const UserTokens();

  @override
  Future<UserTokens> load() async => tokens;

  @override
  Future<void> save(UserTokens value) async => tokens = value;
}
