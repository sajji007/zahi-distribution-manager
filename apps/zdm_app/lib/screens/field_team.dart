import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/proof.dart';
import '../ui/widgets.dart';
import 'activity.dart';
import '../ui/zui.dart';
import 'sale.dart';

/// Order booker's day on the phone: today's route, one tap per shop for
/// order, repeat order, recovery or "no order" with a reason. Everything
/// goes to the office at the next sync (Wi-Fi or internet).
class RouteVisitsScreen extends StatefulWidget {
  const RouteVisitsScreen({super.key});
  @override
  State<RouteVisitsScreen> createState() => _RouteVisitsScreenState();
}

class _RouteVisitsScreenState extends State<RouteVisitsScreen> {
  String q = '';
  String filter = 'all'; // all, left, done

  static Color visitColor(String? v) => switch (v) {
        'order' || 'sale' => Z.g2,
        'recovery' => Colors.blue,
        'no_order' => Z.o2,
        _ => Colors.grey,
      };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = app.device;
    final date = today(context);
    final plan = d.routePlan(app.actor!, date);
    final visited = plan.where((p) => p['visit'] != null).length;
    final productive = plan.where((p) => p['visit'] != null && p['visit'] != 'no_order').length;
    final booked = d.bookedToday(date);
    final shown = plan.where((p) {
      if (filter == 'left' && p['visit'] != null) return false;
      if (filter == 'done' && p['visit'] == null) return false;
      final t = '${p['name']} ${p['shop_name'] ?? ''} ${p['code'] ?? ''} ${p['address'] ?? ''}'.toLowerCase();
      return t.contains(q.toLowerCase());
    }).toList();
    return PageFrame(
      title: context.tr('my_route'),
      actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {}))],
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
        HeroBanner(
          label: context.tr('booked_today'),
          value: rs(booked.value),
          minis: [
            (context.tr('orders'), '${booked.count}'),
            (context.tr('visited'), '$visited / ${plan.length}'),
            (context.tr('productive'), '$productive'),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('route_search'),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search_shop')),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final f in const ['all', 'left', 'done'])
            ZPill(context.tr('visits_$f'), selected: filter == f, onTap: () => setState(() => filter = f)),
        ]),
        const SizedBox(height: 8),
        if (plan.isEmpty)
          EmptyState(context.tr('no_route_today'), icon: Icons.route_outlined)
        else if (shown.isEmpty)
          EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined),
        for (final p in shown)
          ZCard(
            key: Key('visit_${p['id']}'),
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.all(12),
            onTap: () async {
              await shopVisit(context, p);
              if (mounted) setState(() {});
            },
            child: Row(children: [
              LetterAvatar('${p['name']}', size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['shop_name'] ?? p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text([p['name'], p['address']].where((e) => e != null && '$e'.isNotEmpty && e != p['shop_name']).join(' • '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                  if (app.seesBalance && (p['balance'] as int? ?? 0) > 0)
                    Text('${context.tr('balance')}: ${rs(p['balance'])}', style: TextStyle(color: Z.o2, fontSize: 12.5, fontWeight: FontWeight.w600)),
                ]),
              ),
              StatusBadge(context.tr(p['visit'] == null ? 'not_visited' : 'visit_${p['visit']}'), color: visitColor(p['visit'] as String?)),
            ]),
          ),
      ]),
    );
  }
}

Future<(double, double)?> _maybeLocation(BuildContext context) async {
  final app = AppScope.read(context);
  if (!locationSupported || app.db.setting('visit_gps') == 'off') return null;
  try {
    return await currentLocation(context);
  } catch (_) {
    return null;
  }
}

/// One shop on the route: what can be done there.
Future<void> shopVisit(BuildContext context, Map<String, Object?> shop) async {
  final app = AppScope.read(context);
  final cid = shop['id'] as String;
  final last = app.device.lastLines(cid);
  final usual = app.device.usualLines(cid);
  final balance = app.device.customerBalance(cid);
  final can = app.can;
  final pick = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            LetterAvatar('${shop['name']}', size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${shop['shop_name'] ?? shop['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                Text([shop['name'], shop['mobile'], shop['address']].where((e) => e != null && '$e'.isNotEmpty).join(' • '),
                    style: TextStyle(color: Z.sub(c), fontSize: 12.5)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          if (app.seesBalance) Text('${c.tr('balance')}: ${rs(balance)}', style: TextStyle(fontWeight: FontWeight.w700, color: balance > 0 ? Z.o2 : Z.g2)),
          const SizedBox(height: 12),
          if (can(Perm.ordersCreate))
            GradientButton(key: const Key('visit_order'), label: c.tr('book_order'), icon: Icons.assignment_rounded,
                onPressed: () => Navigator.pop(c, 'order')),
          if (can(Perm.ordersCreate) && last.isNotEmpty) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
                key: const Key('visit_repeat'),
                onPressed: () => Navigator.pop(c, 'repeat'),
                icon: const Icon(Icons.replay_rounded),
                label: Text('${c.tr('repeat_last_order')} (${last.length})')),
          ],
          if (can(Perm.ordersCreate) && usual.isNotEmpty) ...[
            const SizedBox(height: 8),
            // 1.4.8: what this shop usually takes in a week (last 4 weeks).
            OutlinedButton.icon(
                key: const Key('visit_usual'),
                onPressed: () => Navigator.pop(c, 'usual'),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: Text('Usual order (${usual.length} items)')),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  usual.map((l) => '${app.db.scalar<String>('SELECT name FROM products WHERE id = ?', [l['product_id']]) ?? '?'} ${l['qty']}').join(', '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(c), fontSize: 12)),
            ),
          ],
          const SizedBox(height: 8),
          Row(children: [
            if (can(Perm.recoveryCreate))
              Expanded(
                child: OutlinedButton.icon(
                    key: const Key('visit_recovery'),
                    onPressed: () => Navigator.pop(c, 'recovery'),
                    icon: const Icon(Icons.savings_rounded),
                    label: Text(c.tr('recovery'))),
              ),
            if (can(Perm.recoveryCreate)) const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                  key: const Key('visit_no_order'),
                  onPressed: () => Navigator.pop(c, 'no_order'),
                  icon: const Icon(Icons.block_rounded),
                  label: Text(c.tr('no_order'))),
            ),
          ]),
          if (shop['lat'] != null && shop['lng'] != null)
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(TeamService.mapLink((shop['lat'] as num).toDouble(), (shop['lng'] as num).toDouble())),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.map_rounded),
              label: Text(c.tr('open_map')),
            ),
        ]),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'order' || 'repeat' || 'usual':
      final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => SaleScreen(
                customerId: cid,
                orderMode: true,
                initialLines: pick == 'repeat'
                    ? [for (final l in last) (productId: l['product_id'] as String, unitId: l['unit_id'] as String, qty: l['qty'] as int)]
                    : pick == 'usual'
                        ? [
                            for (final l in usual)
                              (productId: l['product_id'] as String, unitId: app.core.products.baseUnit(l['product_id'] as String)['id'] as String, qty: l['qty'] as int)
                          ]
                        : const [],
              )));
      if (done == true && context.mounted) {
        final loc = await _maybeLocation(context);
        if (context.mounted) {
          guarded(context, () => app.device.logVisit(app.actor!, customerId: cid, outcome: 'order', lat: loc?.$1, lng: loc?.$2));
        }
      }
    case 'recovery':
      final amount = TextEditingController();
      var method = 'cash';
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, set) => ZDialog(
            compact: true,
            title: Text(c.tr('recovery')),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              MoneyField(controller: amount, label: c.tr('amount'), required: true),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: InputDecoration(labelText: c.tr('method')),
                items: [for (final m in const ['cash', 'jazzcash', 'easypaisa', 'bank', 'cheque']) DropdownMenuItem(value: m, child: Text(m))],
                onChanged: (v) => set(() => method = v ?? 'cash'),
              ),
            ]),
            actions: [
              OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('cancel'))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('save'))),
            ],
          ),
        ),
      );
      if (ok != true || !context.mounted || paisa(amount) <= 0) return;
      final loc = await _maybeLocation(context);
      if (!context.mounted) return;
      guarded(context, () {
        app.device.receive(app.actor!, customerId: cid, amount: paisa(amount), method: method, lat: loc?.$1, lng: loc?.$2);
        return app.device.logVisit(app.actor!, customerId: cid, outcome: 'recovery', amount: paisa(amount), lat: loc?.$1, lng: loc?.$2);
      }, success: context.tr('saved_will_sync'));
    case 'no_order':
      String? reason;
      final notes = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, set) => ZDialog(
            compact: true,
            title: Text(c.tr('why_no_order')),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in noOrderReasons) ZPill(r, selected: reason == r, onTap: () => set(() => reason = r)),
              ]),
              const SizedBox(height: 10),
              TextField(controller: notes, decoration: InputDecoration(labelText: c.tr('notes'))),
            ]),
            actions: [
              OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('cancel'))),
              FilledButton(key: const Key('no_order_save'), onPressed: reason == null ? null : () => Navigator.pop(c, true), child: Text(c.tr('save'))),
            ],
          ),
        ),
      );
      if (ok != true || !context.mounted) return;
      final loc = await _maybeLocation(context);
      if (!context.mounted) return;
      guarded(context, () => app.device.logVisit(app.actor!, customerId: cid, outcome: 'no_order', reason: reason,
          notes: notes.text.trim().isEmpty ? null : notes.text.trim(), lat: loc?.$1, lng: loc?.$2), success: context.tr('saved_will_sync'));
  }
}

// ------------------------------------------------------------------ delivery

/// Delivery man's phone: orders loaded on his vehicle. Deliver all or part,
/// take cash, or mark failed with a reason.
class MyDeliveriesScreen extends StatefulWidget {
  const MyDeliveriesScreen({super.key});
  @override
  State<MyDeliveriesScreen> createState() => _MyDeliveriesScreenState();
}

class _MyDeliveriesScreenState extends State<MyDeliveriesScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.device.myDeliveries();
    final left = list.where((o) => o['local'] == null).toList();
    final done = list.where((o) => o['local'] == 'delivered').length;
    final failed = list.where((o) => o['local'] == 'failed').length;
    final value = left.fold<int>(0, (a, o) => a + (o['remaining'] as int? ?? 0));
    return PageFrame(
      title: context.tr('my_deliveries'),
      actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {}))],
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
        HeroBanner(
          label: context.tr('to_deliver'),
          value: rs(value),
          colors: Z.orange,
          minis: [
            (context.tr('orders'), '${left.length}'),
            (context.tr('delivered'), '$done'),
            (context.tr('failed'), '$failed'),
          ],
        ),
        if (app.device.vehicleId == null)
          Padding(padding: const EdgeInsets.all(12), child: Text(context.tr('no_vehicle_phone'))),
        if (list.isEmpty) EmptyState(context.tr('no_deliveries'), icon: Icons.local_shipping_outlined),
        for (final o in list)
          ZCard(
            key: Key('delivery_${o['id']}'),
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.all(12),
            onTap: o['local'] != null
                ? null
                : () async {
                    await deliverySheet(context, o);
                    if (mounted) setState(() {});
                  },
            child: Row(children: [
              Chip3D(icon: Icons.storefront_rounded, colors: Z.chip(Z.hash('${o['customer_name']}')), size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${o['shop_name'] ?? o['customer_name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  Text('${o['order_no']} • ${o['address'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                  Text(rs(o['remaining']), style: TextStyle(fontWeight: FontWeight.w800, color: Z.accent(context))),
                ]),
              ),
              StatusBadge(
                context.tr(o['local'] == 'delivered' ? 'delivered' : o['local'] == 'failed' ? 'failed' : o['status'] == 'partially_delivered' ? 'partial' : 'to_deliver'),
                color: o['local'] == 'delivered' ? Z.g2 : o['local'] == 'failed' ? Colors.red : Z.o2,
              ),
            ]),
          ),
      ]),
    );
  }
}

Future<void> deliverySheet(BuildContext context, Map<String, Object?> order) async {
  final app = AppScope.read(context);
  final oid = order['id'] as String;
  final lines = app.device.remainingLines(oid).where((l) => (l['remaining'] as int) > 0).toList();
  final qty = {for (final l in lines) l['id'] as String: l['remaining'] as int};
  // + and - move by a carton or by a piece, as picked on each item.
  final step = {for (final l in lines) l['id'] as String: app.core.products.pickUnits(l['product_id'] as String).last};
  final cash = TextEditingController();
  final digital = TextEditingController();
  var digitalMethod = 'jazzcash';
  final proof = Proof();
  String? result;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final partial = lines.any((l) => qty[l['id']] != l['remaining']);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${order['shop_name'] ?? order['customer_name']} • ${order['order_no']}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                if (order['mobile'] != null) Text('${order['mobile']}', style: TextStyle(color: Z.sub(c))),
                const SizedBox(height: 8),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${l['product']}\n${app.core.products.describeQty(l['product_id'] as String, l['remaining'] as int)}',
                              style: const TextStyle(fontSize: 13.5)),
                          if (app.core.products.carton(l['product_id'] as String) != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Wrap(spacing: 6, runSpacing: 4, children: [
                                for (final u in app.core.products.pickUnits(l['product_id'] as String).reversed)
                                  ZPill('${u['name']}', key: Key('deliver_${u['name']}_${l['id']}'), selected: step[l['id']]!['id'] == u['id'],
                                      onTap: () => set(() => step[l['id'] as String] = u)),
                              ]),
                            ),
                        ]),
                      ),
                      QtyStepper(
                        qty: qty[l['id']]!,
                        middle: Text(app.core.products.qtyText(l['product_id'], qty[l['id']]!), style: const TextStyle(fontWeight: FontWeight.w800)),
                        onMinus: qty[l['id']]! > 0
                            ? () => set(() => qty[l['id'] as String] = (qty[l['id']]! - (step[l['id']]!['factor'] as int)).clamp(0, l['remaining'] as int))
                            : null,
                        onPlus: () => set(() => qty[l['id'] as String] = (qty[l['id']]! + (step[l['id']]!['factor'] as int)).clamp(0, l['remaining'] as int)),
                      ),
                    ]),
                  ),
                Text(c.tr('qty_base_hint'), style: TextStyle(color: Z.sub(c), fontSize: 12)),
                const SizedBox(height: 8),
                MoneyField(controller: cash, label: c.tr('cash_received')),
                Row(children: [
                  Expanded(child: MoneyField(controller: digital, label: c.tr('digital_received'))),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: digitalMethod,
                    items: [for (final m in const ['jazzcash', 'easypaisa', 'bank', 'cheque']) DropdownMenuItem(value: m, child: Text(m))],
                    onChanged: (v) => set(() => digitalMethod = v ?? 'jazzcash'),
                  ),
                ]),
                const SizedBox(height: 8),
                ProofSection(proof: proof),
                const SizedBox(height: 12),
                GradientButton(
                  key: const Key('deliver_save'),
                  label: c.tr(partial ? 'deliver_part' : 'deliver_all'),
                  icon: Icons.check_circle_rounded,
                  onPressed: () {
                    final r = guarded(c, () => app.device.deliverOrder(app.actor!,
                        orderId: oid,
                        delivered: partial ? qty : null,
                        payments: [
                          if (paisa(cash) > 0) PaymentInput('cash', paisa(cash)),
                          if (paisa(digital) > 0) PaymentInput(digitalMethod, paisa(digital)),
                        ],
                        attachments: proof.attachments,
                        lat: proof.lat,
                        lng: proof.lng));
                    if (r != null) {
                      result = '${c.tr('delivered')}: ${rs(r.total)}';
                      Navigator.pop(c);
                    }
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('deliver_failed'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () async {
                    final reason = await _pickFailReason(c);
                    if (reason == null || !c.mounted) return;
                    final r = guarded(c, () => app.device.failDelivery(app.actor!, orderId: oid, reason: reason, lat: proof.lat, lng: proof.lng));
                    if (r != null && c.mounted) {
                      result = c.tr('marked_failed');
                      Navigator.pop(c);
                    }
                  },
                  icon: const Icon(Icons.cancel_outlined),
                  label: Text(c.tr('delivery_failed')),
                ),
              ]),
            ),
          ),
        );
      },
    ),
  );
  proof.dispose();
  if (result != null && context.mounted) toast(context, '$result. ${context.tr('saved_will_sync')}');
}

const deliveryFailReasons = ['Shop closed', 'Customer refused', 'No cash', 'Wrong items', 'Could not reach', 'Other'];

Future<String?> _pickFailReason(BuildContext context) {
  String? reason;
  final other = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        compact: true,
        title: Text(c.tr('delivery_failed')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in deliveryFailReasons) ZPill(r, selected: reason == r, onTap: () => set(() => reason = r)),
          ]),
          if (reason == 'Other') TextField(controller: other, decoration: InputDecoration(labelText: c.tr('notes'))),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(c.tr('cancel'))),
          FilledButton(
            onPressed: reason == null ? null : () => Navigator.pop(c, reason == 'Other' && other.text.trim().isNotEmpty ? other.text.trim() : reason),
            child: Text(c.tr('save')),
          ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ office: dispatch

/// Office: approved orders → vehicle (with the load sheet), and the live
/// delivery board.
class DispatchScreen extends StatefulWidget {
  const DispatchScreen({super.key});
  @override
  State<DispatchScreen> createState() => _DispatchScreenState();
}

class _DispatchScreenState extends State<DispatchScreen> {
  final picked = <String>{};
  String? vehicleId;
  bool noVehicle = false;
  String? warehouseId;
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final date = today(context);
    final ready = core.dispatch.readyOrders();
    picked.removeWhere((id) => !ready.any((o) => o['id'] == id));
    final vehicles = core.vehicles.all();
    final warehouses = core.stock.warehouses();
    if (!noVehicle) vehicleId ??= vehicles.firstOrNull?['id'] as String?;
    warehouseId ??= warehouses.firstOrNull?['id'] as String?;
    final counts = core.dispatch.boardCounts(date);
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final summary = picked.isEmpty ? const <Map<String, Object?>>[] : core.dispatch.loadSummary(picked.toList());

    final readyList = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (ready.isEmpty) EmptyState(context.tr('no_ready_orders'), icon: Icons.assignment_turned_in_outlined),
      if (ready.isNotEmpty)
        Row(children: [
          Checkbox(
            value: picked.length == ready.length,
            tristate: false,
            onChanged: (v) => setState(() => v == true ? picked.addAll(ready.map((o) => o['id'] as String)) : picked.clear()),
          ),
          Text('${context.tr('select_all')} (${ready.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      for (final o in ready)
        ZCard(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          onTap: () => setState(() => picked.contains(o['id']) ? picked.remove(o['id']) : picked.add(o['id'] as String)),
          child: Row(children: [
            Checkbox(value: picked.contains(o['id']), onChanged: (v) => setState(() => v == true ? picked.add(o['id'] as String) : picked.remove(o['id']))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${o['shop_name'] ?? o['customer_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${o['order_no']} • ${o['route_name'] ?? '-'} • ${o['date']}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              ]),
            ),
            Text(rs(o['total']), style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ),
    ]);

    final loadPanel = ZCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.tr('load_sheet'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String?>(
          key: const Key('dispatch_vehicle'),
          isExpanded: true,
          initialValue: vehicleId,
          decoration: InputDecoration(labelText: context.tr('vehicle')),
          items: [
            for (final v in vehicles) DropdownMenuItem(value: v['id'] as String, child: Text('${v['number']}')),
            // Vehicle is optional: bills straight from the warehouse.
            const DropdownMenuItem(value: null, child: Text('No vehicle (bill from warehouse)', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            vehicleId = v;
            noVehicle = v == null;
          }),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: warehouseId,
          decoration: InputDecoration(labelText: context.tr('warehouse')),
          items: [for (final w in warehouses) DropdownMenuItem(value: w['id'] as String, child: Text('${w['name']}'))],
          onChanged: (v) => setState(() => warehouseId = v),
        ),
        const SizedBox(height: 10),
        if (summary.isEmpty) Text(context.tr('pick_orders_first'), style: TextStyle(color: Z.sub(context))),
        for (final s in summary)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Expanded(child: Text('${s['name']}')),
              Text(core.products.describeQty(s['product_id'] as String, s['base_qty'] as int), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('print_load_sheet'),
          icon: const Icon(Icons.print),
          label: Text('${context.tr('print')} ${context.tr('load_sheet')}'),
          onPressed: summary.isEmpty
              ? null
              : () => showDocument(
                    context,
                    (l) => core.printing.loadSheet(lang: l, meta: [
                      PrintKV('Date', date),
                      PrintKV(context.tr('vehicle'), vehicleId == null ? '-' : '${vehicles.firstWhere((x) => x['id'] == vehicleId)['number']}'),
                      PrintKV(context.tr('orders'), '${picked.length}'),
                    ], items: [
                      for (final s in summary) ('${s['name']}', core.products.describeQty(s['product_id'] as String, s['base_qty'] as int)),
                    ]),
                    fileName: 'Load sheet $date',
                  ),
        ),
        const SizedBox(height: 12),
        if (vehicleId == null)
          GradientButton(
            key: const Key('bill_no_vehicle'),
            label: 'Make bills (${picked.length})',
            icon: Icons.receipt_long,
            onPressed: picked.isEmpty || warehouseId == null || !app.can(Perm.salesCreate)
                ? null
                : () async {
                    if (!await confirm(context, 'Make ${picked.length} bills from the warehouse?') || !context.mounted) return;
                    final failed = <String, String>{};
                    final ids = guarded(context, () => core.orders.billAll(app.actor!, picked.toList(), warehouseId!, failed: failed));
                    if (ids == null || !context.mounted) return;
                    setState(picked.clear);
                    if (failed.isNotEmpty) toast(context, '${failed.length} not billed: ${failed.values.toSet().join('; ')}', error: true);
                    if (ids.isNotEmpty) {
                      await showDocuments(context, (l) => [for (final i in ids) core.printing.invoice(app.actor!, i, lang: l)], fileName: 'Bills $date');
                    }
                  },
          )
        else
        GradientButton(
          key: const Key('dispatch_go'),
          label: '${context.tr('dispatch')} (${picked.length})',
          icon: Icons.local_shipping_rounded,
          onPressed: picked.isEmpty || vehicleId == null || warehouseId == null || !app.can(Perm.dispatchManage)
              ? null
              : () async {
                  final v = vehicles.firstWhere((x) => x['id'] == vehicleId);
                  if (!await confirm(context, '${context.tr('dispatch')} ${picked.length} → ${v['number']}?') || !context.mounted) return;
                  final r = guarded(context, () => core.dispatch.dispatch(app.actor!, orderIds: picked.toList(), vehicleId: vehicleId!, warehouseId: warehouseId!),
                      success: context.tr('dispatched'));
                  if (r != null) setState(picked.clear);
                },
        ),
      ]),
    );

    final board = core.dispatch.board(date);
    Color statusColor(String s) => switch (s) {
          'delivered' => Z.g2,
          'partially_delivered' => Colors.blue,
          'returned' => Colors.red,
          _ => Z.o2,
        };
    final boardView = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        StatCard(icon: Icons.local_shipping, label: context.tr('on_road'), value: '${counts['on_road']}', width: 170),
        StatCard(icon: Icons.timelapse, label: context.tr('partial'), value: '${counts['partial']}', width: 170, tone: 2),
        StatCard(icon: Icons.check_circle, label: context.tr('delivered'), value: '${counts['delivered']}', width: 170, tone: 1),
        StatCard(icon: Icons.cancel, label: context.tr('failed'), value: '${counts['failed_today']}', width: 170, color: Colors.red),
        StatCard(icon: Icons.pending_actions, label: context.tr('waiting_approval'), value: '${counts['pending_approval']}', width: 170, tone: 3),
      ]),
      const SizedBox(height: 10),
      if (board.isEmpty) EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined),
      for (final o in board)
        ZCard(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${o['shop_name'] ?? o['customer_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${o['order_no']} • ${o['vehicle_no'] ?? '-'}${o['last_failure'] == null ? '' : ' • ${o['last_failure']}'}',
                    style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(rs(o['total']), style: const TextStyle(fontWeight: FontWeight.w800)),
              StatusBadge('${o['status']}'.replaceAll('_', ' '), color: statusColor(o['status'] as String)),
            ]),
          ]),
        ),
    ]);

    return PageFrame(
      title: context.tr('dispatch'),
      actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {}))],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Wrap(spacing: 8, children: [
          ZPill('${context.tr('ready_to_load')} (${counts['ready']})', selected: tab == 0, onTap: () => setState(() => tab = 0)),
          ZPill('${context.tr('delivery_board')} (${counts['on_road']! + counts['partial']!})', selected: tab == 1, onTap: () => setState(() => tab = 1)),
        ]),
        const SizedBox(height: 10),
        if (tab == 1)
          boardView
        else if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: readyList),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: loadPanel),
          ])
        else ...[
          loadPanel,
          const SizedBox(height: 10),
          readyList,
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ office: team

/// What every booker, salesman and driver did today, and where their phone
/// last synced from.
class TeamTodayScreen extends StatefulWidget {
  const TeamTodayScreen({super.key});
  @override
  State<TeamTodayScreen> createState() => _TeamTodayScreenState();
}

class _TeamTodayScreenState extends State<TeamTodayScreen> {
  String? date;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = date ?? today(context);
    final team = app.core.team.today(app.actor!, d);
    final visits = app.core.visits.forDate(d);
    return PageFrame(
      title: context.tr('team_today'),
      actions: [
        IconButton(
          tooltip: context.tr('date'),
          icon: const Icon(Icons.calendar_month),
          onPressed: () async {
            final p = await showDatePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDate: DateTime.parse(d));
            if (p != null) setState(() => date = p.toIso8601String().substring(0, 10));
          },
        ),
        IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {})),
      ],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text(d, style: Theme.of(context).textTheme.titleMedium),
        _staffCash(context, app),
        if (team.isEmpty) EmptyState(context.tr('no_team'), icon: Icons.groups_outlined),
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 1100 ? 3 : box.maxWidth >= 700 ? 2 : 1;
          final w = (box.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final t in team)
              SizedBox(
                width: w,
                child: ZCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      LetterAvatar('${t['name']}', size: 42),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text('${t['role']}${t['device'] == null ? '' : ' • ${t['device']}'}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                        ]),
                      ),
                      if (t['lat'] != null)
                        IconButton(
                          tooltip: context.tr('open_map'),
                          icon: Icon(Icons.location_on, color: Z.o2),
                          onPressed: () => launchUrl(Uri.parse(TeamService.mapLink((t['lat'] as num).toDouble(), (t['lng'] as num).toDouble())),
                              mode: LaunchMode.externalApplication),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 14, runSpacing: 4, children: [
                      _kv(context, context.tr('visited'), '${t['visits']} (${t['productive']} ${context.tr('productive')})'),
                      if (_planned(app, t['user_id'] as String, d) case final p? when p > 0)
                        _kv(context, 'Route', '${t['visits']}/$p ${(t['visits'] as int) >= p ? '✓ done' : 'shops'}'),
                      _kv(context, context.tr('orders'), '${t['orders']} • ${rs(t['order_value'])}'),
                      _kv(context, context.tr('sales'), rs(t['sales'])),
                      _kv(context, context.tr('delivered'), '${t['delivered']}'),
                      _kv(context, context.tr('recovery'), rs(t['recovery'])),
                    ]),
                    if ((t['target'] as int? ?? 0) > 0) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: ((t['achieved'] as int) / (t['target'] as int)).clamp(0, 1).toDouble(),
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      Text('${context.tr('target')}: ${rs(t['achieved'])} / ${rs(t['target'])}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
                    ],
                    if (t['last_seen'] != null)
                      Text('${context.tr('last_sync')}: ${'${t['last_seen']}'.replaceFirst('T', ' ').substring(0, 16)}${t['via'] == 'cloud' ? ' (internet)' : ''}',
                          style: TextStyle(color: Z.sub(context), fontSize: 12)),
                  ]),
                ),
              ),
          ]);
        }),
        SectionTitle('${context.tr('visits')} (${visits.length})'),
        RowsTable(
          rows: visits,
          columns: const ['customer_name', 'user_name', 'outcome', 'reason', 'at'],
          headers: {'customer_name': context.tr('customer'), 'user_name': context.tr('user'), 'outcome': context.tr('result'),
            'reason': context.tr('reason'), 'at': context.tr('time')},
        ),
      ]),
    );
  }

  /// Shops planned on this person's routes for the day (by visit days).
  int? _planned(AppState app, String userId, String date) {
    try {
      return app.core.visits.routePlan(app.core.users.actorFor(userId), date).length;
    } catch (_) {
      return null;
    }
  }

  /// Who holds how much cash, and the office receiving it.
  Widget _staffCash(BuildContext context, AppState app) {
    final cash = app.core.team.staffCash(app.actor!);
    if (cash.isEmpty && !app.can(Perm.setup)) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(context.tr('staff_cash')),
      for (final c in cash)
        ZCard(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            LetterAvatar('${c['name']}', size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${c['name']} • ${context.tr('cash_in_hand')}: ${rs(c['in_hand'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('Collected ${rs(c['collected'])} • spent ${rs(c['spent'])} • given to office ${rs(c['handed'])}',
                    style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                if (c['last_handover'] != null)
                  Text('Last: ${c['last_handover']}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
              ]),
            ),
            IconButton(
              tooltip: 'Recovery voucher',
              icon: const Icon(Icons.receipt),
              onPressed: () => showDocument(context, (l) => app.core.printing.recoveryVoucher(app.actor!, c['user_id'] as String, today(context), lang: l),
                  fileName: 'Voucher ${c['name']}'),
            ),
            if (app.can(Perm.closingApprove) && (c['in_hand'] as int) > 0)
              FilledButton.icon(
                key: Key('receive_cash_${c['user_id']}'),
                icon: const Icon(Icons.payments),
                label: const Text('Receive cash'),
                onPressed: () async {
                  final amt = TextEditingController(text: Money.format(c['in_hand'] as int, symbol: false));
                  final note = TextEditingController();
                  // Today's cash recoveries by this person: the office ticks each one it checked.
                  final recs = app.core.db.query(
                      "SELECT r.id, r.receipt_no, r.amount, cu.name FROM receipts r JOIN customers cu ON cu.id = r.customer_id "
                      "WHERE r.created_by = ? AND r.date = ? AND r.method = 'cash' AND r.status = 'posted' ORDER BY r.created_at",
                      [c['user_id'], today(context)]);
                  final ticked = <String>{for (final r in recs) r['id'] as String};
                  String? handoverId;
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (d) => StatefulBuilder(builder: (d, set) => ZDialog(
                      title: Text('Cash from ${c['name']}'),
                      content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final r in recs)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: ticked.contains(r['id']),
                            title: Text('${r['name']} • ${r['receipt_no']}'),
                            secondary: Text(rs(r['amount'])),
                            onChanged: (v) => set(() {
                              v == true ? ticked.add(r['id'] as String) : ticked.remove(r['id']);
                              amt.text = Money.format(recs.where((x) => ticked.contains(x['id'])).fold<int>(0, (a, x) => a + (x['amount'] as int)),
                                  symbol: false);
                            }),
                          ),
                        TextField(controller: amt, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount received')),
                        TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
                      ]))),
                      actions: [
                        OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
                        FilledButton(
                          onPressed: () {
                            final id = guarded(d, () => app.core.team.receiveCash(app.actor!, userId: c['user_id'] as String, amount: paisa(amt),
                                note: note.text.trim().isEmpty ? null : note.text.trim()));
                            if (id != null) handoverId = id;
                            Navigator.pop(d, id != null);
                          },
                          child: Text(context.tr('save')),
                        ),
                      ],
                    )),
                  );
                  if (ok == true) setState(() {});
                  // Printer settings "Deposit slips" on: slip for the cash taken.
                  if (ok == true && handoverId != null && app.core.printing.depositSlips && context.mounted) {
                    await showDocument(context, (l) => app.core.printing.cashHandoverSlip(app.actor!, handoverId!, lang: l),
                        fileName: 'Cash slip ${c['name']}');
                  }
                },
              ),
          ]),
        ),
      // Owner/Admin: cash taken from staff, tap to edit or delete.
      if (app.can(Perm.setup)) ...[
        SectionTitle('Cash received from staff (last 30 days)'),
        RowsTable(
          rows: app.core.db.query(
              "SELECT h.id, h.date, u.display_name staff, h.amount, CASE h.status WHEN 'posted' THEN '' ELSE h.status END status, "
              'r.display_name by_name FROM cash_handovers h LEFT JOIN users u ON u.id = h.user_id LEFT JOIN users r ON r.id = h.received_by '
              "WHERE h.date >= date('now','-30 day') ORDER BY h.created_at DESC LIMIT 100"),
          columns: const ['date', 'staff', 'amount', 'by_name', 'status'],
          headers: const {'date': 'Date', 'staff': 'Staff', 'amount': 'Amount', 'by_name': 'Received by', 'status': 'Status'},
          money: const {'amount'},
          onTap: (h) async {
            if (await editEntry(context, {
              'type': 'cash_handover', 'id': h['id'], 'status': h['status'], 'amount': h['amount'], 'no': '',
              'party': h['staff'], 'date': h['date'], 'by_name': h['by_name'],
            })) setState(() {});
          },
        ),
      ],
    ]);
  }

  Widget _kv(BuildContext context, String k, String v) => Text.rich(TextSpan(children: [
        TextSpan(text: '$k: ', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
        TextSpan(text: v, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ]));
}
