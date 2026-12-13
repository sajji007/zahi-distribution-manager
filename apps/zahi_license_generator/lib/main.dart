import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:zdm_license/signing.dart';

import 'generator.dart';

void main() => runApp(GeneratorApp(generator: Generator.standard()));

const zahiBlue = Color(0xFF1E5AA8);

class GeneratorApp extends StatelessWidget {
  final Generator generator;
  const GeneratorApp({super.key, required this.generator});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Zahi Tech License Generator',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: zahiBlue, primary: zahiBlue),
          inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
          appBarTheme: const AppBarTheme(backgroundColor: zahiBlue, foregroundColor: Colors.white),
        ),
        home: HomePage(generator: generator),
      );
}

String _err(Object e) => e is LicenseError ? e.message : '$e';

void _toast(BuildContext c, String m, {bool error = false}) => ScaffoldMessenger.of(c)
    .showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red.shade700 : null));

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
    return Scaffold(
      appBar: AppBar(title: const Text('Zahi Tech License Generator')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
            Text(first ? 'Create the Zahi Tech signing key' : 'Unlock the signing key', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(first
                ? 'This is done once. The key signs every license you sell. It is saved encrypted on this PC at:\n${g.keyFile.path}\n'
                    'Choose a strong password (10+ characters). If the password or the file is lost, licenses for existing customers cannot be renewed.'
                : 'Key file: ${g.keyFile.path}'),
            const SizedBox(height: 16),
            TextField(key: const Key('pass'), controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Key password'),
                onSubmitted: first ? null : (_) => _unlock()),
            if (first) ...[
              const SizedBox(height: 8),
              TextField(key: const Key('pass2'), controller: pass2, obscureText: true, decoration: const InputDecoration(labelText: 'Password again')),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('go'),
              onPressed: busy ? null : (first ? _create : _unlock),
              child: Padding(padding: const EdgeInsets.all(10), child: Text(busy ? 'Please wait…' : first ? 'Create key' : 'Unlock')),
            ),
            if (first) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: busy ? null : _import, icon: const Icon(Icons.file_open), label: const Text('Use a key file from my backup')),
            ],
          ]),
        ),
      ),
    );
  }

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
            title: const Text('Signing key created'),
            content: SizedBox(
              width: 520,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Saved at ${g.keyFile.path}'),
                const SizedBox(height: 8),
                const Text('Copy this file to a USB drive and keep it with the password in a safe place. Never put it in GitHub or in the customer app.'),
                const SizedBox(height: 12),
                const Text('Public key (goes into the customer app build as ZDM_LICENSE_PUBLIC_KEY):'),
                SelectableText(pub, style: const TextStyle(fontFamily: 'monospace')),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: pub)), child: const Text('Copy public key')),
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
  String plan = 'standard';
  final modules = <String>{};
  String? lastText;
  bool busy = false;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Zahi Tech License Generator'),
            bottom: const TabBar(labelColor: Colors.white, unselectedLabelColor: Colors.white70, tabs: [
              Tab(text: 'New license'),
              Tab(text: 'Issued licenses'),
              Tab(text: 'Public key'),
            ]),
            actions: [IconButton(tooltip: 'Lock', icon: const Icon(Icons.lock), onPressed: widget.onLock)],
          ),
          body: TabBarView(children: [_issueTab(), _listTab(), _keyTab()]),
        ),
      );

  Widget _issueTab() => ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 12, runSpacing: 12, children: [
          _f('customer', customer, 'Customer name'),
          _f('business', business, 'Business name'),
          _f('phone', phone, 'Phone'),
          _f('code', code, 'Activation code from the customer (XXXX-XXXX-XXXX-XXXX)'),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              initialValue: plan,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Plan'),
              items: [for (final p in licensePlans) DropdownMenuItem(value: p, child: Text(p))],
              onChanged: (v) => setState(() => plan = v!),
            ),
          ),
          _f('devices', devices, 'Phones allowed', width: 160, number: true),
          _f('days', days, 'Valid days (0 = lifetime)', width: 200, number: true),
          _f('notes', notes, 'Notes (payment, invoice no.)', width: 460),
        ]),
        const SizedBox(height: 12),
        const Text('Modules (none selected = all modules)'),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final m in licenseModules)
            FilterChip(label: Text(m.replaceAll('_', ' ')), selected: modules.contains(m), onSelected: (on) => setState(() => on ? modules.add(m) : modules.remove(m))),
        ]),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(key: const Key('issue'), onPressed: busy ? null : _issue, icon: const Icon(Icons.verified), label: const Text('Make license')),
        ),
        if (lastText != null) ...[
          const SizedBox(height: 16),
          const Text('Send this license text to the customer. They paste it on the License screen.'),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            color: Colors.grey.shade100,
            child: SelectableText(lastText!, key: const Key('license_out'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: lastText!));
                  if (mounted) _toast(context, 'Copied');
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy')),
            OutlinedButton.icon(onPressed: () => _saveText(lastText!, 'zdm-license.txt'), icon: const Icon(Icons.save), label: const Text('Save as file')),
          ]),
        ],
      ]);

  Widget _f(String key, TextEditingController c, String label, {double width = 300, bool number = false}) => SizedBox(
        width: width,
        child: TextField(key: Key(key), controller: c, keyboardType: number ? TextInputType.number : null, decoration: InputDecoration(labelText: label)),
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
      setState(() => lastText = r.text);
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
          final rows = snap.data ?? const [];
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Text('${rows.length} licenses'),
                const Spacer(),
                OutlinedButton.icon(
                    onPressed: () async => _saveText(await g.log.csv(), 'issued-licenses.csv'), icon: const Icon(Icons.table_view), label: const Text('Export CSV')),
              ]),
            ),
            Expanded(
              child: ListView(children: [
                for (final r in rows)
                  ListTile(
                    title: Text('${r['business']} • ${r['customer']}'),
                    subtitle: Text('${r['id']} • ${r['plan']} • phones ${r['max_devices']} • ${r['machine']}\n'
                        'issued ${'${r['issued_at']}'.split('T').first} • expires ${r['expires_at'] == null ? 'never' : '${r['expires_at']}'.split('T').first}'),
                    isThreeLine: true,
                    trailing: IconButton(
                        tooltip: 'Copy license text',
                        icon: const Icon(Icons.copy),
                        onPressed: () => Clipboard.setData(ClipboardData(text: '${r['text']}'))),
                  ),
              ]),
            ),
          ]);
        },
      );

  Widget _keyTab() => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Public key. It is safe to share and goes into the customer app build (GitHub secret ZDM_LICENSE_PUBLIC_KEY).'),
        const SizedBox(height: 8),
        SelectableText(g.publicKey ?? '', key: const Key('pubkey'), style: const TextStyle(fontFamily: 'monospace')),
        const SizedBox(height: 8),
        Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: g.publicKey ?? '')), icon: const Icon(Icons.copy), label: const Text('Copy'))),
        const Divider(height: 32),
        Text('Private key file: ${g.keyFile.path}'),
        const Text('Keep a copy of this file and its password offline. Never send it to anyone or put it in GitHub.'),
      ]);
}
