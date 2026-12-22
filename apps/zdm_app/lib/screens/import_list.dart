import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart' show pickFile, saveOrShareFile;
import '../ui/widgets.dart';

/// Adds many customers or products at once from an Excel (.xlsx) or CSV
/// file. The list is shown first; nothing is saved until the button is pressed.
class ImportListScreen extends StatefulWidget {
  final bool customers;
  /// Rows already read (tests); otherwise a file is chosen.
  final List<ImportRow>? rows;
  const ImportListScreen({super.key, required this.customers, this.rows});
  @override
  State<ImportListScreen> createState() => _ImportListScreenState();
}

class _ImportListScreenState extends State<ImportListScreen> {
  late List<ImportRow>? rows = widget.rows;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final imp = app.core.sheetImport;
    final what = widget.customers ? 'customers' : 'products';
    final columns = widget.customers ? SheetImport.customerColumns : SheetImport.productColumns;
    final good = rows?.where((r) => r.ok).length ?? 0;
    final bad = rows?.where((r) => !r.ok).toList() ?? const <ImportRow>[];
    return PageFrame(
      title: 'Add $what from Excel',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text('First row: ${columns.join(', ')}. Only Name is a must. Existing $what are left as they are.'),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            key: const Key('import_template'),
            icon: const Icon(Icons.download),
            label: const Text('Get empty list'),
            onPressed: () async {
              final to = await saveOrShareFile(context, SheetImport.template(columns), '$what-list.csv');
              if (to != null && context.mounted) toast(context, 'Saved. Fill it in Excel, then choose it here.');
            },
          ),
          FilledButton.icon(
            key: const Key('import_pick'),
            icon: const Icon(Icons.folder_open),
            label: const Text('Choose file'),
            onPressed: () async {
              final f = await pickFile(context, extensions: ['xlsx', 'csv']);
              if (f == null || !context.mounted) return;
              final r = guarded(context, () {
                final sheet = readSheet(f.bytes);
                return widget.customers ? imp.customers(sheet) : imp.products(sheet);
              });
              if (r != null) setState(() => rows = r);
            },
          ),
        ]),
        if (rows != null) ...[
          const SizedBox(height: 14),
          Text('$good to add${bad.isEmpty ? '' : ' • ${bad.length} left out'}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const Key('import_save'),
            icon: const Icon(Icons.save),
            label: Text('Add $good $what'),
            onPressed: good == 0
                ? null
                : () {
                    final n = guarded(context, () => imp.save(app.actor!, rows!));
                    if (n == null) return;
                    toast(context, '$n $what added.');
                    Navigator.of(context).maybePop();
                  },
          ),
          for (final r in [...bad, ...rows!.where((r) => r.ok)].take(300))
            ListTile(
              dense: true,
              leading: Icon(r.ok ? Icons.check_circle : Icons.error_outline, color: r.ok ? Colors.green : Colors.red),
              title: Text(r.name.isEmpty ? '(${context.tr('name')}?)' : r.name),
              subtitle: Text('Row ${r.line}${r.ok ? (r.details.isEmpty ? '' : ' • ${r.details}') : ' • ${r.problem}'}'),
            ),
          if (rows!.length > 300) Padding(padding: const EdgeInsets.all(8), child: Text('and ${rows!.length - 300} more')),
        ],
      ]),
    );
  }
}
