/// Frosted "liquid glass" surfaces.
library;

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../state/app_state.dart';

/// --dart-define=DOTWAVE_FLAT=true turns backdrop effects off, for emulators
/// that render in software.
const _flat = bool.fromEnvironment('DOTWAVE_FLAT');

/// Loads the refraction shader once. Without Impeller only blur is used.
class GlassShader {
  static ui.FragmentProgram? program;

  static bool get supported => program != null;

  static Future<void> load() async {
    if (_flat || !ui.ImageFilter.isShaderFilterSupported) return;
    try {
      program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (e) {
      debugPrint('glass shader unavailable: $e');
    }
  }
}

/// Glass that samples what is behind it. Use for fixed chrome (bars, player),
/// not for items of scrolling lists: each instance costs a backdrop pass.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({super.key, required this.child, this.radius, this.padding});

  final Widget child;
  final double? radius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final r = radius ?? settings.radius;
    Widget surface = _GlassPaint(
      radius: r,
      tint: settings.tint,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    // A dark veil keeps labels readable over busy content.
    surface = ColoredBox(
      // Without blur the veil alone has to hide what is underneath.
      color: Color(settings.blur > 0 && !_flat ? 0x66080810 : 0xE6101019),
      child: surface,
    );
    if (settings.refraction && GlassShader.supported) {
      surface = _Lens(
        program: GlassShader.program!,
        radius: r,
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
        child: surface,
      );
    }
    // Blur is a layer of its own: composing it with the shader filter loses the
    // blur on some renderers. The lens above then refracts the blurred result.
    if (settings.blur > 0 && !_flat) {
      surface = BackdropFilter(
        filter: ui.ImageFilter.blur(
            sigmaX: settings.blur, sigmaY: settings.blur, tileMode: TileMode.clamp),
        child: surface,
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(r), child: surface);
  }
}

/// Cheap glass look (tint and rim, no backdrop sampling) for cards in lists.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding, this.radius, this.onTap});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final r = radius ?? settings.radius * 0.75;
    return _GlassPaint(
      radius: r,
      tint: settings.tint * 0.8,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(r),
          child: Padding(padding: padding ?? const EdgeInsets.all(16), child: child),
        ),
      ),
    );
  }
}

class _GlassPaint extends StatelessWidget {
  const _GlassPaint({required this.child, required this.radius, required this.tint});

  final Widget child;
  final double radius;
  final double tint;

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: _RimPainter(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: tint + 0.04),
                Colors.white.withValues(alpha: tint * 0.45),
                Colors.white.withValues(alpha: tint * 0.8),
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
          child: child,
        ),
      );
}

/// Thin highlight that is bright at the top-left and bottom-right corners.
class _RimPainter extends CustomPainter {
  const _RimPainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          const [Color(0x80FFFFFF), Color(0x14FFFFFF), Color(0x0AFFFFFF), Color(0x40FFFFFF)],
          const [0, 0.35, 0.7, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
}

class _Lens extends SingleChildRenderObjectWidget {
  const _Lens({
    required this.program,
    required this.radius,
    required this.pixelRatio,
    super.child,
  });

  final ui.FragmentProgram program;
  final double radius;
  final double pixelRatio;

  @override
  _RenderLens createRenderObject(BuildContext context) =>
      _RenderLens(program.fragmentShader(), radius, pixelRatio);

  @override
  void updateRenderObject(BuildContext context, _RenderLens renderObject) {
    renderObject
      ..radius = radius
      ..pixelRatio = pixelRatio
      ..markNeedsPaint();
  }
}

class _RenderLens extends RenderProxyBox {
  _RenderLens(this.shader, this.radius, this.pixelRatio);

  final ui.FragmentShader shader;
  double radius;
  double pixelRatio;

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      return;
    }
    // The shader works in screen pixels, so it needs the on-screen rectangle.
    final rect = MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
    final bevel = (size.shortestSide * 0.42).clamp(12.0, 34.0);
    shader
      ..setFloat(2, rect.left * pixelRatio)
      ..setFloat(3, rect.top * pixelRatio)
      ..setFloat(4, rect.width * pixelRatio)
      ..setFloat(5, rect.height * pixelRatio)
      ..setFloat(6, radius * pixelRatio)
      ..setFloat(7, bevel * pixelRatio)
      ..setFloat(8, 16 * pixelRatio);
    final backdrop = (layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
    backdrop.filter = ui.ImageFilter.shader(shader);
    layer = backdrop;
    context.pushLayer(backdrop, super.paint, offset);
  }

  @override
  void dispose() {
    shader.dispose();
    super.dispose();
  }
}
