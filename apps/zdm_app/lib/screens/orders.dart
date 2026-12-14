import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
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

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.core.orders.list(status: status);
    return PageFrame(
      title: context.tr('orders'),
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
                        LetterAvatar('${o['customer_name']}', size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${o['customer_name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            Text('${o['order_no']} • ${o['date']}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(rs(o['total']), style: const TextStyle(fontWeight: FontWeight.w800, color: Z.g2)),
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
                final go = await showDialog<bool>(
                  context: c,
                  builder: (d) => ZDialog(
                    title: Text(context.tr('deliver')),
                    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                      final iid = core.orders.deliver(app.actor!, id, locationId: loc);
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
