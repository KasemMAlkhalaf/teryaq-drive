import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Central Damascus, used when the phone can't give a position.
const damascus = LatLng(33.5131, 36.2766);

/// The phone's position, or null if location is off or refused.
Future<LatLng?> myPosition({Duration timeout = const Duration(seconds: 10)}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeout),
    );
    return LatLng(pos.latitude, pos.longitude);
  } catch (_) {
    return null;
  }
}

/// Positions while driving (every ~15 m).
Stream<LatLng> positionStream() => Geolocator.getPositionStream(
  locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 15),
).map((p) => LatLng(p.latitude, p.longitude));
