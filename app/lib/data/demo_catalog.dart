/// Built-in demo music (synthesized by scripts/generate_demo_assets.py).
library;

import 'models.dart';

Track _demo(String file, String title, String artist, String album) => Track(
      id: file,
      source: SourceId.demo,
      title: title,
      artists: [artist],
      album: album,
      durationMs: 42000,
      uri: 'assets/demo/$file.mp3',
    );

final demoTracks = <Track>[
  _demo('neon_tide', 'Neon Tide', 'Lumen Field', 'Coastlines'),
  _demo('glass_rain', 'Glass Rain', 'Mira Vale', 'Still Water'),
  _demo('aurora_drive', 'Aurora Drive', 'Lumen Field', 'Coastlines'),
  _demo('paper_planes', 'Paper Planes', 'Orchard Kids', 'Homemade Skies'),
  _demo('violet_hour', 'Violet Hour', 'Mira Vale', 'Still Water'),
  _demo('copper_sky', 'Copper Sky', 'North Relay', 'Signals'),
  _demo('night_ferry', 'Night Ferry', 'North Relay', 'Signals'),
  _demo('first_light', 'First Light', 'Orchard Kids', 'Homemade Skies'),
];
