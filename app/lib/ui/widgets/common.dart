import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../player/player_controller.dart';

class PlayerScope extends InheritedNotifier<PlayerController> {
  const PlayerScope({super.key, required PlayerController controller, required super.child})
      : super(notifier: controller);

  static PlayerController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerScope>()!.notifier!;

  static PlayerController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlayerScope>()!.notifier!;
}

/// Space lists must keep free for the floating bars.
double bottomInset(BuildContext context) => MediaQuery.paddingOf(context).bottom + 16;

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Color sourceColor(SourceId source) => switch (source) {
      SourceId.yandex => const Color(0xFFFFCC00),
      SourceId.spotify => const Color(0xFF1ED760),
      SourceId.soundcloud => const Color(0xFFFF7A1A),
      SourceId.local => const Color(0xFF7FB4FF),
      SourceId.demo => const Color(0xFFC3A6FF),
    };

class SourceBadge extends StatelessWidget {
  const SourceBadge(this.source, {super.key, this.full = false});

  final SourceId source;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final color = sourceColor(source);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: full ? 9 : 5, vertical: full ? 3 : 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.8),
      ),
      child: Text(
        full ? source.label : source.short,
        style: TextStyle(
            color: color, fontSize: full ? 12 : 10, fontWeight: FontWeight.w700, height: 1.3),
      ),
    );
  }
}

/// Springy press feedback.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.label});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? label;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool value) {
    if (_down != value) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: _down ? 0.94 : 1,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutBack,
            child: widget.child,
          ),
        ),
      );
}

/// Three bouncing bars marking the playing track.
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key, required this.animate, required this.color});

  final bool animate;
  final Color color;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _clock.repeat();
  }

  @override
  void didUpdateWidget(PlayingBars old) {
    super.didUpdateWidget(old);
    widget.animate ? (_clock.isAnimating ? null : _clock.repeat()) : _clock.stop();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(size: const Size(16, 16), painter: _BarsPainter(_clock, widget.color)),
      );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.clock, this.color) : super(repaint: clock);

  final Animation<double> clock;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var i = 0; i < 3; i++) {
      final level = 0.35 + 0.65 * sin(clock.value * 2 * pi * (i == 1 ? 2 : 1) + i * 2).abs();
      final height = size.height * level;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * 6.0, size.height - height, 4, height),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.color != color;
}

/// Shimmering placeholder rows shown while loading.
class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.rows = 9});

  final int rows;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final _clock =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget bone(double width, double height, [double radius = 6]) => Container(
          width: width,
          height: height,
          decoration:
              BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
        );
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _clock,
        builder: (_, child) => ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: const [Color(0x14FFFFFF), Color(0x38FFFFFF), Color(0x14FFFFFF)],
            transform: _Slide(_clock.value),
          ).createShader(bounds),
          child: child,
        ),
        child: ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          itemCount: widget.rows,
          itemExtent: 68,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(children: [
              bone(50, 50, 12),
              const SizedBox(width: 14),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bone(120.0 + (i * 47) % 110, 13),
                  const SizedBox(height: 9),
                  bone(70.0 + (i * 31) % 70, 11),
                ],
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Slide extends GradientTransform {
  const _Slide(this.t);

  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.hint, this.action});

  final IconData icon;
  final String title;
  final String? hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 52, color: Colors.white38),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            if (hint != null) ...[
              const SizedBox(height: 8),
              Text(hint!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ]),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 12, 10),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
          ?trailing,
        ]),
      );
}
