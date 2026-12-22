/// Persistence: a JSON file for the library, Android Keystore for tokens.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'library.dart';

abstract class LibraryStorage {
  Future<Library> load();
  Future<void> save(Library library);
}

class FileLibraryStorage implements LibraryStorage {
  FileLibraryStorage(this.file);

  final File file;
  Future<void> _queue = Future.value();

  @override
  Future<Library> load() async {
    try {
      if (!file.existsSync()) return Library();
      return Library.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      // Keep the unreadable file for manual recovery instead of overwriting it.
      if (file.existsSync()) await file.rename('${file.path}.broken');
      return Library();
    }
  }

  /// Writes are serialized and atomic (temp file + rename).
  @override
  Future<void> save(Library library) {
    final data = jsonEncode(library.toJson());
    return _queue = _queue.then((_) async {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(data, flush: true);
      await tmp.rename(file.path);
    }).catchError((_) {});
  }
}

class UserTokens {
  const UserTokens({this.yandex = '', this.spotify = '', this.soundcloud = '', this.proxyKey = ''});

  final String yandex;
  final String spotify;
  final String soundcloud;
  final String proxyKey;

  Map<String, String> get headers => {
        if (yandex.isNotEmpty) 'X-Yandex-Token': yandex,
        if (spotify.isNotEmpty) 'X-Spotify-Token': spotify,
        if (soundcloud.isNotEmpty) 'X-SoundCloud-Token': soundcloud,
        if (proxyKey.isNotEmpty) 'X-Proxy-Key': proxyKey,
      };
}

abstract class SecretStore {
  Future<UserTokens> load();
  Future<void> save(UserTokens tokens);
}

class SecureSecretStore implements SecretStore {
  static const _storage = FlutterSecureStorage();

  @override
  Future<UserTokens> load() async {
    try {
      final all = await _storage.readAll();
      return UserTokens(
        yandex: all['yandex'] ?? '',
        spotify: all['spotify'] ?? '',
        soundcloud: all['soundcloud'] ?? '',
        proxyKey: all['proxy_key'] ?? '',
      );
    } catch (_) {
      return const UserTokens();
    }
  }

  @override
  Future<void> save(UserTokens tokens) async {
    final values = {
      'yandex': tokens.yandex,
      'spotify': tokens.spotify,
      'soundcloud': tokens.soundcloud,
      'proxy_key': tokens.proxyKey,
    };
    for (final entry in values.entries) {
      if (entry.value.isEmpty) {
        await _storage.delete(key: entry.key);
      } else {
        await _storage.write(key: entry.key, value: entry.value);
      }
    }
  }
}
