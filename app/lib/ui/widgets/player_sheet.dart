/// Mini player that expands into the full-screen player. Drag or tap; the
/// artwork flies between both layouts.
library;

import 'dart:math';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';

import '../../core/app_settings.dart';
import '../../data/models.dart';
import '../../player/play_queue.dart';
import '../../player/player_controller.dart';
import '../../state/app_state.dart';
import '../format.dart';
import 'common.dart';
import 'cover_art.dart';
import 'liquid_glass.dart';
import 'seek_bar.dart';
import 'track_tile.dart';

const miniPlayerHeight = 66.0;

class PlayerSheet extends StatefulWidget {
  const PlayerSheet({super.key, required this.animation, required this.miniBottom});

  /// 0 = mini player, 1 = full screen. Owned by the shell (back button).
  final AnimationController animation;

  /// Distance of the mini player from the bottom edge.
  final double miniBottom;

  static Future<void> settle(AnimationController c, bool open, [double velocity = 0]) =>
      c.animateWith(SpringSimulation(
        SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.92),
        c.value,
        open ? 1 : 0,
        velocity,
      )..tolerance = const Tolerance(distance: 0.001, velocity: 0.01));

  @override
  State<PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<PlayerSheet> {
  AnimationController get _a => widget.animation;
  double _travel = 600;

  void _drag(DragUpdateDetails d) => _a.value -= d.primaryDelta! / _travel;

  void _release(DragEndDetails d) {
    final velocity = -d.primaryVelocity! / _travel;
    final open = velocity.abs() > 1 ? velocity > 0 : _a.value > 0.5;
    PlayerSheet.settle(_a, open, velocity);
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final track = player.current;
    if (track == null) return const SizedBox.shrink();
    final media = MediaQuery.of(context);
    final size = media.size;
    final top = media.padding.top;
    _travel = max(1, size.height - widget.miniBottom - miniPlayerHeight);

    final mini = Rect.fromLTWH(10, size.height - widget.miniBottom - miniPlayerHeight,
        size.width - 20, miniPlayerHeight);
    final full = Offset.zero & size;
    final artMini = Rect.fromLTWH(mini.left + 9, mini.top + 9, 48, 48);
    final artSide = max(120.0, min(size.width - 64, size.height - top - media.padding.bottom - 390));
    final artFull = Rect.fromLTWH((size.width - artSide) / 2, top + 68, artSide, artSide);
    final radius = AppScope.of(context).settings.radius;

    // Built once per state change; only positions change during the animation.
    final miniContent = RepaintBoundary(child: _MiniContent(player, track));
    final fullContent = RepaintBoundary(child: _FullContent(player, track, _a, artSide));
    final art = RepaintBoundary(child: _Artwork(player, track));

    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final t = _a.value.clamp(0.0, 1.0);
        final rect = Rect.lerp(mini, full, t)!;
        final corner = lerpDouble(radius, 0, t)!;
        final miniOpacity = (1 - t * 4).clamp(0.0, 1.0);
        final fullOpacity = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
        return Stack(children: [
          Positioned.fromRect(
            rect: rect,
            child: GestureDetector(
              onTap: t < 0.5 ? () => PlayerSheet.settle(_a, true) : null,
              onVerticalDragUpdate: _drag,
              onVerticalDragEnd: _release,
              onHorizontalDragEnd: t > 0.1
                  ? null
                  : (d) {
                      if ((d.primaryVelocity ?? 0) < -250) player.next();
                      if ((d.primaryVelocity ?? 0) > 250) player.previous();
                    },
              child: LiquidGlass(
                radius: corner,
                child: ColoredBox(
                  // Darken towards full screen so the page below disappears.
                  color: const Color(0xFF0B0B14).withValues(alpha: t * 0.82),
                  child: Stack(children: [
                    if (miniOpacity > 0)
                      Positioned(
                        left: 0,
                        top: 0,
                        width: mini.width,
                        height: miniPlayerHeight,
                        child: Opacity(opacity: miniOpacity, child: miniContent),
                      ),
                    if (fullOpacity > 0)
                      Positioned(
                        left: (rect.width - size.width) / 2,
                        top: 0,
                        width: size.width,
                        height: size.height,
                        child: Opacity(opacity: fullOpacity, child: fullContent),
                      ),
                  ]),
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: Rect.lerp(artMini, artFull, Curves.easeInOutCubic.transform(t))!,
            child: IgnorePointer(child: art),
          ),
        ]);
      },
    );
  }
}

class _Artwork extends StatefulWidget {
  const _Artwork(this.player, this.track);

  final PlayerController player;
  final Track track;

  @override
  State<_Artwork> createState() => _ArtworkState();
}

class _ArtworkState extends State<_Artwork> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 14));

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final vinyl = settings.playerStyle == PlayerStyle.vinyl;
    if (vinyl && widget.player.playing && !settings.reduceMotion) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
    return LayoutBuilder(builder: (context, box) {
      final side = box.maxWidth;
      final glow = artColor(widget.track.album ?? widget.track.key);
      Widget cover = CoverArt.track(widget.track,
          key: ValueKey(widget.track.key), radius: vinyl ? side / 2 : side * 0.08);
      if (vinyl) {
        cover = RotationTransition(
          turns: _spin,
          child: Stack(fit: StackFit.expand, alignment: Alignment.center, children: [
            cover,
            Center(
              child: Container(
                width: side * 0.16,
                height: side * 0.16,
                decoration: BoxDecoration(
                  color: const Color(0xFF0B0B14),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white54, width: max(1, side * 0.008)),
                ),
              ),
            ),
          ]),
        );
      }
      return AnimatedScale(
        // The artwork "breathes in" when paused.
        scale: widget.player.playing || side < 100 ? 1 : 0.9,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(vinyl ? side / 2 : side * 0.08),
            boxShadow: [
              if (side > 100)
                BoxShadow(
                    color: glow.withValues(alpha: 0.45), blurRadius: 48, offset: const Offset(0, 18)),
            ],
          ),
          child: AnimatedSwitcher(duration: const Duration(milliseconds: 380), child: cover),
        ),
      );
    });
  }
}

class _MiniContent extends StatelessWidget {
  const _MiniContent(this.player, this.track);

  final PlayerController player;
  final Track track;

  @override
  Widget build(BuildContext context) {
    final source = player.servedBy ?? track.source;
    return Stack(children: [
      Padding(
        padding: const EdgeInsets.only(left: 69, right: 4),
        child: Row(children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Row(children: [
                  SourceBadge(source),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(player.error ?? track.artistLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            color: player.error == null ? Colors.white60 : Colors.orangeAccent)),
                  ),
                ]),
              ],
            ),
          ),
          if (player.error != null || player.variants.length > 1)
            IconButton(
              tooltip: 'Другой источник',
              icon: const Icon(Icons.swap_horiz_rounded),
              onPressed: player.switchSource,
            ),
          _PlayButton(player, size: 30),
          IconButton(
            tooltip: 'Следующий',
            icon: const Icon(Icons.skip_next_rounded, size: 30),
            onPressed: player.next,
          ),
        ]),
      ),
      Positioned(
        left: 20,
        right: 20,
        bottom: 0,
        height: 2,
        child: PlaybackProgress(
          controller: player,
          builder: (context, position, duration) => LinearProgressIndicator(
            value: duration.inMilliseconds == 0
                ? 0
                : (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1),
            backgroundColor: Colors.white12,
          ),
        ),
      ),
    ]);
  }
}

class _PlayButton extends StatefulWidget {
  const _PlayButton(this.player, {required this.size});

  final PlayerController player;
  final double size;

  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> with SingleTickerProviderStateMixin {
  late final _icon = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: widget.player.playing ? 1 : 0);

  @override
  void dispose() {
    _icon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.player.playing ? _icon.forward() : _icon.reverse();
    return IconButton(
      tooltip: widget.player.playing ? 'Пауза' : 'Играть',
      iconSize: widget.size,
      onPressed: widget.player.togglePlay,
      icon: widget.player.loading
          ? SizedBox.square(
              dimension: widget.size * 0.8,
              child: const CircularProgressIndicator(strokeWidth: 2.5),
            )
          : AnimatedIcon(icon: AnimatedIcons.play_pause, progress: _icon),
    );
  }
}

class _FullContent extends StatelessWidget {
  const _FullContent(this.player, this.track, this.animation, this.artSide);

  final PlayerController player;
  final Track track;
  final AnimationController animation;
  final double artSide;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final padding = MediaQuery.paddingOf(context);
    final source = player.servedBy ?? track.source;
    final liked = app.library.isLiked(track);
    final repeat = player.queue.repeat;
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: EdgeInsets.only(top: padding.top, bottom: padding.bottom),
      child: Column(children: [
        SizedBox(
          height: 52,
          child: Row(children: [
            IconButton(
              tooltip: 'Свернуть',
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
              onPressed: () => PlayerSheet.settle(animation, false),
            ),
            Expanded(
              child: Text(track.album ?? 'Сейчас играет',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white70)),
            ),
            IconButton(
              tooltip: 'Очередь',
              icon: const Icon(Icons.queue_music_rounded),
              onPressed: () => _showQueue(context),
            ),
          ]),
        ),
        SizedBox(height: artSide + 40),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: MediaQuery.sizeOf(context).width,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.only(left: 26, right: 14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(track.artistLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, color: Colors.white70)),
                      ]),
                    ),
                    IconButton(
                      tooltip: liked ? 'Убрать из любимого' : 'В любимое',
                      iconSize: 30,
                      onPressed: () => app.toggleLike(track),
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        transitionBuilder: (child, a) => ScaleTransition(
                            scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                            child: child),
                        child: Icon(
                          liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          key: ValueKey(liked),
                          color: liked ? accent : Colors.white,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Действия',
                      icon: const Icon(Icons.more_vert_rounded),
                      onPressed: () => showTrackMenu(context, track),
                    ),
                  ]),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SeekBar(controller: player),
                ),
                const SizedBox(height: 4),
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  IconButton(
                    tooltip: 'Перемешать',
                    color: player.queue.shuffle ? accent : Colors.white70,
                    icon: const Icon(Icons.shuffle_rounded),
                    onPressed: () => player.setShuffle(!player.queue.shuffle),
                  ),
                  IconButton(
                    tooltip: 'Предыдущий',
                    iconSize: 42,
                    icon: const Icon(Icons.skip_previous_rounded),
                    onPressed: player.previous,
                  ),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: 0.28),
                      border: Border.all(color: Colors.white30),
                    ),
                    padding: const EdgeInsets.all(6),
                    child: _PlayButton(player, size: 46),
                  ),
                  IconButton(
                    tooltip: 'Следующий',
                    iconSize: 42,
                    icon: const Icon(Icons.skip_next_rounded),
                    onPressed: player.next,
                  ),
                  IconButton(
                    tooltip: 'Повтор',
                    color: repeat == QueueRepeat.off ? Colors.white70 : accent,
                    icon: Icon(repeat == QueueRepeat.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded),
                    onPressed: player.cycleRepeat,
                  ),
                ]),
                const SizedBox(height: 14),
                if (player.error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                    child: Text(player.error!,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: const TextStyle(color: Colors.orangeAccent)),
                  ),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SourceBadge(source, full: true),
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: player.loading ? null : player.switchSource,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Другой источник'),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  void _showQueue(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (_) => FractionallySizedBox(heightFactor: 0.75, child: _QueueList(player)),
      );
}

class _QueueList extends StatelessWidget {
  const _QueueList(this.player);

  final PlayerController player;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final items = player.queue.ordered;
          return Column(children: [
            Text('Очередь · ${tracksCount(items.length)}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Expanded(
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: items.length,
                itemExtent: 62,
                onReorderItem: player.moveInQueue,
                itemBuilder: (context, i) {
                  final track = items[i];
                  final current = i == player.queue.position;
                  return Dismissible(
                    key: ValueKey('${track.key}#$i#${items.length}'),
                    onDismissed: (_) => player.removeFromQueue(i),
                    child: ListTile(
                      selected: current,
                      leading: CoverArt.track(track, size: 42, radius: 9),
                      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle:
                          Text(track.artistLine, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: ReorderableDragStartListener(
                          index: i, child: const Icon(Icons.drag_handle_rounded)),
                      onTap: () => player.jumpTo(i),
                    ),
                  );
                },
              ),
            ),
          ]);
        },
      );
}
