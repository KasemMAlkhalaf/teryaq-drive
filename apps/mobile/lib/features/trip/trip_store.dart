import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/location.dart';

/// The open rental (reserved or driving) and an unpaid trip, kept fresh.
/// While driving it also sends the phone's position, which moves the car.
class TripStore extends ChangeNotifier {
  TripStore(this.api);

  final Api api;
  Map<String, dynamic>? rental;
  Map<String, dynamic>? unpaid;
  bool loaded = false;
  Timer? _poll;

  /// The last position the phone reported while driving.
  LatLng? lastPosition;
  StreamSubscription<LatLng>? _gps;

  String? get status => rental?['status'] as String?;
  bool get isActive => status == 'active';

  void start() {
    refresh();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => refresh());
  }

  Future<void> refresh() async {
    try {
      final d = await api.get('rentals/current') as Map<String, dynamic>;
      _set(d['rental'] as Map<String, dynamic>?, d['unpaid'] as Map<String, dynamic>?);
    } catch (_) {
      // Keep what we had; the next poll tries again.
    }
  }

  void _set(Map<String, dynamic>? r, Map<String, dynamic>? u) {
    rental = r;
    unpaid = u;
    loaded = true;
    _followGps();
    notifyListeners();
  }

  /// After an action the server returns the rental: use it at once.
  void apply(Map<String, dynamic> r) {
    final open = r['status'] == 'reserved' || r['status'] == 'active';
    final owes = r['payment']?['status'] == 'pending';
    _set(open ? r : null, owes ? r : (unpaid?['id'] == r['id'] ? null : unpaid));
  }

  void _followGps() {
    if (isActive && _gps == null) {
      _gps = positionStream().listen(_send, onError: (_) {});
    } else if (!isActive && _gps != null) {
      _gps!.cancel();
      _gps = null;
      lastPosition = null;
    }
  }

  Future<void> _send(LatLng p) async {
    lastPosition = p;
    final id = rental?['id'];
    if (id == null || !isActive) return;
    try {
      final t = await api.post('rentals/$id/telemetry', {'lat': p.latitude, 'lng': p.longitude}) as Map<String, dynamic>;
      final car = Map<String, dynamic>.from(rental!['car'] as Map)
        ..['lat'] = p.latitude
        ..['lng'] = p.longitude
        ..['level'] = t['level']
        ..['range_km'] = t['range_km'];
      rental = {...rental!, 'car': car, 'distance_km': t['distance_km'], 'bill': t['bill']};
      notifyListeners();
    } catch (_) {}
  }

  void stop() {
    _poll?.cancel();
    _gps?.cancel();
    _gps = null;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// `TripScope.of(context)` from anywhere below the home screen.
class TripScope extends InheritedNotifier<TripStore> {
  const TripScope({super.key, required TripStore store, required super.child}) : super(notifier: store);

  static TripStore of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<TripScope>()!.notifier!;

  static TripStore read(BuildContext context) => context.getInheritedWidgetOfExactType<TripScope>()!.notifier!;
}
