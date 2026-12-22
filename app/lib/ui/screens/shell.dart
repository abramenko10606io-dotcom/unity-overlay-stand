/// App frame: animated backdrop, four tabs, floating glass nav bar and player.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/backdrop.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/player_sheet.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

const _navHeight = 66.0;
const _destinations = [
  (Icons.home_rounded, 'Главная'),
  (Icons.search_rounded, 'Поиск'),
  (Icons.library_music_rounded, 'Медиатека'),
  (Icons.tune_rounded, 'Настройки'),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  late final _player = AnimationController(vsync: this);
  final _navigator = GlobalKey<NavigatorState>();
  final _tab = ValueNotifier(0);

  @override
  void dispose() {
    _player.dispose();
    _tab.dispose();
    super.dispose();
  }

  void _open(int index) {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _tab.value = index;
  }

  void _back() {
    if (_player.value > 0.5) {
      PlayerSheet.settle(_player, false);
    } else if (_navigator.currentState?.canPop() ?? false) {
      _navigator.currentState!.pop();
    } else if (_tab.value != 0) {
      _tab.value = 0;
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final track = PlayerScope.of(context).current;
    final accent = settings.adaptiveAccent && track != null
        ? artColor(track.album ?? track.key)
        : Color(settings.accent);
    final media = MediaQuery.of(context);
    final navBottom = media.padding.bottom + 8;
    final miniBottom = navBottom + _navHeight + 8;
    final keyboard = media.viewInsets.bottom > 0;
    final reserved = keyboard ? 0.0 : (track == null ? miniBottom : miniBottom + miniPlayerHeight);

    return AnimatedTheme(
      data: buildTheme(accent),
      duration: const Duration(milliseconds: 500),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Stack(children: [
          Positioned.fill(child: AppBackdrop(accent: accent)),
          Positioned.fill(
            child: Scaffold(
              body: MediaQuery(
                data: media.copyWith(padding: media.padding.copyWith(bottom: reserved)),
                child: Navigator(
                  key: _navigator,
                  onGenerateRoute: (_) => glassRoute(_Tabs(tab: _tab, open: _open)),
                ),
              ),
            ),
          ),
          if (!keyboard)
            Positioned(
              left: 10,
              right: 10,
              bottom: navBottom,
              height: _navHeight,
              child: AnimatedBuilder(
                animation: _player,
                builder: (_, child) => Transform.translate(
                  offset: Offset(0, _player.value * (_navHeight + navBottom + 16)),
                  child: child,
                ),
                child: ValueListenableBuilder(
                  valueListenable: _tab,
                  builder: (_, index, _) => _NavBar(index: index, onTap: _open),
                ),
              ),
            ),
          if (!keyboard) Positioned.fill(child: _PlayerLayer(_player, miniBottom)),
        ]),
      ),
    );
  }
}

/// The player floats above the page; a transparent Material gives it ink.
class _PlayerLayer extends StatelessWidget {
  const _PlayerLayer(this.animation, this.miniBottom);

  final AnimationController animation;
  final double miniBottom;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: PlayerSheet(animation: animation, miniBottom: miniBottom),
      );
}

/// Keeps every tab alive and cross-fades between them.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.open});

  final ValueNotifier<int> tab;
  final ValueChanged<int> open;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(openTab: open),
      const SearchScreen(),
      const LibraryScreen(),
      const SettingsScreen(),
    ];
    return ValueListenableBuilder(
      valueListenable: tab,
      builder: (context, index, _) => Stack(children: [
        for (var i = 0; i < pages.length; i++)
          IgnorePointer(
            ignoring: i != index,
            child: AnimatedOpacity(
              opacity: i == index ? 1 : 0,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
              child: AnimatedSlide(
                offset: Offset(i == index ? 0 : (i < index ? -0.04 : 0.04), 0),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                child: TickerMode(enabled: i == index, child: pages[i]),
              ),
            ),
          ),
      ]),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Material(
      type: MaterialType.transparency,
      child: LiquidGlass(
        child: Stack(children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            alignment: Alignment(-1 + index * 2 / (_destinations.length - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / _destinations.length,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < _destinations.length; i++)
              Expanded(
                child: Pressable(
                  key: ValueKey('nav-$i'),
                  label: _destinations[i].$2,
                  onTap: () => onTap(i),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_destinations[i].$1,
                        size: 25, color: i == index ? Colors.white : Colors.white60),
                    const SizedBox(height: 3),
                    Text(_destinations[i].$2,
                        maxLines: 1,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: i == index ? Colors.white : Colors.white60)),
                  ]),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}
