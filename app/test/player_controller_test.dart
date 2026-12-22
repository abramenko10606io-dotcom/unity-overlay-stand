import 'package:dotwave/data/demo_catalog.dart';
import 'package:dotwave/data/models.dart';
import 'package:dotwave/player/play_queue.dart';
import 'package:dotwave/player/player_controller.dart';
import 'package:dotwave/providers/music_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late FakeEngine engine;
  late Set<String> broken;
  late List<Track> alternatives;
  late PlayerController player;

  setUp(() {
    engine = FakeEngine();
    broken = {};
    alternatives = [];
    player = PlayerController(
      engine: engine,
      resolve: (track) async {
        if (broken.contains(track.id)) throw const ProviderException('сломано');
        return PlayableSource(source: track.source, asset: track.id);
      },
      findAlternatives: (_) async => alternatives,
    );
  });

  test('plays, advances on completion and stops at the end', () async {
    await player.playAll(demoTracks.sublist(0, 2));
    expect(player.playing, isTrue);
    engine.complete();
    await pumpEventQueue();
    expect(player.current, demoTracks[1]);
    engine.complete();
    await pumpEventQueue();
    expect(player.playing, isFalse);
    expect(engine.position, Duration.zero);
  });

  test('repeat one replays the same track', () async {
    await player.playAll(demoTracks.sublist(0, 2));
    player.setRepeat(QueueRepeat.one);
    engine.complete();
    await pumpEventQueue();
    expect(player.current, demoTracks[0]);
    expect(engine.loaded, hasLength(1));
    expect(player.playing, isTrue);
  });

  test('falls back to another source when loading fails', () async {
    const primary = Track(id: 'y', source: SourceId.yandex, title: 't', alternatives: [
      Track(id: 'c', source: SourceId.soundcloud, title: 't'),
    ]);
    broken.add('y');
    await player.playAll([primary]);
    expect(player.error, isNull);
    expect(player.servedBy, SourceId.soundcloud);
    expect(player.active?.id, 'c');
  });

  test('searches for a replacement and switches sources manually', () async {
    const primary = Track(id: 'y', source: SourceId.yandex, title: 't');
    alternatives = const [Track(id: 'c', source: SourceId.soundcloud, title: 't')];
    await player.playAll([primary]);
    expect(player.active?.id, 'y');
    engine.position = const Duration(seconds: 12);
    await player.switchSource();
    expect(player.active?.id, 'c');
    expect(engine.position, const Duration(seconds: 12));
    await player.switchSource();
    expect(player.active?.id, 'y');
  });

  test('skips a broken track but does not spin on an all-broken queue', () async {
    broken.addAll(demoTracks.map((t) => t.id));
    player.setRepeat(QueueRepeat.all);
    await player.playAll(demoTracks);
    expect(player.error, 'сломано');
    expect(player.playing, isFalse);
    expect(player.queue.position, 2);
  });

  test('previous restarts after three seconds', () async {
    await player.playAll(demoTracks, start: 1);
    engine.position = const Duration(seconds: 10);
    await player.previous();
    expect(player.current, demoTracks[1]);
    expect(engine.position, Duration.zero);
    await player.previous();
    expect(player.current, demoTracks[0]);
  });
}
