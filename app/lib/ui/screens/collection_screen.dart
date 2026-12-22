/// Every list of tracks: likes, history, device files, playlists, artists.
library;

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/dialogs.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/track_tile.dart';
import 'import_screen.dart';

class PlaylistRow extends StatelessWidget {
  const PlaylistRow(this.playlist, {super.key});

  final SavedPlaylist playlist;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: CoverArt(
            seed: playlist.id, url: playlist.tracks.firstOrNull?.coverUrl, size: 52),
        title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(tracksCount(playlist.tracks.length)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () =>
            Navigator.push(context, glassRoute(CollectionScreen.playlist(playlist.id))),
      );
}

enum _Kind { liked, history, local, playlist, remote }

class RemoteContent {
  const RemoteContent(this.tracks, {this.coverUrl});

  final List<Track> tracks;
  final String? coverUrl;
}

class CollectionScreen extends StatefulWidget {
  const CollectionScreen.liked({super.key})
      : _kind = _Kind.liked,
        id = '',
        title = 'Любимое',
        load = null,
        importUrl = null;

  const CollectionScreen.history({super.key})
      : _kind = _Kind.history,
        id = '',
        title = 'История',
        load = null,
        importUrl = null;

  const CollectionScreen.local({super.key})
      : _kind = _Kind.local,
        id = '',
        title = 'На устройстве',
        load = null,
        importUrl = null;

  const CollectionScreen.playlist(this.id, {super.key})
      : _kind = _Kind.playlist,
        title = '',
        load = null,
        importUrl = null;

  /// An artist or a playlist found by search.
  const CollectionScreen.remote(
      {super.key, required this.title, required Future<RemoteContent> Function() this.load, this.importUrl})
      : _kind = _Kind.remote,
        id = '';

  final _Kind _kind;
  final String id;
  final String title;
  final Future<RemoteContent> Function()? load;
  final String? importUrl;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  Future<RemoteContent>? _remote;
  bool _scanning = false;
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _remote = widget.load?.call();
    if (widget._kind == _Kind.local && !AppScope.read(context).hub.local.scanned) _scan();
  }

  Future<void> _scan() async {
    final app = AppScope.read(context);
    setState(() {
      _scanning = true;
      _scanError = null;
    });
    try {
      await app.scanLocal();
    } catch (e) {
      _scanError = '$e';
    }
    if (mounted) setState(() => _scanning = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (widget._kind == _Kind.remote) {
      return FutureBuilder<RemoteContent>(
        future: _remote,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _frame(context, widget.title, const [],
                empty: EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Не удалось загрузить',
                  hint: '${snapshot.error}',
                  action: FilledButton(
                    onPressed: () => setState(() => _remote = widget.load!()),
                    child: const Text('Повторить'),
                  ),
                ));
          }
          if (!snapshot.hasData) {
            return _frame(context, widget.title, const [], empty: const SkeletonList());
          }
          return _frame(context, widget.title, snapshot.data!.tracks,
              coverUrl: snapshot.data!.coverUrl);
        },
      );
    }
    final playlist = widget._kind == _Kind.playlist ? app.playlist(widget.id) : null;
    final tracks = switch (widget._kind) {
      _Kind.liked => app.library.likes,
      _Kind.history => app.library.history,
      _Kind.local => app.hub.local.cached,
      _ => playlist?.tracks ?? const <Track>[],
    };
    return _frame(
      context,
      playlist?.name ?? widget.title,
      tracks,
      playlist: playlist,
      empty: _scanning
          ? const SkeletonList()
          : widget._kind == _Kind.local
              ? EmptyState(
                  icon: Icons.audio_file_outlined,
                  title: _scanError ?? 'Аудиофайлы не найдены',
                  hint: 'Скопируйте MP3 или FLAC на телефон и повторите сканирование',
                  action: FilledButton(onPressed: _scan, child: const Text('Сканировать')),
                )
              : const EmptyState(
                  icon: Icons.music_note_rounded,
                  title: 'Пока пусто',
                  hint: 'Добавляйте треки через меню ⋮ или долгое нажатие',
                ),
    );
  }

  Widget _frame(BuildContext context, String title, List<Track> tracks,
      {SavedPlaylist? playlist, Widget? empty, String? coverUrl}) {
    final app = AppScope.of(context);
    final player = PlayerScope.read(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (widget._kind == _Kind.local)
            IconButton(
                tooltip: 'Сканировать заново',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: _scanning ? null : _scan),
          if (widget._kind == _Kind.history && tracks.isNotEmpty)
            IconButton(
                tooltip: 'Очистить историю',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: () async {
                  if (await confirm(context, 'Очистить историю?', 'Очистить')) app.clearHistory();
                }),
          if (widget.importUrl != null)
            IconButton(
                tooltip: 'Сохранить в медиатеку',
                icon: const Icon(Icons.library_add_rounded),
                onPressed: () => Navigator.push(
                    context, glassRoute(ImportScreen(initialUrl: widget.importUrl)))),
          if (playlist != null)
            PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == 'rename') {
                  final name = await askText(context, 'Переименовать', initial: playlist.name);
                  if (name != null) app.renamePlaylist(playlist.id, name);
                } else if (await confirm(context, 'Удалить «${playlist.name}»?', 'Удалить')) {
                  if (context.mounted) Navigator.pop(context);
                  app.deletePlaylist(playlist.id);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('Переименовать')),
                PopupMenuItem(value: 'delete', child: Text('Удалить')),
              ],
            ),
        ],
      ),
      body: tracks.isEmpty
          ? Padding(
              padding: EdgeInsets.only(bottom: bottomInset(context)),
              child: empty ?? const EmptyState(icon: Icons.music_off_rounded, title: 'Нет треков'),
            )
          : CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: GlassCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      CoverArt(
                          seed: playlist?.id ?? title,
                          url: coverUrl ?? tracks.first.coverUrl,
                          size: 92,
                          radius: 16),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tracksCount(tracks.length),
                              style: const TextStyle(color: Colors.white70)),
                          const SizedBox(height: 10),
                          Wrap(spacing: 8, runSpacing: 6, children: [
                            FilledButton.icon(
                              onPressed: () => player.playAll(List.of(tracks), shuffle: false),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Слушать'),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'Перемешать',
                              onPressed: () => player.playAll(List.of(tracks), shuffle: true),
                              icon: const Icon(Icons.shuffle_rounded),
                            ),
                          ]),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
              SliverFixedExtentList.builder(
                itemExtent: trackExtent,
                itemCount: tracks.length,
                itemBuilder: (context, i) => TrackTile(
                  key: ValueKey(tracks[i].key),
                  track: tracks[i],
                  playlistId: playlist?.id,
                  onTap: () => player.playAll(List.of(tracks), start: i),
                ),
              ),
              SliverPadding(padding: EdgeInsets.only(bottom: bottomInset(context))),
            ]),
    );
  }
}
