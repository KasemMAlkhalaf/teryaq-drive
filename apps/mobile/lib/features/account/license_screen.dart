
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

/// Upload the driving licence; Teryaq staff approve it before the first trip.
class LicenseScreen extends StatefulWidget {
  const LicenseScreen({super.key});

  @override
  State<LicenseScreen> createState() => _LicenseScreenState();
}

class _LicenseScreenState extends State<LicenseScreen> {
  final _number = TextEditingController();
  DateTime? _expiry;
  Uint8List? _photo;
  bool _busy = false;
  ApiError? _error;

  @override
  void initState() {
    super.initState();
    final lic = SessionScope.read(context).license;
    _number.text = '${lic['number'] ?? ''}';
    _expiry = parseDate(lic['expiry']);
  }

  Future<void> _pick() async {
    try {
      final f = await ImagePicker().pickImage(source: kIsWeb ? ImageSource.gallery : ImageSource.camera, maxWidth: 1600, imageQuality: 80);
      if (f != null) {
        final b = await f.readAsBytes();
        setState(() => _photo = b);
      }
    } catch (_) {
      if (mounted) toast(context, 'ما قدرنا نفتح الكاميرا.');
    }
  }

  Future<void> _submit() async {
    final s = SessionScope.read(context);
    setState(() { _busy = true; _error = null; });
    try {
      final fields = {
        'number': _number.text.trim(),
        if (_expiry != null) 'expiry': '${_expiry!.year}-${_expiry!.month.toString().padLeft(2, '0')}-${_expiry!.day.toString().padLeft(2, '0')}',
      };
      if (_photo != null) {
        await s.api.postFile('license', 'photo', _photo!, 'license.jpg', fields);
      } else {
        throw ApiError('صوّر الرخصة.', fields: {'photo': ['صوّر الرخصة.']});
      }
      await s.refreshMe();
      if (!mounted) return;
      toast(context, s.canDrive ? 'انقبلت رخصتك. بتقدر تحجز هلق!' : 'وصلت رخصتك، رح نراجعها بأقرب وقت.');
      Navigator.pop(context);
    } on ApiError catch (e) {
      setState(() => _error = e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final lic = SessionScope.of(context).license;
    return Scaffold(
      appBar: AppBar(title: const Text('رخصة القيادة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            const Text('الحالة: ', style: TextStyle(fontWeight: FontWeight.w700)),
            statusPill('${lic['status']}', '${lic['status_label']}'),
          ]),
          if ('${lic['note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${lic['note']}', style: const TextStyle(color: BrandColors.danger)),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: 'رقم الرخصة', prefixIcon: const Icon(Icons.badge_outlined), errorText: _error?.field('number')),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(context: context, firstDate: now, lastDate: DateTime(now.year + 15), initialDate: _expiry ?? now.add(const Duration(days: 365)));
              if (d != null) setState(() => _expiry = d);
            },
            child: InputDecorator(
              decoration: InputDecoration(labelText: 'تاريخ الانتهاء (اختياري)', prefixIcon: const Icon(Icons.event_rounded), errorText: _error?.field('expiry')),
              child: Text(_expiry == null ? 'اختار التاريخ' : dateOnly(_expiry!.toIso8601String())),
            ),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: _pick,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              height: 190,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _error?.field('photo') != null ? BrandColors.danger : BrandColors.border, width: 2),
              ),
              child: _photo != null
                  ? Image.memory(_photo!, fit: BoxFit.cover)
                  : const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_rounded, size: 40, color: BrandColors.textMuted),
                        SizedBox(height: 6),
                        Text('صوّر الوجه الأمامي للرخصة', style: TextStyle(fontWeight: FontWeight.w700)),
                        Text('خليها واضحة ومقروءة', style: TextStyle(color: BrandColors.textMuted, fontSize: 12.5)),
                      ],
                    ),
            ),
          ),
          if (_error != null && _error!.field('photo') != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!.field('photo')!, style: const TextStyle(color: BrandColors.danger))),
          if (_error != null && _error!.fields.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!.message, style: const TextStyle(color: BrandColors.danger))),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Text('إرسال للمراجعة'),
          ),
          const SizedBox(height: 10),
          const Text('صورة الرخصة بيشوفها فريق ترياق بس، لنتأكد إنك بتقدر تسوق.',
              textAlign: TextAlign.center, style: TextStyle(color: BrandColors.textMuted, fontSize: 12.5)),
        ],
      ),
    );
  }
}
