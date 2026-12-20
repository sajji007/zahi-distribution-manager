import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';
import '../ui/documents.dart' show openWhatsApp;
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
            child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Summary'), Tab(text: 'Low stock'), Tab(text: 'Expiry'), Tab(text: 'Movements')]),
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
                // 1.4.8: low stock with a buying plan, one tap from Stock.
                if (core.stock.lowStock().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Card(
                      child: ListTile(
                        key: const Key('low_stock_plan'),
                        leading: Icon(Icons.warning_amber_rounded, color: Z.o2),
                        title: Text('${core.stock.lowStock().length} item(s) low on stock'),
                        subtitle: const Text('See what to buy and order from the supplier'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const LowStockPlanScreen())))
                            .then((_) => setState(() {})),
                      ),
                    ),
                  ),
                if (app.can(Perm.pricesView))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: HeroBanner(
                      label: '${context.tr('stock_value')} (at cost)',
                      value: rs(StockService.valueOf(summary).cost),
                      minis: [
                        ('At sale price', rs(StockService.valueOf(summary).sale)),
                        (context.tr('products'), '${summary.length}'),
                        (context.tr('low_stock'), '${core.stock.lowStock().length}'),
                      ],
                    ),
                  ),
                LayoutBuilder(builder: (context, c) {
                  final cols = c.maxWidth >= 1100 ? 3 : c.maxWidth >= 700 ? 2 : 1;
                  final w = (c.maxWidth - 24 - (cols - 1) * 12) / cols;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    child: Wrap(spacing: 12, runSpacing: 12, children: [
                      for (final r in summary)
                        SizedBox(width: w, child: _StockCard(r: r, qtyText: qty(r), showValue: location == null && app.can(Perm.pricesView))),
                    ]),
                  );
                }),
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

class _StockCard extends StatelessWidget {
  final DbRow r;
  final String qtyText;
  final bool showValue;
  const _StockCard({required this.r, required this.qtyText, required this.showValue});
  @override
  Widget build(BuildContext context) {
    final q = r['qty'] as int;
    final min = (r['min_stock'] as int?) ?? 0;
    final (label, color) = q <= 0 ? (context.tr('out_of_stock'), Z.red) : q <= min ? (context.tr('low_stock'), Z.o2) : (context.tr('in_stock'), Z.g2);
    final fill = q <= 0 ? 0.0 : min <= 0 ? 1.0 : (q / (min * 4)).clamp(.06, 1.0);
    return ZCard(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        ProductThumb(name: '${r['name']}', category: r['category'] as String?, size: 54, radius: 16),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
              StatusBadge(label, color: color),
            ]),
            const SizedBox(height: 2),
            Text('${r['sku']} • $qtyText${min > 0 ? ' • Min $min' : ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Stack(children: [
                    Container(height: 8, color: Z.lineOf(context)),
                    FractionallySizedBox(
                      widthFactor: fill,
                      child: Container(height: 8, decoration: BoxDecoration(gradient: Z.grad(color == Z.g2 ? Z.green : color == Z.o2 ? Z.orange : [const Color(0xFFFB7185), Z.red]))),
                    ),
                  ]),
                ),
              ),
              if (showValue) ...[
                const SizedBox(width: 10),
                Text(rs(r['pool_value']), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: Z.accent(context))),
              ],
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Low stock buying plan: each item low on stock, how much to buy (up to
/// its maximum, or twice its minimum) and from which supplier. Sends the
/// list on WhatsApp or makes the purchase orders, one per supplier.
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
          return (name: p['name'] as String, qty: r['qty'] as int, min: r['min_stock'] as int, buy: (max - (r['qty'] as int)).clamp(0, 1 << 30), supplier: sup);
        }()
    ];
    String text() {
      final b = StringBuffer('*Order list* (${core.ctx.today()})\n');
      for (final r in rows) {
        if (r.buy > 0) b.writeln('${r.name}: ${r.buy}');
      }
      return b.toString();
    }

    return PageFrame(
      title: 'Low stock: what to buy',
      actions: [
        IconButton(key: const Key('low_stock_share'), tooltip: 'Send on WhatsApp', icon: const Icon(Icons.share_rounded),
            onPressed: () => openWhatsApp(context, null, text())),
      ],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        for (final r in rows)
          ListTile(
            dense: true,
            title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('In stock ${r.qty} • minimum ${r.min}${r.supplier != null ? ' • ${r.supplier}' : ' • no supplier set'}'),
            trailing: Text('Buy ${r.buy}', style: TextStyle(fontWeight: FontWeight.w800, color: Z.o2)),
          ),
        const SizedBox(height: 12),
        if (app.can(Perm.purchasesManage))
          FilledButton.icon(
            key: const Key('low_stock_make_po'),
            icon: const Icon(Icons.shopping_cart_checkout_rounded),
            label: const Text('Make purchase orders'),
            onPressed: () {
              final r = guarded(context, () => core.purchases.reorderLowStock(app.actor!));
              if (r == null) return;
              toast(context, '${r.orders.length} purchase order(s) made${r.noSupplier.isEmpty ? '' : '. No supplier: ${r.noSupplier.join(', ')}'}');
              setState(() {});
            },
          ),
      ]),
    );
  }
}
