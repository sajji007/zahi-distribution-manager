import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' show Perm;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'shell.dart';

/// Owner/admin phone: opens every office screen on a copy of the office
/// data brought at the last Wi-Fi sync. View only; sales, recovery and
/// orders are still made from the phone's own menu.
class OfficeViewScreen extends StatefulWidget {
  const OfficeViewScreen({super.key});
  @override
  State<OfficeViewScreen> createState() => _OfficeViewScreenState();
}

class _OfficeViewScreenState extends State<OfficeViewScreen> {
  bool busy = false;

  Future<void> _refresh() async {
    final app = AppScope.read(context);
    setState(() => busy = true);
    await guardedAsync(context, () => app.refreshOfficeView(force: true));
    if (mounted) setState(() => busy = false);
  }

  Future<void> _open() async {
    final app = AppScope.read(context);
    // "Sync now" inside the office closes the copy, brings fresh office
    // data and opens it again.
    var again = true;
    while (again && mounted) {
      again = false;
      final view = await guardedAsync(context, () => app.openOfficeView());
      if (view == null || !mounted) return;
      final r = await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<String>(builder: (c) {
        view.onLogout = () => Navigator.of(c).maybePop();
        return AppScope(state: view, child: _OfficeFrame(at: app.db.setting('office_view_at') ?? ''));
      }));
      app.officeViewClosed(view);
      view.dispose();
      view.db.close();
      try {
        await Directory(view.dataDir).delete(recursive: true);
      } catch (_) {}
      if (r == 'sync' && mounted) {
        final msg = await guardedAsync(context, app.syncNow);
        if (msg != null && mounted) {
          toast(context, msg);
          again = true;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final at = app.db.setting('office_view_at') ?? '';
    return PageFrame(
      title: 'Office',
      body: ListView(padding: EdgeInsets.all(Z.compact ? 12 : 20), children: [
        ZCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('All office screens on this phone', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text(
                app.hasOfficeView
                    ? 'Office data from ${localTime(at)}. Reports, stock, products, customers, activity and more. '
                        '${app.officeCanEdit ? 'Changes you make here go to the office PC at once (same Wi-Fi).' : app.can(Perm.setup) ? 'Bring office data to make changes.' : 'View only: make changes on the office PC.'}'
                    : 'Connect to the office Wi-Fi and tap "Bring office data". After that it updates by itself on every sync.',
                style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (app.hasOfficeView)
                FilledButton.icon(key: const Key('office_open'), onPressed: _open, icon: const Icon(Icons.dashboard_rounded), label: const Text('Open office')),
              OutlinedButton.icon(
                key: const Key('office_refresh'),
                onPressed: busy ? null : _refresh,
                icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded),
                label: Text(context.tr('sync_now')),
              ),
            ]),
          ]),
        ),
        if (!app.can(Perm.totalsView))
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(context.tr('no_data'))),
      ]),
    );
  }
}

/// The office menu over the copy, with a strip saying it is view only.
class _OfficeFrame extends StatelessWidget {
  final String at;
  const _OfficeFrame({required this.at});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      body: Column(children: [
        SafeArea(
          bottom: false,
          child: Container(
            width: double.infinity,
            color: Z.g2,
            padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
            child: Row(children: [
              IconButton(
                key: const Key('office_close'),
                tooltip: 'Close office view',
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: ValueListenableBuilder<String?>(
                  valueListenable: app.officeStatus,
                  builder: (c, st, _) => Text(
                    app.viewOnly
                        ? 'Office data (view only)'
                        : st == null
                            ? 'Office: changes go to the PC'
                            : st == 'sending'
                                ? 'Saving on the office PC...'
                                : st == 'saved'
                                    ? 'Saved on the office PC'
                                    : 'Not saved: tap X and bring fresh data',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
              TextButton.icon(
                key: const Key('office_sync_now'),
                onPressed: () => Navigator.of(context).pop('sync'),
                icon: const Icon(Icons.sync_rounded, color: Colors.white, size: 18),
                label: Text(context.tr('sync_now'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
              if (at.isNotEmpty) Text(localTime(at).length > 11 ? localTime(at).substring(11) : localTime(at), style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: const Shell())),
      ]),
    );
  }
}

/// Office times come in UTC; shows them in this phone's own time.
String localTime(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return iso.replaceFirst('T', ' ');
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}
