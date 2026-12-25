import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/documents.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';

/// Water and bottle business: subscriptions, daily orders, prepaid
/// packages, dispensers, security deposits, monthly bills and filling.
class WaterScreen extends StatefulWidget {
  const WaterScreen({super.key});
  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen> {
  late String month = AppScope.read(context).core.ctx.today().substring(0, 7);

  void refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final today = core.ctx.today();
    final subs = core.db.query('SELECT s.*, c.name customer, p.name product FROM subscriptions s JOIN customers c ON c.id = s.customer_id '
        'JOIN products p ON p.id = s.product_id WHERE s.active = 1 ORDER BY c.name');
    final due = core.water.dueOn(today);
    final packages = core.db.query("SELECT k.*, c.name customer FROM prepaid_packages k JOIN customers c ON c.id = k.customer_id "
        "ORDER BY k.date DESC LIMIT 200");
    final bills = core.db.query('SELECT b.*, c.name customer, c.mobile, c.whatsapp FROM monthly_bills b JOIN customers c ON c.id = b.customer_id '
        'WHERE b.month = ? ORDER BY c.name', [month]);
    final dispensers = core.db.query('SELECT d.*, c.name customer FROM dispenser_rentals d JOIN customers c ON c.id = d.customer_id '
        'WHERE d.active = 1 ORDER BY d.serial');
    return DefaultTabController(
      length: 6,
      child: PageFrame(
        title: context.tr('water'),
        body: Column(children: [
          TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: context.tr('subscriptions')),
            const Tab(text: 'Packages'),
            const Tab(text: 'Dispensers'),
            const Tab(text: 'Deposits & bottles'),
            const Tab(text: 'Monthly bills'),
            Tab(text: context.tr('fill_bottles')),
          ]),
          Expanded(
            child: TabBarView(children: [
              // Subscriptions
              ListView(padding: const EdgeInsets.all(12), children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(onPressed: () => _subscribe(context), icon: const Icon(Icons.add), label: const Text('New subscription')),
                  OutlinedButton.icon(
                    onPressed: due.isEmpty
                        ? null
                        : () {
                            final r = guarded(context, () => core.water.generateOrders(app.actor!, today));
                            if (r != null) {
                              toast(context, '${r.length} orders made for today. Approve and load them in Orders.');
                              refresh();
                            }
                          },
                    icon: const Icon(Icons.playlist_add),
                    label: Text('${context.tr('generate_orders')} (${due.length} due today)'),
                  ),
                ]),
                const SizedBox(height: 8),
                for (final s in subs)
                  ListTile(
                    title: Text('${s['customer']} • ${s['product']} × ${s['qty']}'),
                    subtitle: Text('${s['frequency']} ${s['days']} • from ${s['start_date']}'),
                    trailing: IconButton(
                      tooltip: 'End subscription',
                      icon: const Icon(Icons.stop_circle_outlined),
                      onPressed: () async {
                        if (!await confirm(context, 'End this subscription?') || !context.mounted) return;
                        guarded(context, () {
                          core.water.endSubscription(app.actor!, s['id'] as String);
                          return true;
                        });
                        refresh();
                      },
                    ),
                  ),
              ]),
              // Packages
              ListView(padding: const EdgeInsets.all(12), children: [
                FilledButton.icon(onPressed: () => _sellPackage(context), icon: const Icon(Icons.add), label: const Text('Sell prepaid package')),
                const Text('Money for a package is held as advance (not income) until the bottles are delivered.'),
                for (final k in packages)
                  ListTile(
                    title: Text('${k['package_no']} • ${k['customer']} • ${k['name']}'),
                    subtitle: Text('Used ${k['used_base_qty']} of ${k['total_base_qty']} • ${rs(k['amount'])} • ${k['status']}'),
                    trailing: k['status'] == 'active'
                        ? FilledButton.tonal(onPressed: () => _deliverPackage(context, k), child: Text(context.tr('deliver')))
                        : null,
                  ),
              ]),
              // Dispensers
              ListView(padding: const EdgeInsets.all(12), children: [
                FilledButton.icon(onPressed: () => _rentDispenser(context), icon: const Icon(Icons.add), label: const Text('Rent a dispenser')),
                for (final d in dispensers)
                  ListTile(
                    title: Text('${d['serial']} • ${d['customer']}'),
                    subtitle: Text('Rent ${rs(d['monthly_rent'])} a month • since ${d['start_date']}'),
                    trailing: TextButton(
                      onPressed: () {
                        guarded(context, () {
                          core.water.returnDispenser(app.actor!, d['id'] as String);
                          return true;
                        });
                        refresh();
                      },
                      child: const Text('Returned'),
                    ),
                  ),
              ]),
              // Deposits and bottles
              ListView(padding: const EdgeInsets.all(12), children: [
                Wrap(spacing: 8, children: [
                  FilledButton.icon(onPressed: () => _deposit(context, refund: false), icon: const Icon(Icons.savings), label: const Text('Receive deposit')),
                  OutlinedButton.icon(onPressed: () => _deposit(context, refund: true), icon: const Icon(Icons.undo), label: const Text('Refund deposit')),
                  OutlinedButton.icon(onPressed: () => _containerType(context), icon: const Icon(Icons.water_drop), label: const Text('Bottle type')),
                ]),
                const Text('Security deposits are money we owe back to customers (a liability), not income.'),
                const SizedBox(height: 8),
                Text('Deposits held', style: Theme.of(context).textTheme.titleMedium),
                RowsTable(rows: core.containers.depositBalances(), columns: const ['code', 'name', 'held'], money: const {'held'}),
                const SizedBox(height: 8),
                Text(context.tr('bottles_with_customers'), style: Theme.of(context).textTheme.titleMedium),
                if (app.can(Perm.reportsView))
                  RowsTable(rows: core.reports.containerReport(app.actor!), columns: const ['type', 'holder_type', 'state', 'qty']),
              ]),
              // Monthly bills
              ListView(padding: const EdgeInsets.all(12), children: [
                Row(children: [
                  SizedBox(
                    width: 140,
                    child: TextFormField(
                      initialValue: month,
                      decoration: const InputDecoration(labelText: 'Month (YYYY-MM)'),
                      onFieldSubmitted: (v) => setState(() => month = v.trim()),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () {
                      final r = guarded(context, () => core.water.monthlyBillsForAll(app.actor!, month));
                      if (r != null) {
                        toast(context, '${r.length} bills ready for $month');
                        refresh();
                      }
                    },
                    child: const Text('Make bills'),
                  ),
                ]),
                for (final b in bills) _billTile(context, b),
              ]),
              // Filling
              ListView(padding: const EdgeInsets.all(12), children: [
                const Text('Record bottles filled at the plant. They are added to warehouse stock at the cost you enter.'),
                FilledButton.icon(onPressed: () => _fill(context), icon: const Icon(Icons.water), label: Text(context.tr('fill_bottles'))),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _billTile(BuildContext context, DbRow b) {
    final app = AppScope.read(context);
    final data = jsonDecode(b['data'] as String) as Map<String, Object?>;
    final cont = (data['containers'] as Map?)?.entries.map((e) => '${e.key}: ${e.value}').join(', ') ?? '';
    return ListTile(
      title: Text('${b['bill_no']} • ${b['customer']}'),
      subtitle: Text('Delivered ${data['delivered_qty']} • ${rs(data['delivered_amount'])} • Rent ${rs(data['rent'])} • '
          '${app.seesBalance ? 'Opening ${rs(b['opening_balance'])} • Due ${rs(b['closing_balance'])}' : ''}${cont.isEmpty ? '' : '\nBottles: $cont'}'),
      trailing: !app.seesBalance ? null : IconButton(
        icon: const Icon(Icons.chat),
        tooltip: context.tr('whatsapp'),
        onPressed: () => openWhatsApp(context, b['whatsapp'] as String? ?? b['mobile'] as String?,
            WhatsApp.render('monthly_bill', app.lang, {
              'customer': b['customer'], 'month': b['month'], 'opening': b['opening_balance'], 'delivered': data['delivered_qty'],
              'amount': (data['delivered_amount'] as int) + (data['rent'] as int), 'paid': data['payments'], 'balance': b['closing_balance'],
              'containers': cont, 'business': app.db.setting('business_name') ?? '',
            })),
      ),
    );
  }

  Future<DbRow?> _customer(BuildContext context) {
    final app = AppScope.read(context);
    return pickRow(context, context.tr('customer'), app.core.customers.listFor(app.actor!), (r) => r['name'] as String,
        subtitle: (r) => '${r['code']} ${r['mobile'] ?? ''}');
  }

  Future<DbRow?> _product(BuildContext context) {
    final app = AppScope.read(context);
    return pickRow(context, context.tr('product'), app.core.products.all(activeOnly: true), (r) => r['name'] as String);
  }

  Future<void> _subscribe(BuildContext context) async {
    final app = AppScope.read(context);
    final c = await _customer(context);
    if (c == null || !context.mounted) return;
    final p = await _product(context);
    if (p == null || !context.mounted) return;
    final qty = TextEditingController(text: '1');
    var freq = 'weekly';
    final days = <String>{};
    const dayNames = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => ZDialog(
          title: Text('${c['name']} • ${p['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            IntField(controller: qty, label: '${context.tr('qty')} (${p['base_unit']})'),
            DropdownButtonFormField<String>(
              initialValue: freq,
              items: const [
                DropdownMenuItem(value: 'daily', child: Text('Daily')),
                DropdownMenuItem(value: 'weekly', child: Text('Weekly (choose days)')),
                DropdownMenuItem(value: 'monthly', child: Text('Monthly (days of month, e.g. 1,15)')),
              ],
              onChanged: (v) => set(() => freq = v!),
            ),
            if (freq == 'weekly')
              Wrap(spacing: 4, children: [
                for (final n in dayNames)
                  FilterChip(label: Text(n), selected: days.contains(n), onSelected: (s) => set(() => s ? days.add(n) : days.remove(n))),
              ]),
            if (freq == 'monthly')
              TextField(decoration: const InputDecoration(labelText: 'Days of month'), onChanged: (v) {
                days
                  ..clear()
                  ..addAll(v.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty));
              }),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(d, guarded(d, () => app.core.water.subscribe(app.actor!, customerId: c['id'] as String,
                  productId: p['id'] as String, unitId: app.core.products.baseUnit(p['id'] as String)['id'] as String, qty: intOf(qty),
                  frequency: freq, days: days.join(','))) != null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) refresh();
  }

  Future<void> _sellPackage(BuildContext context) async {
    final app = AppScope.read(context);
    final c = await _customer(context);
    if (c == null || !context.mounted) return;
    final p = await _product(context);
    if (p == null || !context.mounted) return;
    final name = TextEditingController(text: '30 bottles');
    final qty = TextEditingController(text: '30');
    final amount = TextEditingController();
    var method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => ZDialog(
          title: Text('Package for ${c['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
            IntField(controller: qty, label: 'Bottles (${p['base_unit']})'),
            MoneyField(controller: amount, label: context.tr('amount'), required: true),
            DropdownButtonFormField<String>(
              initialValue: method,
              items: [for (final m in ['cash', 'bank', 'jazzcash', 'easypaisa']) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
              onChanged: (v) => set(() => method = v!),
            ),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(d, guarded(d, () => app.core.water.sellPackage(app.actor!, customerId: c['id'] as String,
                  productId: p['id'] as String, name: name.text.trim(), totalBaseQty: intOf(qty), amount: paisa(amount), method: method)) != null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) refresh();
  }

  Future<void> _deliverPackage(BuildContext context, DbRow k) async {
    final app = AppScope.read(context);
    final qty = TextEditingController(text: '1');
    String? loc = app.core.stock.warehouses().firstOrNull?['id'] as String?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => ZDialog(
          title: Text('Deliver from ${k['package_no']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            LocationPicker(value: loc, vehicles: true, label: 'From', onChanged: (v) => set(() => loc = v)),
            IntField(controller: qty, label: 'Bottles'),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: loc == null
                  ? null
                  : () => Navigator.pop(d, guarded(d, () => app.core.water.deliverFromPackage(app.actor!, packageId: k['id'] as String,
                      baseQty: intOf(qty), locationId: loc!)) != null),
              child: Text(context.tr('deliver')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) refresh();
  }

  Future<void> _rentDispenser(BuildContext context) async {
    final app = AppScope.read(context);
    final c = await _customer(context);
    if (c == null || !context.mounted) return;
    final serial = TextEditingController();
    final rent = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => ZDialog(
        title: Text('Dispenser for ${c['name']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: serial, decoration: const InputDecoration(labelText: 'Serial number')),
          MoneyField(controller: rent, label: 'Monthly rent', required: true),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(d, guarded(d, () => app.core.water.rentDispenser(app.actor!, customerId: c['id'] as String,
                serial: serial.text.trim(), monthlyRent: paisa(rent))) != null),
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
    if (ok == true) refresh();
  }

  Future<void> _deposit(BuildContext context, {required bool refund}) async {
    final app = AppScope.read(context);
    final c = await _customer(context);
    if (c == null || !context.mounted) return;
    final amount = TextEditingController();
    final qty = TextEditingController();
    final types = app.core.containers.types();
    String? type = types.firstOrNull?['id'] as String?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => ZDialog(
          title: Text('${refund ? 'Refund' : 'Receive'} deposit • ${c['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            MoneyField(controller: amount, label: context.tr('amount'), required: true),
            if (!refund && types.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Bottle type'),
                items: [for (final t in types) DropdownMenuItem(value: t['id'] as String, child: Text(t['name'] as String))],
                onChanged: (v) => set(() => type = v),
              ),
              IntField(controller: qty, label: 'Number of bottles'),
            ],
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(
                  d,
                  guarded(d, () => refund
                          ? app.core.containers.refundDeposit(app.actor!, customerId: c['id'] as String, amount: paisa(amount))
                          : app.core.containers.receiveDeposit(app.actor!, customerId: c['id'] as String, amount: paisa(amount),
                              typeId: type, qty: intOf(qty))) !=
                      null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) refresh();
  }

  Future<void> _containerType(BuildContext context) async {
    final app = AppScope.read(context);
    final name = TextEditingController(text: '19L bottle');
    final deposit = TextEditingController();
    final lost = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => ZDialog(
        title: const Text('Bottle / container type'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
          MoneyField(controller: deposit, label: 'Deposit per bottle'),
          MoneyField(controller: lost, label: 'Charge if lost'),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(d, guarded(d, () => app.core.containers.createType(app.actor!, name: name.text.trim(), kind: 'bottle_19l',
                deposit: paisa(deposit), lostCharge: paisa(lost))) != null),
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
    if (ok == true) refresh();
  }

  Future<void> _fill(BuildContext context) async {
    final app = AppScope.read(context);
    final p = await _product(context);
    if (p == null || !context.mounted) return;
    final qty = TextEditingController();
    final cost = TextEditingController();
    String? loc = app.core.stock.warehouses().firstOrNull?['id'] as String?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => ZDialog(
          title: Text('${context.tr('fill_bottles')} • ${p['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            LocationPicker(value: loc, onChanged: (v) => set(() => loc = v)),
            IntField(controller: qty, label: 'Bottles filled', required: true),
            MoneyField(controller: cost, label: 'Cost per bottle'),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: loc == null
                  ? null
                  : () => Navigator.pop(d, guarded(d, () => app.core.water.fill(app.actor!, productId: p['id'] as String, locationId: loc!,
                      qty: intOf(qty), unitCost: paisa(cost))) != null),
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      toast(context, context.tr('saved'));
      refresh();
    }
  }
}
