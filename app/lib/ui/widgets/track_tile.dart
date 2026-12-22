import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../format.dart';
import 'common.dart';
import 'cover_art.dart';
import 'dialogs.dart';

const trackExtent = 68.0;

class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.playlistId,
    this.trailing,
  });

  final Track track;
  final VoidCallback onTap;

  /// Set inside a saved playlist to offer removal.
  final String? playlistId;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final active = player.current?.key == track.key;
    final accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      onLongPress: () => showTrackMenu(context, track, playlistId: playlistId),
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Row(children: [
          Stack(alignment: Alignment.center, children: [
            CoverArt.track(track, size: 50),
            if (active)
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                child: PlayingBars(animate: player.playing, color: accent),
              ),
          ]),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: active ? accent : Colors.white)),
                const SizedBox(height: 4),
                Row(children: [
                  for (final source in track.sources) ...[
                    SourceBadge(source),
                    const SizedBox(width: 4),
                  ],
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      [track.artistLine, if (track.duration != null) formatDuration(track.duration!)]
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Colors.white60),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          trailing ??
              IconButton(
                tooltip: 'Действия',
                icon: const Icon(Icons.more_vert_rounded, color: Colors.white54),
                onPressed: () => showTrackMenu(context, track, playlistId: playlistId),
              ),
        ]),
      ),
    );
  }
}

Future<void> showTrackMenu(BuildContext context, Track track, {String? playlistId}) {
  final app = AppScope.read(context);
  final player = PlayerScope.read(context);
  final liked = app.library.isLiked(track);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (sheet) {
      Widget item(IconData icon, String text, VoidCallback action) => ListTile(
            leading: Icon(icon),
            title: Text(text),
            onTap: () {
              Navigator.pop(sheet);
              action();
            },
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: CoverArt.track(track, size: 46),
              title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(track.artistLine, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1),
            item(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                liked ? 'Убрать из любимого' : 'В любимое', () => app.toggleLike(track)),
            item(Icons.playlist_play_rounded, 'Играть следующим', () => player.playNext(track)),
            item(Icons.queue_music_rounded, 'В конец очереди', () => player.addToQueue(track)),
            item(Icons.playlist_add_rounded, 'Добавить в плейлист',
                () => addToPlaylistSheet(context, track)),
            if (playlistId != null)
              item(Icons.remove_circle_outline_rounded, 'Убрать из плейлиста',
                  () => app.removeFromPlaylist(playlistId, track)),
          ]),
        ),
      );
    },
  );
}

Future<void> addToPlaylistSheet(BuildContext context, Track track) {
  final app = AppScope.read(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    builder: (sheet) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        ListTile(
          leading: const Icon(Icons.add_rounded),
          title: const Text('Новый плейлист'),
          onTap: () async {
            Navigator.pop(sheet);
            final name = await askText(context, 'Название плейлиста');
            if (name != null) app.createPlaylist(name, tracks: [track]);
          },
        ),
        for (final playlist in app.library.playlists)
          ListTile(
            leading: const Icon(Icons.queue_music_rounded),
            title: Text(playlist.name),
            subtitle: Text(tracksCount(playlist.tracks.length)),
            onTap: () {
              app.addToPlaylist(playlist.id, track);
              Navigator.pop(sheet);
            },
          ),
      ]),
    ),
  );
}
