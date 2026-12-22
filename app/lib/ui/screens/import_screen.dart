import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/url_router.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/import_task.dart';
import '../format.dart';
import '../widgets/common.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/track_tile.dart';

class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, this.initialUrl});

  final String? initialUrl;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  late final _url = TextEditingController(text: widget.initialUrl);
  late final ImportTask _task;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    _task = ImportTask(app.hub, hasYandexToken: app.tokens.yandex.isNotEmpty);
    if (widget.initialUrl != null && !app.hub.demoMode) _start();
  }

  @override
  void dispose() {
    _url.dispose();
    _task.dispose();
    super.dispose();
  }

  void _start() {
    final link = detectLink(_url.text);
    if (link == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _task.run(link.url);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) setState(() => _url.text = data!.text!.trim());
  }

  void _save() {
    final chosen = _task.chosen;
    AppScope.read(context).createPlaylist(_task.playlist!.title,
        tracks: chosen, sourceUrl: detectLink(_url.text)?.url);
    showMessage(context, 'Сохранено в медиатеку: ${tracksCount(chosen.length)}');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final demo = AppScope.of(context).hub.demoMode;
    final link = detectLink(_url.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Импорт плейлиста')),
      body: ListenableBuilder(
        listenable: _task,
        builder: (context, _) => CustomScrollView(slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.list(children: [
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    key: const Key('import-field'),
                    controller: _url,
                    keyboardType: TextInputType.url,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => demo ? null : _start(),
                    decoration: InputDecoration(
                      hintText: 'Ссылка Яндекс Музыки, Spotify или SoundCloud',
                      suffixIcon: IconButton(
                        tooltip: 'Вставить',
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: _paste,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: link != null
                        ? Row(key: ValueKey(link.url), children: [
                            SourceBadge(link.source, full: true),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text('Распознано: ${link.kind.label}',
                                  overflow: TextOverflow.ellipsis),
                            ),
                          ])
                        : Text(
                            _url.text.isEmpty
                                ? 'Источник определится автоматически'
                                : 'Ссылка не распознана',
                            key: ValueKey(_url.text.isEmpty),
                            style: const TextStyle(color: Colors.white60),
                          ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: link == null || demo || _task.busy ? null : _start,
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Импортировать'),
                  ),
                  if (demo)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text(
                        'Для импорта укажите адрес прокси-сервера в настройках.',
                        style: TextStyle(color: Colors.orangeAccent),
                      ),
                    ),
                ]),
              ),
              if (_task.busy) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: _task.progress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 8),
                Text(_task.stage == ImportStage.parsing
                    ? 'Читаем плейлист…'
                    : 'Подбираем источники: ${_task.matched} из ${_task.toMatch}'),
              ],
              if (_task.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_task.error!, style: const TextStyle(color: Colors.orangeAccent)),
                ),
              if (_task.playlist != null) ...[
                const SizedBox(height: 16),
                Text(_task.playlist!.title, style: Theme.of(context).textTheme.titleLarge),
                Row(children: [
                  Expanded(
                    child: Text(
                      'Выбрано ${_task.selected.length} из ${_task.tracks.length}'
                      '${_task.unavailable > 0 ? ' · без замены: ${_task.unavailable}' : ''}',
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ),
                  TextButton(
                    onPressed: _task.toggleAll,
                    child: Text(_task.selected.length == _task.tracks.length
                        ? 'Снять все'
                        : 'Выбрать все'),
                  ),
                ]),
                for (final ProviderWarning warning in _task.playlist!.warnings)
                  Text(warning.text, style: const TextStyle(color: Colors.amber, fontSize: 12.5)),
                const SizedBox(height: 6),
                FilledButton.tonalIcon(
                  onPressed: _task.busy || _task.selected.isEmpty ? null : _save,
                  icon: const Icon(Icons.playlist_add_check_rounded),
                  label: const Text('Сохранить в плейлист'),
                ),
              ],
            ]),
          ),
          SliverFixedExtentList.builder(
            itemExtent: trackExtent,
            itemCount: _task.tracks.length,
            itemBuilder: (context, i) => TrackTile(
              track: _task.tracks[i],
              onTap: () => _task.toggle(i),
              trailing: Checkbox(
                value: _task.selected.contains(i),
                onChanged: (_) => _task.toggle(i),
              ),
            ),
          ),
          SliverPadding(padding: EdgeInsets.only(bottom: bottomInset(context))),
        ]),
      ),
    );
  }
}
