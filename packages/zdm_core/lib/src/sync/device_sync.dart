import 'dart:convert';

import '../core.dart';
import '../db/database.dart';
import '../parties/parties.dart';
import '../sales/attachments.dart';
import '../sales/sales.dart';
import '../field/field_team.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import 'sync.dart';
import 'sync_crypto.dart';
import 'transport.dart' show SyncClient;

/// Field device (salesman / driver phone) side of sync.
///
/// The device keeps the office snapshot (products, prices, assigned
/// customers, vehicle stock allocation, balances) and records its work as
/// outbox events. Local figures are snapshot − pending events, so the
/// device never sells stock it doesn't have, even offline for days.
class DeviceSync {
  final ZdmCore core;
  DeviceSync(this.core);
  ZdmDatabase get db => core.db;

  bool get paired => db.setting('sync_key') != null;
  String? get deviceId => db.setting('sync_device_id');
  String? get vehicleId => db.setting('sync_vehicle_id');

  /// Step 1 on the phone after scanning the office QR.
  Future<Map<String, Object?>> pairingRequest(Map<String, Object?> qr, {String? deviceId}) async {
    require(qr['zdm_pair'] == 1, 'bad_qr', 'This QR code is not a ZDM pairing code');
    final kp = await SyncCrypto.newKeyPair();
    final id = deviceId ?? 'dev-${Ids.newId()}';
    db.setSetting('sync_pending_priv', kp.priv);
    db.setSetting('sync_device_id', id);
    return {'device_id': id, 'device_pub': kp.pub, 'code': qr['code'],
      'proof': SyncCrypto.pairingProof(qr['code'] as String, kp.pub, id)};
  }

  /// Step 2: office answered; derive the shared key and load the snapshot.
  Future<void> finishPairing(Map<String, Object?> qr, Map<String, Object?> response) async {
    require(response['ok'] == true, 'pair_failed', 'Pairing failed');
    final id = db.setting('sync_device_id')!;
    final key = await SyncCrypto.deriveKey(myPrivB64: db.setting('sync_pending_priv')!,
        theirPubB64: qr['office_pub'] as String, code: qr['code'] as String, deviceId: id);
    db.tx(() {
      db.setSetting('sync_key', key);
      db.setSetting('sync_office_id', response['office'] as String);
      db.setSetting('sync_office_host', '${qr['host'] ?? ''}');
      db.setSetting('sync_office_port', '${qr['port'] ?? ''}');
      db.setSetting('number_prefix', '${response['number_prefix']}-');
      db.exec("DELETE FROM settings WHERE key = 'sync_pending_priv'");
    });
    await handleReply((response['first'] as Map).cast<String, Object?>());
  }

  // ---------------- recording work offline ----------------

  int _nextSeq() => int.parse(db.nextNo('outbox_seq', ''));

  String _record(Actor actor, String type, Map<String, Object?> payload, {Map<String, Object?> effect = const {}}) {
    require(paired, 'not_paired', 'Pair this device with the office first');
    require(syncEventTypes.contains(type), 'bad_type', 'Unknown event');
    core.ctx.guardWrite();
    final id = payload['id'] as String? ?? Ids.newId();
    final p = {...payload, 'id': id};
    final seq = _nextSeq();
    final hash = eventHash(id, type, seq, p);
    db.insert('outbox', {
      'event_id': id, 'seq': seq, 'type': type, 'hash': hash, 'created_at': core.ctx.now(),
      'payload': jsonEncode({'payload': p, 'user_id': actor.userId, 'effect': effect}),
    });
    return id;
  }

  /// Owner/admin phone: switch a feature on or off. It shows here at once
  /// and goes to the office (and every phone) at the next sync.
  String setFeature(Actor actor, String key, bool on) {
    actor.require(Perm.setup);
    final off = core.setup.featuresOff();
    on ? off.remove(key) : off.add(key);
    db.setSetting('office_features_off', jsonEncode(off.toList()..sort()));
    if (key == 'reorder_low_stock') db.setSetting('purchase_orders_on', on ? '1' : '0');
    return _record(actor, 'feature.set', {'key': key, 'on': on});
  }

  /// Events not yet confirmed by the office (still affect local figures).
  List<Row> _open() => db.query("SELECT * FROM outbox WHERE status IN ('pending','sent','conflict') ORDER BY seq");

  Map<String, Object?> _effect(Row r) => ((jsonDecode(r['payload'] as String) as Map)['effect'] as Map).cast();

  int allocation(String productId) =>
      db.intOf('SELECT COALESCE(qty,0) FROM m_vehicle_allocation WHERE product_id = ?', [productId]);

  int available(String productId) {
    var q = allocation(productId);
    for (final r in _open()) {
      q -= ((_effect(r)['stock'] as Map?)?[productId] as int?) ?? 0;
    }
    return q;
  }

  /// The office does not send balances to this phone's user (user
  /// permission "see customer's udhaar", 1.4.19).
  bool get hidesBalance => db.setting('office_hide_balance') == '1';

  int customerBalance(String customerId) {
    var b = db.intOf('SELECT COALESCE(balance,0) FROM m_customer_balances WHERE customer_id = ?', [customerId]);
    for (final r in _open()) {
      final e = _effect(r);
      if (e['customer_id'] == customerId) b += e['balance'] as int? ?? 0;
    }
    return b;
  }

  int customerContainers(String customerId) {
    var b = db.intOf('SELECT COALESCE(container_balance,0) FROM m_customer_balances WHERE customer_id = ?', [customerId]);
    for (final r in _open()) {
      final e = _effect(r);
      if (e['customer_id'] == customerId) b += e['containers'] as int? ?? 0;
    }
    return b;
  }

  Row _customer(Actor actor, String id) {
    final c = core.customers.get(id);
    core.customers.checkAccess(actor, c);
    return c;
  }

  /// Van sale on the phone. Checks vehicle stock and credit limit the same
  /// way the office will, then queues the invoice.
  ({String id, String invoiceNo, int total}) sell(Actor actor, {required String customerId, required List<SaleLineInput> lines,
      List<PaymentInput> payments = const [], Map<String, int> empties = const {}, String? notes, String? id, int invoiceDiscount = 0,
      List<AttachmentInput> attachments = const [], double? lat, double? lng}) {
    actor.require(Perm.salesCreate);
    final c = _customer(actor, customerId);
    final draft = core.sales.price(actor, customerId: customerId, lines: lines, invoiceDiscount: invoiceDiscount);
    final need = <String, int>{};
    for (final l in draft.lines) {
      need[l.input.productId] = (need[l.input.productId] ?? 0) + l.baseQty + l.freeBaseQty;
    }
    for (final e in need.entries) {
      final have = available(e.key);
      require(e.value <= have, 'insufficient_stock',
          'Only $have ${core.products.get(e.key)['base_unit']} of ${core.products.get(e.key)['name']} left ${vehicleId == null ? 'in stock' : 'in vehicle'}');
    }
    final paid = payments.fold<int>(0, (a, p) => a + p.amount);
    // More than the bill is allowed: the office puts the rest against the old balance.
    final limit = c['credit_limit'] as int;
    final newBal = customerBalance(customerId) + draft.total - paid;
    // Balance not known here: the office checks the limit when the bill arrives.
    if (!hidesBalance && limit > 0 && newBal > limit && draft.total > paid && !actor.can(Perm.creditOverride)) {
      throw ValidationError('credit_limit', 'Credit limit ${Money.format(limit)} exceeded (balance would be ${Money.format(newBal)})');
    }
    var containers = 0;
    for (final l in draft.lines) {
      if (l.product['container_type_id'] != null) containers += l.baseQty + l.freeBaseQty;
    }
    containers -= empties.values.fold<int>(0, (a, b) => a + b);
    final no = core.ctx.docNo('invoice', 'INV-');
    final iid = _record(actor, 'invoice.create', {
      'id': id ?? Ids.newId(), 'customer_id': customerId, 'kind': vehicleId == null ? 'counter' : 'van', 'vehicle_id': vehicleId,
      if (vehicleId == null && db.setting('sync_stock_location_id') != null) 'location_id': db.setting('sync_stock_location_id'),
      'lines': lines.map((l) => l.toJson()).toList(), 'payments': payments.map((p) => p.toJson()).toList(),
      'empties': empties, 'notes': notes, if (invoiceDiscount > 0) 'invoice_discount': invoiceDiscount, 'date': core.ctx.today(), 'invoice_no': no,
      if (attachments.isNotEmpty) 'attachments': [for (final a in attachments) a.toJson()],
      if (lat != null && lng != null) 'lat': lat, if (lat != null && lng != null) 'lng': lng,
    }, effect: {
      'stock': need, 'customer_id': customerId, 'balance': draft.total - paid, 'containers': containers,
      'cash': payments.where((p) => p.method == 'cash').fold<int>(0, (a, p) => a + p.amount),
      'digital': payments.where((p) => p.method != 'cash').fold<int>(0, (a, p) => a + p.amount),
      'sales': draft.total, 'date': core.ctx.today(),
    });
    return (id: iid, invoiceNo: no, total: draft.total);
  }

  String receive(Actor actor, {required String customerId, required int amount, String method = 'cash', String? ref, String? id,
      double? lat, double? lng}) {
    actor.require(Perm.recoveryCreate);
    _customer(actor, customerId);
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    require(['cash', 'bank', 'cheque', 'jazzcash', 'easypaisa'].contains(method), 'bad_method', 'Invalid payment method');
    return _record(actor, 'receipt.create', {
      'id': id ?? Ids.newId(), 'customer_id': customerId, 'amount': amount, 'method': method, 'vehicle_id': vehicleId,
      'ref': ref, 'date': core.ctx.today(), if (lat != null && lng != null) 'lat': lat, if (lat != null && lng != null) 'lng': lng,
    }, effect: {'customer_id': customerId, 'balance': -amount, 'recovery': amount,
      'cash': method == 'cash' ? amount : 0, 'digital': method == 'cash' ? 0 : amount, 'date': core.ctx.today()});
  }

  String expense(Actor actor, {required String categoryId, required int amount, String? description, String? id}) {
    actor.require(Perm.expensesCreate);
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    return _record(actor, 'expense.create', {
      'id': id ?? Ids.newId(), 'category_id': categoryId, 'amount': amount, 'method': 'cash', 'vehicle_id': vehicleId,
      'description': description, 'date': core.ctx.today(),
    }, effect: {'cash': -amount, 'expense': amount, 'date': core.ctx.today()});
  }

  String collectEmpties(Actor actor, {required String typeId, required String customerId, required int qty, String? id}) {
    actor.require(Perm.containersManage);
    _customer(actor, customerId);
    require(qty > 0, 'qty_positive', 'Quantity must be more than zero');
    return _record(actor, 'empties.collect', {
      'id': id ?? Ids.newId(), 'type_id': typeId, 'customer_id': customerId, 'qty': qty, 'vehicle_id': vehicleId,
    }, effect: {'customer_id': customerId, 'containers': -qty});
  }

  String bookOrder(Actor actor, {required String customerId, required List<SaleLineInput> lines, String? deliveryDate,
      String? notes, String? id}) {
    actor.require(Perm.ordersCreate);
    _customer(actor, customerId);
    require(lines.isNotEmpty, 'no_lines', 'Add at least one product');
    final value = core.sales.price(actor, customerId: customerId, lines: lines).total;
    return _record(actor, 'order.create', {
      'id': id ?? Ids.newId(), 'customer_id': customerId, 'lines': lines.map((l) => l.toJson()).toList(),
      'delivery_date': deliveryDate, 'notes': notes, 'order_no': core.ctx.docNo('order', 'ORD-'),
    }, effect: {'value': value, 'date': core.ctx.today()});
  }

  String failDelivery(Actor actor, {required String orderId, required String reason, double? lat, double? lng}) {
    actor.require(Perm.salesCreate);
    require(reason.trim().isNotEmpty, 'reason_required', 'Reason required');
    return _record(actor, 'order.failed', {'id': 'fail:$orderId:${Ids.newId()}', 'order_id': orderId, 'reason': reason,
      if (lat != null && lng != null) 'lat': lat, if (lat != null && lng != null) 'lng': lng, 'at': core.ctx.now()},
        effect: {'order_id': orderId, 'failed': true, 'date': core.ctx.today()});
  }

  // ---------------- order booker ----------------

  /// Records a shop visit (order / sale / recovery / no order + reason).
  String logVisit(Actor actor, {required String customerId, required String outcome, String? reason, String? orderId,
      int amount = 0, String? notes, double? lat, double? lng, String? id}) {
    actor.require(Perm.visitsCreate);
    _customer(actor, customerId);
    require(VisitService.outcomes.contains(outcome), 'bad_outcome', 'Unknown visit result');
    if (outcome == 'no_order') require((reason ?? '').trim().isNotEmpty, 'reason_required', 'Pick why there was no order');
    return _record(actor, 'visit.log', {
      'id': id ?? Ids.newId(), 'customer_id': customerId, 'outcome': outcome, 'reason': reason, 'order_id': orderId,
      'amount': amount, 'notes': notes, 'date': core.ctx.today(), 'at': core.ctx.now(),
      if (lat != null && lng != null) 'lat': lat, if (lat != null && lng != null) 'lng': lng,
    }, effect: {'visit_customer': customerId, 'outcome': outcome, 'date': core.ctx.today()});
  }

  /// What happened at a shop today: from the office snapshot or from this
  /// phone's own unsent work. Order beats sale beats recovery beats no order.
  String? visitState(String customerId, String date) {
    const rank = {'order': 4, 'sale': 3, 'recovery': 2, 'no_order': 1};
    String? best = db.scalar<String>('SELECT outcome FROM m_visits_done WHERE customer_id = ? AND date = ?', [customerId, date]);
    for (final r in db.query("SELECT type, payload FROM outbox WHERE status <> 'rejected'")) {
      final j = jsonDecode(r['payload'] as String) as Map;
      final p = (j['payload'] as Map).cast<String, Object?>();
      if (p['customer_id'] != customerId) continue;
      final e = (j['effect'] as Map).cast<String, Object?>();
      final d = e['date'] ?? p['date'];
      if (d != date) continue;
      final o = switch (r['type']) {
        'visit.log' => p['outcome'] as String,
        'order.create' => 'order',
        'invoice.create' => 'sale',
        'receipt.create' => 'recovery',
        _ => null,
      };
      if (o != null && (rank[o] ?? 0) > (rank[best] ?? 0)) best = o;
    }
    return best;
  }

  /// Today's shops on this user's routes, in visit order, with what was
  /// done at each.
  List<Map<String, Object?>> routePlan(Actor actor, String date) {
    final wd = DateTime.parse(date).weekday.toString();
    final due = {
      for (final r in db.query('SELECT id, visit_days FROM routes WHERE active = 1'))
        if ((r['visit_days'] as String).isEmpty || (r['visit_days'] as String).split(',').contains(wd)) r['id'] as String,
    };
    final list = core.customers.listFor(actor).where((c) => c['route_id'] != null && due.contains(c['route_id'])).toList()
      ..sort((a, b) {
        final r = '${a['route_id']}'.compareTo('${b['route_id']}');
        return r != 0 ? r : (a['visit_seq'] as int).compareTo(b['visit_seq'] as int);
      });
    return [for (final c in list) {...c, 'visit': visitState(c['id'] as String, date), 'balance': customerBalance(c['id'] as String)}];
  }

  /// The shop's last order (product, unit, qty) for one-tap repeat.
  /// What this shop usually takes in a week, in base units (1.4.8).
  List<Map<String, Object?>> usualLines(String customerId) {
    final all = (jsonDecode(db.setting('m_usual_lines') ?? '[]') as List).cast<Map>();
    return [for (final l in all) if (l['customer_id'] == customerId) l.cast<String, Object?>()];
  }

  List<Row> lastLines(String customerId) =>
      db.query('SELECT * FROM m_last_lines WHERE customer_id = ?', [customerId]);

  /// Orders booked on this phone today and their value.
  ({int count, int value}) bookedToday(String date) {
    var n = 0, v = 0;
    for (final r in db.query("SELECT payload FROM outbox WHERE type = 'order.create' AND status <> 'rejected'")) {
      final j = jsonDecode(r['payload'] as String) as Map;
      final e = (j['effect'] as Map).cast<String, Object?>();
      if (e['date'] != date) continue;
      n++;
      v += e['value'] as int? ?? 0;
    }
    return (count: n, value: v);
  }

  // ---------------- delivery ----------------

  /// Orders loaded on this phone's vehicle, with what this phone already
  /// delivered or marked failed (not yet confirmed by the office).
  List<Map<String, Object?>> myDeliveries() {
    final v = vehicleId;
    if (v == null) return const [];
    final orders = db.query(
        "SELECT o.*, c.name customer_name, c.shop_name, c.address, c.mobile, c.lat, c.lng FROM orders o "
        "JOIN customers c ON c.id = o.customer_id WHERE o.vehicle_id = ? AND o.status IN ('loaded','out_for_delivery','partially_delivered') "
        "ORDER BY c.route_id, c.visit_seq, c.name", [v]);
    final local = <String, String>{};
    for (final r in db.query("SELECT type, payload FROM outbox WHERE type IN ('order.deliver','order.failed') AND status <> 'rejected' ORDER BY seq")) {
      final p = ((jsonDecode(r['payload'] as String) as Map)['payload'] as Map).cast<String, Object?>();
      local[p['order_id'] as String] = r['type'] == 'order.deliver' ? 'delivered' : 'failed';
    }
    return [
      for (final o in orders)
        {...o, 'remaining': remainingValue(o['id'] as String), 'local': local[o['id']]}
    ];
  }

  /// Lines still to deliver on an order: ordered − delivered (office) −
  /// delivered on this phone and not yet synced.
  List<Map<String, Object?>> remainingLines(String orderId) {
    final pending = <String, int>{};
    for (final r in db.query("SELECT payload FROM outbox WHERE type = 'order.deliver' AND status IN ('pending','sent','conflict')")) {
      final p = ((jsonDecode(r['payload'] as String) as Map)['payload'] as Map).cast<String, Object?>();
      if (p['order_id'] != orderId) continue;
      final d = (p['delivered'] as Map?)?.cast<String, int>();
      for (final l in db.query('SELECT id, base_qty, delivered_base_qty FROM order_lines WHERE order_id = ?', [orderId])) {
        final q = d == null ? (l['base_qty'] as int) - (l['delivered_base_qty'] as int) : (d[l['id']] ?? 0);
        pending[l['id'] as String] = (pending[l['id']] ?? 0) + q;
      }
    }
    return [
      for (final l in db.query(
          'SELECT l.*, p.name product FROM order_lines l JOIN products p ON p.id = l.product_id WHERE l.order_id = ? ORDER BY p.name', [orderId]))
        {
          ...l,
          'remaining': ((l['base_qty'] as int) - (l['delivered_base_qty'] as int) - (pending[l['id']] ?? 0)).clamp(0, 1 << 40),
        }
    ];
  }

  int _lineValue(Map<String, Object?> l, int want) =>
      Money.mulDiv(l['price'] as int, want, l['factor'] as int) - Money.mulDiv(l['discount'] as int, want, l['base_qty'] as int);

  int remainingValue(String orderId) =>
      remainingLines(orderId).fold<int>(0, (a, l) => a + _lineValue(l, l['remaining'] as int));

  /// Delivers an order from the vehicle (all that is left, or [delivered]
  /// = order line id → base qty for a part delivery) and takes payment.
  ({String invoiceId, int total}) deliverOrder(Actor actor, {required String orderId, Map<String, int>? delivered,
      List<PaymentInput> payments = const [], List<AttachmentInput> attachments = const [], double? lat, double? lng}) {
    actor.require(Perm.salesCreate);
    require(vehicleId != null, 'no_vehicle', 'This device has no vehicle');
    final o = db.one('SELECT * FROM orders WHERE id = ?', [orderId]) ?? (throw ValidationError('order_missing', 'Order not found'));
    final lines = remainingLines(orderId);
    final want = <String, int>{
      for (final l in lines) l['id'] as String: delivered == null ? l['remaining'] as int : (delivered[l['id']] ?? 0),
    };
    var total = 0;
    final stock = <String, int>{};
    for (final l in lines) {
      final q = want[l['id']]!;
      require(q >= 0 && q <= (l['remaining'] as int), 'over_delivery', 'Delivering more than ordered for ${l['product']}');
      if (q == 0) continue;
      total += _lineValue(l, q);
      final free = Money.mulDiv(l['free_base_qty'] as int, q, l['base_qty'] as int);
      stock[l['product_id'] as String] = (stock[l['product_id'] as String] ?? 0) + q + free;
    }
    require(total > 0 || stock.isNotEmpty, 'nothing_to_deliver', 'Nothing left to deliver on this order');
    final paid = payments.fold<int>(0, (a, p) => a + p.amount);
    // More than the delivery is allowed: the rest goes against the old balance.
    final iid = Ids.newId();
    final n = db.intOf("SELECT COUNT(*) FROM outbox WHERE type = 'order.deliver'") + 1;
    _record(actor, 'order.deliver', {
      'id': 'deliver:$orderId:$iid', 'order_id': orderId, 'invoice_id': iid, 'delivery_key': 'dev:$deviceId:$orderId:$n',
      'delivered': delivered == null ? null : want, 'payments': payments.map((p) => p.toJson()).toList(),
      'vehicle_id': vehicleId, 'at': core.ctx.now(),
      if (attachments.isNotEmpty) 'attachments': [for (final a in attachments) a.toJson()],
      if (lat != null && lng != null) 'lat': lat, if (lat != null && lng != null) 'lng': lng,
    }, effect: {
      'stock': stock, 'customer_id': o['customer_id'], 'balance': total - paid, 'order_id': orderId,
      'cash': payments.where((p) => p.method == 'cash').fold<int>(0, (a, p) => a + p.amount),
      'digital': payments.where((p) => p.method != 'cash').fold<int>(0, (a, p) => a + p.amount),
      'sales': total, 'delivered_value': total, 'date': core.ctx.today(),
    });
    return (invoiceId: iid, total: total);
  }

  String submitClosing(Actor actor, {required String date, required int handedCash, String? explanation}) {
    actor.require(Perm.closingSubmit);
    require(vehicleId != null, 'no_vehicle', 'This device has no vehicle');
    return _record(actor, 'closing.submit', {
      'id': 'closing:${vehicleId!}:$date:${Ids.newId()}', 'vehicle_id': vehicleId, 'date': date, 'handed_cash': handedCash,
      'explanation': explanation,
    });
  }

  String addCustomer(Actor actor, CustomerInput c, {String? id, bool allowDuplicate = false, int openingBalance = 0}) {
    actor.require(Perm.customersManage);
    if (openingBalance != 0) actor.require(Perm.customersAll);
    final cid = id ?? Ids.newId();
    return _record(actor, 'customer.create', {
      'id': cid, 'customer': c.toJson(), 'allow_duplicate': allowDuplicate,
      if (openingBalance != 0) 'opening_balance': openingBalance,
    }, effect: {if (openingBalance != 0) 'customer_id': cid, if (openingBalance != 0) 'balance': openingBalance});
  }

  /// What the phone recorded today (the office does the full closing).
  /// Office summary for owner/admin phones (null for staff phones).
  Map<String, Object?>? ownerView() {
    final t = db.setting('office_owner_view');
    return t == null ? null : (jsonDecode(t) as Map).cast<String, Object?>();
  }

  Map<String, int> daySummary(String date) {
    final out = <String, int>{'sales': 0, 'cash': 0, 'digital': 0, 'recovery': 0, 'expense': 0, 'invoices': 0, 'pending': 0};
    for (final r in db.query('SELECT * FROM outbox WHERE status <> ? ORDER BY seq', ['rejected'])) {
      final e = _effect(r);
      if (e['date'] != date) continue;
      for (final k in ['sales', 'cash', 'digital', 'recovery', 'expense']) {
        out[k] = out[k]! + (e[k] as int? ?? 0);
      }
      if (r['type'] == 'invoice.create') out['invoices'] = out['invoices']! + 1;
      if (r['status'] != 'applied') out['pending'] = out['pending']! + 1;
    }
    out['expected_cash_from_today'] = out['cash']!;
    return out;
  }

  List<Row> pendingEvents() => db.query("SELECT event_id, seq, type, status, last_error, created_at FROM outbox WHERE status <> 'applied' ORDER BY seq");

  // ---------------- transport ----------------

  List<Map<String, Object?>> _toSend() => [
        for (final r in db.query("SELECT * FROM outbox WHERE status IN ('pending','sent') ORDER BY seq"))
          () {
            final j = jsonDecode(r['payload'] as String) as Map;
            return <String, Object?>{'id': r['event_id'], 'type': r['type'], 'seq': r['seq'], 'hash': r['hash'],
              'user_id': j['user_id'], 'payload': j['payload']};
          }()
      ];

  Future<Map<String, Object?>> _seal(Object body, String kind) async {
    final counter = int.parse(db.nextNo('device_out', ''));
    return SyncCrypto.seal(keyB64: db.setting('sync_key')!, from: deviceId!, to: db.setting('sync_office_id')!,
        counter: counter, ts: core.ctx.now(), body: body, kind: kind);
  }

  /// The last bills of a shop from the office, newest first, to send again.
  List<Map<String, Object?>> oldBills(String customerId) => [
        for (final b in (jsonDecode(db.setting('m_bills') ?? '[]') as List))
          if ((b as Map)['c'] == customerId) b.cast<String, Object?>(),
      ];

  (String?, Map<String, List<Row>>)? _rates;

  /// What this shop last paid for each product, as the office sent it.
  List<Row> lastRates(String customerId) {
    final mark = db.setting('m_rates_mark');
    if (_rates == null || _rates!.$1 != mark) {
      final m = <String, List<Row>>{};
      for (final x in (jsonDecode(db.setting('m_rates') ?? '[]') as List).cast<List>()) {
        (m[x[0] as String] ??= []).add({'product_id': x[1], 'price': x[2], 'unit_name': x[3], 'date': x[4]});
      }
      _rates = (mark, m);
    }
    return _rates!.$2[customerId] ?? const [];
  }

  /// Owner/admin phone: fetches a view-only copy of the office data over
  /// Wi-Fi. Returns the database bytes (the caller saves them).
  Future<List<int>> fetchMirror(SyncClient client) async {
    require(paired, 'not_paired', 'Pair this device with the office first');
    final env = await _seal({'want': 'mirror'}, 'mirror');
    final reply = await client.post('/zdm/mirror', env);
    require(reply['to'] == deviceId && reply['from'] == db.setting('sync_office_id'), 'wrong_device', 'This data is for another device');
    final body = (await SyncCrypto.open(reply, db.setting('sync_key')!) as Map).cast<String, Object?>();
    db.setSetting('office_view_at', body['at'] as String);
    db.setSetting('office_view_base', body['base'] as String?);
    db.setSetting('office_view_edit', body['edit'] == true ? '1' : '0');
    return base64Decode(body['db'] as String);
  }

  /// Owner/admin phone: sends the writes made on its office copy to the
  /// office PC. Returns status ok (saved there), stale (office changed
  /// first, nothing saved) or failed, plus the office's new base.
  Future<Map<String, Object?>> sendOfficeChanges(SyncClient client, String base, List<List<Object?>> statements) async {
    require(paired, 'not_paired', 'Pair this device with the office first');
    final env = await _seal({'base': base, 'statements': statements}, 'apply');
    final reply = await client.post('/zdm/apply', env);
    require(reply['to'] == deviceId && reply['from'] == db.setting('sync_office_id'), 'wrong_device', 'This data is for another device');
    return (await SyncCrypto.open(reply, db.setting('sync_key')!) as Map).cast<String, Object?>();
  }

  /// Message for a Wi-Fi sync.
  /// This app's version, told to the office at every sync (set by the app).
  static String? appVersion;

  /// [cleared]: the last message of a phone the office deleted.
  Future<Map<String, Object?>> buildMessage({bool cleared = false}) async {
    require(paired, 'not_paired', 'Pair this device with the office first');
    final ev = _toSend();
    final check = [for (final r in db.query("SELECT event_id FROM outbox WHERE status = 'conflict'")) r['event_id']];
    final env = await _seal({'events': ev, 'check': check, 'can_clear': true, if (cleared) 'cleared': true,
      'have': {'art': db.setting('m_art_mark') ?? '', 'bills': db.setting('m_bills_mark') ?? '',
        'rates': db.setting('m_rates_mark') ?? ''}, 'app': ?appVersion}, 'lan');
    _markSent(ev);
    return env;
  }

  void _markSent(List<Map<String, Object?>> ev) {
    for (final e in ev) {
      db.exec("UPDATE outbox SET status = 'sent', attempts = attempts + 1 WHERE event_id = ? AND status = 'pending'", [e['id']]);
    }
  }

  /// File package of all unconfirmed events (resending is safe).
  Future<List<int>> exportPackage() async {
    require(paired, 'not_paired', 'Pair this device with the office first');
    final ev = _toSend();
    final env = await _seal({'package_id': Ids.newId(), 'events': ev}, 'file');
    _markSent(ev);
    return utf8.encode(jsonEncode(env));
  }

  Future<Map<String, Object?>> importPackage(List<int> bytes) async {
    final env = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    require(env['kind'] == 'file', 'bad_kind', 'Not a ZDM office package');
    return handleReply(env);
  }

  /// The office data mark of the last Wi-Fi sync ([OfficeSync.officeBase]);
  /// null with an older office PC.
  String? officeBaseSeen;

  /// The office deleted this phone (said in its last, sealed reply). What was
  /// not sent yet still goes; then the app clears this phone's data.
  bool removedByOffice = false;

  /// Work the office has not answered yet.
  bool get hasUnsent => db.one("SELECT 1 FROM outbox WHERE status IN ('pending','sent')") != null;

  /// Takes over the unsent work of this same phone's older pairing, exactly as
  /// it was written, so the office can still tell what it already has.
  void takeOver(DeviceSync old) {
    db.tx(() {
      for (final r in old.db.query("SELECT * FROM outbox WHERE status IN ('pending','sent')")) {
        db.insert('outbox', {...r, 'status': 'pending'});
      }
      final next = old.db.intOf("SELECT next FROM sequences WHERE name = 'outbox_seq'");
      if (next > 0) db.exec("INSERT OR REPLACE INTO sequences(name, next) VALUES ('outbox_seq', ?)", [next]);
    });
  }

  /// Applies an office reply: event results then the snapshot.
  Future<Map<String, Object?>> handleReply(Map<String, Object?> env) async {
    require(env['to'] == deviceId && env['from'] == db.setting('sync_office_id'), 'wrong_device', 'This data is for another device');
    final counter = env['counter'] as int;
    final last = int.tryParse(db.setting('sync_office_counter') ?? '0') ?? 0;
    if (env['kind'] == 'lan') require(counter > last, 'replay', 'Old or repeated office data was rejected');
    final body = await SyncCrypto.open(env, db.setting('sync_key')!) as Map<String, Object?>;
    final pid = body['package_id'] as String?;
    if (pid != null && db.one('SELECT 1 FROM imported_packages WHERE package_id = ?', [pid]) != null) {
      return {'already_imported': true};
    }
    // An older file package still confirms events, but its snapshot is
    // older than what the phone has, so it is not applied.
    final newer = counter > last;
    var applied = 0, conflicts = 0, rejected = 0;
    db.tx(() {
      for (final r in (body['results'] as List).cast<Map>()) {
        final st = r['status'] as String;
        if (st == 'applied') applied++;
        if (st == 'conflict') conflicts++;
        if (st == 'rejected') rejected++;
        db.exec('UPDATE outbox SET status = ?, last_error = ?, acked_at = ? WHERE event_id = ?',
            [st, st == 'applied' ? null : r['message'], core.ctx.now(), r['id']]);
        if (st == 'applied') db.exec('INSERT OR IGNORE INTO m_applied_events(event_id) VALUES (?)', [r['id']]);
      }
      if (newer) db.setSetting('sync_office_counter', '$counter');
      if (pid != null) {
        db.insert('imported_packages', {'package_id': pid, 'device_id': 'office', 'direction': 'in', 'imported_at': core.ctx.now()});
      }
    });
    if (newer && body['snapshot'] != null) applySnapshot((body['snapshot'] as Map).cast<String, Object?>());
    if (newer) officeBaseSeen = body['base'] as String?;
    if (body['removed'] == true) removedByOffice = true;
    db.setSetting('sync_last_ok', core.ctx.now());
    return {'applied': applied, 'conflicts': conflicts, 'rejected': rejected};
  }

  static const _tableOrder = [
    'roles', 'staff', 'users', 'cities', 'zones', 'areas', 'accounts', 'locations', 'vehicles', 'routes',
    'container_types', 'suppliers', 'products', 'product_units', 'customers', 'customer_prices', 'schemes',
    'expense_categories', 'orders', 'order_lines',
  ];

  void applySnapshot(Map<String, Object?> s) {
    final tables = (s['tables'] as Map).cast<String, Object?>();
    db.raw.execute('PRAGMA foreign_keys = OFF');
    try {
      db.tx(() {
        for (final t in _tableOrder.reversed) {
          if (tables.containsKey(t)) db.exec('DELETE FROM $t');
        }
        for (final t in _tableOrder) {
          for (final r in ((tables[t] as List?) ?? const []).cast<Map>()) {
            db.insert(t, r.cast<String, Object?>());
          }
        }
        db.exec('DELETE FROM m_vehicle_allocation');
        for (final a in (s['allocation'] as List).cast<Map>()) {
          db.insert('m_vehicle_allocation', {'product_id': a['product_id'], 'qty': a['qty']});
        }
        db.setSetting('m_usual_lines', jsonEncode(s['usual_lines'] ?? const []));
        db.exec('DELETE FROM m_last_lines');
        for (final l in ((s['last_lines'] as List?) ?? const []).cast<Map>()) {
          db.exec('INSERT OR REPLACE INTO m_last_lines(customer_id, product_id, unit_id, qty) VALUES (?,?,?,?)',
              [l['customer_id'], l['product_id'], l['unit_id'], l['qty']]);
        }
        db.exec('DELETE FROM m_visits_done');
        for (final v in ((s['visits_done'] as List?) ?? const []).cast<Map>()) {
          db.exec('INSERT OR REPLACE INTO m_visits_done(customer_id, date, outcome) VALUES (?,?,?)', [v['customer_id'], v['date'], v['outcome']]);
        }
        db.exec('DELETE FROM m_customer_balances');
        for (final b in (s['balances'] as List).cast<Map>()) {
          db.insert('m_customer_balances', {'customer_id': b['customer_id'], 'balance': b['balance'], 'container_balance': b['containers']});
        }
        final lic = s['license'] as String?;
        if (lic != null && lic.isNotEmpty) db.setSetting('office_license_text', lic);
        final dev = (s['device'] as Map).cast<String, Object?>();
        if (dev['vehicle_id'] != null) {
          db.setSetting('sync_vehicle_id', dev['vehicle_id'] as String);
        } else {
          db.exec("DELETE FROM settings WHERE key = 'sync_vehicle_id'");
        }
        db.setSetting('sync_user_id', dev['user_id'] as String);
        if (dev['stock_location_id'] != null) {
          db.setSetting('sync_stock_location_id', dev['stock_location_id'] as String);
        } else {
          db.exec("DELETE FROM settings WHERE key = 'sync_stock_location_id'");
        }
        for (final e in ((s['settings'] as Map?) ?? const {}).entries) {
          if (e.value != null) {
            db.setSetting('office_${e.key}', e.value as String);
          } else {
            db.exec('DELETE FROM settings WHERE key = ?', ['office_${e.key}']);
          }
        }
        // Logo, payment QR and old bills come only when they changed.
        final art = s['art'] as Map?;
        if (art != null) {
          for (final e in (art['data'] as Map).entries) {
            db.setSetting('office_${e.key}', e.value as String);
          }
          db.setSetting('m_art_mark', art['mark'] as String);
        }
        final bills = s['bills'] as Map?;
        if (bills != null) {
          db.setSetting('m_bills', jsonEncode(bills['data']));
          db.setSetting('m_bills_mark', bills['mark'] as String);
        }
        final rates = s['rates'] as Map?;
        if (rates != null) {
          db.setSetting('m_rates', rates['data'] as String);
          db.setSetting('m_rates_mark', rates['mark'] as String);
        }
        if (s.containsKey('cloud')) {
          final cl = (s['cloud'] as Map?)?.cast<String, Object?>();
          if (cl == null) {
            db.exec("DELETE FROM settings WHERE key IN ('cloud_url', 'cloud_device_token', 'cloud_code')");
          } else {
            db.setSetting('cloud_url', cl['url'] as String);
            db.setSetting('cloud_device_token', cl['token'] as String);
            if (cl['code'] != null) db.setSetting('cloud_code', cl['code'] as String);
          }
        }
        final owner = s['owner'];
        if (owner != null) {
          db.setSetting('office_owner_view', jsonEncode(owner));
        } else {
          db.exec("DELETE FROM settings WHERE key = 'office_owner_view'");
        }
        db.setSetting('sync_snapshot_at', s['at'] as String);
      });
    } finally {
      db.raw.execute('PRAGMA foreign_keys = ON');
    }
    core.ledger.clearCache();
  }
}
