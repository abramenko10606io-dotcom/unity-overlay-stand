/// Unified search over every enabled source.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/dedup.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/track_tile.dart';
import 'collection_screen.dart';

const _filters = [null, SourceId.yandex, SourceId.spotify, SourceId.soundcloud, SourceId.local];

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _text = TextEditingController();
  final _results = <SearchKind, SearchResults>{};
  Timer? _debounce;
  SearchKind _kind = SearchKind.tracks;
  SourceId? _filter;
  bool _loading = false;
  int _generation = 0;
  String _query = '';
  String _backend = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(value));
    setState(() {});
  }

  Future<void> _search(String value, {bool remember = false}) async {
    _debounce?.cancel();
    final query = value.trim();
    final app = AppScope.read(context);
    if (query != _query || _backend != app.settings.backendUrl) _results.clear();
    _query = query;
    _backend = app.settings.backendUrl;
    final generation = ++_generation;
    if (query.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    if (remember) app.addSearch(query);
    if (_results[_kind] != null) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final kind = _kind;
    final found = await app.hub.search(query, kind: kind);
    if (!mounted || generation != _generation) return;
    setState(() {
      _results[kind] = found;
      _loading = false;
    });
  }

  void _use(String query) {
    _text.text = query;
    _search(query, remember: true);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: LiquidGlass(
              radius: 20,
              child: TextField(
                key: const Key('search-field'),
                controller: _text,
                textInputAction: TextInputAction.search,
                onChanged: _changed,
                onSubmitted: (v) => _search(v, remember: true),
                onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                decoration: InputDecoration(
                  hintText: 'Треки, плейлисты, артисты',
                  filled: false,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _text.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Очистить',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _text.clear();
                            _search('');
                          },
                        ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final source in _filters)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(source?.label ?? 'Все'),
                      selected: _filter == source,
                      onSelected: (_) => setState(() => _filter = source),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<SearchKind>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: SearchKind.tracks, label: Text('Треки')),
                  ButtonSegment(value: SearchKind.playlists, label: Text('Плейлисты')),
                  ButtonSegment(value: SearchKind.artists, label: Text('Артисты')),
                ],
                selected: {_kind},
                onSelectionChanged: (value) {
                  setState(() => _kind = value.first);
                  _search(_text.text);
                },
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              child: _body(context, app),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _body(BuildContext context, AppState app) {
    if (_text.text.trim().isEmpty) return _history(context, app);
    if (_loading) return const SkeletonList(key: ValueKey('loading'));
    final results = _results[_kind];
    if (results == null) return const SizedBox.shrink();

    final filter = _filter;
    final tracks = [
      for (final t in results.tracks)
        if (filter == null || t.sources.contains(filter)) preferSource(t, filter),
    ];
    final playlists =
        results.playlists.where((p) => filter == null || p.source == filter).toList();
    final artists = results.artists.where((a) => filter == null || a.source == filter).toList();
    final count = switch (_kind) {
      SearchKind.tracks => tracks.length,
      SearchKind.playlists => playlists.length,
      SearchKind.artists => artists.length,
    };

    final notes = [
      for (final w in results.warnings) w.text,
      if (app.hub.demoMode && filter != null && filter.isRemote)
        'Для источника ${filter.label} укажите адрес сервера в настройках',
    ];
    final needsScan = filter == SourceId.local && !app.hub.local.scanned;
    final header = [
      if (notes.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: GlassCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.amber),
              const SizedBox(width: 10),
              Expanded(child: Text(notes.join('\n'), style: const TextStyle(fontSize: 12.5))),
            ]),
          ),
        ),
      if (needsScan)
        Center(
          child: FilledButton.tonalIcon(
            onPressed: () async {
              try {
                await app.scanLocal();
                _results.clear();
                await _search(_text.text);
              } catch (e) {
                if (context.mounted) showMessage(context, '$e');
              }
            },
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Сканировать файлы на устройстве'),
          ),
        ),
    ];

    return CustomScrollView(
      key: ValueKey('$_kind-$_query-$filter'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverList.list(children: header),
        if (count == 0)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(icon: Icons.search_off_rounded, title: 'Ничего не найдено'),
          )
        else
          switch (_kind) {
            SearchKind.tracks => SliverFixedExtentList.builder(
                itemExtent: trackExtent,
                itemCount: tracks.length,
                itemBuilder: (context, i) => TrackTile(
                  track: tracks[i],
                  onTap: () {
                    app.addSearch(_query);
                    PlayerScope.read(context).playAll(tracks, start: i);
                  },
                ),
              ),
            SearchKind.playlists => SliverList.builder(
                itemCount: playlists.length,
                itemBuilder: (context, i) => _playlistRow(context, app, playlists[i]),
              ),
            SearchKind.artists => SliverList.builder(
                itemCount: artists.length,
                itemBuilder: (context, i) => _artistRow(context, app, artists[i]),
              ),
          },
        SliverPadding(padding: EdgeInsets.only(bottom: bottomInset(context))),
      ],
    );
  }

  Widget _playlistRow(BuildContext context, AppState app, PlaylistInfo info) => ListTile(
        leading: CoverArt(seed: info.id, url: info.coverUrl, size: 52),
        title: Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text([
          ?info.owner,
          if (info.trackCount != null) tracksCount(info.trackCount!),
        ].join(' · ')),
        trailing: SourceBadge(info.source),
        onTap: () => Navigator.push(
          context,
          glassRoute(CollectionScreen.remote(
            title: info.title,
            importUrl: info.source.isRemote ? info.url : null,
            load: () async {
              final provider = app.hub.providerFor(info.source);
              final playlist = await provider.getPlaylist(info.url);
              return RemoteContent(playlist.tracks,
                  coverUrl: playlist.coverUrl ?? info.coverUrl);
            },
          )),
        ),
      );

  Widget _artistRow(BuildContext context, AppState app, ArtistInfo artist) => ListTile(
        leading: CoverArt(seed: artist.name, url: artist.coverUrl, size: 52, radius: 26),
        title: Text(artist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: SourceBadge(artist.source),
        onTap: () => Navigator.push(
          context,
          glassRoute(CollectionScreen.remote(
            title: artist.name,
            load: () async {
              final page = await app.hub.providerFor(artist.source).getArtist(artist);
              return RemoteContent(page.tracks, coverUrl: artist.coverUrl);
            },
          )),
        ),
      );

  Widget _history(BuildContext context, AppState app) {
    final searches = app.library.searches;
    if (searches.isEmpty) {
      return const EmptyState(
        icon: Icons.graphic_eq_rounded,
        title: 'Что послушаем?',
        hint: 'Поиск идёт сразу по всем включённым источникам',
      );
    }
    return ListView(
      padding: EdgeInsets.only(bottom: bottomInset(context)),
      children: [
        SectionTitle('Недавние запросы',
            trailing: TextButton(onPressed: app.clearSearches, child: const Text('Очистить'))),
        for (final query in searches)
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: Text(query),
            trailing: IconButton(
              tooltip: 'Удалить',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => app.removeSearch(query),
            ),
            onTap: () => _use(query),
          ),
      ],
    );
  }
}
