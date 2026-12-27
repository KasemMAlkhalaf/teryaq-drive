
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'trip_store.dart';

const sides = [
  ('front', 'قدّام', Icons.north_rounded),
  ('back', 'ورا', Icons.south_rounded),
  ('left', 'الجهة اليسار', Icons.west_rounded),
  ('right', 'الجهة اليمين', Icons.east_rounded),
];

/// Four photos of the car, before unlocking ([phase] before) or after
/// parking (after). Pops true once all four are on the server.
class InspectionScreen extends StatefulWidget {
  const InspectionScreen({super.key, required this.phase});

  final String phase;

  @override
  State<InspectionScreen> createState() => _InspectionScreenState();
}

class _InspectionScreenState extends State<InspectionScreen> {
  final _local = <String, Uint8List>{};
  final _uploading = <String>{};
  final _picker = ImagePicker();

  bool get _before => widget.phase == 'before';

  Map<String, dynamic> _server(TripStore store) =>
      ((store.rental?['photos'] as Map?)?[widget.phase] as Map?)?.cast<String, dynamic>() ?? const {};

  Future<void> _take(String side) async {
    final store = TripScope.read(context);
    final api = SessionScope.read(context).api;
    final id = store.rental?['id'];
    if (id == null) return;
    XFile? f;
    try {
      f = await _picker.pickImage(
        source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 75,
      );
    } catch (_) {
      if (mounted) toast(context, 'ما قدرنا نفتح الكاميرا. اسمح للتطبيق فيها.');
      return;
    }
    if (f == null) return;
    final bytes = await f.readAsBytes();
    setState(() {
      _local[side] = bytes;
      _uploading.add(side);
    });
    try {
      final r = await api.postFile('rentals/$id/photos', 'image', bytes, '$side.jpg', {'phase': widget.phase, 'side': side});
      store.apply(r as Map<String, dynamic>);
    } catch (e) {
      if (mounted) {
        toastError(context, e);
        setState(() => _local.remove(side));
      }
    }
    if (mounted) setState(() => _uploading.remove(side));
  }

  Future<void> _damage() async {
    final note = await askText(context, 'شو لاحظت؟', hint: 'مثلاً: خدش عالباب اليمين، أو المقعد وسخ');
    if (note == null || !mounted) return;
    final store = TripScope.read(context);
    final id = store.rental?['id'];
    final r = await busy(context, () => SessionScope.read(context).api.post('rentals/$id/damage', {'phase': widget.phase, 'note': note}),
        done: 'انحفظت الملاحظة. شكراً!');
    if (r != null) store.apply(r as Map<String, dynamic>);
  }

  @override
  Widget build(BuildContext context) {
    final store = TripScope.of(context);
    final server = _server(store);
    final done = sides.where((s) => server.containsKey(s.$1)).length;
    final damages = ((store.rental?['damages'] as List?) ?? const []).where((d) => d['phase'] == widget.phase).toList();
    return Scaffold(
      appBar: AppBar(title: Text(_before ? 'صوّر السيارة قبل ما تفتحها' : 'صوّر السيارة بعد ما صفّيتها')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: BrandColors.mint, borderRadius: BorderRadius.circular(16)),
            child: Text(
              _before
                  ? 'صوّر السيارة من الجهات الأربعة. إذا في خدش أو ضربة قديمة صوّرها منيح واكتب ملاحظة، هيك ما بتنحسب عليك.'
                  : 'تأكد إنك صافف بمكان مسموح، وإنك سكّرت الشبابيك وما نسيت أغراضك. بعدين صوّر السيارة من الجهات الأربعة.',
              style: const TextStyle(height: 1.6, color: BrandColors.forest, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.15,
            children: [
              for (final (side, label, icon) in sides)
                _Slot(
                  label: label,
                  icon: icon,
                  local: _local[side],
                  url: server[side] as String?,
                  uploading: _uploading.contains(side),
                  onTap: _uploading.contains(side) ? null : () => _take(side),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (final d in damages)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InfoRow(Icons.report_outlined, '${d['note']}'),
            ),
          OutlinedButton.icon(onPressed: _damage, icon: const Icon(Icons.report_gmailerrorred_rounded), label: const Text('في ضرر أو شي مو طبيعي؟')),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: BrandColors.drive),
            onPressed: done == 4 && _uploading.isEmpty ? () => Navigator.pop(context, true) : null,
            icon: Icon(_before ? Icons.key_rounded : Icons.flag_rounded),
            label: Text(done < 4 ? 'باقي ${4 - done} صور' : (_before ? 'افتح السيارة وشغّلها' : 'سكّر السيارة وأنهِ الرحلة')),
          ),
        ],
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({required this.label, required this.icon, this.local, this.url, required this.uploading, this.onTap});

  final String label;
  final IconData icon;
  final Uint8List? local;
  final String? url;
  final bool uploading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final has = local != null || url != null;
    final Widget? image = local != null
        ? Image.memory(local!, fit: BoxFit.cover)
        : url != null
            ? Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
            : null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: has ? BrandColors.incoming : BrandColors.border, width: 2),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ?image,
            if (image == null)
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(alignment: Alignment.center, children: [
                    const Icon(Icons.directions_car_outlined, size: 44, color: BrandColors.textMuted),
                    PositionedDirectional(end: 0, top: 0, child: Icon(icon, size: 18, color: BrandColors.drive)),
                  ]),
                  const SizedBox(height: 6),
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Text('اضغط لتصوّر', style: TextStyle(color: BrandColors.textMuted, fontSize: 12)),
                ],
              ),
            if (image != null)
              PositionedDirectional(
                start: 8,
                bottom: 8,
                child: Pill(label, icon: uploading ? Icons.cloud_upload_rounded : Icons.check_circle_rounded,
                    color: uploading ? BrandColors.warning : BrandColors.incoming,
                    background: Colors.white),
              ),
            if (uploading) const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    );
  }
}
