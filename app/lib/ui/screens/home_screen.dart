import 'package:material_ui/material_ui.dart';

import '../../data/demo_catalog.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/track_tile.dart';
import 'collection_screen.dart';
import 'import_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.openTab});

  final ValueChanged<int> openTab;

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 5) return 'Доброй ночи';
    if (hour < 12) return 'Доброе утро';
    if (hour < 18) return 'Добрый день';
    return 'Добрый вечер';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final player = PlayerScope.read(context);
    final library = app.library;
    void push(Widget page) => Navigator.push(context, glassRoute(page));

    Widget shortcut(IconData icon, String title, VoidCallback onTap) => GlassCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
        );

    return CustomScrollView(
      key: const PageStorageKey('home'),
      slivers: [
        SliverSafeArea(
          bottom: false,
          sliver: SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            sliver: SliverToBoxAdapter(
              child: Text(_greeting,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid.count(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.7,
            children: [
              shortcut(Icons.favorite_rounded, 'Любимое',
                  () => push(const CollectionScreen.liked())),
              shortcut(Icons.history_rounded, 'История',
                  () => push(const CollectionScreen.history())),
              shortcut(Icons.smartphone_rounded, 'На устройстве',
                  () => push(const CollectionScreen.local())),
              shortcut(Icons.add_link_rounded, 'Импорт', () => push(const ImportScreen())),
            ],
          ),
        ),
        if (app.hub.demoMode)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            sliver: SliverToBoxAdapter(
              child: GlassCard(
                onTap: () => openTab(3),
                child: const Row(children: [
                  Icon(Icons.cloud_off_rounded, size: 30),
                  SizedBox(width: 14),
                  Expanded(
                    child: Text(
                        'Демо-режим. Укажите адрес прокси-сервера в настройках, чтобы искать '
                        'в Яндекс Музыке, Spotify и SoundCloud.'),
                  ),
                  Icon(Icons.chevron_right_rounded),
                ]),
              ),
            ),
          ),
        if (library.history.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Недавно слушали')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: library.history.length.clamp(0, 15),
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, i) {
                  final track = library.history[i];
                  return Pressable(
                    label: track.title,
                    onTap: () => player.playAll(List.of(library.history), start: i),
                    child: SizedBox(
                      width: 128,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        CoverArt.track(track, size: 128, radius: 18),
                        const SizedBox(height: 8),
                        Text(track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(track.artistLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Colors.white60)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        if (library.playlists.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Ваши плейлисты')),
          SliverList.builder(
            itemCount: library.playlists.length.clamp(0, 5),
            itemBuilder: (context, i) => PlaylistRow(library.playlists[i]),
          ),
        ],
        if (app.hub.demoMode) ...[
          SliverToBoxAdapter(
            child: SectionTitle(
              'Демо-каталог',
              trailing: TextButton.icon(
                onPressed: () => player.playAll(demoTracks, shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
                label: const Text('Вперемешку'),
              ),
            ),
          ),
          SliverFixedExtentList.builder(
            itemExtent: trackExtent,
            itemCount: demoTracks.length,
            itemBuilder: (context, i) => TrackTile(
              track: demoTracks[i],
              onTap: () => player.playAll(demoTracks, start: i),
            ),
          ),
        ],
        SliverPadding(padding: EdgeInsets.only(bottom: bottomInset(context))),
      ],
    );
  }
}
