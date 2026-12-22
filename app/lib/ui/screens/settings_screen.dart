import 'package:material_ui/material_ui.dart';

import '../../core/app_settings.dart';
import '../../data/models.dart';
import '../../data/storage.dart';
import '../../providers/proxy_api_provider.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/liquid_glass.dart';
import 'library_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url, _key, _yandex, _spotify, _soundcloud;
  HealthReport? _health;
  String? _healthError;
  bool _checking = false;
  bool _reveal = false;
  double? _hz;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    _url = TextEditingController(text: app.settings.backendUrl);
    _key = TextEditingController(text: app.tokens.proxyKey);
    _yandex = TextEditingController(text: app.tokens.yandex);
    _spotify = TextEditingController(text: app.tokens.spotify);
    _soundcloud = TextEditingController(text: app.tokens.soundcloud);
    app.bridge.setHighRefreshRate(app.settings.highRefresh).then((hz) {
      if (mounted) setState(() => _hz = hz);
    });
  }

  @override
  void dispose() {
    for (final c in [_url, _key, _yandex, _spotify, _soundcloud]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Persists the server address and every token field.
  Future<void> _apply() async {
    final app = AppScope.read(context);
    final url = AppSettings.cleanUrl(_url.text);
    _url.text = url;
    app.updateSettings(app.settings.copyWith(backendUrl: url));
    await app.saveTokens(UserTokens(
      yandex: _yandex.text.trim(),
      spotify: _spotify.text.trim(),
      soundcloud: _soundcloud.text.trim(),
      proxyKey: _key.text.trim(),
    ));
  }

  Future<void> _check() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final app = AppScope.read(context);
    setState(() {
      _checking = true;
      _health = null;
      _healthError = null;
    });
    try {
      await _apply();
      _health = await app.hub.proxy.health();
    } catch (e) {
      _healthError = '$e';
    }
    if (mounted) setState(() => _checking = false);
  }

  Widget _section(String title, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GlassCard(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ],
      );

  Widget _secret(TextEditingController controller, String label, String hint) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          obscureText: !_reveal,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) =>
      Row(children: [
        SizedBox(width: 108, child: Text(label)),
        Expanded(child: Slider(value: value, min: min, max: max, onChanged: onChanged)),
      ]);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.settings;
    final update = app.updateSettings;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        key: const PageStorageKey('settings'),
        padding: EdgeInsets.only(bottom: bottomInset(context)),
        children: [
          _section('Прокси-сервер', [
            TextField(
              key: const Key('backend-url'),
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onSubmitted: (_) => _apply(),
              decoration: const InputDecoration(
                  labelText: 'URL бэкенда', hintText: 'http://192.168.1.10:8000'),
            ),
            const SizedBox(height: 10),
            _secret(_key, 'Ключ доступа (если задан PROXY_API_KEY)', ''),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.spaceBetween, children: [
              FilledButton.icon(
                onPressed: _checking ? null : _check,
                icon: _checking
                    ? const SizedBox.square(
                        dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.wifi_tethering_rounded),
                label: const Text('Проверить соединение'),
              ),
              OutlinedButton(
                onPressed: () async {
                  await _apply();
                  if (context.mounted) showMessage(context, 'Сохранено');
                },
                child: const Text('Сохранить'),
              ),
            ]),
            if (_healthError != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_healthError!, style: const TextStyle(color: Colors.orangeAccent)),
              ),
            if (_health != null) ...[
              const SizedBox(height: 10),
              Text('Сервер доступен · версия ${_health!.version}',
                  style: const TextStyle(color: Colors.greenAccent)),
              for (final e in _health!.sources.entries)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    e.value.available ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                    color: e.value.available ? Colors.greenAccent : Colors.orangeAccent,
                  ),
                  title: Text(SourceId.parse(e.key)?.label ?? e.key),
                  subtitle: Text(e.value.detail),
                ),
            ],
          ]),
          _section('Источники', [
            for (final source in const [
              SourceId.yandex,
              SourceId.spotify,
              SourceId.soundcloud,
              SourceId.local,
            ])
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(source.label),
                secondary: SourceBadge(source),
                value: s.sources.contains(source),
                onChanged: (on) => update(s.copyWith(
                    sources: on ? {...s.sources, source} : s.sources.difference({source}))),
              ),
          ]),
          _section('Токены', [
            const Text(
              'Хранятся в защищённом хранилище Android и передаются только вашему прокси.',
              style: TextStyle(color: Colors.white60, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            _secret(_yandex, 'Яндекс Музыка (OAuth-токен)', 'y0_…'),
            _secret(_spotify, 'Spotify', 'client_id:client_secret или access token'),
            _secret(_soundcloud, 'SoundCloud (OAuth, необязательно)', '2-…'),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.spaceBetween, children: [
              TextButton.icon(
                onPressed: () => setState(() => _reveal = !_reveal),
                icon: Icon(_reveal ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                label: Text(_reveal ? 'Скрыть' : 'Показать'),
              ),
              FilledButton.tonal(
                onPressed: () async {
                  await _apply();
                  if (context.mounted) showMessage(context, 'Токены сохранены');
                },
                child: const Text('Сохранить токены'),
              ),
            ]),
          ]),
          _section('Оформление', [
            const Text('Акцентный цвет'),
            const SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final color in accentChoices)
                Pressable(
                  label: 'Цвет',
                  onTap: () => update(s.copyWith(accent: color, adaptiveAccent: false)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Color(color),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: s.accent == color && !s.adaptiveAccent
                            ? Colors.white
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Цвет по обложке трека'),
              value: s.adaptiveAccent,
              onChanged: (v) => update(s.copyWith(adaptiveAccent: v)),
            ),
            const Text('Фон'),
            const SizedBox(height: 8),
            SegmentedButton<BackdropStyle>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: BackdropStyle.aurora, label: Text('Аврора')),
                ButtonSegment(value: BackdropStyle.gradient, label: Text('Градиент')),
                ButtonSegment(value: BackdropStyle.black, label: Text('AMOLED')),
              ],
              selected: {s.backdrop},
              onSelectionChanged: (v) => update(s.copyWith(backdrop: v.first)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Движение фона'),
              value: s.animateBackdrop,
              onChanged: s.backdrop == BackdropStyle.aurora
                  ? (v) => update(s.copyWith(animateBackdrop: v))
                  : null,
            ),
            const Text('Жидкое стекло'),
            _slider('Размытие', s.blur, 0, 40, (v) => update(s.copyWith(blur: v))),
            _slider('Плотность', s.tint, 0, 0.35, (v) => update(s.copyWith(tint: v))),
            _slider('Скругление', s.radius, 8, 36, (v) => update(s.copyWith(radius: v))),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Преломление по краям'),
              subtitle: GlassShader.supported
                  ? null
                  : const Text('Недоступно на этом устройстве (нужен Impeller)'),
              value: s.refraction && GlassShader.supported,
              onChanged:
                  GlassShader.supported ? (v) => update(s.copyWith(refraction: v)) : null,
            ),
            const Text('Стиль обложки в плеере'),
            const SizedBox(height: 8),
            SegmentedButton<PlayerStyle>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: PlayerStyle.card, label: Text('Карточка')),
                ButtonSegment(value: PlayerStyle.vinyl, label: Text('Винил')),
              ],
              selected: {s.playerStyle},
              onSelectionChanged: (v) => update(s.copyWith(playerStyle: v.first)),
            ),
          ]),
          _section('Плавность', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Высокая частота экрана'),
              subtitle: Text(_hz == null
                  ? '90 / 120 / 144 Гц, если поддерживает дисплей'
                  : 'Сейчас запрошено ${_hz!.round()} Гц'),
              value: s.highRefresh,
              onChanged: (v) async {
                update(s.copyWith(highRefresh: v));
                final hz = await app.bridge.setHighRefreshRate(v);
                if (mounted) setState(() => _hz = hz);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Меньше движения'),
              subtitle: const Text('Отключает фоновую анимацию и вращение'),
              value: s.reduceMotion,
              onChanged: (v) => update(s.copyWith(reduceMotion: v)),
            ),
          ]),
          _section('Данные', [
            OutlinedButton.icon(
              onPressed: () => exportLibrary(context),
              icon: const Icon(Icons.upload_rounded),
              label: const Text('Экспорт медиатеки в JSON'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => importLibrary(context),
              icon: const Icon(Icons.download_rounded),
              label: const Text('Импорт медиатеки из JSON'),
            ),
          ]),
        ],
      ),
    );
  }
}
