/// Network artwork with a generated fallback that is unique per track.
library;

import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/models.dart';

/// Stable across launches (FNV-1a).
int artSeed(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}

Color artColor(String seed) =>
    HSLColor.fromAHSL(1, (artSeed(seed) % 360).toDouble(), 0.75, 0.66).toColor();

class CoverArt extends StatelessWidget {
  const CoverArt({super.key, required this.seed, this.url, this.size, this.radius = 12});

  CoverArt.track(Track track, {super.key, this.size, this.radius = 12})
      : seed = track.album ?? track.key,
        url = track.coverUrl;

  final String seed;
  final String? url;
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final placeholder = CustomPaint(painter: GeneratedArtPainter(seed), size: Size.infinite);
    Widget child = placeholder;
    if (url != null && url!.startsWith('http')) {
      // Decode at display size: full-size covers would stutter scrolling.
      final cache = ((size ?? 360) * MediaQuery.devicePixelRatioOf(context)).round();
      child = Image.network(
        url!,
        fit: BoxFit.cover,
        cacheWidth: cache,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: (_, image, frame, sync) => sync
            ? image
            : Stack(fit: StackFit.expand, children: [
                placeholder,
                AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 250),
                  child: image,
                ),
              ]),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: child),
    );
  }
}

class GeneratedArtPainter extends CustomPainter {
  const GeneratedArtPainter(this.seed);

  final String seed;

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(artSeed(seed));
    final hue = random.nextDouble() * 360;
    Color tone(double shift, double light) =>
        HSLColor.fromAHSL(1, (hue + shift) % 360, 0.72, light).toColor();
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
            rect.topLeft, rect.bottomRight, [tone(0, 0.52), tone(70, 0.18)]),
    );
    for (var i = 0; i < 3; i++) {
      final center =
          Offset(random.nextDouble() * size.width, random.nextDouble() * size.height);
      final radius = size.width * (0.3 + random.nextDouble() * 0.45);
      final color = tone(-60 + i * 75, 0.62);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
              center, radius, [color.withValues(alpha: 0.85), color.withValues(alpha: 0)]),
      );
    }
    final ring = Offset(size.width * (0.3 + random.nextDouble() * 0.4),
        size.height * (0.3 + random.nextDouble() * 0.4));
    for (var i = 1; i <= 4; i++) {
      canvas.drawCircle(
        ring,
        size.width * 0.11 * i,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(0.8, size.width * 0.006)
          ..color = Colors.white.withValues(alpha: 0.28 - i * 0.05),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GeneratedArtPainter old) => old.seed != seed;
}

/// Artwork URI for the system notification and the lock screen.
Future<Uri?> notificationArt(Track track) async {
  final url = track.coverUrl;
  if (url != null && url.startsWith('http')) return Uri.parse(url);
  try {
    final seed = track.album ?? track.key;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/art_${artSeed(seed)}.png');
    if (!file.existsSync()) {
      final recorder = ui.PictureRecorder();
      GeneratedArtPainter(seed).paint(Canvas(recorder), const Size.square(512));
      final picture = recorder.endRecording();
      final image = await picture.toImage(512, 512);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      image.dispose();
      await file.writeAsBytes(png!.buffer.asUint8List());
    }
    return file.uri;
  } catch (_) {
    return null;
  }
}
