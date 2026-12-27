import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';

Color hexColor(String? hex, [Color fallback = Colors.grey]) {
  final h = (hex ?? '').replaceFirst('#', '');
  if (h.length != 6) return fallback;
  return Color(int.parse('FF$h', radix: 16));
}

/// Green when full, amber when half, red when low.
Color levelColor(num level) {
  if (level >= 50) return BrandColors.incoming;
  if (level >= 25) return BrandColors.warning;
  return BrandColors.danger;
}

/// The car's own colour on the pin; very light paint gets a grey so it shows on white.
Color pinColor(Map<String, dynamic> car) {
  final c = hexColor(car['color_hex'] as String?, BrandColors.text);
  return c.computeLuminance() > .6 ? const Color(0xFF9AA4AC) : c;
}

IconData energyIcon(String? energy) => energy == 'electric' ? Icons.bolt_rounded : Icons.local_gas_station_rounded;

/// The pin on the map: a round badge with the car's colour and a level ring.
class CarPin extends StatelessWidget {
  const CarPin({super.key, required this.car, this.selected = false, this.mine = false});

  final Map<String, dynamic> car;
  final bool selected;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final level = (car['level'] as num?) ?? 0;
    final size = selected || mine ? 50.0 : 40.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: mine ? BrandColors.drive : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: selected ? BrandColors.drive : levelColor(level), width: selected ? 4 : 3),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.directions_car_filled_rounded, size: size * .52, color: mine ? Colors.white : pinColor(car)),
          if (car['energy'] == 'electric')
            PositionedDirectional(
              end: 0,
              top: 0,
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: const BoxDecoration(color: BrandColors.driving, shape: BoxShape.circle),
                child: const Icon(Icons.bolt_rounded, size: 11, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }
}

/// "▮▮▮▯ 72% · 360 كم"
class LevelBar extends StatelessWidget {
  const LevelBar({super.key, required this.car, this.big = false});

  final Map<String, dynamic> car;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final level = ((car['level'] as num?) ?? 0).toDouble();
    final c = levelColor(level);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(energyIcon(car['energy'] as String?), size: big ? 22 : 17, color: c),
        const SizedBox(width: 4),
        SizedBox(
          width: big ? 70 : 46,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: level / 100,
              minHeight: big ? 9 : 7,
              color: c,
              backgroundColor: c.withValues(alpha: .15),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text('${level.round()}%', style: TextStyle(fontWeight: FontWeight.w800, color: c, fontSize: big ? 16 : 13, fontFeatures: tabular)),
        Text(' · ${car['range_km']} كم', style: TextStyle(color: BrandColors.textMuted, fontSize: big ? 14 : 12.5)),
      ],
    );
  }
}

/// Make, model, plate and colour, used on every card.
class CarTitle extends StatelessWidget {
  const CarTitle({super.key, required this.car, this.trailing});

  final Map<String, dynamic> car;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(color: BrandColors.driveBg, borderRadius: BorderRadius.circular(16)),
        child: Icon(Icons.directions_car_filled_rounded, size: 34, color: hexColor(car['color_hex'] as String?, BrandColors.drive)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${car['make']} ${car['model']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                  decoration: BoxDecoration(border: Border.all(color: BrandColors.text), borderRadius: BorderRadius.circular(6)),
                  child: Text('${car['plate']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                ),
                Text('${car['color_name']} · ${car['year']} · ${car['seats']} مقاعد',
                    style: const TextStyle(color: BrandColors.textMuted, fontSize: 12.5)),
              ],
            ),
          ],
        ),
      ),
      ?trailing,
    ],
  );
}

/// The three prices of a tariff.
class PriceRow extends StatelessWidget {
  const PriceRow({super.key, required this.prices});

  final Map<String, dynamic> prices;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: _Price(Icons.directions_car_rounded, 'قيادة', prices['drive_per_min'], BrandColors.driving, BrandColors.drivingBg)),
      const SizedBox(width: 8),
      Expanded(child: _Price(Icons.local_parking_rounded, 'انتظار', prices['wait_per_min'], BrandColors.waiting, BrandColors.waitingBg)),
      const SizedBox(width: 8),
      Expanded(
        child: _Price(Icons.timer_outlined, 'حجز', null, BrandColors.forest, BrandColors.mint,
            note: '${prices['free_reserve_minutes']} د ببلاش'),
      ),
    ],
  );
}

class _Price extends StatelessWidget {
  const _Price(this.icon, this.label, this.perMin, this.color, this.bg, {this.note});

  final IconData icon;
  final String label;
  final Object? perMin;
  final Color color, bg;
  final String? note;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
    child: Column(
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12.5)),
        ]),
        const SizedBox(height: 2),
        Text(note ?? '${money(perMin as num?)}/د',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: BrandColors.text, fontFeatures: tabular)),
      ],
    ),
  );
}
