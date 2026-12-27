import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/car_widgets.dart';
import '../../widgets/common.dart';
import 'trip_store.dart';

/// What a trip cost, minute by minute, and paying for it.
class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({super.key, required this.rentalId, this.initial});

  final int rentalId;
  final Map<String, dynamic>? initial;

  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  Map<String, dynamic>? _r;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _r = widget.initial;
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await SessionScope.read(context).api.get('rentals/${widget.rentalId}') as Map<String, dynamic>;
      if (mounted) setState(() { _r = r; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Ask the bank again: a paid request turns the trip paid; an expired one
  /// is replaced with a new one.
  Future<void> _check({bool silent = false}) async {
    setState(() => _busy = true);
    try {
      final r = await SessionScope.read(context).api.post('rentals/${widget.rentalId}/pay') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _r = r);
      TripScope.read(context).apply(r);
      if (!silent) toast(context, r['payment']['status'] == 'paid' ? 'وصلت الدفعة. شكراً!' : 'لسا ما وصلت الدفعة.');
    } catch (e) {
      if (mounted) toastError(context, e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      appBar: AppBar(title: Text(r == null ? 'الفاتورة' : 'رحلة ${r['code']}')),
      body: r == null
          ? (_error != null ? ErrorRetry(error: _error!, onRetry: _load) : const Center(child: CircularProgressIndicator()))
          : RefreshIndicator(onRefresh: _load, child: _body(r)),
    );
  }

  Widget _body(Map<String, dynamic> r) {
    final b = r['bill'] as Map<String, dynamic>;
    final p = r['prices'] as Map<String, dynamic>;
    final pay = r['payment'] as Map<String, dynamic>;
    final cancelled = r['status'] == 'cancelled';
    final photos = (r['photos'] as Map).cast<String, dynamic>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Panel(
          child: Column(
            children: [
              Icon(cancelled ? Icons.event_busy_rounded : Icons.check_circle_rounded,
                  size: 46, color: cancelled ? BrandColors.textMuted : BrandColors.incoming),
              const SizedBox(height: 6),
              Text(cancelled ? 'انلغى الحجز' : 'خلصت الرحلة', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (r['cancel_reason'] != null)
                Text('${r['cancel_reason']}', style: const TextStyle(color: BrandColors.textMuted)),
              const SizedBox(height: 8),
              Text(money(b['total'] as num?),
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, fontFeatures: tabular)),
              const SizedBox(height: 6),
              statusPill(pay['status'] == 'none' ? 'finished' : pay['status'] as String,
                  pay['status'] == 'none' ? 'ما في شي للدفع' : pay['status_label'] as String),
            ],
          ),
        ),
        if (pay['status'] == 'pending') ...[
          const SizedBox(height: 12),
          _PayBox(link: pay['link'] as String?, busy: _busy, onCheck: () => _check()),
        ],
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CarTitle(car: r['car'] as Map<String, dynamic>),
              const Divider(height: 24),
              _Line('الحجز', (b['paid_reserve_minutes'] as num) == 0
                      ? '${b['reserve_minutes']} دقيقة، ضمن الوقت المجاني'
                      : '${b['reserve_minutes']} دقيقة، أول ${b['free_reserve_minutes']} ببلاش',
                  b['reserve_cost'] as num, sub: b['paid_reserve_minutes'] == 0 ? null : '${b['paid_reserve_minutes']} × ${money(p['reserve_per_min'] as num?)}'),
              if (!cancelled) ...[
                _Line('قيادة', '${b['drive_minutes']} دقيقة', b['drive_cost'] as num,
                    sub: '${b['drive_minutes']} × ${money(p['drive_per_min'] as num?)}'),
                _Line('انتظار', '${b['wait_minutes']} دقيقة', b['wait_cost'] as num,
                    sub: '${b['wait_minutes']} × ${money(p['wait_per_min'] as num?)}'),
              ],
              const Divider(height: 20),
              Row(children: [
                const Expanded(child: Text('المجموع', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                Text(money(b['total'] as num?), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, fontFeatures: tabular)),
              ]),
              const SizedBox(height: 10),
              if (!cancelled) InfoRow(Icons.route_rounded, 'المسافة: ${r['distance_km']} كم'),
              InfoRow(Icons.schedule_rounded, 'الحجز: ${dateTime(r['reserved_at'])}'),
              if (r['started_at'] != null) InfoRow(Icons.play_arrow_rounded, 'البداية: ${dateTime(r['started_at'])}'),
              if (r['ended_at'] != null) InfoRow(Icons.stop_rounded, 'النهاية: ${dateTime(r['ended_at'])}'),
              if (pay['paid_at'] != null) InfoRow(Icons.account_balance_wallet_rounded, 'الدفع: ${dateTime(pay['paid_at'])}'),
            ],
          ),
        ),
        for (final phase in const [('before', 'صور قبل الرحلة'), ('after', 'صور بعد الرحلة')])
          if ((photos[phase.$1] as Map).isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(phase.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            SizedBox(
              height: 86,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final url in (photos[phase.$1] as Map).values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network('$url', width: 120, height: 86, fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(width: 120, color: BrandColors.border)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        if ((r['damages'] as List).isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('ملاحظاتك', style: TextStyle(fontWeight: FontWeight.w800)),
          for (final d in r['damages'] as List) InfoRow(Icons.report_outlined, '${d['note']}'),
        ],
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.detail, this.amount, {this.sub});

  final String label, detail;
  final num amount;
  final String? sub;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(sub == null ? detail : '$detail · $sub', style: const TextStyle(color: BrandColors.textMuted, fontSize: 12.5)),
            ],
          ),
        ),
        Text(money(amount), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
      ],
    ),
  );
}

class _PayBox extends StatelessWidget {
  const _PayBox({required this.link, required this.busy, required this.onCheck});

  final String? link;
  final bool busy;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: BrandColors.warningBg, borderRadius: BorderRadius.circular(20)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('ادفع من محفظتك بترياق بنك', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 4),
        const Text('بيفتح ترياق بنك، بتأكد المبلغ برمزك السري، وبترجع لهون.',
            style: TextStyle(color: BrandColors.warning, height: 1.5)),
        const SizedBox(height: 12),
        if (link != null)
          FilledButton.icon(
            onPressed: () => openLink(context, link!),
            icon: const Icon(Icons.account_balance_wallet_rounded),
            label: const Text('ادفع بترياق بنك'),
          ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: busy ? null : onCheck,
          child: Text(link == null ? 'جرّب نجهّز طلب الدفع كمان مرة' : 'دفعت؟ تحقّق من الدفع'),
        ),
      ],
    ),
  );
}
