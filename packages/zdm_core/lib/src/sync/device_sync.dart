import 'dart:convert';

import '../core.dart';
import '../db/database.dart';
import '../parties/parties.dart';
import '../sales/attachments.dart';
import '../sales/sales.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import 'sync.dart';
import 'sync_crypto.dart';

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
      List<PaymentInput> payments = const [], Map<String, int> empties = const {}, String? notes, String? id,
      List<AttachmentInput> attachments = const [], double? lat, double? lng}) {
    actor.require(Perm.salesCreate);
    final c = _customer(actor, customerId);
    final draft = core.sales.price(actor, customerId: customerId, lines: lines);
    final need = <String, int>{};
    for (final l in draft.lines) {
      need[l.input.productId] = (need[l.input.productId] ?? 0) + l.baseQty + l.freeBaseQty;
    }
    for (final e in need.entries) {
      final have = available(e.key);
      require(e.value <= have, 'insufficient_stock',
          'Only $have ${core.products.get(e.key)['base_unit']} of ${core.products.get(e.key)['name']} left in vehicle');
    }
    final paid = payments.fold<int>(0, (a, p) => a + p.amount);
    require(paid <= draft.total, 'overpaid', 'Payment is more than the invoice');
    final limit = c['credit_limit'] as int;
    final newBal = customerBalance(customerId) + draft.total - paid;
    if (limit > 0 && newBal > limit && draft.total > paid && !actor.can(Perm.creditOverride)) {
      throw ValidationError('credit_limit', 'Credit limit ${Money.format(limit)} exceeded (balance would be ${Money.format(newBal)})');
    }
    var containers = 0;
    for (final l in draft.lines) {
      if (l.product['container_type_id'] != null) containers += l.baseQty + l.freeBaseQty;
    }
    containers -= empties.values.fold<int>(0, (a, b) => a + b);
    final no = core.ctx.docNo('invoice', 'INV-');
    final iid = _record(actor, 'invoice.create', {
      'id': id ?? Ids.newId(), 'customer_id': customerId, 'kind': 'van', 'vehicle_id': vehicleId,
      'lines': lines.map((l) => l.toJson()).toList(), 'payments': payments.map((p) => p.toJson()).toList(),
      'empties': empties, 'notes': notes, 'date': core.ctx.today(), 'invoice_no': no,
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
    return _record(actor, 'order.create', {
      'id': id ?? Ids.newId(), 'customer_id': customerId, 'lines': lines.map((l) => l.toJson()).toList(),
      'delivery_date': deliveryDate, 'notes': notes, 'order_no': core.ctx.docNo('order', 'ORD-'),
    });
  }

  String failDelivery(Actor actor, {required String orderId, required String reason}) {
    actor.require(Perm.salesCreate);
    require(reason.trim().isNotEmpty, 'reason_required', 'Reason required');
    return _record(actor, 'order.failed', {'id': 'fail:$orderId:${Ids.newId()}', 'order_id': orderId, 'reason': reason});
  }

  String submitClosing(Actor actor, {required String date, required int handedCash, String? explanation}) {
    actor.require(Perm.closingSubmit);
    require(vehicleId != null, 'no_vehicle', 'This device has no vehicle');
    return _record(actor, 'closing.submit', {
      'id': 'closing:${vehicleId!}:$date:${Ids.newId()}', 'vehicle_id': vehicleId, 'date': date, 'handed_cash': handedCash,
      'explanation': explanation,
    });
  }

  String addCustomer(Actor actor, CustomerInput c, {String? id, bool allowDuplicate = false}) {
    actor.require(Perm.customersManage);
    return _record(actor, 'customer.create', {'id': id ?? Ids.newId(), 'customer': c.toJson(), 'allow_duplicate': allowDuplicate});
  }

  /// What the phone recorded today (the office does the full closing).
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

  /// Message for a Wi-Fi sync.
  Future<Map<String, Object?>> buildMessage() async {
    require(paired, 'not_paired', 'Pair this device with the office first');
    final ev = _toSend();
    final check = [for (final r in db.query("SELECT event_id FROM outbox WHERE status = 'conflict'")) r['event_id']];
    final env = await _seal({'events': ev, 'check': check}, 'lan');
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
        for (final e in ((s['settings'] as Map?) ?? const {}).entries) {
          if (e.value != null) db.setSetting('office_${e.key}', e.value as String);
        }
        db.setSetting('sync_snapshot_at', s['at'] as String);
      });
    } finally {
      db.raw.execute('PRAGMA foreign_keys = ON');
    }
    core.ledger.clearCache();
  }
}
