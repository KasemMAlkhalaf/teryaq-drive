import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/theme.dart';

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void toastError(BuildContext context, Object e) => toast(context, e is ApiError ? e.message : 'صار خطأ، جرّب كمان مرة.');

Future<bool> confirm(BuildContext context, String title, {String? body, String ok = 'تأكيد', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('رجوع')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: danger ? BrandColors.danger : null),
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Asks for a line of text (a reason, a note).
Future<String?> askText(BuildContext context, String title, {String hint = '', bool required = true}) async {
  final ctl = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctl, autofocus: true, maxLines: 3, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('رجوع')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          onPressed: () {
            if (required && ctl.text.trim().isEmpty) return;
            Navigator.pop(c, ctl.text.trim());
          },
          child: const Text('إرسال'),
        ),
      ],
    ),
  );
  return r;
}

Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, 'ما قدرنا نفتح الرابط.');
}

Future<void> call(BuildContext context, String phone) => openLink(context, 'tel:$phone');

/// Runs [action], shows its error, and returns its result (null on error).
Future<T?> busy<T>(BuildContext context, Future<T> Function() action, {String? done}) async {
  try {
    final r = await action();
    if (done != null && context.mounted) toast(context, done);
    return r;
  } catch (e) {
    if (context.mounted) toastError(context, e);
    return null;
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body, this.action, this.onAction});

  final IconData icon;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(color: BrandColors.mint, shape: BoxShape.circle),
            child: Icon(icon, size: 40, color: BrandColors.primary),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(body!, textAlign: TextAlign.center, style: const TextStyle(color: BrandColors.textMuted)),
          ],
          if (action != null) ...[
            const SizedBox(height: 16),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(180, 48)), onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    ),
  );
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.wifi_off_rounded,
    title: error is ApiError ? (error as ApiError).message : 'ما قدرنا نجيب البيانات.',
    action: 'جرّب كمان مرة',
    onAction: onRetry,
  );
}

/// Loads [load] and builds [builder]; pull to refresh; error with retry.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (mounted) setState(() { _data = d; _error = null; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_data == null) return ErrorRetry(error: _error ?? 'x', onRetry: _reload);
    return RefreshIndicator(onRefresh: _reload, child: widget.builder(context, _data as T, _reload));
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = BrandColors.forest, this.background = BrandColors.mint, this.icon});

  final String text;
  final Color color;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
        Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ],
    ),
  );
}

/// Colour of a status pill: good / waiting / bad / neutral.
Pill statusPill(String status, String label) {
  const good = {'approved', 'finished', 'paid', 'available'};
  const bad = {'rejected', 'cancelled', 'none'};
  const wait = {'pending', 'reserved'};
  if (good.contains(status)) return Pill(label, color: BrandColors.incoming, background: BrandColors.incomingBg);
  if (bad.contains(status)) return Pill(label, color: BrandColors.danger, background: BrandColors.dangerBg);
  if (wait.contains(status)) return Pill(label, color: BrandColors.warning, background: BrandColors.warningBg);
  return Pill(label, color: BrandColors.driving, background: BrandColors.drivingBg);
}

/// A white rounded card with padding.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
  );
}

/// A label · value row inside a panel.
class InfoRow extends StatelessWidget {
  const InfoRow(this.icon, this.text, {super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Icon(icon, size: 17, color: BrandColors.textMuted),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(color: BrandColors.textMuted, fontSize: 13.5))),
      ],
    ),
  );
}

