import 'package:dotwave/app.dart';
import 'package:dotwave/data/device_bridge.dart';
import 'package:dotwave/player/player_controller.dart';
import 'package:dotwave/state/app_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  testWidgets('demo mode: play, open the player, search and settings', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    final state = await AppState.load(MemoryStorage(), MemorySecrets(), DeviceBridge());
    state.library.settings = state.settings.copyWith(animateBackdrop: false);
    final player = PlayerController(
      engine: FakeEngine(),
      resolve: state.hub.getTrackStream,
      findAlternatives: state.hub.findAlternatives,
      onTrackStarted: state.addHistory,
    );
    await tester.pumpWidget(DotwaveApp(state: state, player: player));

    final report = FlutterError.onError!;
    FlutterError.onError = (details) {
      // Printed immediately, while the widget that failed is still alive.
      final text = details.toString().split('\n').take(30).join('\n');
      debugPrint('Error: during test\n$text');
      report(details);
    };
    addTearDown(() => FlutterError.onError = report);

    Future<void> settle() async {
      // Playing indicators animate forever, so pumpAndSettle would time out.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    expect(find.text('Демо-каталог'), findsOneWidget);

    await tester.tap(find.text('Neon Tide').first);
    await settle();
    expect(player.playing, isTrue);
    expect(state.library.history, hasLength(1));

    await tester.tap(find.byTooltip('Пауза'));
    await settle();
    expect(player.playing, isFalse);

    // The mini player expands into the full one and collapses again.
    await tester.drag(find.byTooltip('Следующий'), const Offset(0, -500));
    await settle();
    expect(find.text('Другой источник'), findsOneWidget);
    await tester.tap(find.byTooltip('Очередь'));
    await settle();
    expect(find.textContaining('Очередь ·'), findsOneWidget);
    await tester.tapAt(const Offset(20, 40));
    await settle();
    await tester.tap(find.byTooltip('Свернуть'));
    await settle();

    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await settle();
    await tester.enterText(find.byKey(const Key('search-field')), 'mira');
    await settle();
    expect(find.text('Glass Rain'), findsWidgets);
    await tester.tap(find.text('Артисты'));
    await settle();
    expect(find.text('Mira Vale'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('nav-2')));
    await settle();
    expect(find.text('Импорт по ссылке'), findsOneWidget);
    await tester.tap(find.text('Импорт по ссылке'));
    await settle();
    await tester.enterText(
        find.byKey(const Key('import-field')), 'https://soundcloud.com/a/sets/b');
    await settle();
    expect(find.text('Распознано: плейлист'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle();

    await tester.tap(find.byKey(const ValueKey('nav-3')));
    await settle();
    expect(find.text('Проверить соединение'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await state.flush();
    FlutterError.onError = report;
  });
}
