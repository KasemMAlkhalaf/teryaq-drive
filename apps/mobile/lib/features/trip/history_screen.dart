import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/car_widgets.dart';
import '../../widgets/common.dart';
import 'receipt_screen.dart';

/// Past trips and cancelled reservations, newest first.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('رحلاتي')),
    body: Loader<List<Map<String, dynamic>>>(
      load: () async => ((await SessionScope.read(context).api.get('rentals'))['results'] as List).cast<Map<String, dynamic>>(),
      builder: (context, items, _) => items.isEmpty
          ? const EmptyState(icon: Icons.receipt_long_rounded, title: 'لسا ما عملت أي رحلة', body: 'لما تخلص رحلتك الأولى بتلاقي فاتورتها هون.')
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final r = items[i];
                final car = r['car'] as Map<String, dynamic>;
                final pay = r['payment'] as Map<String, dynamic>;
                return Panel(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptScreen(rentalId: r['id'] as int, initial: r))),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(color: BrandColors.driveBg, borderRadius: BorderRadius.circular(14)),
                        child: Icon(Icons.directions_car_filled_rounded, color: hexColor(car['color_hex'] as String?, BrandColors.drive)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${car['make']} ${car['model']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(
                              r['status'] == 'cancelled'
                                  ? 'حجز ملغى · ${ago(r['reserved_at'])}'
                                  : '${r['distance_km']} كم · ${r['bill']['drive_minutes'] + r['bill']['wait_minutes']} دقيقة · ${ago(r['ended_at'])}',
                              style: const TextStyle(color: BrandColors.textMuted, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(money(r['bill']['total'] as num?), style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: tabular)),
                          if (pay['status'] != 'none') statusPill(pay['status'] as String, pay['status_label'] as String),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    ),
  );
}
