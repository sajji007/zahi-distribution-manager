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
      return AppScope(state: view, child: const OfficeFrame());
    }));
    app.officeViewClosed(view);
    view.dispose();
    view.db.close();
    try {
      await Directory(view.dataDir).delete(recursive: true);
    } catch (_) {}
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
                        '${app.officeCanEdit ? 'Changes you make here go to the office PC at once (same Wi-Fi).' : app.can(Perm.setup) ? 'Tap Sync now to make changes.' : 'View only: make changes on the office PC.'}'
                    : 'Connect to the office Wi-Fi and tap Sync now. After that it updates by itself on every sync.',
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

/// The office menu over the copy, with one slim line on top: how fresh the
/// data is, and Sync now. The data keeps itself fresh.
class OfficeFrame extends StatefulWidget {
  const OfficeFrame();
  @override
  State<OfficeFrame> createState() => _OfficeFrameState();
}

class _OfficeFrameState extends State<OfficeFrame> {
  bool busy = false;

  Future<void> _sync(AppState phone) async {
    setState(() => busy = true);
    final msg = await guardedAsync(context, phone.syncNow);
    if (!mounted) return;
    setState(() => busy = false);
    if (msg != null) toast(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final phone = app.officeParent!;
    return Scaffold(
      // The menu inside makes room for the keyboard; doing it here too left
      // no space for the page.
      resizeToAvoidBottomInset: false,
      body: Column(children: [
        ColoredBox(
          color: Z.g2,
          child: SafeArea(
            bottom: false,
            // Same small line on every phone, also with a big phone font.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.1,
              child: SizedBox(
                key: const Key('office_strip'),
                height: 34,
                child: ListenableBuilder(
                  listenable: Listenable.merge([phone, app.officeStatus]),
                  builder: (context, _) {
                    final st = app.officeStatus.value;
                    final off = phone.lanOnline == false;
                    final at = localTime(phone.db.setting('office_view_at') ?? '');
                    final text = switch (st) {
                      'sending' => 'Saving...',
                      'again' => 'Last change not saved. Do it again',
                      _ when app.officeBroken => 'Not saved. Getting fresh data...',
                      _ when off => 'PC not reachable',
                      'saved' => 'Saved on PC',
                      _ => app.viewOnly ? 'View only' : 'Office live',
                    };
                    return Row(children: [
                      SizedBox(
                        width: 40,
                        child: IconButton(
                          key: const Key('office_close'),
                          tooltip: 'Close office view',
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      Icon(Icons.circle, size: 9, color: off || app.officeBroken || st == 'again' ? Colors.amberAccent : Colors.lightGreenAccent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(at.length > 11 ? '$text • ${at.substring(11)}' : text,
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
                      ),
                      SizedBox(
                        width: 44,
                        child: IconButton(
                          key: const Key('office_sync_now'),
                          tooltip: context.tr('sync_now'),
                          padding: EdgeInsets.zero,
                          onPressed: busy ? null : () => _sync(phone),
                          icon: busy
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.sync_rounded, color: Colors.white, size: 20),
                        ),
                      ),
                    ]);
                  },
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Builder(builder: (c) => MediaQuery.removePadding(context: c, removeTop: true, child: const Shell())),
        ),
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
