import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/location.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/brand.dart';
import '../../widgets/car_widgets.dart';
import '../../widgets/common.dart';
import 'inspection_screen.dart';
import 'trip_store.dart';

import 'receipt_screen.dart';

export 'receipt_screen.dart';

/// The open rental: walking to the car, then driving. When it ends the
/// screen turns into the receipt.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key});

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  Timer? _tick;
  bool _busy = false;
  final _map = MapController();
  LatLng? _lastCarPos;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Api get _api => SessionScope.read(context).api;

  Future<void> _act(String what, [Map<String, dynamic>? body, String? done]) async {
    final store = TripScope.read(context);
    final id = store.rental?['id'];
    if (id == null) return;
    setState(() => _busy = true);
    try {
      final r = await _api.post('rentals/$id/$what', body) as Map<String, dynamic>;
      store.apply(r);
      if (done != null && mounted) toast(context, done);
      if (mounted && (r['status'] == 'finished' || r['status'] == 'cancelled')) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ReceiptScreen(rentalId: r['id'] as int, initial: r)));
      }
    } catch (e) {
      if (mounted) toastError(context, e);
      store.refresh();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _honk() async {
    final id = TripScope.read(context).rental?['id'];
    await busy(context, () => _api.post('rentals/$id/honk'), done: 'زمّرت السيارة وضوّت الفلاشات 📣');
  }

  Future<void> _cancel() async {
    final r = TripScope.read(context).rental!;
    final paid = (r['bill']['reserve_cost'] as num? ?? 0) > 0;
    final ok = await confirm(context, 'إلغاء الحجز؟',
        body: paid ? 'رح تنحسب دقائق الحجز يلي بعد الوقت المجاني.' : 'لسا ضمن الوقت المجاني، الإلغاء ببلاش.',
        ok: 'ألغِ الحجز', danger: true);
    if (ok) await _act('cancel', null, 'انلغى الحجز.');
  }

  /// Where the phone is now: the last GPS fix while driving, or a quick new one.
  Future<LatLng?> _here() async {
    setState(() => _busy = true);
    return TripScope.read(context).lastPosition ?? await myPosition(timeout: const Duration(seconds: 4));
  }

  Future<void> _inspectAndStart() async {
    final store = TripScope.read(context);
    final ready = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const InspectionScreen(phase: 'before')));
    if (ready != true || !mounted) return;
    final me = await _here();
    if (!mounted) return;
    await _act('start', {if (me != null) 'lat': me.latitude, if (me != null) 'lng': me.longitude}, 'انفتحت السيارة وشغّلنا المحرك. طريق السلامة!');
    store.refresh();
  }

  Future<void> _finish() async {
    final ready = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const InspectionScreen(phase: 'after')));
    if (ready != true || !mounted) return;
    final me = await _here();
    if (!mounted) return;
    await _act('finish', {if (me != null) 'lat': me.latitude, if (me != null) 'lng': me.longitude});
  }

  @override
  Widget build(BuildContext context) {
    final store = TripScope.of(context);
    final r = store.rental;
    if (r == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('الرحلة')),
        body: store.loaded
            ? EmptyState(
                icon: Icons.directions_car_outlined,
                title: 'ما في رحلة مفتوحة',
                action: 'رجوع للخريطة',
                onAction: () => Navigator.pop(context),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final active = r['status'] == 'active';
    final car = r['car'] as Map<String, dynamic>;
    final carPos = LatLng((car['lat'] as num).toDouble(), (car['lng'] as num).toDouble());
    if (_lastCarPos != null && _lastCarPos != carPos) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _map.move(carPos, _map.camera.zoom);
        } catch (_) {}
      });
    }
    _lastCarPos = carPos;
    return Scaffold(
      appBar: AppBar(title: Text(active ? 'رحلتك' : 'سيارتك محجوزة')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (active) _ActiveHeader(rental: r) else _ReservedHeader(rental: r),
          const SizedBox(height: 14),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CarTitle(car: car),
                const SizedBox(height: 12),
                LevelBar(car: car, big: true),
                if (active) ...[
                  const SizedBox(height: 8),
                  InfoRow(Icons.route_rounded, 'مشيت ${r['distance_km']} كم بهالرحلة'),
                  InfoRow(car['locked'] == true ? Icons.lock_rounded : Icons.lock_open_rounded,
                      car['locked'] == true ? 'السيارة مسكّرة والمحرك طافي' : 'السيارة مفتوحة والمحرك شغّال'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 200,
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(initialCenter: carPos, initialZoom: 16),
                children: [
                  TileLayer(urlTemplate: tilesUrl, userAgentPackageName: 'org.kasemalkhalaf.teryaq.drive'),
                  MarkerLayer(markers: [
                    Marker(point: carPos, width: 54, height: 54, child: Center(child: CarPin(car: car, mine: true))),
                  ]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (active) ...[
            _ModeSwitch(
              mode: r['mode'] as String? ?? 'drive',
              prices: r['prices'] as Map<String, dynamic>,
              busy: _busy,
              onChanged: (m) => _act('mode', {'mode': m},
                  m == 'wait' ? 'وضع الانتظار: سكّرنا السيارة وطفينا المحرك.' : 'رجعنا فتحنا السيارة وشغّلنا المحرك.'),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _honk, icon: const Icon(Icons.campaign_rounded), label: const Text('زمّور وفلاشات'))),
            ]),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: BrandColors.drive),
              onPressed: _busy ? null : _finish,
              icon: const Icon(Icons.flag_rounded),
              label: const Text('صفّيت؟ صوّرها وأنهِ الرحلة'),
            ),
          ] else ...[
            PriceRow(prices: {...(r['prices'] as Map<String, dynamic>)}),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _honk, icon: const Icon(Icons.campaign_rounded), label: const Text('ما لاقيها؟ زمّرلي')),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: BrandColors.drive),
              onPressed: _busy ? null : _inspectAndStart,
              icon: const Icon(Icons.photo_camera_rounded),
              label: const Text('وصلت؟ صوّر السيارة وشغّلها'),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _busy ? null : _cancel,
              style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
              child: const Text('إلغاء الحجز'),
            ),
          ],
        ],
      ),
    );
  }
}

int _secondsSince(dynamic iso) {
  final d = parseDate(iso);
  return d == null ? 0 : DateTime.now().difference(d).inSeconds.clamp(0, 1 << 31);
}

class _ReservedHeader extends StatelessWidget {
  const _ReservedHeader({required this.rental});

  final Map<String, dynamic> rental;

  @override
  Widget build(BuildContext context) {
    final free = (rental['prices']['free_reserve_minutes'] as num).toInt() * 60;
    final gone = _secondsSince(rental['reserved_at']);
    final inFree = gone < free;
    final deadline = parseDate(rental['reserve_deadline']);
    final left = deadline == null ? 0 : deadline.difference(DateTime.now()).inSeconds.clamp(0, 1 << 31);
    return BrandHero(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(inFree ? 'الحجز ببلاش لسا' : 'خلص الوقت المجاني',
              style: TextStyle(color: Colors.white.withValues(alpha: .85), fontWeight: FontWeight.w700)),
          Text(clock(inFree ? free - gone : left),
              style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w800, fontFeatures: tabular)),
          Text(
            inFree
                ? 'امشي لعند السيارة. بعد ما يخلص الوقت المجاني بتنحسب الدقيقة ${money(rental['prices']['reserve_per_min'] as num?)}.'
                : 'عم تنحسب الدقيقة ${money(rental['prices']['reserve_per_min'] as num?)}. إذا ما فتحتها قبل ما يخلص هالوقت بينلغى الحجز.',
            style: const TextStyle(color: Colors.white, height: 1.5),
          ),
          if (!inFree) ...[
            const SizedBox(height: 6),
            Text('لهلق: ${money(rental['bill']['reserve_cost'] as num?)}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ],
        ],
      ),
    );
  }
}

class _ActiveHeader extends StatelessWidget {
  const _ActiveHeader({required this.rental});

  final Map<String, dynamic> rental;

  @override
  Widget build(BuildContext context) {
    final waiting = rental['mode'] == 'wait';
    final rate = (waiting ? rental['prices']['wait_per_min'] : rental['prices']['drive_per_min']) as num;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: waiting ? BrandColors.waiting : BrandColors.driving,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(waiting ? Icons.local_parking_rounded : Icons.speed_rounded, color: Colors.white),
            const SizedBox(width: 6),
            Text(waiting ? 'انتظار · ${money(rate)}/دقيقة' : 'قيادة · ${money(rate)}/دقيقة',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          Text(clock(_secondsSince(rental['started_at'])),
              style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w800, fontFeatures: tabular)),
          Row(
            children: [
              const Text('لهلق ', style: TextStyle(color: Colors.white)),
              Text(money(rental['bill']['total'] as num?),
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, fontFeatures: tabular)),
            ],
          ),
          Text('كل دقيقة بلّشت بتنحسب. المبلغ بيتحدّث كل كم ثانية.',
              style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12.5)),
        ],
      ),
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.prices, required this.busy, required this.onChanged});

  final String mode;
  final Map<String, dynamic> prices;
  final bool busy;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
    style: SegmentedButton.styleFrom(
      selectedBackgroundColor: mode == 'wait' ? BrandColors.waitingBg : BrandColors.drivingBg,
      selectedForegroundColor: mode == 'wait' ? BrandColors.waiting : BrandColors.driving,
      minimumSize: const Size(0, 54),
    ),
    segments: [
      ButtonSegment(
        value: 'drive',
        icon: const Icon(Icons.directions_car_rounded),
        label: Text('قيادة\n${money(prices['drive_per_min'] as num?)}/د', textAlign: TextAlign.center),
      ),
      ButtonSegment(
        value: 'wait',
        icon: const Icon(Icons.local_parking_rounded),
        label: Text('انتظار\n${money(prices['wait_per_min'] as num?)}/د', textAlign: TextAlign.center),
      ),
    ],
    selected: {mode},
    onSelectionChanged: busy ? null : (v) => onChanged(v.first),
  );
}
