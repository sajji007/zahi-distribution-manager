import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';

/// Office PC: ZDM Cloud. Links the company to the owner's email login, then
/// phones can sync over the internet, the owner sees a live dashboard on
/// any phone or computer, a backup is kept in the cloud every day, and
/// shops can send orders from their own link.
class CloudScreen extends StatefulWidget {
  const CloudScreen({super.key});
  @override
  State<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends State<CloudScreen> {
  bool busy = false;
  Future<List<Map<String, Object?>>>? logins;

  Future<void> _run(Future<void> Function() f, {String? success}) async {
    setState(() => busy = true);
    await guardedAsync(context, f, success: success);
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final cloud = app.cloud;
    if (!cloud.linked) return _LinkView(onLinked: () => setState(() {}));
    final st = cloud.status();
    final manage = app.can(Perm.cloudManage);
    final ownerUrl = '${cloud.url}/owner';
    logins ??= manage ? cloud.users() : null;
    final log = cloud.log(limit: 30);
    return PageFrame(
      title: context.tr('zdm_cloud'),
      actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() => logins = null))],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        ZCard(
          gradient: Z.grad(Z.green),
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            const Chip3D(icon: Icons.cloud_done_rounded, colors: [Colors.white24, Colors.white38], size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('cloud_on'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                Text('${context.tr('company_code')}: ${st['code']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                Text('${st['owner_email']}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          StatCard(icon: Icons.sync, label: context.tr('last_sync'), value: _when(st['last_ok']), width: 230),
          StatCard(icon: Icons.cloud_upload, label: context.tr('cloud_backup'), value: _when(st['last_backup']), width: 230, tone: 1),
        ]),
        if (st['last_error'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ZCard(color: Colors.red.withValues(alpha: .08), padding: const EdgeInsets.all(12), child: Text('${st['last_error']}')),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            key: const Key('cloud_sync_now'),
            onPressed: busy
                ? null
                : () => _run(() async {
                      final r = await cloud.poll(pushSummaryNow: true);
                      if (mounted) toast(this.context, '${this.context.tr('done')}: ${r['handled']} • ${this.context.tr('online_orders')}: ${r['web_orders']}');
                    }),
            icon: const Icon(Icons.sync),
            label: Text(context.tr('sync_now')),
          ),
          if (app.can(Perm.backupManage))
            OutlinedButton.icon(
              key: const Key('cloud_backup_now'),
              onPressed: busy
                  ? null
                  : () => _run(() async {
                        final tmp = await Directory.systemTemp.createTemp('zdm-cloud');
                        try {
                          await cloud.backupNow(app.actor!, tempDir: tmp.path);
                        } finally {
                          await tmp.delete(recursive: true);
                        }
                      }, success: context.tr('cloud_backup_done')),
              icon: const Icon(Icons.cloud_upload),
              label: Text(context.tr('backup_now')),
            ),
          if (manage && app.db.setting('cf_account_id') != null)
            OutlinedButton.icon(
              key: const Key('cf_update'),
              onPressed: busy ? null : () => cloudflareSetupDialog(context, update: true),
              icon: const Icon(Icons.system_update_alt_rounded),
              label: Text(context.tr('cf_update')),
            ),
          OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse(ownerUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: Text(context.tr('open_owner_page')),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: ownerUrl));
              if (context.mounted) toast(context, context.tr('copied'));
            },
            icon: const Icon(Icons.copy),
            label: Text(context.tr('copy_owner_link')),
          ),
        ]),
        if (busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
        SectionTitle(context.tr('settings')),
        ZCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            SwitchListTile(
              title: Text(context.tr('cloud_auto')),
              subtitle: Text(context.tr('cloud_auto_hint')),
              value: cloud.autoSync,
              onChanged: manage ? (v) => setState(() => cloud.setAuto(app.actor!, v)) : null,
            ),
            SwitchListTile(
              title: Text(context.tr('cloud_backup_daily')),
              subtitle: Text(context.tr('cloud_backup_hint')),
              value: app.db.setting('cloud_backup_auto') != 'off',
              onChanged: manage ? (v) => setState(() => app.db.setSetting('cloud_backup_auto', v ? 'on' : 'off')) : null,
            ),
            SwitchListTile(
              key: const Key('shop_switch'),
              title: Text(context.tr('online_order_page')),
              subtitle: Text(context.tr('online_order_hint')),
              value: st['shop_enabled'] == true,
              onChanged: !manage || busy ? null : (v) => _run(() => cloud.publishShop(app.actor!, enabled: v)),
            ),
            if (st['shop_enabled'] == true)
              ListTile(
                leading: const Icon(Icons.refresh),
                title: Text(context.tr('update_rates_online')),
                onTap: busy ? null : () => _run(() => cloud.publishShop(app.actor!, enabled: true), success: context.tr('done')),
              ),
          ]),
        ),
        if (manage) ...[
          SectionTitle(context.tr('web_logins'), action: context.tr('add'), onAction: () => _addLogin(context)),
          Text(context.tr('web_logins_hint'), style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
          const SizedBox(height: 6),
          FutureBuilder<List<Map<String, Object?>>>(
            future: logins,
            builder: (c, snap) {
              if (snap.hasError) return Text(errorText(snap.error!), style: const TextStyle(color: Colors.red));
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
              return ZCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final u in snap.data!)
                    ListTile(
                      leading: LetterAvatar('${u['name'] ?? u['email']}', size: 38),
                      title: Text('${u['email']}'),
                      subtitle: Text('${u['name'] ?? ''} • ${u['role'] == 'viewer' ? context.tr('manager') : u['role']}'),
                      trailing: u['role'] == 'owner'
                          ? StatusBadge(context.tr('owner'))
                          : IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: () async {
                                if (!await confirm(context, '${context.tr('remove')} ${u['email']}?') || !context.mounted) return;
                                await _run(() => cloud.removeLogin(app.actor!, u['email'] as String));
                                setState(() => logins = null);
                              },
                            ),
                    ),
                ]),
              );
            },
          ),
        ],
        SectionTitle(context.tr('cloud_log')),
        if (log.isEmpty) Text(context.tr('no_data')),
        for (final l in log)
          Text('${'${l['at']}'.replaceFirst('T', ' ').substring(0, 16)}  ${l['direction']} ${l['kind']} ${l['status']}${l['message'] == null ? '' : ' • ${l['message']}'}',
              style: TextStyle(fontSize: 12, color: l['status'] == 'ok' ? Z.sub(context) : Colors.red)),
        const SizedBox(height: 16),
        if (manage)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () async {
              if (!await confirm(context, context.tr('cloud_unlink_confirm')) || !context.mounted) return;
              guarded(context, () => cloud.unlink(app.actor!));
              setState(() {});
            },
            icon: const Icon(Icons.link_off),
            label: Text(context.tr('cloud_unlink')),
          ),
      ]),
    );
  }

  static String _when(Object? iso) {
    if (iso == null) return '-';
    final t = DateTime.tryParse('$iso')?.toLocal();
    if (t == null) return '$iso';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '$t'.substring(0, 16);
  }

  Future<void> _addLogin(BuildContext context) async {
    final app = AppScope.read(context);
    final email = TextEditingController();
    final name = TextEditingController();
    final pw = TextEditingController();
    var role = 'viewer';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          compact: true,
          title: Text(c.tr('web_logins')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: c.tr('name'))),
            TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: c.tr('email'))),
            TextField(controller: pw, obscureText: true, decoration: InputDecoration(labelText: '${c.tr('password')} (8+)')),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'viewer', label: Text(c.tr('manager'))),
                ButtonSegment(value: 'admin', label: Text(c.tr('admin'))),
              ],
              selected: {role},
              onSelectionChanged: (s) => set(() => role = s.first),
            ),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('save'))),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(() => app.cloud.addLogin(app.actor!, email: email.text, password: pw.text, role: role, name: name.text.trim()),
        success: context.tr('done'));
    if (mounted) setState(() => logins = null);
  }
}

class _LinkView extends StatefulWidget {
  final VoidCallback onLinked;
  const _LinkView({required this.onLinked});
  @override
  State<_LinkView> createState() => _LinkViewState();
}

class _LinkViewState extends State<_LinkView> {
  final url = TextEditingController();
  final email = TextEditingController();
  final pw = TextEditingController();
  final pw2 = TextEditingController();
  final name = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    url.text = app.db.setting('cloud_url_default') ?? '';
    name.text = (app.core.setup.company()['owner_name'] ?? '').toString();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return PageFrame(
      title: context.tr('zdm_cloud'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        HeroBanner(label: context.tr('zdm_cloud'), value: context.tr('cloud_pitch'), colors: Z.orange),
        const SizedBox(height: 12),
        for (final k in const ['cloud_point_1', 'cloud_point_2', 'cloud_point_3', 'cloud_point_4', 'cloud_point_5'])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.check_circle_rounded, color: Z.g2, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(context.tr(k))),
            ]),
          ),
        const SizedBox(height: 12),
        if (!app.can(Perm.cloudManage))
          Text(context.tr('cloud_owner_only'))
        else ...[
          ZCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.tr('cf_title'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 4),
              Text(context.tr('cf_intro')),
              const SizedBox(height: 10),
              GradientButton(
                key: const Key('cf_setup'),
                label: context.tr('cf_run'),
                icon: Icons.rocket_launch_rounded,
                onPressed: busy
                    ? null
                    : () async {
                        final u = await cloudflareSetupDialog(context);
                        if (u != null && mounted) setState(() => url.text = u);
                      },
              ),
            ]),
          ),
          const SizedBox(height: 10),
          ZCard(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextFormField(
                  key: const Key('cloud_url'),
                  controller: url,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(labelText: context.tr('cloud_address'), hintText: 'https://zdm-cloud.example.workers.dev',
                      prefixIcon: const Icon(Icons.cloud_outlined)),
                  validator: (v) => (v ?? '').trim().startsWith('http') ? null : context.tr('cloud_address_hint'),
                ),
                TextFormField(controller: name, decoration: InputDecoration(labelText: context.tr('owner_name'), prefixIcon: const Icon(Icons.person))),
                TextFormField(
                  key: const Key('cloud_email'),
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: context.tr('owner_email'), prefixIcon: const Icon(Icons.email_outlined)),
                  validator: (v) => CloudCrypto.validEmail(CloudCrypto.normEmail(v ?? '')) ? null : context.tr('email'),
                ),
                TextFormField(
                  key: const Key('cloud_pw'),
                  controller: pw,
                  obscureText: true,
                  decoration: InputDecoration(labelText: '${context.tr('password')} (8+)', prefixIcon: const Icon(Icons.lock_outline)),
                  validator: (v) => (v ?? '').length >= 8 ? null : '8+',
                ),
                TextFormField(
                  controller: pw2,
                  obscureText: true,
                  decoration: InputDecoration(labelText: '${context.tr('password')} (again)', prefixIcon: const Icon(Icons.lock_outline)),
                  validator: (v) => v == pw.text ? null : 'Passwords do not match',
                ),
                const SizedBox(height: 8),
                Text(context.tr('cloud_password_warning'), style: TextStyle(color: Z.o2, fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                GradientButton(
                  key: const Key('cloud_link'),
                  label: busy ? '...' : context.tr('cloud_link'),
                  icon: Icons.cloud_sync_rounded,
                  onPressed: busy
                      ? null
                      : () async {
                          if (!form.currentState!.validate()) return;
                          setState(() => busy = true);
                          final ok = await guardedAsync(context, () async {
                            await app.cloud.register(app.actor!, cloudUrl: url.text, email: email.text, password: pw.text,
                                ownerName: name.text.trim().isEmpty ? null : name.text.trim());
                            await app.cloud.poll(pushSummaryNow: true);
                            return true;
                          });
                          if (!mounted) return;
                          setState(() => busy = false);
                          if (ok == true) {
                            toast(this.context, this.context.tr('cloud_linked'));
                            widget.onLinked();
                          }
                        },
                ),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ owner

/// Owner / manager: sign in with email from any phone or PC to see the
/// live dashboard, and get a cloud backup back on a new computer.
class OwnerCloudScreen extends StatefulWidget {
  const OwnerCloudScreen({super.key});
  @override
  State<OwnerCloudScreen> createState() => _OwnerCloudScreenState();
}

class _OwnerCloudScreenState extends State<OwnerCloudScreen> {
  final url = TextEditingController();
  final email = TextEditingController();
  final pw = TextEditingController();
  OwnerCloud? owner;
  Map<String, Object?>? summary;
  bool busy = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    url.text = app.db.setting('cloud_url') ?? app.db.setting('owner_cloud_url') ?? '';
    email.text = app.db.setting('owner_cloud_email') ?? '';
  }

  @override
  void dispose() {
    timer?.cancel();
    unawaited(owner?.logout());
    super.dispose();
  }

  Future<void> _login() async {
    final app = AppScope.read(context);
    setState(() => busy = true);
    final o = OwnerCloud(HttpCloudTransport(CloudCrypto.cleanUrl(url.text)));
    final ok = await guardedAsync(context, () async {
      await o.login(email.text, pw.text);
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok != true) return;
    app.db.setSetting('owner_cloud_url', CloudCrypto.cleanUrl(url.text));
    app.db.setSetting('owner_cloud_email', CloudCrypto.normEmail(email.text));
    pw.clear();
    owner = o;
    await _refresh();
    timer = Timer.periodic(const Duration(seconds: 60), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (owner == null) return;
    try {
      final s = await owner!.summary();
      if (mounted) setState(() => summary = s);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = owner;
    if (o == null) {
      return Scaffold(
        appBar: AppBar(title: Text(context.tr('owner_login'))),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
              const Center(child: Chip3D(icon: Icons.admin_panel_settings_rounded, colors: Z.orange, size: 72)),
              const SizedBox(height: 12),
              Text(context.tr('owner_login_hint'), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              TextField(controller: url, keyboardType: TextInputType.url,
                  decoration: InputDecoration(labelText: context.tr('cloud_address'), prefixIcon: const Icon(Icons.cloud_outlined))),
              TextField(key: const Key('owner_email'), controller: email, keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: context.tr('email'), prefixIcon: const Icon(Icons.email_outlined))),
              TextField(key: const Key('owner_pw'), controller: pw, obscureText: true, onSubmitted: (_) => _login(),
                  decoration: InputDecoration(labelText: context.tr('password'), prefixIcon: const Icon(Icons.lock_outline))),
              const SizedBox(height: 14),
              GradientButton(label: busy ? '...' : context.tr('login'), icon: Icons.login_rounded, onPressed: busy ? null : _login),
            ]),
          ),
        ),
      );
    }
    final s = summary;
    final dash = (s?['dash'] as Map?)?.cast<String, Object?>() ?? const {};
    final team = ((s?['team'] as List?) ?? const []).cast<Map>();
    final board = (s?['board'] as Map?)?.cast<String, Object?>() ?? const {};
    final recv = ((s?['receivables_top'] as List?) ?? const []).cast<Map>();
    final low = ((s?['low_stock'] as List?) ?? const []).cast<Map>();
    return Scaffold(
      appBar: AppBar(
        title: Text('${o.company?['name'] ?? ''}'),
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
          IconButton(tooltip: context.tr('cloud_backup'), onPressed: () => _backups(context), icon: const Icon(Icons.cloud_download)),
          IconButton(
            tooltip: context.tr('logout'),
            onPressed: () async {
              timer?.cancel();
              await o.logout();
              if (mounted) setState(() => owner = null);
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: s == null
          ? EmptyState(context.tr('owner_no_summary'), icon: Icons.hourglass_empty)
          : LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              final card = w >= 1100 ? (w - 64) / 4 : w >= 700 ? (w - 48) / 3 : (w - 34) / 2;
              return ListView(padding: const EdgeInsets.all(12), children: [
                Text('${context.tr('updated')}: ${'${s['at']}'.replaceFirst('T', ' ').substring(0, 16)}', style: TextStyle(color: Z.sub(context))),
                const SizedBox(height: 8),
                HeroBanner(
                  label: context.tr('today_sales'),
                  value: rs(dash['sales_today']),
                  minis: [
                    (context.tr('recovery'), rs(dash['recovery_today'])),
                    (context.tr('expenses'), rs(dash['expenses_today'])),
                    (context.tr('orders'), '${dash['orders_today'] ?? 0}'),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  StatCard(icon: Icons.calendar_month, label: context.tr('sales_month'), value: rs(dash['sales_month']), width: card),
                  if (dash['receivables'] != null) StatCard(icon: Icons.account_balance_wallet, label: context.tr('receivables'), value: rs(dash['receivables']), width: card, tone: 2),
                  if (dash['cash_in_hand'] != null) StatCard(icon: Icons.payments, label: context.tr('cash_in_hand'), value: rs(dash['cash_in_hand']), width: card, tone: 1),
                  if (dash['net_profit_month'] != null) StatCard(icon: Icons.trending_up, label: context.tr('net_profit_month'), value: rs(dash['net_profit_month']), width: card, tone: 3),
                  StatCard(icon: Icons.local_shipping, label: context.tr('on_road'), value: '${board['on_road'] ?? 0}', width: card),
                  StatCard(icon: Icons.check_circle, label: context.tr('delivered'), value: '${board['delivered'] ?? 0}', width: card, tone: 1),
                  StatCard(icon: Icons.pending_actions, label: context.tr('waiting_approval'), value: '${board['pending_approval'] ?? 0}', width: card, tone: 2),
                  StatCard(icon: Icons.language, label: context.tr('online_orders'), value: '${s['web_orders_today'] ?? 0}', width: card, tone: 3),
                ]),
                SectionTitle(context.tr('team_today')),
                for (final t in team)
                  ZCard(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      LetterAvatar('${t['name']}', size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${t['name']} • ${t['role']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${context.tr('visited')} ${t['visits']} • ${context.tr('orders')} ${t['orders']} (${rs(t['order_value'])}) • '
                              '${context.tr('sales')} ${rs(t['sales'])} • ${context.tr('recovery')} ${rs(t['recovery'])}',
                              style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                        ]),
                      ),
                    ]),
                  ),
                if (recv.isNotEmpty) ...[
                  SectionTitle(context.tr('top_receivables')),
                  ZCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(children: [
                      for (final r in recv)
                        Row(children: [Expanded(child: Text('${r['name']}')), Text(rs(r['balance']), style: const TextStyle(fontWeight: FontWeight.w700))]),
                    ]),
                  ),
                ],
                if (low.isNotEmpty) ...[
                  SectionTitle(context.tr('low_stock')),
                  ZCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(children: [
                      for (final r in low) Row(children: [Expanded(child: Text('${r['name']}')), Text('${r['qty_text']}', style: const TextStyle(color: Z.o2))]),
                    ]),
                  ),
                ],
              ]);
            }),
    );
  }

  /// Cloud backups: download one and restore it on this computer (for a new
  /// or replaced office PC).
  Future<void> _backups(BuildContext context) async {
    final app = AppScope.read(context);
    final list = await guardedAsync(context, () => owner!.backups());
    if (list == null || !context.mounted) return;
    final pick = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(c.tr('cloud_backup')),
        content: SizedBox(
          width: 440,
          child: list.isEmpty
              ? Text(c.tr('no_data'))
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final b in list)
                    ListTile(
                      leading: const Icon(Icons.cloud_done),
                      title: Text('${b['label'] ?? b['backup_id']}'),
                      subtitle: Text('${b['at'] ?? ''}${b['complete'] == false ? ' • incomplete' : ''}'),
                      trailing: owner!.role == 'viewer' ? null : const Icon(Icons.download),
                      onTap: owner!.role == 'viewer' ? null : () => Navigator.pop(c, b),
                    ),
                ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(c.tr('close')))],
      ),
    );
    if (pick == null || !context.mounted) return;
    if (!await confirm(context, context.tr('cloud_restore_confirm')) || !context.mounted) return;
    setState(() => busy = true);
    final ok = await guardedAsync(context, () async {
      final dir = await Directory.systemTemp.createTemp('zdm-restore');
      final path = '${dir.path}${Platform.pathSeparator}cloud.zdmbackup';
      final secret = await owner!.downloadBackup(pick['backup_id'] as String, path);
      await app.restoreFrom(path, secret);
      await dir.delete(recursive: true);
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) {
      toast(this.context, this.context.tr('restored'));
      app.changed();
      Navigator.of(this.context).popUntil((r) => r.isFirst);
    }
  }
}

// ------------------------------------------------------------ own Cloudflare

/// Puts ZDM Cloud on the customer's own free Cloudflare account. Returns the
/// new cloud link, or null if cancelled. The token is not saved anywhere.
Future<String?> cloudflareSetupDialog(BuildContext context, {bool update = false}) {
  return showDialog<String>(context: context, barrierDismissible: false, builder: (_) => _CloudflareSetup(update: update));
}

class _CloudflareSetup extends StatefulWidget {
  final bool update;
  const _CloudflareSetup({required this.update});
  @override
  State<_CloudflareSetup> createState() => _CloudflareSetupState();
}

class _CloudflareSetupState extends State<_CloudflareSetup> {
  final token = TextEditingController();
  String? step;
  String? error;
  bool busy = false;

  @override
  void dispose() {
    token.clear();
    token.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final app = AppScope.read(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await CloudflareSetup(token.text).deploy(
        accountId: app.db.setting('cf_account_id'),
        companyName: (app.core.setup.company()['name'] ?? '').toString(),
        onStep: (s) => mounted ? setState(() => step = s) : null,
      );
      app.db.setSetting('cf_account_id', r.accountId);
      app.db.setSetting('cf_account_name', r.accountName);
      app.db.setSetting('cloud_url_default', r.url);
      if (mounted) setState(() => step = 'wait_live');
      final live = await CloudflareSetup.waitUntilLive(r.url);
      if (!mounted) return;
      token.clear();
      toast(context, live ? context.tr('cf_ready') : context.tr('cf_ready_later'));
      Navigator.pop(context, r.url);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr(widget.update ? 'cf_update' : 'cf_title')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.tr(widget.update ? 'cf_update_hint' : 'cf_intro')),
            const SizedBox(height: 10),
            for (final k in const ['cf_help_1', 'cf_help_2', 'cf_help_3'])
              Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(context.tr(k))),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(CloudflareSetup.tokenHelpUrl), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(context.tr('cf_open_tokens')),
              ),
            ),
            TextField(
              key: const Key('cf_token'),
              controller: token,
              obscureText: true,
              enabled: !busy,
              decoration: InputDecoration(labelText: context.tr('cf_token'), prefixIcon: const Icon(Icons.key_rounded)),
            ),
            const SizedBox(height: 6),
            Text(context.tr('cf_token_not_saved'), style: TextStyle(color: Z.o2, fontSize: 12.5, fontWeight: FontWeight.w600)),
            if (busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(context.tr('cf_step_${step ?? 'account'}')),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: Text(context.tr('cancel'))),
        FilledButton.icon(
          key: const Key('cf_run'),
          onPressed: busy ? null : _go,
          icon: const Icon(Icons.rocket_launch_rounded),
          label: Text(context.tr(widget.update ? 'cf_update' : 'cf_run')),
        ),
      ],
    );
  }
}
