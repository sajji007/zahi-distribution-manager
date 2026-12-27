import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';
import 'opening_stock.dart';
import 'purchases.dart' show PurchaseForm;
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
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: FitTabBar(['Summary', 'Low stock', 'Expiry', 'Movements']),
          ),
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
                // His ask, after 1.4.23: old godown stock without touching cash, supplier or profit.
                if (app.can(Perm.setup) && !app.viewOnly && core.stock.warehouses().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.icon(
                        key: const Key('opening_stock'),
                        onPressed: () async {
                          final w = core.stock.warehouses();
                          final l = w.length == 1 ? w.first : await pickRow(context, context.tr('warehouse'), w, (r) => r['name'] as String);
                          if (l == null || !context.mounted) return;
                          await Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: OpeningStockScreen(locationId: l['id'] as String))));
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.warehouse_rounded),
                        label: Text(context.tr('opening_stock')),
                      ),
                    ),
                  ),
                // 1.4.8: low stock with a buying plan, one tap from Stock.
                if (core.stock.lowStock().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Card(
                      child: ListTile(
                        key: const Key('low_stock_plan'),
                        leading: Icon(Icons.warning_amber_rounded, color: Z.o2),
                        title: Text('${core.stock.lowStock().length} item(s) low or out of stock'),
                        subtitle: const Text('See which items are low'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const LowStockPlanScreen())))
                            .then((_) => setState(() {})),
                      ),
                    ),
                  ),
                // 1.4.11: small boxes on top and small tiles (same look as Products).
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    if (app.can(Perm.pricesView)) ...[
                      _miniStat(context, 'Stock value (cost)', rs(StockService.valueOf(summary).cost)),
                      _miniStat(context, 'Stock value (sale)', rs(StockService.valueOf(summary).sale)),
                    ],
                    _miniStat(context, context.tr('products'), '${summary.length}'),
                    _miniStat(context, context.tr('low_stock'), '${summary.where((r) => (r['qty'] as int) > 0 && (r['qty'] as int) <= ((r['min_stock'] as int?) ?? 0)).length}', color: Z.o2),
                    _miniStat(context, context.tr('out_of_stock'), '${summary.where((r) => (r['qty'] as int) <= 0).length}', color: Z.red),
                  ]),
                ),
                LayoutBuilder(builder: (context, c) {
                  final cols = (c.maxWidth / 190).floor().clamp(2, 10);
                  final w = (c.maxWidth - 24 - (cols - 1) * 8) / cols;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final r in summary)
                        SizedBox(width: w, height: 132 * math.max(1, MediaQuery.textScalerOf(context).scale(10) / 10), child: _StockCard(r: r, qtyText: qty(r), showValue: location == null && app.can(Perm.pricesView))),
                    ]),
                  );
                }),
              ]),
              ListView(children: [
                RowsTable(
                  rows: [for (final r in core.stock.lowStock()) {...r, 'stock': core.products.noFullCarton(r['id'] as String, r['qty'] as int) ?? qty(r),
                    'min_stock': core.products.qtyText(r['id'], r['min_stock'] as int)}],
                  columns: const ['sku', 'name', 'stock', 'min_stock'],
                  headers: const {'min_stock': 'Min'},
                ),
              ]),
              ListView(children: [
                RowsTable(rows: [for (final r in core.stock.expiring(withinDays: 60)) {...r, 'qty': core.products.qtyText(r['product_id'], r['qty'] as int)}], columns: const ['name', 'batch_no', 'expiry_date', 'location', 'qty']),
              ]),
              ListView(children: [
                RowsTable(
                  rows: [for (final r in core.stock.movements(limit: 300)) {...r, 'qty': core.products.qtyText(r['product_id'], r['qty'] as int)}],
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
      builder: (c) => ZDialog(
        title: Text('${context.tr('add')} ${context.tr('warehouse')}'),
        content: TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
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
        builder: (c, set) => ZDialog(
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
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: loc == null
                  ? null
                  : () async {
                      final r = await withApproval(c, (ap) => app.core.stock.adjust(app.actor!, locationId: loc!, kind: kind, reason: reason.text,
                          lines: [for (final l in lines) (productId: l.productId, baseQty: l.baseQty, batchId: null)], approver: ap));
                      if (c.mounted) Navigator.pop(c, r != null);
                    },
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
        builder: (c, set) => ZDialog(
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
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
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

Widget _miniStat(BuildContext context, String label, String value, {Color? color}) => Container(
      width: 200,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(12), border: Border.all(color: Z.lineOf(context))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: Z.sub(context), fontSize: 12)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(value, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: color)),
        ),
      ]),
    );

/// One product's stock as a small tile (same look as the Products page).
class _StockCard extends StatelessWidget {
  final DbRow r;
  final String qtyText;
  final bool showValue;
  const _StockCard({required this.r, required this.qtyText, required this.showValue});
  @override
  Widget build(BuildContext context) {
    final q = r['qty'] as int;
    final min = (r['min_stock'] as int?) ?? 0;
    final color = q <= 0 ? Z.red : q <= min ? Z.o2 : Z.g2;
    final fill = q <= 0 ? 0.0 : min <= 0 ? 1.0 : (q / (min * 4)).clamp(.06, 1.0);
    return ZCard(
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          LetterAvatar('${r['name']}', size: 34),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
              child: Text(q <= 0 ? 'Out' : qtyText, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
        Text('${r['sku']}${min > 0 ? ' • alert at ${AppScope.of(context).core.products.qtyText(r['id'], min)}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
        const Spacer(),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Stack(children: [
            Container(height: 5, color: Z.lineOf(context)),
            FractionallySizedBox(widthFactor: fill, child: Container(height: 5, color: color)),
          ]),
        ),
        if (showValue) ...[
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(rs(r['pool_value']), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: Z.accent(context))),
          ),
        ],
      ]),
    );
  }
}

/// Low stock: each item low on stock, how much is left and roughly how much
/// to buy (up to its maximum, or twice its minimum). Purchases stay simple:
/// "Add purchase" opens the normal purchase entry, which adds the stock.
class LowStockPlanScreen extends StatefulWidget {
  const LowStockPlanScreen({super.key});
  @override
  State<LowStockPlanScreen> createState() => _LowStockPlanScreenState();
}

class _LowStockPlanScreenState extends State<LowStockPlanScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final rows = [
      for (final r in core.stock.lowStock())
        () {
          final p = core.products.get(r['id'] as String);
          final max = (r['max_stock'] as int? ?? 0) > 0 ? r['max_stock'] as int : (r['min_stock'] as int) * 2;
          final sup = p['supplier_id'] == null ? null : core.db.scalar<String>('SELECT name FROM suppliers WHERE id = ?', [p['supplier_id']]);
          String t(int n) => core.products.qtyText(r['id'], n);
          return (name: p['name'] as String, qty: t(r['qty'] as int), min: t(r['min_stock'] as int), buy: t((max - (r['qty'] as int)).clamp(0, 1 << 30)), supplier: sup,
              loose: core.products.noFullCarton(r['id'] as String, r['qty'] as int));
        }()
    ];
    return PageFrame(
      title: 'Low stock',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        for (final r in rows)
          ListTile(
            dense: true,
            title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${r.loose ?? 'In stock ${r.qty}'} • minimum ${r.min}${r.supplier != null ? ' • ${r.supplier}' : ' • no supplier set'}'),
            trailing: Text('Buy ${r.buy}', style: TextStyle(fontWeight: FontWeight.w800, color: Z.o2)),
          ),
        const SizedBox(height: 12),
        if (app.can(Perm.purchasesManage))
          FilledButton.icon(
            key: const Key('low_stock_add_purchase'),
            icon: const Icon(Icons.add_shopping_cart_rounded),
            label: const Text('Add purchase'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const PurchaseForm())));
              if (mounted) setState(() {});
            },
          ),
      ]),
    );
  }
}
