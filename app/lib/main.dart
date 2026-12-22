import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/device_bridge.dart';
import 'data/storage.dart';
import 'player/just_audio_engine.dart';
import 'player/media_session.dart';
import 'player/player_controller.dart';
import 'state/app_state.dart';
import 'ui/widgets/cover_art.dart';
import 'ui/widgets/liquid_glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await GlassShader.load();

  final directory = await getApplicationDocumentsDirectory();
  final bridge = DeviceBridge();
  final state = await AppState.load(
    FileLibraryStorage(File('${directory.path}/library.json')),
    SecureSecretStore(),
    bridge,
  );

  final player = PlayerController(
    engine: JustAudioEngine(),
    resolve: state.hub.getTrackStream,
    findAlternatives: state.hub.findAlternatives,
    onTrackStarted: state.addHistory,
  );
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    await MediaSessionHandler.attach(player, notificationArt);
  } catch (e, stack) {
    // Playback still works without the notification.
    debugPrint('media session unavailable: $e\n$stack');
  }

  // Save pending changes when the app goes to the background.
  AppLifecycleListener(onPause: () => unawaited(state.flush()));

  runApp(DotwaveApp(state: state, player: player));

  unawaited(() async {
    await bridge.requestNotificationPermission();
    await bridge.setHighRefreshRate(state.settings.highRefresh);
  }());
}
