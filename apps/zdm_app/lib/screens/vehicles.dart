import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/documents.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';

class VehiclesScreen extends StatefulWidget {
  const VehiclesScreen({super.key});
  @override
  State<VehiclesScreen> createState() => _VehiclesScreenState();
}

class _VehiclesScreenState extends State<VehiclesScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.core.vehicles.all();
    return PageFrame(
      title: context.tr('vehicles'),
      fab: app.can(Perm.vehiclesManage)
          ? FloatingActionButton.extended(
              key: const Key('add_vehicle'),
              onPressed: () async {
                if (await _addVehicle(context)) setState(() {});
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('add')))
          : null,
      body: list.isEmpty
          ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
          : ListView(children: [
              for (final v in list)
                ListTile(
                  leading: const Icon(Icons.local_shipping),
                  title: Text(v['number'] as String),
                  subtitle: Text(_closingLine(app, v)),
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VehicleDetail(vehicleId: v['id'] as String)));
                    setState(() {});
                  },
                ),
            ]),
    );
  }

  String _closingLine(AppState app, DbRow v) {
    final c = app.core.vehicles.closing(v['id'] as String, app.core.ctx.today());
    return c == null ? 'Today: not closed' : 'Today: closing ${c['status']}';
  }

  Future<bool> _addVehicle(BuildContext context) async {
    final app = AppScope.read(context);
    final number = TextEditingController();
    final cap = TextEditingController();
    String? driver;
    String? salesman;
    final drivers = app.core.staff.all(kind: 'driver');
    final salesmen = app.core.staff.all(kind: 'salesman');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text('${context.tr('add')} ${context.tr('vehicle')}'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(key: const Key('v_number'), controller: number, decoration: InputDecoration(labelText: context.tr('number'))),
              DropdownButtonFormField<String?>(
                initialValue: driver,
                decoration: const InputDecoration(labelText: 'Driver'),
                items: [const DropdownMenuItem(value: null, child: Text('-')), for (final s in drivers) DropdownMenuItem(value: s['id'] as String, child: Text(s['name'] as String))],
                onChanged: (v) => set(() => driver = v),
              ),
              DropdownButtonFormField<String?>(
                initialValue: salesman,
                decoration: const InputDecoration(labelText: 'Salesman'),
                items: [const DropdownMenuItem(value: null, child: Text('-')), for (final s in salesmen) DropdownMenuItem(value: s['id'] as String, child: Text(s['name'] as String))],
                onChanged: (v) => set(() => salesman = v),
              ),
              IntField(controller: cap, label: 'Capacity in base units (0 = no limit)'),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('v_save'),
              onPressed: () => Navigator.pop(c, guarded(c, () => app.core.vehicles.create(app.actor!, number: number.text.trim(),
                  driverId: driver, salesmanId: salesman, capacityBase: intOf(cap))) != null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }
}

class VehicleDetail extends StatefulWidget {
  final String vehicleId;
  const VehicleDetail({super.key, required this.vehicleId});
  @override
  State<VehicleDetail> createState() => _VehicleDetailState();
}

class _VehicleDetailState extends State<VehicleDetail> {
  late String date = AppScope.read(context).core.ctx.today();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final v = core.vehicles.get(widget.vehicleId);
    final stock = core.vehicles.vehicleStock(widget.vehicleId);
    final loadings = core.db.query('SELECT * FROM loadings WHERE vehicle_id = ? ORDER BY created_at DESC LIMIT 50', [widget.vehicleId]);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${context.tr('vehicle')} ${v['number']}'),
          bottom: PreferredSize(preferredSize: const Size.fromHeight(56), child: Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: context.tr('stock')), Tab(text: context.tr('loading')), Tab(text: context.tr('closing'))]))),
        ),
        body: TabBarView(children: [
          ListView(padding: const EdgeInsets.all(12), children: [
            if (stock.isEmpty) EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined),
            for (final s in stock)
              ListTile(title: Text(s['name'] as String), trailing: Text(core.products.describeQty(s['product_id'] as String, s['qty'] as int))),
            if (stock.isNotEmpty && app.can(Perm.loadingManage))
              FilledButton.tonalIcon(onPressed: () => _unload(context, stock), icon: const Icon(Icons.move_to_inbox), label: Text(context.tr('unload'))),
          ]),
          ListView(padding: const EdgeInsets.all(12), children: [
            if (app.can(Perm.loadingManage))
              Wrap(spacing: 8, children: [
                FilledButton.icon(key: const Key('new_loading'), onPressed: () => _newLoading(context, fromOrders: false), icon: const Icon(Icons.add), label: Text(context.tr('loading'))),
                OutlinedButton.icon(onPressed: () => _newLoading(context, fromOrders: true), icon: const Icon(Icons.assignment), label: const Text('Load approved orders')),
              ]),
            const SizedBox(height: 8),
            for (final l in loadings)
              Card(
                child: ListTile(
                  title: Text('${l['loading_no']} • ${l['date']} • ${l['kind']}'),
                  subtitle: Text([
                    for (final x in core.vehicles.loadingLines(l['id'] as String))
                      '${x['product']}: ${core.products.describeQty(x['product_id'] as String, (x['base_qty'] as int?) ?? 0)}'
                  ].join('\n')),
                  trailing: l['status'] == 'draft' && app.can(Perm.loadingManage)
                      ? FilledButton(
                          key: Key('confirm_${l['loading_no']}'),
                          onPressed: () {
                            if (guarded(context, () {
                                  core.vehicles.confirmLoading(app.actor!, l['id'] as String);
                                  return true;
                                }, success: 'Loaded. Stock moved to the vehicle.') !=
                                null) {
                              setState(() {});
                            }
                          },
                          child: Text(context.tr('confirm_loading')))
                      : Text(l['status'] as String),
                ),
              ),
          ]),
          _ClosingTab(vehicleId: widget.vehicleId, date: date, onDate: (d) => setState(() => date = d)),
        ]),
      ),
    );
  }

  Future<void> _newLoading(BuildContext context, {required bool fromOrders}) async {
    final app = AppScope.read(context);
    final core = app.core;
    String? wh = core.stock.warehouses().firstOrNull?['id'] as String?;
    final lines = <QtyLine>[];
    List<LoadLine>? orderLines;
    if (fromOrders) {
      final approved = core.orders.list(status: OrderStatus.approved);
      if (approved.isEmpty) {
        toast(context, 'No approved orders to load', error: true);
        return;
      }
      orderLines = core.vehicles.linesFromOrders([for (final o in approved) o['id'] as String]);
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text(context.tr('loading')),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                LocationPicker(value: wh, onChanged: (v) => set(() => wh = v)),
                const SizedBox(height: 8),
                if (orderLines != null)
                  for (final l in orderLines) Text('• ${core.products.get(l.productId)['name']}: ${core.products.describeQty(l.productId, l.qty)}')
                else
                  LinesEditor(lines: lines, stockAt: wh, onChanged: () => set(() {})),
                const SizedBox(height: 8),
                const Text('Saved as a draft. Stock moves only when you confirm the loading, and never more than the warehouse has.'),
              ]),
            ),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('loading_save'),
              onPressed: wh == null
                  ? null
                  : () {
                      final existing = core.db.intOf("SELECT COUNT(*) FROM loadings WHERE vehicle_id = ? AND date = ? AND status <> 'draft'",
                          [widget.vehicleId, core.ctx.today()]);
                      Navigator.pop(c, guarded(c, () => core.vehicles.createLoading(app.actor!, vehicleId: widget.vehicleId, warehouseId: wh!,
                          kind: existing > 0 ? 'additional' : 'initial',
                          lines: orderLines ?? [for (final l in lines) for (final x in l.parts) LoadLine(l.productId, x.unitId, x.qty)])) != null);
                    },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) setState(() {});
  }

  Future<void> _unload(BuildContext context, List<DbRow> stock) async {
    final app = AppScope.read(context);
    final core = app.core;
    String? wh = core.stock.warehouses().firstOrNull?['id'] as String?;
    final ctrls = {for (final s in stock) s['product_id'] as String: TextEditingController(text: '${s['qty']}')};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text(context.tr('unload')),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                LocationPicker(value: wh, onChanged: (v) => set(() => wh = v)),
                for (final s in stock) IntField(controller: ctrls[s['product_id']]!, label: '${s['name']} (${s['base_unit']}) — on vehicle ${s['qty']}'),
              ]),
            ),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: wh == null
                  ? null
                  : () => Navigator.pop(c, guarded(c, () => core.vehicles.unload(app.actor!, vehicleId: widget.vehicleId, warehouseId: wh!,
                      lines: [for (final e in ctrls.entries) if (intOf(e.value) > 0) (productId: e.key, baseQty: intOf(e.value))])) != null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) setState(() {});
  }
}

/// Daily closing for one vehicle: what went out, what came back, and the
/// cash the driver must hand over. After approval it is locked.
class _ClosingTab extends StatefulWidget {
  final String vehicleId;
  final String date;
  final ValueChanged<String> onDate;
  const _ClosingTab({required this.vehicleId, required this.date, required this.onDate});
  @override
  State<_ClosingTab> createState() => _ClosingTabState();
}

class _ClosingTabState extends State<_ClosingTab> {
  final handed = TextEditingController();
  final explanation = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final saved = core.vehicles.closing(widget.vehicleId, widget.date);
    final data = core.vehicles.computeClosing(widget.vehicleId, widget.date);
    final status = saved?['status'] as String? ?? 'not submitted';
    final expected = data['expected_cash'] as int;
    final diff = paisa(handed) - expected;
    Widget kv(String k, Object? v, {bool bold = false}) => ListTile(
          dense: true,
          title: Text(k),
          trailing: Text(v is int ? rs(v) : '$v', style: bold ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 18) : null),
        );
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        Text('${context.tr('date')}: ${widget.date}'),
        IconButton(
          icon: const Icon(Icons.calendar_month),
          onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime(2100), initialDate: DateTime.parse(widget.date));
            if (d != null) widget.onDate(Clock.dateKey(d));
          },
        ),
        const Spacer(),
        Chip(label: Text(status)),
      ]),
      kv(context.tr('sales'), data['sales_total']),
      kv('Cash sales', data['cash_sales']),
      kv('Digital at sale', data['digital_sales']),
      kv('Credit sales', data['credit_sales']),
      kv(context.tr('recovery'), data['recovery']),
      kv('Deposits', data['deposits']),
      kv(context.tr('expenses'), data['expenses']),
      if ((data['pending_expenses'] as int) > 0) kv('Expenses waiting for approval', data['pending_expenses']),
      kv(context.tr('expected_cash'), expected, bold: true),
      if (saved != null) kv(context.tr('handed_cash'), saved['handed_cash']),
      if (saved != null) kv('Difference', saved['difference']),
      const Divider(),
      Text(context.tr('stock'), style: Theme.of(context).textTheme.titleMedium),
      RowsTable(
        rows: (data['stock'] as List).cast<DbRow>(),
        columns: const ['name', 'opening', 'loaded', 'delivered', 'returned_to_warehouse', 'expected_closing'],
        headers: const {'returned_to_warehouse': 'Unloaded', 'expected_closing': 'Left'},
      ),
      if (data['stock_reconciled'] == false) const Text('Stock does not match the count. An explanation is required.'),
      const SizedBox(height: 12),
      if (status != 'approved' && app.can(Perm.closingSubmit)) ...[
        MoneyField(key: const Key('handed_cash'), controller: handed, label: context.tr('handed_cash'), onChanged: (_) => setState(() {})),
        if (handed.text.isNotEmpty) Text('Difference: ${rs(diff)}${diff < 0 ? ' (short)' : diff > 0 ? ' (excess)' : ''}'),
        TextField(controller: explanation, decoration: InputDecoration(labelText: context.tr('explanation'))),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('submit_closing'),
          onPressed: () {
            if (guarded(context, () => core.vehicles.submitClosing(app.actor!, vehicleId: widget.vehicleId, date: widget.date,
                    handedCash: paisa(handed), explanation: explanation.text.trim().isEmpty ? null : explanation.text.trim()),
                    success: 'Closing submitted') != null) {
              setState(() {});
            }
          },
          child: Text(context.tr('submit')),
        ),
      ],
      if (status == 'submitted' && app.can(Perm.closingApprove))
        Wrap(spacing: 8, children: [
          FilledButton(
            key: const Key('approve_closing'),
            onPressed: () async {
              if (!await confirm(context, 'After approval this closing is locked and cash moves to the main cash account.')) return;
              if (!context.mounted) return;
              if (guarded(context, () {
                    core.vehicles.approveClosing(app.actor!, saved!['id'] as String);
                    return true;
                  }, success: 'Closing approved and locked') !=
                  null) {
                setState(() {});
              }
            },
            child: Text(context.tr('approve')),
          ),
          OutlinedButton(
            onPressed: () {
              if (guarded(context, () {
                    core.vehicles.rejectClosing(app.actor!, saved!['id'] as String, explanation.text.trim().isEmpty ? 'Check again' : explanation.text.trim());
                    return true;
                  }) !=
                  null) {
                setState(() {});
              }
            },
            child: Text(context.tr('reject')),
          ),
        ]),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => showDocument(context, (l) => core.printing.closing(app.actor!, widget.vehicleId, widget.date, lang: l),
            fileName: 'closing-${widget.date}'),
        icon: const Icon(Icons.print),
        label: Text(context.tr('print')),
      ),
    ]);
  }
}
