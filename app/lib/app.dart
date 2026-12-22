import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'player/player_controller.dart';
import 'state/app_state.dart';
import 'ui/screens/shell.dart';
import 'ui/theme.dart';
import 'ui/widgets/common.dart';

class DotwaveApp extends StatelessWidget {
  const DotwaveApp({super.key, required this.state, required this.player});

  final AppState state;
  final PlayerController player;

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: PlayerScope(
          controller: player,
          child: Builder(
            builder: (context) => MaterialApp(
              title: 'Dotwave',
              debugShowCheckedModeBanner: false,
              theme: buildTheme(Color(AppScope.of(context).settings.accent)),
              home: const AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: Brightness.light,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarIconBrightness: Brightness.light,
                ),
                child: AppShell(),
              ),
            ),
          ),
        ),
      );
}
