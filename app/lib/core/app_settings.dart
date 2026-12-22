/// User preferences. Tokens are not here: they live in secure storage.
library;

import '../data/models.dart';

enum BackdropStyle { aurora, gradient, black }

enum PlayerStyle { card, vinyl }

class AppSettings {
  const AppSettings({
    this.backendUrl = '',
    this.sources = const {SourceId.yandex, SourceId.spotify, SourceId.soundcloud, SourceId.local},
    this.accent = 0xFF8B6CFF,
    this.adaptiveAccent = false,
    this.backdrop = BackdropStyle.aurora,
    this.animateBackdrop = true,
    this.blur = 18,
    this.tint = 0.10,
    this.refraction = true,
    this.radius = 26,
    this.highRefresh = true,
    this.reduceMotion = false,
    this.playerStyle = PlayerStyle.card,
  });

  final String backendUrl;
  final Set<SourceId> sources;
  final int accent;
  final bool adaptiveAccent;
  final BackdropStyle backdrop;
  final bool animateBackdrop;
  final double blur;
  final double tint;
  final bool refraction;
  final double radius;
  final bool highRefresh;
  final bool reduceMotion;
  final PlayerStyle playerStyle;

  bool get hasBackend => backendUrl.isNotEmpty;

  /// Accepts "192.168.1.10:8000" as well as full URLs.
  static String cleanUrl(String input) {
    var url = input.trim();
    if (url.isEmpty) return '';
    if (!url.contains('://')) url = 'http://$url';
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  AppSettings copyWith({
    String? backendUrl,
    Set<SourceId>? sources,
    int? accent,
    bool? adaptiveAccent,
    BackdropStyle? backdrop,
    bool? animateBackdrop,
    double? blur,
    double? tint,
    bool? refraction,
    double? radius,
    bool? highRefresh,
    bool? reduceMotion,
    PlayerStyle? playerStyle,
  }) =>
      AppSettings(
        backendUrl: backendUrl ?? this.backendUrl,
        sources: sources ?? this.sources,
        accent: accent ?? this.accent,
        adaptiveAccent: adaptiveAccent ?? this.adaptiveAccent,
        backdrop: backdrop ?? this.backdrop,
        animateBackdrop: animateBackdrop ?? this.animateBackdrop,
        blur: blur ?? this.blur,
        tint: tint ?? this.tint,
        refraction: refraction ?? this.refraction,
        radius: radius ?? this.radius,
        highRefresh: highRefresh ?? this.highRefresh,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        playerStyle: playerStyle ?? this.playerStyle,
      );

  Map<String, Object?> toJson() => {
        'backend_url': backendUrl,
        'sources': [for (final s in sources) s.name],
        'accent': accent,
        'adaptive_accent': adaptiveAccent,
        'backdrop': backdrop.name,
        'animate_backdrop': animateBackdrop,
        'blur': blur,
        'tint': tint,
        'refraction': refraction,
        'radius': radius,
        'high_refresh': highRefresh,
        'reduce_motion': reduceMotion,
        'player_style': playerStyle.name,
      };

  static AppSettings fromJson(Object? json) {
    const d = AppSettings();
    if (json is! Map) return d;
    double number(String key, double fallback, double min, double max) =>
        ((json[key] as num?)?.toDouble() ?? fallback).clamp(min, max);
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    return AppSettings(
      backendUrl: json['backend_url'] as String? ?? '',
      sources: json['sources'] is List
          ? {for (final s in json['sources'] as List) ?SourceId.parse(s)}
          : d.sources,
      accent: (json['accent'] as num?)?.toInt() ?? d.accent,
      adaptiveAccent: flag('adaptive_accent', d.adaptiveAccent),
      backdrop: BackdropStyle.values.asNameMap()[json['backdrop']] ?? d.backdrop,
      animateBackdrop: flag('animate_backdrop', d.animateBackdrop),
      blur: number('blur', d.blur, 0, 40),
      tint: number('tint', d.tint, 0, 0.35),
      refraction: flag('refraction', d.refraction),
      radius: number('radius', d.radius, 8, 36),
      highRefresh: flag('high_refresh', d.highRefresh),
      reduceMotion: flag('reduce_motion', d.reduceMotion),
      playerStyle: PlayerStyle.values.asNameMap()[json['player_style']] ?? d.playerStyle,
    );
  }
}
