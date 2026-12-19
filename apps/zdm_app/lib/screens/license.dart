import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';

/// Offline license. The customer sends the activation code to Zahi Tech
/// and pastes back the signed license text. No internet is needed.
class LicenseScreen extends StatefulWidget {
  const LicenseScreen({super.key});
  @override
  State<LicenseScreen> createState() => _LicenseScreenState();
}

class _LicenseScreenState extends State<LicenseScreen> {
  final text = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.license;
    final l = st.license;
    final color = st.readOnly ? Colors.red : st.expiringSoon ? Colors.orange : Colors.green;
    return PageFrame(
      title: context.tr('license'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: Icon(st.readOnly ? Icons.lock : Icons.verified_user, color: color),
            title: Text(st.message),
            subtitle: st.readOnly ? Text(context.tr('read_only')) : null,
          ),
        ),
        if (l != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('License ${l.id}', style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('${l.businessName} • ${l.customerName}'),
                Text('Plan: ${l.plan} • Phones: ${l.maxDevices}'),
                Text('Valid until: ${l.expiresAt == null ? 'lifetime' : Clock.dateKey(l.expiresAt!)}'),
                if (l.modules.isNotEmpty) Text('Modules: ${l.modules.join(', ')}'),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        Text(context.tr('activation_code'), style: Theme.of(context).textTheme.titleMedium),
        Row(children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: SelectableText(st.activationCode,
                  key: const Key('activation_code'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 2)),
            ),
          ),
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: st.activationCode));
              if (context.mounted) toast(context, 'Copied');
            },
          ),
        ]),
        const Text('Send this code to Zahi Tech. You will receive a license text for this computer.'),
        if (licensePublicKey.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('This copy of the app was built without the Zahi Tech license key, so only the free trial works.',
                style: TextStyle(color: Colors.orange)),
          ),
        if (app.can(Perm.licenseManage)) ...[
          const SizedBox(height: 16),
          TextField(
            key: const Key('license_text'),
            controller: text,
            maxLines: 4,
            decoration: InputDecoration(labelText: context.tr('paste_license'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            FilledButton.icon(
              key: const Key('activate'),
              onPressed: () async {
                final r = await guardedAsync(context, () => app.core.activateLicense(app.actor!, text.text.trim()));
                if (r != null && context.mounted) {
                  await app.refreshLicense();
                  app.shareLicense();
                  if (!context.mounted) return;
                  toast(context, 'License activated: ${r.plan}');
                  text.clear();
                }
              },
              icon: const Icon(Icons.verified),
              label: Text(context.tr('activate')),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final f = await pickFile(context);
                if (f != null) text.text = String.fromCharCodes(f.bytes).trim();
              },
              icon: const Icon(Icons.file_open),
              label: const Text('Open license file'),
            ),
          ]),
        ],
      ]),
    );
  }
}
