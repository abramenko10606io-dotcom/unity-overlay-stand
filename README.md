# Dotwave

Музыкальный плеер для Android (Flutter) и прокси-сервер (FastAPI), который объединяет поиск и импорт из Яндекс Музыки, Spotify и SoundCloud.

Без сервера приложение работает в демо-режиме (8 встроенных синтезированных треков) и играет файлы с телефона.

## Возможности

- Параллельный поиск по источникам, склейка дублей, фильтры, вкладки «Треки / Плейлисты / Артисты», история запросов.
- Импорт по ссылке с подбором замены в других источниках, экспорт и импорт медиатеки в JSON.
- Очередь, shuffle, repeat, фоновое воспроизведение, управление из уведомления и с экрана блокировки.
- «Жидкое стекло»: размытие и преломление по краям (шейдер, нужен Impeller), настройка цвета, фона, плотности и скругления, обложка «карточка» или «винил», запрос высокой частоты экрана.

## Бэкенд

Локально (Python 3.11+):

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env          # все значения необязательны
uvicorn app.main:app --host 0.0.0.0 --port 8000 --env-file .env
```

Docker:

```bash
cd backend
docker compose up -d --build
```

Тесты: `pip install -r requirements-dev.txt && pytest`.

### Примеры запросов

```bash
curl 'http://localhost:8000/health?probe=true'
curl 'http://localhost:8000/search?q=daft%20punk&providers=yandex,spotify,soundcloud&limit=20'
curl -X POST http://localhost:8000/import/playlist \
  -H 'Content-Type: application/json' \
  -d '{"url":"https://soundcloud.com/USER/sets/PLAYLIST","resolve_fallbacks":true}'
curl http://localhost:8000/resolve/soundcloud/TRACK_ID
curl -H 'Range: bytes=0-1023' -D - -o /dev/null http://localhost:8000/stream/soundcloud/TRACK_ID
```

Токены можно передавать заголовками `X-Yandex-Token`, `X-Spotify-Token`, `X-SoundCloud-Token`:

```bash
curl -H "X-Yandex-Token: $YANDEX_TOKEN" 'http://localhost:8000/search?q=test&providers=yandex'
```

Если задан `PROXY_API_KEY`, добавляйте `-H "X-Proxy-Key: ..."`.

## Подключение телефона

1. Телефон и компьютер должны быть в одной Wi‑Fi сети.
2. Узнайте IP компьютера: `ip addr` (Linux), `ipconfig` (Windows), `ipconfig getifaddr en0` (macOS).
3. Разрешите входящие подключения на порт 8000 в файрволе.
4. В приложении: **Настройки → URL бэкенда** → `http://IP:8000` → **Проверить соединение** → **Сохранить**.

Для сервера в интернете (VPS) задайте `PROXY_API_KEY`, введите его в приложении и поставьте перед сервером HTTPS: по HTTP токены идут открытым текстом.

## Токены

Вводятся в **Настройки → Токены**, хранятся в защищённом хранилище Android.

| Источник | Что вводить | Без токена |
|---|---|---|
| Яндекс Музыка | OAuth-токен аккаунта (`y0_…`) | поиск и импорт, без воспроизведения |
| Spotify | `client_id:client_secret` из [Developer Dashboard](https://developer.spotify.com/dashboard) или access token | только импорт по ссылке |
| SoundCloud | OAuth-токен (необязательно) | работает с публичными треками |

Spotify не отдаёт аудиопоток: для его треков сервер ищет ту же запись в SoundCloud или Яндекс Музыке. Приватные плейлисты Spotify могут требовать access token пользователя.

Интерфейсы Яндекс Музыки и SoundCloud, которые использует прокси, неофициальные и могут измениться. Используйте свои аккаунты и соблюдайте условия сервисов.

## Сборка APK

Flutter 3.50.4, Java 21, Android SDK:

```bash
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
flutter build apk --debug --target-platform android-arm64
```

Результат: `app/build/app/outputs/flutter-apk/app-release.apk` и `app-debug.apk`.

Без `app/android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) release подписывается отладочным ключом. В CI этот ключ создаётся заново при каждом запуске, поэтому перед установкой другой сборки старую нужно удалить (сначала экспортируйте медиатеку).

Готовые APK: **Actions → build → последний запуск → Artifacts** (`dotwave-release-arm64`, `dotwave-debug-arm64`).

## CI

`.github/workflows/build.yml` запускает тесты и Docker-проверку бэкенда, `analyze`, тесты и сборку APK, затем smoke-тест на эмуляторе. Эмулятор рисует программно и не тянет размытие, поэтому для него эффекты отключены (`--dart-define=DOTWAVE_FLAT=true`); релизный APK собирается с эффектами.
