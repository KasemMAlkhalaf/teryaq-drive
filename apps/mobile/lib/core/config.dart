import 'package:flutter/foundation.dart';

/// Where the app finds the Teryaq Drive API.
///
/// `--dart-define=API_URL=...` wins. Otherwise the Android emulator reaches
/// the host computer at 10.0.2.2, and web uses 127.0.0.1.
String apiBaseUrl() {
  const fromEnv = String.fromEnvironment('API_URL');
  if (fromEnv.isNotEmpty) return fromEnv;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8400/api';
  }
  return 'http://127.0.0.1:8400/api';
}

/// The public demo shows the demo accounts on the sign-in screen.
const demoBuild = bool.fromEnvironment('DEMO');

/// MapTiler key, given at build time (`--dart-define=MAPTILER_KEY=...`, never
/// committed). Without one the map falls back to plain OpenStreetMap tiles.
const mapTilerKey = String.fromEnvironment('MAPTILER_KEY');

const tilesUrl = mapTilerKey == ''
    ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
    : 'https://api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}@2x.png?key=$mapTilerKey';

const tilesAttribution = mapTilerKey == '' ? 'OpenStreetMap' : 'MapTiler · OpenStreetMap';
