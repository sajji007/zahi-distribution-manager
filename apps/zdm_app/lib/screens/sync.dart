import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';

/// Office ↔ phone sync. The office computer is the main record. Phones
/// send their sales, recovery and expenses; the office checks and posts
/// them, and sends back stock, prices and customers. Works over the shop's
/// Wi-Fi (no internet needed) or by sending an encrypted file.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});
  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return app.isFieldDevice ? const _DeviceSyncView() : const _OfficeSyncView();
  }
}

// ---------------------------------------------------------------- office

class _OfficeSyncView extends StatefulWidget {
  const _OfficeSyncView();
  @override
  State<_OfficeSyncView> createState() => _OfficeSyncViewState();
}

class _OfficeSyncViewState extends State<_OfficeSyncView> {
  List<String> addresses = const [];
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // Keeps each phone's "last sync" fresh while this screen is open.
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
    SyncServer.localAddresses().then((a) {
      if (mounted) setState(() => addresses = a);
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  /// "10:42 AM (12 sec ago)" in this PC's time.
  static String lastSync(Object? iso) {
    final t = iso == null ? null : DateTime.tryParse('$iso');
    if (t == null) return 'never';
    final l = t.toLocal();
    final d = DateTime.now().difference(l);
    final ago = d.inSeconds < 60 ? '${d.inSeconds.clamp(0, 59)} sec ago' : d.inMinutes < 60 ? '${d.inMinutes} min ago'
        : d.inHours < 24 ? '${d.inHours} hr ago' : '${d.inDays} day(s) ago';
    final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
    final today = DateTime.now();
    final day = l.year == today.year && l.month == today.month && l.day == today.day ? '' : '${l.day}/${l.month} ';
    return '$day$h:${l.minute.toString().padLeft(2, '0')} ${l.hour < 12 ? 'AM' : 'PM'} ($ago)';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final office = app.office;
    final devices = office.devices();
    final conflicts = office.conflicts();
    final running = app.serverPort != null;
    return PageFrame(
      title: context.tr('sync'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: Icon(running ? Icons.wifi : Icons.wifi_off, color: running ? Colors.green : null),
            title: Text(running ? 'Office sync is on' : 'Office sync is off'),
            subtitle: Text(running
                ? 'Phones on the same Wi-Fi can sync with ${addresses.isEmpty ? 'this computer' : addresses.join(' or ')} (port ${app.serverPort})'
                : 'Turn on so phones can sync over Wi-Fi. Nothing goes to the internet.'),
            trailing: Switch(
              key: const Key('server_switch'),
              value: running,
              onChanged: app.can(Perm.syncManage)
                  ? (v) => guardedAsync(context, () async {
                        if (v) {
                          await app.startServer();
                        } else {
                          await app.stopServer();
                        }
                      })
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (app.can(Perm.syncManage))
            FilledButton.icon(key: const Key('pair_device'), onPressed: () => _pair(context), icon: const Icon(Icons.qr_code), label: Text(context.tr('pair_device'))),
          OutlinedButton.icon(onPressed: () => _importFile(context), icon: const Icon(Icons.file_open), label: Text(context.tr('import_file'))),
        ]),
        const SizedBox(height: 16),
        Text(context.tr('devices'), style: Theme.of(context).textTheme.titleMedium),
        if (devices.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No phones paired yet')),
        for (final d in devices)
          ListTile(
            leading: Icon(Icons.phone_android, color: d['status'] == 'active' ? null : Colors.grey),
            title: Text('${d['name']} (${d['number_prefix']})'),
            subtitle: Text.rich(TextSpan(children: [
              TextSpan(text: 'Last sync: ${lastSync(d['last_seen'])} • ${d['status']}'),
              // Which app is on the phone (his ask, 1.4.19).
              if (d['status'] == 'active')
                switch (office.appOf(d['id'] as String)) {
                  null => const TextSpan(text: '\nApp version: shows after the next sync'),
                  appVersion => const TextSpan(text: '\nApp $appVersion', style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600)),
                  final v => TextSpan(
                      text: '\n${v == 'old' ? 'Old app' : 'App $v'}: install $appVersion on this phone',
                      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                },
            ])),
            trailing: d['status'] != 'active'
                ? (app.can(Perm.syncManage) ? _deleteDevice(context, app, d) : null)
                : Wrap(children: [
                    IconButton(
                      tooltip: context.tr('export_file'),
                      icon: const Icon(Icons.upload_file),
                      onPressed: () async {
                        final bytes = await guardedAsync(context, () => office.exportPackage(d['id'] as String));
                        if (bytes != null && context.mounted) {
                          await saveOrShareFile(context, bytes, 'ZDM-office-to-${d['number_prefix']}-${app.core.ctx.today()}.zdmsync');
                        }
                      },
                    ),
                    if (app.can(Perm.syncManage))
                      IconButton(
                        tooltip: 'Block this phone',
                        icon: const Icon(Icons.block, color: Colors.red),
                        onPressed: () async {
                          if (!await confirm(context, 'Block ${d['name']}? It will not be able to sync again.') || !context.mounted) return;
                          guarded(context, () {
                            office.revoke(app.actor!, d['id'] as String);
                            return true;
                          });
                          setState(() {});
                        },
                      ),
                    if (app.can(Perm.syncManage)) _deleteDevice(context, app, d),
                  ]),
          ),
        const SizedBox(height: 16),
        Text('${context.tr('conflicts')} (${conflicts.length})', style: Theme.of(context).textTheme.titleMedium),
        const Text('Entries from phones that the office could not post, for example not enough stock or credit limit. Fix the cause, then retry.'),
        for (final c in conflicts)
          Card(
            child: ListTile(
              title: Text('${c['type']} from ${c['device'] ?? c['device_id']}'),
              subtitle: Text('${c['reason']}\n${c['created_at']}'),
              isThreeLine: true,
              trailing: app.can(Perm.syncManage)
                  ? Wrap(children: [
                      TextButton(
                        onPressed: () {
                          final r = guarded(context, () => office.resolve(app.actor!, c['id'] as String, retry: true));
                          if (r != null) toast(context, 'Result: ${r['status']} ${r['message'] ?? ''}');
                          setState(() {});
                        },
                        child: const Text('Retry'),
                      ),
                      TextButton(
                        onPressed: () {
                          guarded(context, () => office.resolve(app.actor!, c['id'] as String, retry: false, note: 'Rejected by office'));
                          setState(() {});
                        },
                        child: Text(context.tr('reject')),
                      ),
                    ])
                  : null,
            ),
          ),
      ]),
    );
  }

  /// Delete a paired phone from the list (e.g. one phone added twice).
  Widget _deleteDevice(BuildContext context, AppState app, Map<String, Object?> d) => IconButton(
        key: Key('delete_device_${d['number_prefix']}'),
        tooltip: 'Delete this phone',
        icon: const Icon(Icons.delete_outline, color: Colors.red),
        onPressed: () async {
          if (!await confirm(context, 'Delete ${d['name']} (${d['number_prefix']})? The next time it is on the office Wi-Fi it first sends the work it still has, '
                  'then its old data is cleared by itself. Bills and recovery stay in the office. '
                  'To use the phone again, scan a new QR code. (Lost phone? Use Block.)') ||
              !context.mounted) return;
          guarded(context, () {
            app.office.removeDevice(app.actor!, d['id'] as String);
            return true;
          });
          setState(() {});
        },
      );

  Future<void> _pair(BuildContext context) async {
    final app = AppScope.read(context);
    final users = app.core.users.users().where((u) => (u['active'] as int? ?? 1) == 1).toList();
    final vehicles = app.core.vehicles.all();
    final name = TextEditingController(text: 'Phone ${app.office.devices().length + 1}');
    String? userId;
    String? vehicleId = vehicles.firstOrNull?['id'] as String?;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text(context.tr('pair_device')),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
              DropdownButtonFormField<String>(
                initialValue: userId,
                decoration: const InputDecoration(labelText: 'Who uses this phone'),
                items: [for (final u in users) DropdownMenuItem(value: u['id'] as String, child: Text('${u['display_name'] ?? u['username']} (${u['role']})'))],
                onChanged: (v) => set(() => userId = v),
              ),
              DropdownButtonFormField<String?>(
                initialValue: vehicleId,
                decoration: InputDecoration(labelText: context.tr('vehicle')),
                items: [const DropdownMenuItem(value: null, child: Text('-')), for (final v in vehicles) DropdownMenuItem(value: v['id'] as String, child: Text(v['number'] as String))],
                onChanged: (v) => set(() => vehicleId = v),
              ),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(onPressed: userId == null ? null : () => Navigator.pop(c, true), child: Text(context.tr('next'))),
          ],
        ),
      ),
    );
    if (go != true || !context.mounted) return;
    final qr = await guardedAsync(context, () async {
      final port = app.serverPort ?? await app.startServer();
      final ips = await SyncServer.localAddresses();
      final q = await app.office.startPairing(app.actor!, deviceName: name.text.trim(), userId: userId!, vehicleId: vehicleId,
          host: ips.firstOrNull, port: port);
      // With ZDM Cloud on, the same code also pairs over the internet.
      if (app.cloud.linked) {
        q['cloud_url'] = app.cloud.url;
        q['cloud_code'] = app.cloud.companyCode;
      }
      return q;
    });
    if (qr == null || !context.mounted) return;
    final text = jsonEncode(qr);
    await showDialog<void>(
      context: context,
      builder: (c) => ZDialog(
        title: const Text('Scan on the phone'),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(color: Colors.white, padding: const EdgeInsets.all(8), child: QrImageView(data: text, size: 260)),
            const SizedBox(height: 12),
            SelectableText('Code: ${qr['code']}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 2)),
            const Text('On the phone: open Zahi Distribution Manager, choose "Connect to office" (or "Connect another business" on the login page), and scan this. The code works once, for a few minutes.'),
            if (qr['cloud_code'] != null) ...[
              const SizedBox(height: 8),
              Text('${context.tr('over_internet')}: ${context.tr('company_code')} ${qr['cloud_code']} • ${context.tr('pair_code')} ${qr['code']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => saveOrShareFile(c, utf8.encode(text), 'ZDM-pairing.txt'), child: const Text('Save as text')),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('close'))),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _importFile(BuildContext context) async {
    final app = AppScope.read(context);
    final f = await pickFile(context);
    if (f == null || !context.mounted) return;
    final preview = await guardedAsync(context, () => app.office.importPackage(f.bytes, preview: true));
    if (preview == null || !context.mounted) return;
    if (preview['already_imported'] == true) {
      toast(context, 'This file was already imported. Nothing was added twice.');
      return;
    }
    final ok = await confirm(context,
        'From ${preview['device']}: ${preview['events']} entries (${preview['new_events']} new).\n${(preview['by_type'] as Map).entries.map((e) => '${e.key}: ${e.value}').join('\n')}\n\nImport now?');
    if (!ok || !context.mounted) return;
    final r = await guardedAsync(context, () => app.office.importPackage(f.bytes));
    if (r == null || !context.mounted) return;
    final results = (r['results'] as List? ?? const []).cast<Map>();
    final applied = results.where((x) => x['status'] == 'applied').length;
    final conflicts = results.where((x) => x['status'] == 'conflict').length;
    toast(context, 'Imported: $applied posted, $conflicts need attention');
    setState(() {});
  }
}

// ---------------------------------------------------------------- phone

class _DeviceSyncView extends StatefulWidget {
  const _DeviceSyncView();
  @override
  State<_DeviceSyncView> createState() => _DeviceSyncViewState();
}

class _DeviceSyncViewState extends State<_DeviceSyncView> {
  bool busy = false;
  String? lastResult;

  Future<void> _syncNow() async {
    final app = AppScope.read(context);
    final host = app.db.setting('sync_office_host');
    final port = int.tryParse(app.db.setting('sync_office_port') ?? '') ?? 47321;
    if (host == null || host.isEmpty) {
      if (app.deviceCloud.ready) return _syncCloud();
      toast(context, 'Office address unknown. Use a sync file, or pair again on the same Wi-Fi.', error: true);
      return;
    }
    setState(() => busy = true);
    final r = await guardedAsync(context, () async {
      final msg = await app.device.buildMessage();
      final reply = await SyncClient(host, port).post('/zdm/sync', msg);
      final d = app.device;
      final res = await d.handleReply(reply);
      if (await app.clearIfRemoved(d)) return res;
      // Owner/admin phone: bring the office copy too.
      await app.refreshOfficeView(force: true);
      return res;
    });
    if (!mounted) return;
    setState(() {
      busy = false;
      if (r != null) lastResult = _describe(r);
    });
    app.changed();
  }

  Future<void> _syncCloud() async {
    final app = AppScope.read(context);
    setState(() => busy = true);
    final r = await guardedAsync(context, () => app.deviceCloud.syncNow());
    if (!mounted) return;
    setState(() {
      busy = false;
      if (r != null) lastResult = r['waiting'] == true ? context.tr('sent_office_busy') : _describe(r);
    });
    app.changed();
  }

  String _describe(Map<String, Object?> r) {
    if (r['already_imported'] == true) return 'This file was already used. Nothing changed.';
    return 'Done: ${r['applied'] ?? 0} posted by office, ${r['conflicts'] ?? 0} need office attention, ${r['rejected'] ?? 0} refused.';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final pending = app.device.pendingEvents();
    return PageFrame(
      title: context.tr('sync'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.business),
            title: Text(app.businessName.isEmpty ? 'Office' : app.businessName),
            subtitle: Text('Office: ${(app.db.setting('sync_office_host') ?? '').isEmpty ? (app.deviceCloud.ready ? 'internet' : '-') : app.db.setting('sync_office_host')}'
                '${app.deviceCloud.ready ? ' + internet' : ''} • Last sync: ${app.db.setting('sync_last_ok') ?? 'never'}'),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const Key('sync_now'),
          onPressed: busy ? null : _syncNow,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync),
          label: Text(context.tr('sync_now')),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
        if (app.deviceCloud.ready && (app.db.setting('sync_office_host') ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('sync_cloud'),
            onPressed: busy ? null : _syncCloud,
            icon: const Icon(Icons.cloud_sync),
            label: Text(context.tr('sync_internet')),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ],
        if ((app.db.setting('sync_office_host') ?? '').isNotEmpty)
          SwitchListTile(
            key: const Key('lan_auto'),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(app.lanOnline == true ? Icons.wifi : Icons.wifi_off,
                color: app.lanOnline == true ? Colors.green : null),
            title: const Text('Live sync on office Wi-Fi'),
            subtitle: Text(app.db.setting('lan_auto_sync') == 'off'
                ? 'Off: tap Sync now to send and receive'
                : app.lanOnline == true
                    ? 'Connected to the office computer. Work is sent within seconds.'
                    : app.lanOnline == false
                        ? 'Office computer not reachable. Working offline; it will sync by itself on the office Wi-Fi.'
                        : 'Checking the office computer...'),
            value: app.db.setting('lan_auto_sync') != 'off',
            onChanged: (v) => setState(() => app.db.setSetting('lan_auto_sync', v ? 'on' : 'off')),
          ),
        if (app.deviceCloud.ready)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr('cloud_phone_auto')),
            value: app.db.setting('cloud_phone_auto') != 'off',
            onChanged: (v) => setState(() => app.db.setSetting('cloud_phone_auto', v ? 'on' : 'off')),
          ),
        if (lastResult != null) Padding(padding: const EdgeInsets.all(8), child: Text(lastResult!)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: () async {
              final bytes = await guardedAsync(context, () => app.device.exportPackage());
              if (bytes != null && context.mounted) {
                await saveOrShareFile(context, bytes, 'ZDM-${app.device.deviceId?.substring(0, 6)}-${app.core.ctx.today()}.zdmsync',
                    text: 'Sync file for the office');
              }
            },
            icon: const Icon(Icons.upload_file),
            label: Text(context.tr('export_file')),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final f = await pickFile(context);
              if (f == null || !context.mounted) return;
              final r = await guardedAsync(context, () => app.device.importPackage(f.bytes));
              if (r != null && mounted) {
                setState(() => lastResult = _describe(r));
                app.changed();
              }
            },
            icon: const Icon(Icons.file_open),
            label: Text(context.tr('import_file')),
          ),
        ]),
        const SizedBox(height: 16),
        Text('Waiting to send (${pending.length})', style: Theme.of(context).textTheme.titleMedium),
        for (final e in pending)
          ListTile(
            dense: true,
            title: Text('${e['type']}'),
            subtitle: Text('${e['created_at']} • ${e['status']}${e['last_error'] == null ? '' : ' • ${e['last_error']}'}'),
          ),
      ]),
    );
  }
}

/// First-time pairing of a phone with the office (from the setup screen).
class DevicePairScreen extends StatefulWidget {
  /// One more business on a phone that already has one.
  final bool more;
  const DevicePairScreen({super.key, this.more = false});

  static void another(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DevicePairScreen(more: true)));

  @override
  State<DevicePairScreen> createState() => _DevicePairScreenState();
}

class _DevicePairScreenState extends State<DevicePairScreen> {
  final pasted = TextEditingController();
  final host = TextEditingController();
  final cloudUrl = TextEditingController();
  final companyCode = TextEditingController();
  final pairCode = TextEditingController();
  bool scanning = false;
  bool busy = false;

  /// Runs [pair] on this phone's own file, or on a new one for one more business.
  Future<void> _on(AppState app, Future<void> Function(ZdmCore core, DeviceSync device) pair) =>
      widget.more ? app.pairAnotherBusiness(pair) : pair(app.core, app.device);

  Future<void> _pair(String text) async {
    final app = AppScope.read(context);
    Map<String, Object?> qr;
    try {
      qr = (jsonDecode(text.trim()) as Map).cast<String, Object?>();
    } catch (_) {
      toast(context, 'This is not a ZDM pairing code', error: true);
      return;
    }
    if (host.text.trim().isNotEmpty) qr['host'] = host.text.trim();
    final hasCloud = qr['cloud_url'] != null && qr['cloud_code'] != null;
    if (qr['host'] == null && !hasCloud) {
      toast(context, 'Enter the office computer address shown on the office screen', error: true);
      return;
    }
    setState(() => busy = true);
    final ok = await guardedAsync(context, () async {
      if (widget.more) await app.checkNewOffice(qr['office']);
      if (qr['host'] != null) {
        try {
          await _on(app, (core, device) async {
            final req = await device.pairingRequest(qr);
            final resp = await SyncClient(qr['host'] as String, (qr['port'] as int?) ?? 47321).post('/zdm/pair', req);
            await device.finishPairing(qr, resp);
            core.db.setSetting('sync_office_host', qr['host'] as String);
            core.db.setSetting('sync_office_port', '${qr['port'] ?? 47321}');
          });
          return true;
        } on ZdmException catch (e) {
          // Only "can't reach the office" falls back to the internet.
          if (!hasCloud || !const {'office_unreachable', 'timeout'}.contains(e.code)) rethrow;
        } on SocketException {
          if (!hasCloud) rethrow;
        }
      }
      // Not on the office Wi-Fi: pair over the internet with ZDM Cloud.
      await _on(app, (core, device) => DeviceCloud(core, device)
          .pairByCode(cloudUrl: qr['cloud_url'] as String, companyCode: qr['cloud_code'] as String, pairCode: qr['code'] as String));
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) {
      toast(context, 'Connected to ${qr['company']}. Log in with your office username.');
      app.clearedByOffice = false;
      app.changed();
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.more ? context.tr('pair_another') : 'Connect to office')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (AppScope.of(context).clearedByOffice) ...[
          const Text(AppState.removedText, key: Key('phone_cleared'), style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
        ],
        if (widget.more) ...[
          const Text('On the office computer open the other business first, then make its code there. '
              'The business already on this phone stays as it is.', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
        ],
        const Text('On the office computer open Sync → Pair a phone. Then scan the QR code here. '
            'The phone and computer must be on the same Wi-Fi for the first connection.'),
        const SizedBox(height: 12),
        if (isPhone && !scanning)
          FilledButton.icon(onPressed: () => setState(() => scanning = true), icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan QR code')),
        if (scanning)
          SizedBox(
            height: 320,
            child: MobileScanner(
              onDetect: (cap) {
                final v = cap.barcodes.firstOrNull?.rawValue;
                if (v != null && !busy) {
                  setState(() => scanning = false);
                  _pair(v);
                }
              },
            ),
          ),
        const SizedBox(height: 16),
        const Text('Or paste the pairing text:'),
        TextField(controller: pasted, maxLines: 4, decoration: const InputDecoration(border: OutlineInputBorder())),
        TextField(controller: host, decoration: const InputDecoration(labelText: 'Office address (only if different, e.g. 192.168.1.10)')),
        const SizedBox(height: 8),
        FilledButton(onPressed: busy ? null : () => _pair(pasted.text), child: busy ? const CircularProgressIndicator() : const Text('Connect')),
        const SizedBox(height: 24),
        SectionTitle(context.tr('over_internet')),
        Text(context.tr('pair_internet_hint')),
        TextField(controller: cloudUrl, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: context.tr('cloud_address'))),
        TextField(key: const Key('pair_company_code'), controller: companyCode, textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: context.tr('company_code'))),
        TextField(key: const Key('pair_code'), controller: pairCode, textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: context.tr('pair_code'))),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy
              ? null
              : () async {
                  if (cloudUrl.text.trim().isEmpty || companyCode.text.trim().isEmpty || pairCode.text.trim().isEmpty) {
                    toast(context, context.tr('fill_all'), error: true);
                    return;
                  }
                  final app = AppScope.read(context);
                  setState(() => busy = true);
                  final ok = await guardedAsync(context, () async {
                    await _on(app, (core, device) => DeviceCloud(core, device)
                        .pairByCode(cloudUrl: cloudUrl.text, companyCode: companyCode.text, pairCode: pairCode.text));
                    return true;
                  });
                  if (!mounted) return;
                  setState(() => busy = false);
                  if (ok == true) {
                    toast(this.context, 'Connected. Log in with your office username.');
                    app.clearedByOffice = false;
                    app.changed();
                    Navigator.of(this.context).popUntil((r) => r.isFirst);
                  }
                },
          icon: const Icon(Icons.cloud_sync),
          label: Text(context.tr('connect_internet')),
        ),
      ]),
    );
  }
}
