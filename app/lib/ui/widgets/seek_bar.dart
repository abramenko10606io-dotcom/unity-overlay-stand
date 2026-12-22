import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../player/player_controller.dart';
import '../format.dart';

/// Repaints every frame while playing, so progress moves at the full display
/// refresh rate instead of the player's periodic position events.
class PlaybackProgress extends StatefulWidget {
  const PlaybackProgress({super.key, required this.controller, required this.builder});

  final PlayerController controller;
  final Widget Function(BuildContext context, Duration position, Duration duration) builder;

  @override
  State<PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<PlaybackProgress> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) {
      final position = widget.controller.position;
      if (position != _position) setState(() => _position = position);
    });
    widget.controller.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (!mounted) return;
    if (widget.controller.playing && !_ticker.isActive) {
      _ticker.start();
    } else if (!widget.controller.playing && _ticker.isActive) {
      _ticker.stop();
    }
    setState(() => _position = widget.controller.position);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _position, widget.controller.duration);
}

class SeekBar extends StatefulWidget {
  const SeekBar({super.key, required this.controller});

  final PlayerController controller;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: PlaybackProgress(
          controller: widget.controller,
          builder: (context, position, duration) {
            final total = duration.inMilliseconds;
            final value = _drag ?? (total == 0 ? 0 : position.inMilliseconds / total);
            final shown = _drag == null ? position : duration * _drag!;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: _drag == null ? 4 : 8,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                  thumbShape: RoundSliderThumbShape(enabledThumbRadius: _drag == null ? 6 : 9),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
                ),
                child: Slider(
                  value: value.clamp(0, 1).toDouble(),
                  onChanged: total == 0 ? null : (v) => setState(() => _drag = v),
                  onChangeEnd: (v) async {
                    await widget.controller.seek(duration * v);
                    if (mounted) setState(() => _drag = null);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(formatDuration(shown), style: _time),
                  Text(formatDuration(duration), style: _time),
                ]),
              ),
            ]);
          },
        ),
      );

  static const _time = TextStyle(
      fontSize: 12, color: Colors.white60, fontFeatures: [FontFeature.tabularFigures()]);
}
