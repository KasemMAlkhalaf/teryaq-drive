/// Numbers and dates the Syrian way: 1,500,000 ل.س, "منذ 3 أيام".
String money(num? amount, [String currency = 'SYP']) {
  if (amount == null) return '';
  final s = amount.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return currency == 'USD' ? '\$$b' : '$b ل.س';
}

DateTime? parseDate(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

String ago(dynamic iso) {
  final d = parseDate(iso);
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'هلق';
  if (diff.inMinutes < 60) return 'منذ ${diff.inMinutes} دقيقة';
  if (diff.inHours < 24) return 'منذ ${diff.inHours} ساعة';
  if (diff.inDays == 1) return 'مبارح';
  if (diff.inDays < 30) return 'منذ ${diff.inDays} يوم';
  return dateOnly(iso);
}

String dateOnly(dynamic iso) {
  final d = parseDate(iso);
  if (d == null) return '';
  return '${d.year}/${d.month}/${d.day}';
}

String dateTime(dynamic iso) {
  final d = parseDate(iso);
  if (d == null) return '';
  final h = d.hour.toString().padLeft(2, '0');
  final m = d.minute.toString().padLeft(2, '0');
  return '${dateOnly(iso)} · $h:$m';
}

/// 12:05 or 1:02:05 from seconds.
String clock(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// 350 م or 2.4 كم.
String distance(num? meters) {
  if (meters == null) return '';
  if (meters < 1000) return '${(meters / 10).round() * 10} م';
  return '${(meters / 1000).toStringAsFixed(1)} كم';
}

/// Walking minutes at about 80 metres a minute.
String walkMinutes(num meters) => '${(meters / 80).ceil().clamp(1, 999)} دقيقة مشي';
