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
    final view = await guardedAsync(context, () => app.openOfficeView());
    if (view == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (c) {
      view.onLogout = () => Navigator.of(c).maybePop();
      return AppScope(state: view, child: _OfficeFrame(at: app.db.setting('office_view_at') ?? ''));
    }));
    view.dispose();
    view.db.close();
    try {
      await Directory(view.dataDir).delete(recursive: true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final at = (app.db.setting('office_view_at') ?? '').replaceFirst('T', ' ');
    return PageFrame(
      title: 'Office',
      body: ListView(padding: EdgeInsets.all(Z.compact ? 12 : 20), children: [
        ZCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('All office screens on this phone', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text(
                app.hasOfficeView
                    ? 'Office data from ${at.length > 16 ? at.substring(0, 16) : at}. Reports, stock, products, customers, activity and more. View only: make changes on the office PC.'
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
                label: const Text('Bring office data'),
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
              const Expanded(
                child: Text('Office data (view only)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              if (at.isNotEmpty) Text(at.length > 16 ? at.substring(11, 16) : at, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: const Shell())),
      ]),
    );
  }
}
