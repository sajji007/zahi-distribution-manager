import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/zui.dart';
import '../ui/proof.dart';
import '../ui/widgets.dart';
import 'sale.dart';

/// Pre-sales orders: booked → approved (stock reserved) → loaded on a
/// vehicle → delivered (one invoice per delivery) or failed/returned.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String? status = OrderStatus.booked;
  final picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.core.orders.list(status: status);
    final canBill = status == OrderStatus.booked && app.can(Perm.ordersApprove) && app.can(Perm.salesCreate);
    picked.removeWhere((id) => !rows.any((o) => o['id'] == id));
    return PageFrame(
      title: context.tr('orders'),
      actions: [
        IconButton(
          key: const Key('print_route_bills'),
          tooltip: 'Print all bills of a day / route',
          icon: const Icon(Icons.print),
          onPressed: () => printDayBills(context),
        ),
      ],
      fab: app.can(Perm.ordersCreate)
          ? FloatingActionButton.extended(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SaleScreen(orderMode: true)));
                setState(() {});
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('book_order')))
          : null,
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 6, children: [
            ChoiceChip(label: const Text('All'), selected: status == null, onSelected: (_) => setState(() => status = null)),
            for (final s in OrderStatus.all)
              ChoiceChip(label: Text(s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ')), selected: status == s, onSelected: (_) => setState(() => status = s)),
          ]),
        ),
        if (canBill && rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Checkbox(
                value: picked.length == rows.length,
                onChanged: (v) => setState(() => v == true ? picked.addAll(rows.map((o) => o['id'] as String)) : picked.clear()),
              ),
              Text('${context.tr('select_all')} (${rows.length})'),
              FilledButton.icon(
                key: const Key('bill_orders'),
                icon: const Icon(Icons.receipt_long),
                label: Text('Make bills (${picked.length})'),
                onPressed: picked.isEmpty ? null : () => _billPicked(context),
              ),
            ]),
          ),
        Expanded(
          child: rows.isEmpty
              ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                  itemCount: rows.length,
                  itemBuilder: (c, i) {
                    final o = rows[i];
                    final st = (o['status'] as String).replaceAll('_', ' ');
                    return ZCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      onTap: () async {
                        await _detail(context, o);
                        setState(() {});
                      },
                      child: Row(children: [
                        if (canBill)
                          Checkbox(
                            value: picked.contains(o['id']),
                            onChanged: (v) => setState(() => v == true ? picked.add(o['id'] as String) : picked.remove(o['id'])),
                          ),
                        LetterAvatar('${o['customer_name']}', size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${o['customer_name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            Text('${o['order_no']} • ${o['date']}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(rs(o['total']), style: TextStyle(fontWeight: FontWeight.w800, color: Z.g2)),
                          const SizedBox(height: 4),
                          StatusBadge(st[0].toUpperCase() + st.substring(1), color: st == 'cancelled' ? Colors.red : st == 'delivered' ? Z.g2 : Z.o2),
                        ]),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  /// Office finalize: every ticked booked order becomes a bill from the
  /// warehouse in one go, then all the new bills can be printed together.
  Future<void> _billPicked(BuildContext context) async {
    final app = AppScope.read(context);
    final core = app.core;
    final w = core.stock.warehouses();
    if (w.isEmpty) return;
    if (!await confirm(context, 'Make bills for ${picked.length} orders from ${w.first['name']}?') || !context.mounted) return;
    final failed = <String, String>{};
    final ids = guarded(context, () => core.orders.billAll(app.actor!, picked.toList(), w.first['id'] as String, failed: failed));
    if (ids == null || !context.mounted) return;
    setState(picked.clear);
    app.changed();
    if (failed.isNotEmpty) {
      toast(context, '${failed.length} not billed: ${failed.values.toSet().join('; ')}', error: true);
    }
    if (ids.isNotEmpty && await confirm(context, '${ids.length} bills made. Print them all now?') && context.mounted) {
      await showDocuments(context, (l) => [for (final i in ids) core.printing.invoice(app.actor!, i, lang: l)], fileName: 'Bills');
    }
  }

  /// Office edits quantities of a booked order before billing (0 removes a line).
  Future<bool> _editOrder(BuildContext context, String id) async {
    final app = AppScope.read(context);
    final core = app.core;
    final lines = core.orders.lines(id);
    final ctl = [for (final l in lines) TextEditingController(text: '${l['qty']}')];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => ZDialog(
        title: const Text('Edit order'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < lines.length; i++)
              Row(children: [
                Expanded(child: Text('${lines[i]['product']} (${lines[i]['unit_name']})')),
                SizedBox(
                  width: 90,
                  child: TextField(key: Key('edit_qty_$i'), controller: ctl[i], keyboardType: TextInputType.number, textAlign: TextAlign.end),
                ),
              ]),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('edit_order_save'),
            onPressed: () {
              final r = guarded(c, () {
                core.orders.updateLines(app.actor!, id, [
                  for (var i = 0; i < lines.length; i++)
                    if ((int.tryParse(ctl[i].text.trim()) ?? 0) > 0)
                      SaleLineInput(productId: lines[i]['product_id'] as String, unitId: lines[i]['unit_id'] as String,
                          qty: int.parse(ctl[i].text.trim()), price: lines[i]['price'] as int, discount: 0),
                ]);
                return true;
              });
              if (r != null) Navigator.pop(c, true);
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _detail(BuildContext context, DbRow o) async {
    final app = AppScope.read(context);
    final core = app.core;
    final id = o['id'] as String;
    final st = o['status'] as String;
    final lines = core.orders.lines(id);
    await showDialog<void>(
      context: context,
      builder: (c) => ZDialog(
        title: Text('${o['order_no']} • ${o['customer_name']}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('Status: ${st.replaceAll('_', ' ')} • ${context.tr('total')} ${rs(o['total'])}'),
              const SizedBox(height: 8),
              for (final l in lines)
                Text('• ${core.products.get(l['product_id'] as String)['name']}: '
                    '${core.products.describeQty(l['product_id'] as String, (l['base_qty'] as int?) ?? 0)}'),
            ]),
          ),
        ),
        actions: [
          if (app.can(Perm.ordersApprove) && [OrderStatus.booked, OrderStatus.draft].contains(st))
            OutlinedButton(
              key: const Key('edit_order'),
              onPressed: () async {
                if (await _editOrder(c, id) && c.mounted) Navigator.pop(c);
              },
              child: const Text('Edit'),
            ),
          if (app.can(Perm.ordersApprove) && [OrderStatus.booked, OrderStatus.draft].contains(st))
            FilledButton(
              onPressed: () async {
                final w = core.stock.warehouses();
                if (w.isEmpty) return;
                final r = guarded(c, () {
                  core.orders.approve(app.actor!, id, w.first['id'] as String);
                  return true;
                }, success: 'Approved. Stock is reserved in ${w.first['name']}.');
                if (r != null) Navigator.pop(c);
              },
              child: Text(context.tr('approve')),
            ),
          if (app.can(Perm.salesCreate) && [OrderStatus.approved, OrderStatus.packed, OrderStatus.loaded, OrderStatus.outForDelivery,
                OrderStatus.partiallyDelivered].contains(st))
            FilledButton.tonal(
              key: const Key('deliver_order'),
              onPressed: () async {
                final loc = o['vehicle_id'] != null && [OrderStatus.loaded, OrderStatus.outForDelivery, OrderStatus.partiallyDelivered].contains(st)
                    ? core.vehicles.locationOf(o['vehicle_id'] as String)
                    : core.stock.warehouses().first['id'] as String;
                final proof = Proof();
                final cashCtl = TextEditingController();
                final oldBal = core.customers.balance(o['customer_id'] as String);
                final go = await showDialog<bool>(
                  context: c,
                  builder: (d) => ZDialog(
                    title: Text(context.tr('deliver')),
                    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Order ${rs(o['total'])}${app.seesBalance ? ' • old balance ${rs(oldBal)} • total due ${rs(oldBal + (o['total'] as int))}' : ''}'),
                      const SizedBox(height: 8),
                      MoneyField(key: const Key('deliver_cash'), controller: cashCtl,
                          label: 'Cash received now (more than the order clears the old balance)'),
                      const SizedBox(height: 8),
                      const Text('Optional: customer signature, photo of the goods, location.'),
                      const SizedBox(height: 8),
                      ProofSection(proof: proof),
                    ]),
                    actions: [
                      OutlinedButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                      FilledButton(key: const Key('confirm_deliver'), onPressed: () => Navigator.pop(d, true), child: Text(context.tr('deliver'))),
                    ],
                  ),
                );
                if (go != true || !c.mounted) return;
                final r = guarded(c, () => app.db.tx(() {
                      final iid = core.orders.deliver(app.actor!, id, locationId: loc,
                          payments: [if (paisa(cashCtl) > 0) PaymentInput('cash', paisa(cashCtl))]);
                      proof.saveTo(core, app.actor!, 'invoice', iid);
                      return iid;
                    }), success: 'Delivered. Invoice made.');
                proof.dispose();
                if (r != null && c.mounted) Navigator.pop(c);
              },
              child: Text(context.tr('deliver')),
            ),
          if (app.can(Perm.salesCreate) && [OrderStatus.loaded, OrderStatus.outForDelivery, OrderStatus.partiallyDelivered].contains(st))
            TextButton(
              onPressed: () async {
                final reason = await _askReason(c, 'Why was it not delivered?');
                if (reason == null || !c.mounted) return;
                if (guarded(c, () {
                      core.orders.markReturned(app.actor!, id, reason);
                      return true;
                    }) !=
                    null) {
                  Navigator.pop(c);
                }
              },
              child: Text(context.tr('failed')),
            ),
          if (app.can(Perm.ordersApprove) && ![OrderStatus.delivered, OrderStatus.cancelled, OrderStatus.returned].contains(st))
            TextButton(
              onPressed: () async {
                final reason = await _askReason(c, 'Why cancel this order?');
                if (reason == null || !c.mounted) return;
                if (guarded(c, () {
                      core.orders.cancel(app.actor!, id, reason);
                      return true;
                    }) !=
                    null) {
                  Navigator.pop(c);
                }
              },
              child: Text(context.tr('cancel')),
            ),
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('close'))),
        ],
      ),
    );
  }
}

Future<String?> _askReason(BuildContext context, String title) async {
  final t = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: Text(title),
      content: TextField(controller: t, autofocus: true, decoration: InputDecoration(labelText: context.tr('reason'))),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, t.text.trim().isEmpty ? null : t.text.trim()), child: Text(context.tr('save'))),
      ],
    ),
  );
}

/// Prints every bill of one day (one route or all), in the route's shop order.
Future<void> printDayBills(BuildContext context) async {
  final app = AppScope.read(context);
  final core = app.core;
  var date = core.ctx.today();
  String? routeId;
  final routes = core.routes.routes();
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: const Text('Print bills'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_month),
            title: Text(date),
            onTap: () async {
              final p = await showDatePicker(context: c, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDate: DateTime.parse(date));
              if (p != null) set(() => date = p.toIso8601String().substring(0, 10));
            },
          ),
          DropdownButtonFormField<String?>(
            initialValue: routeId,
            decoration: InputDecoration(labelText: context.tr('route')),
            items: [
              const DropdownMenuItem(value: null, child: Text('All routes')),
              for (final r in routes) DropdownMenuItem(value: r['id'] as String, child: Text('${r['name']}')),
            ],
            onChanged: (v) => set(() => routeId = v),
          ),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('print'))),
        ],
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  final ids = core.printing.dayInvoiceIds(date, routeId: routeId);
  if (ids.isEmpty) {
    toast(context, 'No bills on $date');
    return;
  }
  await showDocuments(context, (l) => [for (final i in ids) core.printing.invoice(app.actor!, i, lang: l)], fileName: 'Bills $date');
}
