import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/location.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/brand.dart';
import '../../widgets/car_widgets.dart';
import '../../widgets/common.dart';
import '../account/account_screen.dart';
import '../account/license_screen.dart';
import '../trip/history_screen.dart';
import '../trip/trip_screen.dart';
import '../trip/trip_store.dart';

/// The map with every free car. Tap one to see it and reserve it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _map = MapController();
  List<Map<String, dynamic>> _cars = [];
  List<Map<String, dynamic>> _tariffs = [];
  Map<String, dynamic>? _selected;
  LatLng? _me;
  String _filter = 'all';
  Timer? _timer;
  bool _loading = true, _reserving = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      TripScope.read(context).start();
      _locate(move: true);
    });
    _load();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _locate({bool move = false}) async {
    final p = await myPosition();
    if (!mounted) return;
    if (p == null) {
      if (!move) toast(context, 'ما قدرنا نعرف موقعك. شغّل الموقع واسمح للتطبيق فيه.');
      return;
    }
    setState(() => _me = p);
    _map.move(p, 15);
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await SessionScope.read(context).api.get('cars', {
        if (_me != null) 'lat': _me!.latitude,
        if (_me != null) 'lng': _me!.longitude,
      }) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _cars = (d['cars'] as List).cast<Map<String, dynamic>>();
        _tariffs = (d['tariffs'] as List).cast<Map<String, dynamic>>();
        _loading = false;
        _error = null;
        if (_selected != null) {
          _selected = _cars.where((c) => c['id'] == _selected!['id']).firstOrNull;
        }
      });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  List<Map<String, dynamic>> get _visible => _cars.where((c) {
    if (_filter == 'all') return true;
    if (_filter == 'electric') return c['energy'] == 'electric';
    return '${c['tariff']['id']}' == _filter;
  }).toList();

  Future<void> _reserve(Map<String, dynamic> car) async {
    final s = SessionScope.read(context);
    if (!s.canDrive) {
      final go = await confirm(context, 'لازم رخصة قيادة',
          body: s.license['status'] == 'pending'
              ? 'رخصتك عم تنراجع. رح نبلّغك لما تنقبل.'
              : 'قبل أول رحلة، صوّر رخصة القيادة ليراجعها فريق ترياق.',
          ok: s.license['status'] == 'pending' ? 'شوفها' : 'ارفع الرخصة');
      if (go && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const LicenseScreen()));
      return;
    }
    final store = TripScope.read(context);
    setState(() => _reserving = true);
    try {
      final r = await s.api.post('rentals', {'car': car['id']}) as Map<String, dynamic>;
      store.apply(r);
      if (!mounted) return;
      setState(() => _selected = null);
      Navigator.push(context, MaterialPageRoute(builder: (_) => const TripScreen()));
    } catch (e) {
      if (mounted) toastError(context, e);
      _load();
    }
    if (mounted) setState(() => _reserving = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = TripScope.of(context);
    final open = store.rental;
    final myCar = open?['car'] as Map<String, dynamic>?;
    final cars = open == null ? _visible : <Map<String, dynamic>>[];
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: damascus,
              initialZoom: 14,
              minZoom: 10,
              maxZoom: 19,
              onTap: (_, _) => setState(() => _selected = null),
            ),
            children: [
              TileLayer(urlTemplate: tilesUrl, userAgentPackageName: 'org.kasemalkhalaf.teryaq.drive'),
              if (myCar != null && _me != null && open?['status'] == 'reserved')
                PolylineLayer(polylines: [
                  Polyline(
                    points: [_me!, LatLng((myCar['lat'] as num).toDouble(), (myCar['lng'] as num).toDouble())],
                    color: BrandColors.drive,
                    strokeWidth: 4,
                    pattern: StrokePattern.dashed(segments: const [10, 8]),
                  ),
                ]),
              MarkerLayer(markers: [
                for (final c in cars)
                  Marker(
                    point: LatLng((c['lat'] as num).toDouble(), (c['lng'] as num).toDouble()),
                    width: 54,
                    height: 54,
                    child: GestureDetector(
                      onTap: () => setState(() => _selected = c),
                      child: Center(child: CarPin(car: c, selected: _selected?['id'] == c['id'])),
                    ),
                  ),
                if (myCar != null)
                  Marker(
                    point: LatLng((myCar['lat'] as num).toDouble(), (myCar['lng'] as num).toDouble()),
                    width: 54,
                    height: 54,
                    child: Center(child: CarPin(car: myCar, mine: true)),
                  ),
                if (_me != null)
                  Marker(point: _me!, width: 24, height: 24, child: const _MeDot()),
              ]),
              SimpleAttributionLayer(alignment: Alignment.bottomLeft, builder: (_) => const Text(tilesAttribution, style: TextStyle(fontSize: 11))),
            ],
          ),
          SafeArea(
            child: Column(
              children: [
                _TopBar(
                  onAccount: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountScreen())),
                  onHistory: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
                ),
                if (open == null && _tariffs.isNotEmpty) _Filters(tariffs: _tariffs, value: _filter, onChanged: (v) => setState(() {
                  _filter = v;
                  _selected = null;
                })),
              ],
            ),
          ),
          PositionedDirectional(
            end: 16,
            bottom: _bottomHeight(open, store) + 16,
            child: FloatingActionButton.small(
              heroTag: 'me',
              backgroundColor: Colors.white,
              foregroundColor: BrandColors.driving,
              tooltip: 'موقعي',
              onPressed: () => _locate(),
              child: const Icon(Icons.my_location_rounded),
            ),
          ),
          Align(alignment: Alignment.bottomCenter, child: SafeArea(child: _bottom(open, store))),
        ],
      ),
    );
  }

  double _bottomHeight(Map<String, dynamic>? open, TripStore store) {
    if (open != null || store.unpaid != null) return 110;
    if (_selected != null) return 300;
    return 90;
  }

  Widget _bottom(Map<String, dynamic>? open, TripStore store) {
    if (open != null) {
      return _OpenTripBanner(rental: open, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TripScreen())));
    }
    if (store.unpaid != null) {
      return _UnpaidBanner(rental: store.unpaid!, onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => ReceiptScreen(rentalId: store.unpaid!['id'] as int))));
    }
    if (_selected != null) {
      return _CarCard(car: _selected!, busy: _reserving, onReserve: () => _reserve(_selected!));
    }
    return _Hint(
      loading: _loading,
      error: _error,
      count: _visible.length,
      nearest: _me == null || _visible.isEmpty ? null : _visible.first,
      onRetry: _load,
      onNearest: () {
        final c = _visible.first;
        setState(() => _selected = c);
        _map.move(LatLng((c['lat'] as num).toDouble(), (c['lng'] as num).toDouble()), 16);
      },
    );
  }
}

class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: BrandColors.driving,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(color: Color(0x551E6FD9), blurRadius: 10, spreadRadius: 4)],
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onAccount, required this.onHistory});

  final VoidCallback onAccount, onHistory;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: Material(
      elevation: 3,
      shadowColor: const Color(0x33000000),
      borderRadius: BorderRadius.circular(18),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const BrandMark(size: 30),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('ترياق درايف', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            IconButton(tooltip: 'رحلاتي', onPressed: onHistory, icon: const Icon(Icons.receipt_long_rounded)),
            IconButton(tooltip: 'حسابي', onPressed: onAccount, icon: const Icon(Icons.person_rounded)),
          ],
        ),
      ),
    ),
  );
}

class _Filters extends StatelessWidget {
  const _Filters({required this.tariffs, required this.value, required this.onChanged});

  final List<Map<String, dynamic>> tariffs;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String)>[
      ('all', 'الكل'),
      ('electric', 'كهربا ⚡'),
      for (final t in tariffs.where((t) => t['name'] != 'كهربائي')) ('${t['id']}', '${t['name']}'),
    ];
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        children: [
          for (final (k, label) in items)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                label: Text(label),
                selected: value == k,
                onSelected: (_) => onChanged(k),
                selectedColor: BrandColors.driveBg,
                backgroundColor: Colors.white,
                labelStyle: TextStyle(fontWeight: FontWeight.w700, color: value == k ? BrandColors.drive : BrandColors.text),
                side: BorderSide(color: value == k ? BrandColors.drive : BrandColors.border),
                showCheckmark: false,
              ),
            ),
        ],
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: const BoxConstraints(maxWidth: 560),
    margin: const EdgeInsets.all(12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
    ),
    child: child,
  );
}

class _CarCard extends StatelessWidget {
  const _CarCard({required this.car, required this.busy, required this.onReserve});

  final Map<String, dynamic> car;
  final bool busy;
  final VoidCallback onReserve;

  @override
  Widget build(BuildContext context) {
    final tariff = car['tariff'] as Map<String, dynamic>;
    final d = car['distance_m'] as num?;
    return _Sheet(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CarTitle(car: car, trailing: Pill('${tariff['name']}', color: BrandColors.drive, background: BrandColors.driveBg)),
          const SizedBox(height: 12),
          Row(
            children: [
              LevelBar(car: car),
              const Spacer(),
              if (d != null) Text('${distance(d)} · ${walkMinutes(d)}', style: const TextStyle(color: BrandColors.textMuted, fontSize: 12.5)),
            ],
          ),
          if ((car['address'] as String?)?.isNotEmpty ?? false) ...[
            const SizedBox(height: 4),
            InfoRow(Icons.place_outlined, 'صافة بـ ${car['address']}'),
          ],
          const SizedBox(height: 10),
          PriceRow(prices: tariff),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: BrandColors.drive),
            onPressed: busy ? null : onReserve,
            icon: busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Icon(Icons.lock_clock_rounded),
            label: Text('احجزها · ${tariff['free_reserve_minutes']} دقيقة ببلاش'),
          ),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.loading, required this.error, required this.count, required this.nearest, required this.onRetry, required this.onNearest});

  final bool loading;
  final Object? error;
  final int count;
  final Map<String, dynamic>? nearest;
  final VoidCallback onRetry, onNearest;

  @override
  Widget build(BuildContext context) => _Sheet(
    child: Row(
      children: [
        const IconTile(Icons.directions_car_filled_rounded, color: BrandColors.drive, background: BrandColors.driveBg),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            loading
                ? 'عم نجيب السيارات…'
                : error != null
                    ? 'ما قدرنا نجيب السيارات.'
                    : count == 0
                        ? 'ما في سيارات متاحة هون هلق.'
                        : '$count سيارة متاحة. اختار وحدة عالخريطة.',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        if (error != null)
          TextButton(onPressed: onRetry, child: const Text('جرّب كمان'))
        else if (nearest != null)
          TextButton(onPressed: onNearest, child: Text('الأقرب · ${distance(nearest!['distance_m'] as num?)}')),
      ],
    ),
  );
}

class _OpenTripBanner extends StatelessWidget {
  const _OpenTripBanner({required this.rental, required this.onTap});

  final Map<String, dynamic> rental;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = rental['status'] == 'active';
    final car = rental['car'] as Map<String, dynamic>;
    return GestureDetector(
      onTap: onTap,
      child: _Sheet(
        child: Row(
          children: [
            IconTile(active ? Icons.speed_rounded : Icons.lock_clock_rounded,
                color: Colors.white, background: active ? BrandColors.driving : BrandColors.drive),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(active ? 'رحلتك شغّالة' : 'سيارتك محجوزة', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  Text('${car['make']} ${car['model']} · ${car['plate']}', style: const TextStyle(color: BrandColors.textMuted)),
                ],
              ),
            ),
            Text(money(rental['bill']['total'] as num?), style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: tabular)),
            const Icon(Icons.chevron_left_rounded),
          ],
        ),
      ),
    );
  }
}

class _UnpaidBanner extends StatelessWidget {
  const _UnpaidBanner({required this.rental, required this.onTap});

  final Map<String, dynamic> rental;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: _Sheet(
      child: Row(
        children: [
          const IconTile(Icons.account_balance_wallet_rounded, color: BrandColors.warning, background: BrandColors.warningBg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('في رحلة ما ندفعت', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text('ادفع ${money(rental['bill']['total'] as num?)} لتقدر تحجز من جديد',
                    style: const TextStyle(color: BrandColors.textMuted)),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_rounded),
        ],
      ),
    ),
  );
}
