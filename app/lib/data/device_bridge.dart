/// Calls into MainActivity.kt.
library;

import 'package:flutter/services.dart';

import 'models.dart';

class DeviceBridge {
  static const _channel = MethodChannel('dotwave/device');

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null; // tests and unsupported platforms
    }
  }

  Future<bool> requestAudioPermission() async =>
      await _invoke<bool>('requestAudioPermission') ?? false;

  Future<bool> requestNotificationPermission() async =>
      await _invoke<bool>('requestNotificationPermission') ?? false;

  /// Returns the refresh rate now in use, or null if unknown.
  Future<double?> setHighRefreshRate(bool enabled) => _invoke<double>('setHighRefreshRate', enabled);

  Future<List<Track>> queryAudio() async {
    final rows = await _invoke<List<Object?>>('queryAudio') ?? const [];
    return [
      for (final row in rows.cast<Map<Object?, Object?>>())
        Track(
          id: '${row['id']}',
          source: SourceId.local,
          title: '${row['title'] ?? 'Без названия'}',
          artists: [
            if (row['artist'] != null && row['artist'] != '<unknown>') '${row['artist']}',
          ],
          album: row['album'] as String?,
          durationMs: (row['duration_ms'] as num?)?.toInt(),
          uri: row['uri'] as String?,
        ),
    ];
  }

  /// False when the user cancelled the system dialog.
  Future<bool> exportDocument(String name, String content) async =>
      await _invoke<bool>('exportDocument', {'name': name, 'content': content}) ?? false;

  Future<String?> importDocument() => _invoke<String>('importDocument');
}
