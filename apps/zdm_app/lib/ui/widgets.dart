import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';

String rs(Object? paisa) => Money.format((paisa as num?)?.toInt() ?? 0);

/// Message for an error from the business core, in plain words.
String errorText(Object e) {
  if (e is ZdmException) return e.message;
  if (e is LicenseError) return e.message;
  return 'Something went wrong: $e';
}

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    duration: Duration(seconds: error ? 6 : 3),
  ));
}

/// Runs a business action; shows the core's own message if it is refused.
T? guarded<T>(BuildContext context, T Function() action, {String? success}) {
  AppScope.read(context).touch();
  try {
    final r = action();
    if (success != null) toast(context, success);
    return r;
  } catch (e) {
    toast(context, errorText(e), error: true);
    return null;
  }
}

Future<T?> guardedAsync<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  AppScope.read(context).touch();
  try {
    final r = await action();
    if (success != null && context.mounted) toast(context, success);
    return r;
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
    return null;
  }
}

Future<bool> confirm(BuildContext context, String message) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(context.tr('confirm')),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('no'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('yes'))),
      ],
    ),
  );
  return r ?? false;
}

/// Money input in rupees (e.g. 1,250.50) returning paisa.
class MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool required;
  final ValueChanged<String>? onChanged;
  const MoneyField({super.key, required this.controller, required this.label, this.required = false, this.onChanged});

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label, prefixText: 'Rs '),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: onChanged,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return required ? '$label?' : null;
          return Money.parse(v!) == null ? 'Enter an amount like 1,250 or 99.50' : null;
        },
      );
}

int paisa(TextEditingController c) => Money.parse(c.text) ?? 0;
int intOf(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

class IntField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool required;
  const IntField({super.key, required this.controller, required this.label, this.required = false});
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        keyboardType: TextInputType.number,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return required ? '$label?' : null;
          return int.tryParse(v!.trim()) == null ? 'Whole number' : null;
        },
      );
}

/// Searchable list in a dialog, for choosing a customer, product, etc.
/// With [scan], a barcode typed by a USB scanner (it types and presses
/// Enter) or read with the phone camera picks the matching row at once.
Future<DbRow?> pickRow(BuildContext context, String title, List<DbRow> rows, String Function(DbRow) label,
    {String Function(DbRow)? subtitle, DbRow? Function(String code)? scan}) {
  return showDialog<DbRow>(
    context: context,
    builder: (c) {
      var q = '';
      return StatefulBuilder(builder: (c, set) {
        final shown = rows.where((r) => '${label(r)} ${subtitle?.call(r) ?? ''}'.toLowerCase().contains(q.toLowerCase())).take(200).toList();
        return AlertDialog(
          title: Row(children: [
            Expanded(child: Text(title)),
            if (scan != null && Platform.isAndroid)
              IconButton(
                key: const Key('scan_barcode'),
                tooltip: context.tr('barcode'),
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () async {
                  final code = await scanBarcode(c);
                  if (code == null || !c.mounted) return;
                  final hit = scan(code);
                  if (hit != null) {
                    Navigator.pop(c, hit);
                  } else {
                    toast(c, 'No product with barcode $code', error: true);
                  }
                },
              ),
          ]),
          content: SizedBox(
            width: 480,
            height: 460,
            child: Column(children: [
              TextField(
                  key: const Key('pick_search'),
                  autofocus: true,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search')),
                  onChanged: (v) => set(() => q = v),
                  onSubmitted: (v) {
                    final hit = scan == null || v.trim().isEmpty ? null : scan(v.trim());
                    if (hit != null) {
                      Navigator.pop(c, hit);
                    } else if (shown.length == 1) {
                      Navigator.pop(c, shown.first);
                    }
                  }),
              const SizedBox(height: 8),
              Expanded(
                child: shown.isEmpty
                    ? Center(child: Text(context.tr('no_data')))
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (c, i) => ListTile(
                          title: Text(label(shown[i])),
                          subtitle: subtitle == null ? null : Text(subtitle(shown[i])),
                          onTap: () => Navigator.pop(c, shown[i]),
                        ),
                      ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel')))],
        );
      });
    },
  );
}

/// Plain table of query rows. Columns listed in [money] show as rupees.
class RowsTable extends StatelessWidget {
  final List<DbRow> rows;
  final List<String> columns;
  final Set<String> money;
  final Map<String, String> headers;
  final void Function(DbRow)? onTap;
  const RowsTable({super.key, required this.rows, required this.columns, this.money = const {}, this.headers = const {}, this.onTap});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(context.tr('no_data'))));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columns: [for (final c in columns) DataColumn(label: Text(headers[c] ?? context.tr(c)), numeric: money.contains(c))],
        rows: [
          for (final r in rows)
            DataRow(
              onSelectChanged: onTap == null ? null : (_) => onTap!(r),
              cells: [for (final c in columns) DataCell(Text(money.contains(c) ? rs(r[c]) : '${r[c] ?? ''}'))],
            ),
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  const StatCard({super.key, required this.label, required this.value, required this.icon, this.color});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 220,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(icon, color: color ?? cs.primary, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 4),
                Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Standard page with a title and optional floating action.
class PageFrame extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? fab;
  const PageFrame({super.key, required this.title, required this.body, this.actions = const [], this.fab});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: actions,
          leading: ShellMenu.of(context) != null && !Navigator.of(context).canPop()
              ? IconButton(icon: const Icon(Icons.menu), tooltip: 'Menu', onPressed: ShellMenu.of(context))
              : null,
        ),
        body: body,
        floatingActionButton: fab,
      );
}

String today(BuildContext context) => AppScope.read(context).core.ctx.today();

/// Lets pages open the phone menu from their own app bar.
class ShellMenu extends InheritedWidget {
  final VoidCallback open;
  const ShellMenu({super.key, required this.open, required super.child});
  static VoidCallback? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellMenu>()?.open;
  @override
  bool updateShouldNotify(ShellMenu old) => false;
}

/// Opens the phone camera and returns the first barcode it reads.
Future<String?> scanBarcode(BuildContext context) => showDialog<String>(
      context: context,
      builder: (d) {
        var done = false;
        return AlertDialog(
          title: const Text('Scan barcode'),
          content: SizedBox(
            width: 320,
            height: 320,
            child: MobileScanner(onDetect: (cap) {
              final v = cap.barcodes.firstOrNull?.rawValue;
              if (v != null && !done) {
                done = true;
                Navigator.pop(d, v);
              }
            }),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel')))],
        );
      },
    );

/// Barcode lookup for [pickRow]: the product row, with the unit the code
/// belongs to (e.g. the carton barcode picks the carton) under `scan_unit_id`.
DbRow? Function(String) productScan(ZdmCore core) => (code) {
      final hit = core.products.byBarcode(code);
      if (hit == null || hit.product['active'] != 1) return null;
      return {...hit.product, 'scan_unit_id': hit.unit['id']};
    };
