import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';

/// Encrypted backups. Every backup is checked after it is written. On a
/// phone, Share sends the file to the customer's own Google Drive, Files
/// or WhatsApp; no developer account is involved.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  String? dir;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).backupDir().then((d) {
      if (mounted) setState(() => dir = d);
    });
  }

  Future<void> _backupNow({String? password}) async {
    final app = AppScope.read(context);
    setState(() => busy = true);
    final r = await guardedAsync(context, () async {
      final res = await app.core.backups.create(app.actor!, dir!, secret: password);
      await BackupService.prune(dir!, keep: int.tryParse(app.db.setting('backup_keep') ?? '') ?? 30);
      await app.copyBackupOut(res.path);
      return res;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (r == null) return;
    toast(context, 'Backup saved and checked: ${r.path.split(Platform.pathSeparator).last}');
    if (isPhone) {
      final bytes = await File(r.path).readAsBytes();
      if (!mounted) return;
      await saveOrShareFile(context, bytes, r.path.split(Platform.pathSeparator).last,
          text: 'Zahi Distribution Manager backup');
    }
  }

  Future<void> _auditFile() async {
    final app = AppScope.read(context);
    setState(() => busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // shows the wait sign first
    if (!mounted) return;
    final bytes = guarded(context, () => AuditFile(app.core).build(app.actor!));
    setState(() => busy = false);
    if (bytes == null) return;
    final name = app.businessName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    final to = await saveOrShareFile(context, bytes, 'ZDM-Audit-$name-${app.core.ctx.today()}.xlsx');
    if (to != null && mounted) toast(context, 'Audit file saved: $to');
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final history = app.core.backups.history();
    final last = app.db.setting('last_backup_at');
    final canManage = app.can(Perm.backupManage);
    return PageFrame(
      title: context.tr('backup'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: Icon(last == null ? Icons.warning_amber : Icons.verified, color: last == null ? Colors.orange : Colors.green),
            title: Text(last == null ? 'No backup yet' : 'Last backup: $last'),
            subtitle: Text('Folder: ${dir ?? '...'}\nAutomatic backup runs once a day after login.'),
            isThreeLine: true,
          ),
        ),
        if (canManage && !isPhone && !app.isFieldDevice)
          Card(
            child: ListTile(
              key: const Key('backup_copy_dir'),
              leading: const Icon(Icons.add_to_drive_rounded, color: Color(0xFF1A73E8)),
              title: const Text('Also copy every backup to Google Drive folder'),
              subtitle: Text(app.db.setting('backup_copy_dir') ??
                  'Off. Install "Google Drive for desktop" on this PC, then pick its folder here. Drive puts the backups online by itself.'),
              trailing: const Icon(Icons.edit_rounded),
              onTap: () async {
                final t = TextEditingController(text: app.db.setting('backup_copy_dir') ?? AppState.googleDriveFolder() ?? '');
                final v = await showDialog<String>(
                  context: context,
                  builder: (c) => ZDialog(
                    title: const Text('Folder for backup copies'),
                    content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(hintText: r'G:\My Drive\ZDM Backups')),
                    actions: [
                      OutlinedButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Turn off')),
                      FilledButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: Text(context.tr('save'))),
                    ],
                  ),
                );
                if (v == null) return;
                if (v.isEmpty) {
                  app.db.exec("DELETE FROM settings WHERE key = 'backup_copy_dir'");
                } else {
                  app.db.setSetting('backup_copy_dir', v);
                }
                setState(() {});
              },
            ),
          ),
        const SizedBox(height: 8),
        if (canManage)
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              key: const Key('backup_now'),
              onPressed: busy || dir == null ? null : () => _backupNow(),
              icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.backup),
              label: Text(context.tr('backup_now')),
            ),
            OutlinedButton.icon(
              onPressed: busy || dir == null
                  ? null
                  : () async {
                      final p = await _askSecret(context, 'Backup password (at least 6 characters)');
                      if (p != null) await _backupNow(password: p);
                    },
              icon: const Icon(Icons.password),
              label: const Text('Backup with my own password'),
            ),
            if (!isPhone)
              OutlinedButton.icon(
                onPressed: () async {
                  final t = await _askText(context, 'Backup folder', dir ?? '');
                  if (t != null && t.isNotEmpty) {
                    app.db.setSetting('backup_dir', t);
                    setState(() => dir = t);
                  }
                },
                icon: const Icon(Icons.folder),
                label: const Text('Change folder'),
              ),
            OutlinedButton.icon(
              onPressed: () => _showRecovery(context),
              icon: const Icon(Icons.key),
              label: Text(context.tr('recovery_code')),
            ),
            OutlinedButton.icon(
              key: const Key('restore'),
              onPressed: () => _restore(context),
              icon: const Icon(Icons.settings_backup_restore, color: Colors.red),
              label: Text(context.tr('restore')),
            ),
          ]),
        // His ask, 1.4.22: a backup is locked; this one an accountant can open.
        if (!isPhone && !app.isFieldDevice && AuditFile.allowed(app.actor!)) ...[
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              key: const Key('audit_file'),
              leading: const Icon(Icons.table_view_rounded, color: Color(0xFF1D6F42)),
              title: Text(context.tr('audit_file')),
              subtitle: const Text('All accounts of this business in one Excel file: profit, khata, bills, payments, stock. '
                  'Opens on any PC without a code, so give it only to someone you trust. '
                  'It is for checking only; keep the normal backup to restore your data.'),
              trailing: const Icon(Icons.download_rounded),
              onTap: busy ? null : _auditFile,
            ),
          ),
        ],
        const SizedBox(height: 8),
        const Text('Google Drive: on Android, tap Backup now and choose Drive in the share menu to keep a copy in your own Drive. '
            'Direct automatic upload to Google Drive is not built in yet.'),
        const SizedBox(height: 16),
        Text('History', style: Theme.of(context).textTheme.titleMedium),
        RowsTable(rows: history, columns: const ['at', 'kind', 'status', 'size', 'path', 'message']),
      ]),
    );
  }

  Future<void> _showRecovery(BuildContext context) async {
    final app = AppScope.read(context);
    if (!app.can(Perm.backupManage)) return;
    final code = app.core.backups.recoveryCode();
    await showDialog<void>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(context.tr('recovery_code')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(code, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          const Text('Write this on paper and keep it safe. Automatic backups can only be opened with this code. '
              'Zahi Tech cannot recover it for you.'),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('close')))],
      ),
    );
  }

  Future<void> _restore(BuildContext context) async {
    final app = AppScope.read(context);
    final f = await pickFile(context, extensions: ['zdmbak']);
    if (f == null || f.path == null || !context.mounted) return;
    final info = await guardedAsync(context, () => BackupService.inspect(f.path!));
    if (info == null || !context.mounted) return;
    final ok = await confirm(context,
        'Backup of "${info.company}" made ${info.createdAt} (${info.kind}).\n\nRestoring replaces ALL current data with this backup. '
        'A safety copy of the current data is kept first. Continue?');
    if (!ok || !context.mounted) return;
    final secret = await _askSecret(context, 'Recovery code or backup password');
    if (secret == null || !context.mounted) return;
    final safety = await guardedAsync(context, () => app.restoreFrom(f.path!, secret));
    if (!context.mounted) return;
    if (safety != null || app.actor == null) {
      toast(context, 'Restored. Please log in again.${safety == null ? '' : ' Safety copy: $safety'}');
      app.changed();
    }
  }
}

Future<String?> _askSecret(BuildContext context, String title) async {
  final t = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: Text(title),
      content: TextField(controller: t, obscureText: true, autofocus: true),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, t.text.trim().isEmpty ? null : t.text.trim()), child: Text(context.tr('next'))),
      ],
    ),
  );
}

Future<String?> _askText(BuildContext context, String title, String initial) async {
  final t = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: Text(title),
      content: TextField(controller: t, autofocus: true),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: Text(context.tr('save'))),
      ],
    ),
  );
}
