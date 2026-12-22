import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import '../widgets/liquid_glass.dart';
import 'collection_screen.dart';
import 'import_screen.dart';

Future<void> exportLibrary(BuildContext context) async {
  final app = AppScope.read(context);
  try {
    if (await app.bridge.exportDocument('dotwave-library.json', app.exportJson()) &&
        context.mounted) {
      showMessage(context, 'Медиатека сохранена');
    }
  } catch (e) {
    if (context.mounted) showMessage(context, 'Не удалось сохранить файл: $e');
  }
}

Future<void> importLibrary(BuildContext context) async {
  final app = AppScope.read(context);
  try {
    final text = await app.bridge.importDocument();
    if (text == null) return;
    app.importJson(text);
    if (context.mounted) showMessage(context, 'Медиатека импортирована');
  } on FormatException {
    if (context.mounted) showMessage(context, 'Это не файл медиатеки Dotwave');
  } catch (e) {
    if (context.mounted) showMessage(context, 'Не удалось прочитать файл: $e');
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final library = app.library;
    void push(Widget page) => Navigator.push(context, glassRoute(page));

    Widget entry(IconData icon, String title, String subtitle, Widget page) => ListTile(
          leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => push(page),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Медиатека'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Экспорт и импорт',
            icon: const Icon(Icons.import_export_rounded),
            onSelected: (v) => v == 'export' ? exportLibrary(context) : importLibrary(context),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'export', child: Text('Экспорт в JSON')),
              PopupMenuItem(value: 'import', child: Text('Импорт из JSON')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: bottomInset(context)),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                entry(Icons.favorite_rounded, 'Любимое', tracksCount(library.likes.length),
                    const CollectionScreen.liked()),
                entry(Icons.history_rounded, 'История', tracksCount(library.history.length),
                    const CollectionScreen.history()),
                entry(
                    Icons.smartphone_rounded,
                    'На устройстве',
                    app.hub.local.scanned
                        ? tracksCount(app.hub.local.cached.length)
                        : 'MP3 и FLAC с телефона',
                    const CollectionScreen.local()),
                entry(Icons.add_link_rounded, 'Импорт по ссылке', 'Яндекс, Spotify, SoundCloud',
                    const ImportScreen()),
              ]),
            ),
          ),
          SectionTitle(
            'Плейлисты',
            trailing: IconButton.filledTonal(
              tooltip: 'Создать плейлист',
              icon: const Icon(Icons.add_rounded),
              onPressed: () async {
                final name = await askText(context, 'Название плейлиста');
                if (name != null) app.createPlaylist(name);
              },
            ),
          ),
          if (library.playlists.isEmpty)
            const EmptyState(
              icon: Icons.queue_music_rounded,
              title: 'Плейлистов пока нет',
              hint: 'Создайте свой или импортируйте по ссылке',
            )
          else
            for (final playlist in library.playlists) PlaylistRow(playlist),
        ],
      ),
    );
  }
}
