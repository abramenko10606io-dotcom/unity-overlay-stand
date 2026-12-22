/// The animated background everything floats on.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/app_settings.dart';
import '../../state/app_state.dart';
import '../theme.dart';

class AppBackdrop extends StatefulWidget {
  const AppBackdrop({super.key, required this.accent});

  final Color accent;

  @override
  State<AppBackdrop> createState() => _AppBackdropState();
}

class _AppBackdropState extends State<AppBackdrop> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 40));

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final animate = settings.backdrop == BackdropStyle.aurora &&
        settings.animateBackdrop &&
        !settings.reduceMotion &&
        !MediaQuery.disableAnimationsOf(context);
    if (animate && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!animate && _clock.isAnimating) {
      _clock.stop();
    }
    return RepaintBoundary(
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: widget.accent),
        duration: const Duration(milliseconds: 900),
        builder: (_, color, _) => CustomPaint(
          size: Size.infinite,
          painter: _BackdropPainter(_clock, color ?? widget.accent, settings.backdrop),
        ),
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.clock, this.accent, this.style) : super(repaint: clock);

  final Animation<double> clock;
  final Color accent;
  final BackdropStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = style == BackdropStyle.black ? Colors.black : background);
    if (style == BackdropStyle.black) return;
    if (style == BackdropStyle.gradient) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withValues(alpha: 0.38), background, _shift(70).withValues(alpha: 0.22)],
          ).createShader(rect),
      );
      return;
    }
    final t = clock.value * 2 * pi;
    // Soft radial gradients are far cheaper than blurring solid circles.
    void blob(double x, double y, double radius, Color color, double alpha) {
      final center = Offset(x * size.width, y * size.height);
      final r = radius * size.longestSide;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    blob(0.15 + 0.18 * sin(t), 0.12 + 0.08 * cos(t * 2), 0.52, accent, 0.55);
    blob(0.95 + 0.12 * cos(t * 2), 0.34 + 0.14 * sin(t), 0.44, _shift(90), 0.36);
    blob(0.30 + 0.30 * cos(t), 0.92 + 0.06 * sin(t * 3), 0.50, _shift(-70), 0.34);
    blob(0.62 + 0.22 * sin(t * 2), 0.62 + 0.18 * cos(t), 0.26, _shift(150), 0.20);
  }

  Color _shift(double degrees) {
    final hsl = HSLColor.fromColor(accent);
    return hsl.withHue((hsl.hue + degrees) % 360).toColor();
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.accent != accent || old.style != style;
}
