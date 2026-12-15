import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:zdm_license/signing.dart';

import 'generator.dart';
import 'ui.dart';

void main() => runApp(GeneratorApp(generator: Generator.standard()));

/// Kept for older references; the brand colour is now the Zahi green.
const zahiBlue = G.g2;

class GeneratorApp extends StatelessWidget {
  final Generator generator;
  const GeneratorApp({super.key, required this.generator});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Zahi Tech License Generator',
        debugShowCheckedModeBanner: false,
        theme: generatorTheme(),
        home: HomePage(generator: generator),
      );
}

String _err(Object e) => e is LicenseError ? e.message : '$e';

void _toast(BuildContext c, String m, {bool error = false}) => ScaffoldMessenger.of(c)
    .showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red.shade700 : null));

String _day(Object? iso) => iso == null ? 'never' : '$iso'.split('T').first;

class HomePage extends StatefulWidget {
  final Generator generator;
  const HomePage({super.key, required this.generator});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Generator get g => widget.generator;
  bool loading = true;
  bool busy = false;
  bool show = false;
  final pass = TextEditingController();
  final pass2 = TextEditingController();

  @override
  void initState() {
    super.initState();
    g.load().catchError((Object e) {
      if (mounted) _toast(context, _err(e), error: true);
    }).whenComplete(() {
      if (mounted) setState(() => loading = false);
    });
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) _toast(context, _err(e), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (g.unlocked) return IssuePage(generator: g, onLock: () => setState(g.lock));
    final first = !g.hasKey;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final form = GCard(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle(first ? Icons.key_rounded : Icons.lock_open_rounded, first ? 'Create the Zahi Tech signing key' : 'Unlock the signing key',
            sub: first ? 'This is done once on this PC' : 'Enter the key password to start', colors: first ? G.orange : G.green),
        Text(
          first
              ? 'The key signs every license you sell. It is saved encrypted on this PC. Choose a strong password (10+ characters). '
                  'If the password or the file is lost, licenses for existing customers cannot be renewed.'
              : 'Key file on this PC:',
          style: const TextStyle(color: G.muted, height: 1.45),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: G.bg, borderRadius: BorderRadius.circular(12)),
          child: Text(g.keyFile.path, style: const TextStyle(fontSize: 12, color: G.ink, fontWeight: FontWeight.w500)),
        ),
        const SizedBox(height: 18),
        TextField(
          key: const Key('pass'),
          controller: pass,
          obscureText: !show,
          decoration: InputDecoration(
            labelText: 'Key password',
            prefixIcon: const Icon(Icons.lock_rounded, color: G.g2),
            suffixIcon: IconButton(icon: Icon(show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => show = !show)),
          ),
          onSubmitted: first ? null : (_) => _unlock(),
        ),
        if (first) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('pass2'),
            controller: pass2,
            obscureText: !show,
            decoration: const InputDecoration(labelText: 'Password again', prefixIcon: Icon(Icons.lock_outline_rounded, color: G.g2)),
          ),
        ],
        const SizedBox(height: 20),
        GradientButton(
          key: const Key('go'),
          busy: busy,
          icon: first ? Icons.key_rounded : Icons.lock_open_rounded,
          label: first ? 'Create key' : 'Unlock',
          onPressed: first ? _create : _unlock,
        ),
        if (first) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: busy ? null : _import, icon: const Icon(Icons.file_open_rounded), label: const Text('Use a key file from my backup')),
        ],
      ]),
    );
    final hero = Container(
      decoration: BoxDecoration(gradient: G.grad(G.green)),
      padding: const EdgeInsets.all(40),
      child: Stack(children: [
        Positioned(right: -80, top: -60, child: _bubble(260)),
        Positioned(left: -40, bottom: -70, child: _bubble(200)),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          const BrandMark(size: 64),
          const SizedBox(height: 22),
          const Text('Zahi Tech\nLicense Generator',
              style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800, height: 1.15)),
          const SizedBox(height: 10),
          Text('Make signed licenses for Zahi Distribution Manager customers.',
              style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 15)),
          const SizedBox(height: 26),
          for (final (i, t) in [
            (Icons.verified_rounded, 'Each license works only on the customer\'s own computer'),
            (Icons.phone_android_rounded, 'Choose plan, phones allowed and how long it lasts'),
            (Icons.shield_rounded, 'The signing key never leaves this PC'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(11)),
                  child: Icon(i, color: Colors.white, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
              ]),
            ),
        ]),
      ]),
    );
    if (wide) {
      return Scaffold(
        body: Row(children: [
          Expanded(flex: 5, child: hero),
          Expanded(
            flex: 6,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 500), child: form),
              ),
            ),
          ),
        ]),
      );
    }
    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        SizedBox(height: 360, child: hero),
        Padding(padding: const EdgeInsets.all(16), child: form),
      ]),
    );
  }

  static Widget _bubble(double s) =>
      Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .09)));

  Future<void> _unlock() => _run(() async {
        await g.unlock(pass.text);
        pass.clear();
      });

  Future<void> _create() => _run(() async {
        final pub = await g.createKey(pass.text, pass2.text);
        pass.clear();
        pass2.clear();
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (c) => AlertDialog(
            icon: const Chip3D(Icons.check_rounded, size: 58),
            title: const Text('Signing key created'),
            content: SizedBox(
              width: 540,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Saved at ${g.keyFile.path}', style: const TextStyle(color: G.muted)),
                const SizedBox(height: 10),
                const _Warn('Copy this file to a USB drive and keep it with the password in a safe place. Never put it in GitHub or in the customer app.'),
                const SizedBox(height: 14),
                const Text('Public key (goes into the customer app build as ZDM_LICENSE_PUBLIC_KEY):', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                _KeyBox(pub),
              ]),
            ),
            actions: [
              OutlinedButton.icon(
                  onPressed: () => Clipboard.setData(ClipboardData(text: pub)), icon: const Icon(Icons.copy_rounded), label: const Text('Copy public key')),
              FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
            ],
          ),
        );
      });

  Future<void> _import() => _run(() async {
        final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
        final f = r?.files.firstOrNull;
        if (f == null) return;
        final bytes = f.bytes ?? await File(f.path!).readAsBytes();
        await g.importKey(utf8.decode(bytes), pass.text);
        pass.clear();
      });
}

class _Warn extends StatelessWidget {
  final String text;
  const _Warn(this.text);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFFFF4E8), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFFED7AA))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber_rounded, color: G.o2),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w600, height: 1.4))),
        ]),
      );
}

class _KeyBox extends StatelessWidget {
  final String text;
  final Key? textKey;
  const _KeyBox(this.text, {this.textKey});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: G.ink, borderRadius: BorderRadius.circular(14)),
        child: SelectableText(text, key: textKey, style: const TextStyle(fontFamily: 'Consolas', fontFamilyFallback: ['Courier New', 'monospace'], fontSize: 12.5, color: Color(0xFFB7F7CF), height: 1.45)),
      );
}

class IssuePage extends StatefulWidget {
  final Generator generator;
  final VoidCallback onLock;
  const IssuePage({super.key, required this.generator, required this.onLock});
  @override
  State<IssuePage> createState() => _IssuePageState();
}

class _IssuePageState extends State<IssuePage> {
  Generator get g => widget.generator;
  final customer = TextEditingController();
  final business = TextEditingController();
  final phone = TextEditingController();
  final code = TextEditingController();
  final devices = TextEditingController(text: '3');
  final days = TextEditingController(text: '365');
  final notes = TextEditingController();
  final search = TextEditingController();
  String plan = 'standard';
  final modules = <String>{};
  String? lastText;
  String? lastId;
  bool busy = false;
  int tab = 0;

  static const _tabs = [
    (Icons.add_card_rounded, 'New license', G.green),
    (Icons.receipt_long_rounded, 'Issued licenses', G.blue),
    (Icons.key_rounded, 'Public key', G.orange),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final body = [_issueTab, _listTab, _keyTab][tab]();
    if (wide) {
      return Scaffold(
        body: Row(children: [
          _sidebar(),
          Expanded(child: SafeArea(child: body)),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: const Row(children: [BrandMark(size: 36), SizedBox(width: 10), Text('License Generator')]),
        actions: [if (!widget.generator.builtIn) IconButton(tooltip: 'Lock', icon: const Icon(Icons.lock_rounded), onPressed: widget.onLock)],
      ),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        backgroundColor: Colors.white,
        indicatorColor: G.soft,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), label: t.$2)],
      ),
    );
  }

  Widget _sidebar() => Container(
        width: 260,
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Row(children: [
            BrandMark(size: 44),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Zahi Tech', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: G.ink)),
                Text('License Generator', style: TextStyle(fontSize: 12, color: G.muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 30),
          for (final (i, t) in _tabs.indexed) _navItem(i, t.$1, t.$2),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: G.soft, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              const Icon(Icons.lock_open_rounded, color: G.g2),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(widget.generator.builtIn ? 'Zahi Tech key built in' : 'Key unlocked',
                      style: const TextStyle(fontWeight: FontWeight.w700, color: G.ink))),
              if (!widget.generator.builtIn)
                IconButton(key: const Key('lock'), tooltip: 'Lock', icon: const Icon(Icons.lock_rounded, color: G.g2), onPressed: widget.onLock),
            ]),
          ),
        ]),
      );

  Widget _navItem(int i, IconData icon, String label) {
    final on = tab == i;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: on ? G.grad(G.green) : null,
            borderRadius: BorderRadius.circular(16),
            boxShadow: on ? [BoxShadow(color: G.g2.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 6))] : null,
          ),
          child: InkWell(
            key: Key('tab_$i'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => tab = i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(children: [
                Icon(icon, color: on ? Colors.white : G.muted, size: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: on ? Colors.white : G.ink, fontWeight: on ? FontWeight.w800 : FontWeight.w600)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String title, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: G.ink)),
          Text(sub, style: const TextStyle(color: G.muted)),
        ]),
      );

  Widget _issueTab() => LayoutBuilder(builder: (context, c) {
        final two = c.maxWidth >= 1100;
        final left = Column(children: [
          GCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const CardTitle(Icons.storefront_rounded, 'Customer', sub: 'Who is buying the license'),
              _grid([
                _f('customer', customer, 'Customer name', Icons.person_rounded),
                _f('business', business, 'Business name', Icons.store_rounded),
                _f('phone', phone, 'Phone', Icons.phone_rounded),
                _f('code', code, 'Activation code (XXXX-XXXX-XXXX-XXXX)', Icons.qr_code_2_rounded),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          GCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const CardTitle(Icons.workspace_premium_rounded, 'Plan and limits', sub: 'What the customer paid for', colors: G.orange),
              const Text('Plan', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final p in licensePlans)
                  ChoiceChip(
                    key: Key('plan_$p'),
                    label: Text(p[0].toUpperCase() + p.substring(1)),
                    selected: plan == p,
                    onSelected: (_) => setState(() => plan = p),
                  ),
              ]),
              const SizedBox(height: 16),
              _grid([
                _f('devices', devices, 'Phones allowed', Icons.phone_android_rounded, number: true),
                _f('days', days, 'Valid days (0 = lifetime)', Icons.event_rounded, number: true),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (d, l) in [('30', '1 month'), ('90', '3 months'), ('180', '6 months'), ('365', '1 year'), ('0', 'Lifetime')])
                  ActionChip(label: Text(l), onPressed: () => setState(() => days.text = d)),
              ]),
              const SizedBox(height: 16),
              const Text('Modules (none selected = all modules)', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final m in licenseModules)
                  FilterChip(
                    label: Text(m.replaceAll('_', ' ')),
                    selected: modules.contains(m),
                    onSelected: (on) => setState(() => on ? modules.add(m) : modules.remove(m)),
                  ),
              ]),
              const SizedBox(height: 16),
              _f('notes', notes, 'Notes (payment, invoice no.)', Icons.sticky_note_2_rounded),
            ]),
          ),
        ]);
        final right = GCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const CardTitle(Icons.verified_rounded, 'License', sub: 'Check, then make it', colors: G.blue),
            _sumRow('Business', business.text.isEmpty ? '—' : business.text),
            _sumRow('Plan', plan[0].toUpperCase() + plan.substring(1)),
            _sumRow('Phones', devices.text),
            _sumRow('Valid', days.text.trim() == '0' ? 'Lifetime' : '${days.text} days'),
            _sumRow('Modules', modules.isEmpty ? 'All' : '${modules.length} selected'),
            const SizedBox(height: 16),
            GradientButton(key: const Key('issue'), busy: busy, icon: Icons.verified_rounded, label: 'Make license', onPressed: _issue),
            if (lastText != null) ...[
              const SizedBox(height: 20),
              Row(children: [
                const Icon(Icons.check_circle_rounded, color: G.g2),
                const SizedBox(width: 8),
                Expanded(child: Text('License ${lastId ?? ''} is ready', style: const TextStyle(fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 6),
              const Text('Send this text to the customer. They paste it on the License screen.', style: TextStyle(color: G.muted)),
              const SizedBox(height: 10),
              _KeyBox(lastText!, textKey: const Key('license_out')),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: lastText!));
                      if (mounted) _toast(this.context, 'Copied');
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy')),
                OutlinedButton.icon(
                    onPressed: () => _saveText(lastText!, 'zdm-license.txt'), icon: const Icon(Icons.save_alt_rounded), label: const Text('Save as file')),
              ]),
            ],
          ]),
        );
        return ListView(padding: const EdgeInsets.all(24), children: [
          _header('New license', 'Fill in the customer, pick the plan and make a signed license.'),
          if (two)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: left),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: right),
            ])
          else ...[
            left,
            const SizedBox(height: 16),
            right,
          ],
        ]);
      });

  Widget _grid(List<Widget> children) => LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth >= 560 ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 12) / cols;
          return Wrap(spacing: 12, runSpacing: 12, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
        },
      );

  Widget _sumRow(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Text(k, style: const TextStyle(color: G.muted)),
          const SizedBox(width: 12),
          Expanded(child: Text(v, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _f(String key, TextEditingController c, String label, IconData icon, {bool number = false}) => TextField(
        key: Key(key),
        controller: c,
        keyboardType: number ? TextInputType.number : null,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon, color: G.g2)),
      );

  Future<void> _issue() async {
    setState(() => busy = true);
    try {
      final r = await g.issue(
        customerName: customer.text,
        businessName: business.text,
        phone: phone.text,
        activationCode: code.text,
        plan: plan,
        maxDevices: int.tryParse(devices.text.trim()) ?? -1,
        days: int.tryParse(days.text.trim()) ?? -1,
        modules: modules.toList(),
        notes: notes.text,
      );
      setState(() {
        lastText = r.text;
        lastId = r.license.id;
      });
      if (mounted) _toast(context, 'License ${r.license.id} made for ${r.license.businessName}');
    } catch (e) {
      if (mounted) _toast(context, _err(e), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveText(String text, String name) async {
    try {
      final path = await FilePicker.platform.saveFile(fileName: name, bytes: utf8.encode(text));
      if (path != null) {
        final f = File(path);
        if (!f.existsSync() || f.lengthSync() == 0) await f.writeAsString(text);
        if (mounted) _toast(context, 'Saved $path');
      }
    } catch (e) {
      if (mounted) _toast(context, _err(e), error: true);
    }
  }

  Widget _listTab() => FutureBuilder(
        future: g.issued(),
        builder: (c, snap) {
          final all = snap.data ?? const [];
          final now = DateTime.now();
          DateTime? exp(Map<String, Object?> r) => r['expires_at'] == null ? null : DateTime.tryParse('${r['expires_at']}');
          final active = all.where((r) => exp(r) == null || exp(r)!.isAfter(now)).length;
          final soon = all.where((r) {
            final e = exp(r);
            return e != null && e.isAfter(now) && e.difference(now).inDays <= 30;
          }).length;
          final q = search.text.trim().toLowerCase();
          final rows = q.isEmpty
              ? all
              : all.where((r) => '${r['business']} ${r['customer']} ${r['id']} ${r['machine']}'.toLowerCase().contains(q)).toList();
          return ListView(padding: const EdgeInsets.all(24), children: [
            Row(children: [
              Expanded(child: _header('Issued licenses', 'Every license made on this PC.')),
              OutlinedButton.icon(
                  onPressed: () async => _saveText(await g.log.csv(), 'issued-licenses.csv'),
                  icon: const Icon(Icons.table_view_rounded),
                  label: const Text('Export CSV')),
            ]),
            Wrap(spacing: 12, runSpacing: 12, children: [
              _stat('Licenses', '${all.length}', Icons.receipt_long_rounded, G.green),
              _stat('Active', '$active', Icons.verified_rounded, G.blue),
              _stat('Ending in 30 days', '$soon', Icons.timer_rounded, G.orange),
            ]),
            const SizedBox(height: 16),
            TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Search business, customer or code', prefixIcon: Icon(Icons.search_rounded, color: G.g2)),
            ),
            const SizedBox(height: 14),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Column(children: [
                  Chip3D(Icons.inbox_rounded, colors: [Color(0xFFCBD5E1), Color(0xFF64748B)], size: 58),
                  SizedBox(height: 12),
                  Text('No licenses yet', style: TextStyle(color: G.muted, fontWeight: FontWeight.w600)),
                ]),
              ),
            for (final r in rows) _licenseCard(r, exp(r), now),
          ]);
        },
      );

  Widget _stat(String label, String value, IconData icon, List<Color> colors) => SizedBox(
        width: 230,
        child: GCard(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Chip3D(icon, colors: colors, size: 46),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: G.ink)),
              Text(label, style: const TextStyle(color: G.muted, fontSize: 12.5)),
            ]),
          ]),
        ),
      );

  Widget _licenseCard(Map<String, Object?> r, DateTime? e, DateTime now) {
    final ended = e != null && !e.isAfter(now);
    final soon = e != null && !ended && e.difference(now).inDays <= 30;
    final name = '${r['business']}';
    return GCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Chip3D(Icons.storefront_rounded, colors: ended ? G.red : G.green, size: 46),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$name • ${r['customer']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text('${r['id']} • ${r['plan']} • phones ${r['max_devices']} • ${r['machine']}', style: const TextStyle(color: G.muted, fontSize: 12.5)),
            Text('Issued ${_day(r['issued_at'])} • ends ${_day(r['expires_at'])}', style: const TextStyle(color: G.muted, fontSize: 12.5)),
          ]),
        ),
        Badge2(ended ? 'Ended' : soon ? 'Ends soon' : 'Active', color: ended ? Colors.red : soon ? G.o2 : G.g2),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Copy license text',
          icon: const Icon(Icons.copy_rounded),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: '${r['text']}'));
            if (mounted) _toast(context, 'Copied');
          },
        ),
      ]),
    );
  }

  Widget _keyTab() => ListView(padding: const EdgeInsets.all(24), children: [
        _header('Public key', 'Safe to share. It goes into the customer app build.'),
        GCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const CardTitle(Icons.key_rounded, 'Public key', sub: 'GitHub secret ZDM_LICENSE_PUBLIC_KEY', colors: G.orange),
            _KeyBox(g.publicKey ?? '', textKey: const Key('pubkey')),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: g.publicKey ?? ''));
                  if (mounted) _toast(context, 'Copied');
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy public key'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        GCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const CardTitle(Icons.shield_rounded, 'Private key file', sub: 'Stays on this PC', colors: G.red),
            Text(g.keyFile.path, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            const _Warn('Keep a copy of this file and its password offline. Never send it to anyone or put it in GitHub.'),
          ]),
        ),
      ]);
}
