/// Android notification, lock screen and headset buttons via audio_service.
library;

import 'package:audio_service/audio_service.dart';

import '../data/models.dart';
import 'audio_engine.dart';
import 'play_queue.dart';
import 'player_controller.dart';

class MediaSessionHandler extends BaseAudioHandler with SeekHandler {
  MediaSessionHandler(this.controller, this.artFor) {
    controller.addListener(_publish);
    _publish();
  }

  final PlayerController controller;

  /// Artwork URI for the notification (network URL or a rendered file).
  final Future<Uri?> Function(Track track) artFor;

  String? _itemKey;
  Duration? _itemDuration;

  static Future<void> attach(
      PlayerController controller, Future<Uri?> Function(Track) artFor) async {
    await AudioService.init(
      builder: () => MediaSessionHandler(controller, artFor),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.dotwave.audio',
        androidNotificationChannelName: 'Воспроизведение',
        androidNotificationIcon: 'drawable/ic_stat_dotwave',
        androidNotificationOngoing: true,
      ),
    );
  }

  Future<void> _publishItem(Track track) async {
    final item = MediaItem(
      id: track.key,
      title: track.title,
      artist: track.artistLine,
      album: track.album,
      duration: controller.duration == Duration.zero ? null : controller.duration,
    );
    mediaItem.add(item);
    final art = await artFor(track);
    if (art != null && _itemKey == track.key) {
      mediaItem.add(item.copyWith(artUri: art, duration: _itemDuration));
    }
  }

  void _publish() {
    final track = controller.current;
    if (track != null && (track.key != _itemKey || controller.duration != _itemDuration)) {
      final sameTrack = track.key == _itemKey;
      _itemKey = track.key;
      _itemDuration = controller.duration;
      if (sameTrack && mediaItem.value != null) {
        mediaItem.add(mediaItem.value!.copyWith(duration: _itemDuration));
      } else {
        _publishItem(track);
      }
    }
    final playing = controller.playing;
    final status = controller.engine.state.status;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {MediaAction.seek, MediaAction.setShuffleMode, MediaAction.setRepeatMode},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: track == null
          ? AudioProcessingState.idle
          : controller.loading
              ? AudioProcessingState.loading
              : controller.error != null
                  ? AudioProcessingState.ready
                  : switch (status) {
                      EngineStatus.loading => AudioProcessingState.loading,
                      EngineStatus.buffering => AudioProcessingState.buffering,
                      _ => AudioProcessingState.ready,
                    },
      playing: playing,
      updatePosition: controller.position,
      bufferedPosition: controller.engine.buffered,
      speed: 1,
      shuffleMode: controller.queue.shuffle
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      repeatMode: switch (controller.queue.repeat) {
        QueueRepeat.off => AudioServiceRepeatMode.none,
        QueueRepeat.all => AudioServiceRepeatMode.all,
        QueueRepeat.one => AudioServiceRepeatMode.one,
      },
    ));
  }

  @override
  Future<void> play() => controller.play();

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> skipToNext() => controller.next();

  @override
  Future<void> skipToPrevious() => controller.previous();

  @override
  Future<void> seek(Duration position) => controller.seek(position);

  @override
  Future<void> stop() async {
    await controller.stop();
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
    await super.stop();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      controller.setShuffle(shuffleMode != AudioServiceShuffleMode.none);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async =>
      controller.setRepeat(switch (repeatMode) {
        AudioServiceRepeatMode.none => QueueRepeat.off,
        AudioServiceRepeatMode.one => QueueRepeat.one,
        _ => QueueRepeat.all,
      });
}
