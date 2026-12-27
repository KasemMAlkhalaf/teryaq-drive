import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';
import 'license_screen.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    final u = s.user ?? const {};
    final lic = s.license;
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BrandHero(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.white24,
                  child: Text('${u['name'] ?? '؟'}'.characters.first,
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${u['name']}', style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                      Text('${u['phone']}', textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Panel(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LicenseScreen())),
            child: Row(
              children: [
                IconTile(Icons.badge_rounded,
                    color: s.canDrive ? BrandColors.incoming : BrandColors.warning,
                    background: s.canDrive ? BrandColors.incomingBg : BrandColors.warningBg),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('رخصة القيادة', style: TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                        lic['status'] == 'none' ? 'لازم ترفعها قبل أول رحلة' : '${lic['status_label']}${lic['number'] != '' ? ' · ${lic['number']}' : ''}',
                        style: const TextStyle(color: BrandColors.textMuted),
                      ),
                    ],
                  ),
                ),
                statusPill('${lic['status']}', '${lic['status_label']}'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const SectionHeader('كيف بتشتغل؟'),
          const _How(Icons.map_rounded, 'اختار سيارة', 'شوف السيارات القريبة عالخريطة، وكم فيها بنزين أو شحن، وشقد بتمشي فيها.'),
          const _How(Icons.lock_clock_rounded, 'احجزها', 'أول 15 دقيقة من الحجز ببلاش لتوصل لعندها. بعدين بتنحسب الدقيقة بسعر الانتظار، وبعد 20 دقيقة زيادة بينلغى الحجز.'),
          const _How(Icons.photo_camera_rounded, 'صوّرها', 'أربع صور من كل الجهات قبل ما تفتحها، هيك أي ضرر قديم ما بينحسب عليك.'),
          const _How(Icons.key_rounded, 'شغّلها وسوق', 'بتنفتح السيارة وبيشتغل المحرك من التطبيق. كل دقيقة قيادة بسعر القيادة.'),
          const _How(Icons.local_parking_rounded, 'انتظار أرخص', 'إذا وقفت شوي لتجيب غرض، حط وضع الانتظار: بتتسكّر السيارة والدقيقة أرخص.'),
          const _How(Icons.account_balance_wallet_rounded, 'صفّها وادفع', 'صوّرها كمان مرة بعد ما تصفّها، وادفع الفاتورة من محفظتك بترياق بنك.'),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: BrandColors.danger),
            onPressed: () async {
              if (await confirm(context, 'تسجيل الخروج؟', ok: 'خروج', danger: true)) {
                await s.signOut();
                if (context.mounted) Navigator.popUntil(context, (r) => r.isFirst);
              }
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('تسجيل الخروج'),
          ),
          const SizedBox(height: 8),
          Center(child: Text('عضو من ${dateOnly(u['date_joined'])}', style: const TextStyle(color: BrandColors.textMuted, fontSize: 12))),
        ],
      ),
    );
  }
}

class _How extends StatelessWidget {
  const _How(this.icon, this.title, this.body);

  final IconData icon;
  final String title, body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconTile(icon, size: 40, color: BrandColors.drive, background: BrandColors.driveBg),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(body, style: const TextStyle(color: BrandColors.textMuted, height: 1.5)),
            ],
          ),
        ),
      ],
    ),
  );
}
