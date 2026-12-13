import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';
import 'stock_count.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String? location;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final summary = core.stock.stockSummary(locationId: location);
    String qty(DbRow r) => core.products.describeQty(r['id'] as String, r['qty'] as int);
    return DefaultTabController(
      length: 4,
      child: PageFrame(
        title: context.tr('stock'),
        actions: [
          if (app.can(Perm.stockAdjust))
            IconButton(tooltip: context.tr('adjust'), icon: const Icon(Icons.tune), onPressed: () => _adjust(context)),
          if (app.can(Perm.stockAdjust))
            IconButton(
              key: const Key('stock_count'),
              tooltip: 'Stock count',
              icon: const Icon(Icons.fact_check),
              onPressed: () async {
                final locs = [
                  ...core.stock.warehouses(),
                  for (final v in core.vehicles.all()) {'id': v['location_id'], 'name': '${context.tr('vehicle')} ${v['number']}'},
                ];
                final l = location != null ? {'id': location} : await pickRow(context, 'Count which place?', locs, (r) => r['name'] as String);
                if (l != null && context.mounted) {
                  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StockCountScreen(locationId: l['id'] as String)));
                  setState(() {});
                }
              },
            ),
          if (app.can(Perm.stockManage)) ...[
            IconButton(tooltip: 'Transfer', icon: const Icon(Icons.swap_horiz), onPressed: () => _transfer(context)),
            IconButton(tooltip: '${context.tr('add')} ${context.tr('warehouse')}', icon: const Icon(Icons.add_business), onPressed: () => _warehouse(context)),
          ],
        ],
        body: Column(children: [
          const TabBar(isScrollable: true, tabs: [Tab(text: 'Summary'), Tab(text: 'Low stock'), Tab(text: 'Expiry'), Tab(text: 'Movements')]),
          Expanded(
            child: TabBarView(children: [
              ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: 320,
                    child: DropdownButtonFormField<String?>(
                      initialValue: location,
                      decoration: const InputDecoration(labelText: 'Location'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('All warehouses and vehicles')),
                        for (final w in core.stock.warehouses()) DropdownMenuItem(value: w['id'] as String, child: Text(w['name'] as String)),
                        for (final v in core.vehicles.all())
                          DropdownMenuItem(value: v['location_id'] as String, child: Text('${context.tr('vehicle')} ${v['number']}')),
                      ],
                      onChanged: (v) => setState(() => location = v),
                    ),
                  ),
                ),
                if (location == null && app.can(Perm.pricesView))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('${context.tr('stock_value')}: ${rs(summary.fold<int>(0, (a, r) => a + ((r['pool_value'] as int?) ?? 0)))}',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                RowsTable(
                  rows: [for (final r in summary) {...r, 'stock': qty(r)}],
                  columns: ['sku', 'name', 'stock', 'min_stock', if (location == null && app.can(Perm.pricesView)) 'pool_value'],
                  headers: const {'pool_value': 'Value', 'min_stock': 'Min'},
                  money: const {'pool_value'},
                ),
              ]),
              ListView(children: [
                RowsTable(
                  rows: [for (final r in core.stock.lowStock()) {...r, 'stock': qty(r)}],
                  columns: const ['sku', 'name', 'stock', 'min_stock'],
                  headers: const {'min_stock': 'Min'},
                ),
              ]),
              ListView(children: [
                RowsTable(rows: core.stock.expiring(withinDays: 60), columns: const ['name', 'batch_no', 'expiry_date', 'location', 'qty']),
              ]),
              ListView(children: [
                RowsTable(
                  rows: core.stock.movements(limit: 300),
                  columns: const ['date', 'txn_type', 'product', 'qty', 'from_name', 'to_name', 'reason'],
                  headers: const {'from_name': 'From', 'to_name': 'To', 'txn_type': 'Type'},
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _warehouse(BuildContext context) async {
    final app = AppScope.read(context);
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${context.tr('add')} ${context.tr('warehouse')}'),
        content: TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, guarded(c, () => app.core.stock.createWarehouse(app.actor!, name.text.trim())) != null),
              child: Text(context.tr('save'))),
        ],
      ),
    );
    if (ok == true) setState(() {});
  }

  /// Damaged, expired, missing or found stock. A reason is required and
  /// the change is written to the audit log and the ledger.
  Future<void> _adjust(BuildContext context) async {
    final app = AppScope.read(context);
    var loc = app.core.stock.warehouses().firstOrNull?['id'] as String?;
    var kind = 'damaged';
    final reason = TextEditingController();
    final lines = <QtyLine>[];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(context.tr('adjust')),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                LocationPicker(value: loc, vehicles: true, onChanged: (v) => set(() => loc = v)),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(value: 'damaged', child: Text('Damaged (stock out)')),
                    DropdownMenuItem(value: 'expired', child: Text('Expired (stock out)')),
                    DropdownMenuItem(value: 'missing', child: Text('Missing (stock out)')),
                    DropdownMenuItem(value: 'write_off', child: Text('Write off (stock out)')),
                    DropdownMenuItem(value: 'found', child: Text('Found (stock in)')),
                  ],
                  onChanged: (v) => set(() => kind = v!),
                ),
                TextField(controller: reason, decoration: InputDecoration(labelText: context.tr('reason'))),
                const SizedBox(height: 8),
                LinesEditor(lines: lines, stockAt: loc, onChanged: () => set(() {})),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: loc == null
                  ? null
                  : () => Navigator.pop(
                      c,
                      guarded(c, () => app.core.stock.adjust(app.actor!, locationId: loc!, kind: kind, reason: reason.text,
                              lines: [for (final l in lines) (productId: l.productId, baseQty: l.baseQty, batchId: null)])) !=
                          null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      toast(context, context.tr('saved'));
      setState(() {});
    }
  }

  Future<void> _transfer(BuildContext context) async {
    final app = AppScope.read(context);
    final w = app.core.stock.warehouses();
    String? from = w.firstOrNull?['id'] as String?;
    String? to = w.length > 1 ? w[1]['id'] as String : null;
    final note = TextEditingController();
    final lines = <QtyLine>[];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Transfer between warehouses'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                LocationPicker(value: from, label: 'From', onChanged: (v) => set(() => from = v)),
                LocationPicker(value: to, label: 'To', onChanged: (v) => set(() => to = v)),
                TextField(controller: note, decoration: InputDecoration(labelText: context.tr('notes'))),
                const SizedBox(height: 8),
                LinesEditor(lines: lines, stockAt: from, onChanged: () => set(() {})),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: from == null || to == null
                  ? null
                  : () => Navigator.pop(
                      c,
                      guarded(c, () => app.core.stock.transferNote(app.actor!, from: from!, to: to!, note: note.text,
                              lines: [for (final l in lines) (productId: l.productId, baseQty: l.baseQty, batchId: null)])) !=
                          null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      toast(context, context.tr('saved'));
      setState(() {});
    }
  }
}
