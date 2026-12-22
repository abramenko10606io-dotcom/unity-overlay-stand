import 'package:material_ui/material_ui.dart';

const background = Color(0xFF07070D);

const accentChoices = <int>[
  0xFF8B6CFF, // violet
  0xFF1ED760, // green
  0xFFFFCC00, // yellow
  0xFFFF7A1A, // orange
  0xFFFF4D8D, // pink
  0xFF22D3EE, // cyan
  0xFF4C8DFF, // blue
  0xFFFF5252, // red
];

ThemeData buildTheme(Color accent) {
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark)
      .copyWith(primary: accent, surface: const Color(0xFF12121C), onPrimary: _on(accent));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: background,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.07),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: accent.withValues(alpha: 0.7)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xF2141420),
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
  );
}

Color _on(Color color) => color.computeLuminance() > 0.4 ? Colors.black : Colors.white;

/// Detail screens fade and rise; an opaque-looking transition over the
/// shared animated background.
Route<T> glassRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, secondary, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          // The page underneath fades out so the two never overlap visibly.
          opacity: Tween(begin: 1.0, end: 0.0).animate(
              CurvedAnimation(parent: secondary, curve: const Interval(0, 0.5))),
          child: FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
