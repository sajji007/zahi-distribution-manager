import 'dart:convert';

import '../accounting/ledger.dart';
import '../containers/containers.dart';
import '../context.dart';
import '../db/database.dart';
import '../inventory/products.dart';
import '../inventory/stock.dart';
import '../security/permissions.dart';
import '../util/common.dart';

class LoadLine {
  final String productId;
  final String unitId;
  final int qty;
  final String? batchId;
  final String? orderId;
  LoadLine(this.productId, this.unitId, this.qty, {this.batchId, this.orderId});
}

/// Vehicles are controlled inventory locations with their own cash
/// account. Loading moves stock warehouse → vehicle (never revenue).
class VehicleService {
  final Ctx ctx;
  final Ledger ledger;
  final StockService stock;
  final ProductService products;
  final ContainerService containers;
  VehicleService(this.ctx, this.ledger, this.stock, this.products, this.containers);
  ZdmDatabase get db => ctx.db;

  String create(Actor actor, {required String number, String? type, String? driverId, String? salesmanId,
      int capacityBase = 0, String? routeId, String? id}) {
    actor.require(Perm.vehiclesManage);
    ctx.guardWrite();
    require(number.trim().isNotEmpty, 'number_required', 'Vehicle number required');
    require(db.one('SELECT 1 FROM vehicles WHERE number = ?', [number.trim()]) == null, 'dup_vehicle',
        'Vehicle number already exists');
    final vid = id ?? Ids.newId();
    return db.tx(() {
      final loc = Ids.newId();
      db.insert('locations', {
        'id': loc, 'type': 'vehicle', 'name': 'Vehicle ${number.trim()}', 'vehicle_id': vid, 'created_at': ctx.now(),
      });
      final cashCode = '1010-${number.trim().toUpperCase()}';
      final cashAcc = Ids.newId();
      db.insert('accounts', {
        'id': cashAcc, 'code': cashCode, 'name': 'Cash with vehicle ${number.trim()}', 'name_ur': 'گاڑی کیش ${number.trim()}',
        'type': 'asset', 'subtype': 'cash', 'is_system': 1, 'created_at': ctx.now(),
      });
      db.insert('vehicles', {
        'id': vid, 'number': number.trim(), 'type': type, 'driver_id': driverId, 'salesman_id': salesmanId,
        'capacity_base': capacityBase, 'route_id': routeId, 'location_id': loc, 'cash_account_id': cashAcc,
        'created_at': ctx.now(),
      });
      ctx.audit(actor, 'vehicle.create', entity: 'vehicle', entityId: vid, details: {'number': number});
      return vid;
    });
  }

  void update(Actor actor, String id, Row fields) {
    actor.require(Perm.vehiclesManage);
    ctx.guardWrite();
    const allowed = {'type', 'driver_id', 'salesman_id', 'capacity_base', 'route_id', 'active'};
    final f = {for (final e in fields.entries) if (allowed.contains(e.key)) e.key: e.value};
    db.update('vehicles', {...f, 'rev': db.intOf('SELECT rev FROM vehicles WHERE id = ?', [id]) + 1}, 'id = ?', [id]);
    ctx.audit(actor, 'vehicle.update', entity: 'vehicle', entityId: id, details: f);
  }

  Row get(String id) {
    final r = db.one('SELECT * FROM vehicles WHERE id = ?', [id]);
    if (r == null) throw ValidationError('vehicle_missing', 'Vehicle not found');
    return r;
  }

  List<Row> all({bool activeOnly = true}) =>
      db.query('SELECT * FROM vehicles ${activeOnly ? 'WHERE active = 1' : ''} ORDER BY number');

  String locationOf(String vehicleId) => get(vehicleId)['location_id'] as String;

  List<Row> vehicleStock(String vehicleId) => db.query(
      'SELECT p.id product_id, p.name, p.name_ur, p.base_unit, SUM(s.qty) qty FROM stock_balances s '
      'JOIN products p ON p.id = s.product_id WHERE s.location_id = ? GROUP BY p.id HAVING SUM(s.qty) <> 0 ORDER BY p.name',
      [locationOf(vehicleId)]);

  /// Creates a draft loading sheet. Nothing moves until [confirmLoading].
  String createLoading(Actor actor, {required String vehicleId, required String warehouseId, required List<LoadLine> lines,
      String kind = 'initial', String? routeId, Map<String, int> emptyContainers = const {}, String? notes, String? date}) {
    actor.require(Perm.loadingManage);
    ctx.guardWrite();
    require(['initial', 'additional'].contains(kind), 'bad_kind', 'Invalid loading type');
    require(lines.isNotEmpty || emptyContainers.isNotEmpty, 'no_lines', 'Nothing to load');
    final v = get(vehicleId);
    final d = date ?? ctx.today();
    ctx.ensureVehicleDayOpen(vehicleId, d);
    return db.tx(() {
      final id = Ids.newId();
      db.insert('loadings', {
        'id': id, 'loading_no': ctx.docNo('loading', 'LD-'), 'date': d, 'vehicle_id': vehicleId,
        'driver_id': v['driver_id'], 'salesman_id': v['salesman_id'], 'route_id': routeId ?? v['route_id'],
        'warehouse_id': warehouseId, 'kind': kind, 'notes': notes, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      for (final l in lines) {
        db.insert('loading_lines', {
          'id': Ids.newId(), 'loading_id': id, 'product_id': l.productId, 'unit_id': l.unitId, 'qty': l.qty,
          'base_qty': products.toBase(l.productId, l.unitId, l.qty), 'batch_id': l.batchId ?? '', 'order_id': l.orderId,
        });
      }
      for (final e in emptyContainers.entries) {
        db.insert('loading_containers', {'loading_id': id, 'container_type_id': e.key, 'empty_qty': e.value});
      }
      return id;
    });
  }

  /// Loading sheet lines for all approved/packed orders on a route+date.
  List<LoadLine> linesFromOrders(List<String> orderIds) {
    final out = <LoadLine>[];
    for (final oid in orderIds) {
      for (final l in db.query('SELECT * FROM order_lines WHERE order_id = ?', [oid])) {
        final base = db.scalar<String>('SELECT id FROM product_units WHERE product_id = ? AND is_base = 1', [l['product_id']])!;
        final q = (l['base_qty'] as int) + (l['free_base_qty'] as int) - (l['delivered_base_qty'] as int);
        if (q > 0) out.add(LoadLine(l['product_id'] as String, base, q, orderId: oid));
      }
    }
    return out;
  }

  /// Confirms loading: checks warehouse stock and vehicle capacity, moves
  /// stock (and full containers) to the vehicle, and marks linked orders
  /// loaded. Loading is a transfer, never a sale.
  void confirmLoading(Actor actor, String loadingId) {
    actor.require(Perm.loadingManage);
    ctx.guardWrite();
    final ld = db.one('SELECT * FROM loadings WHERE id = ?', [loadingId]);
    require(ld != null, 'loading_missing', 'Loading sheet not found');
    require(ld!['status'] == 'draft', 'already_confirmed', 'Loading already confirmed');
    final v = get(ld['vehicle_id'] as String);
    final lines = db.query('SELECT * FROM loading_lines WHERE loading_id = ?', [loadingId]);
    final cap = v['capacity_base'] as int;
    if (cap > 0) {
      final onboard = db.intOf('SELECT COALESCE(SUM(qty),0) FROM stock_balances WHERE location_id = ?', [v['location_id']]);
      final adding = lines.fold<int>(0, (a, l) => a + (l['base_qty'] as int));
      require(onboard + adding <= cap, 'over_capacity', 'Vehicle capacity $cap exceeded (${onboard + adding})');
    }
    db.tx(() {
      final orderIds = <String>{};
      for (final l in lines) {
        final pid = l['product_id'] as String;
        final oid = l['order_id'] as String?;
        if (oid != null) {
          // Reserved stock for this order is released into the loading.
          orderIds.add(oid);
          db.exec("UPDATE stock_reservations SET status = 'consumed' WHERE order_id = ? AND product_id = ? AND status = 'active'",
              [oid, pid]);
        }
        stock.transfer(txnId: loadingId, txnType: ld['kind'] == 'additional' ? 'loading_additional' : 'loading',
            productId: pid, from: ld['warehouse_id'] as String, to: v['location_id'] as String, qty: l['base_qty'] as int,
            batchId: (l['batch_id'] as String).isEmpty ? null : l['batch_id'] as String, by: actor.userId,
            date: ld['date'] as String, respectReservations: oid == null);
      }
      for (final c in db.query('SELECT * FROM loading_containers WHERE loading_id = ?', [loadingId])) {
        containers.move(txnId: loadingId, txnType: 'loading_empty', typeId: c['container_type_id'] as String,
            from: Holder.location(ld['warehouse_id'] as String, 'empty'), to: Holder.location(v['location_id'] as String, 'empty'),
            qty: c['empty_qty'] as int, by: actor.userId, date: ld['date'] as String);
      }
      for (final oid in orderIds) {
        db.exec("UPDATE orders SET status = 'loaded', vehicle_id = ?, updated_at = ?, rev = rev + 1 WHERE id = ? AND status IN ('approved','packed','booked')",
            [v['id'], ctx.now(), oid]);
      }
      db.exec("UPDATE loadings SET status = 'confirmed', confirmed_by = ?, confirmed_at = ? WHERE id = ?",
          [actor.userId, ctx.now(), loadingId]);
      ctx.audit(actor, 'loading.confirm', entity: 'loading', entityId: loadingId);
    });
  }

  Row loading(String id) => db.one('SELECT * FROM loadings WHERE id = ?', [id])!;
  List<Row> loadingLines(String id) => db.query(
      'SELECT l.*, p.name product, p.name_ur product_ur, u.name unit, u.factor, b.batch_no FROM loading_lines l '
      'JOIN products p ON p.id = l.product_id JOIN product_units u ON u.id = l.unit_id '
      'LEFT JOIN batches b ON b.id = l.batch_id WHERE l.loading_id = ?', [id]);

  /// Returns remaining stock (and empties) from vehicle to warehouse.
  String unload(Actor actor, {required String vehicleId, required String warehouseId,
      required List<({String productId, int baseQty})> lines, Map<String, int> empties = const {},
      Map<String, int> damagedContainers = const {}, String? date}) {
    actor.require(Perm.loadingManage);
    ctx.guardWrite();
    final v = get(vehicleId);
    final d = date ?? ctx.today();
    ctx.ensureVehicleDayOpen(vehicleId, d);
    return db.tx(() {
      final id = Ids.newId();
      db.insert('vehicle_unloads', {
        'id': id, 'unload_no': ctx.docNo('unload', 'UL-'), 'date': d, 'vehicle_id': vehicleId,
        'warehouse_id': warehouseId, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      for (final l in lines) {
        if (l.baseQty <= 0) continue;
        stock.transfer(txnId: id, txnType: 'unload', productId: l.productId, from: v['location_id'] as String,
            to: warehouseId, qty: l.baseQty, by: actor.userId, date: d);
      }
      for (final e in empties.entries) {
        containers.move(txnId: id, txnType: 'unload_empty', typeId: e.key, from: Holder.location(v['location_id'] as String, 'empty'),
            to: Holder.location(warehouseId, 'empty'), qty: e.value, by: actor.userId, date: d);
      }
      for (final e in damagedContainers.entries) {
        containers.move(txnId: id, txnType: 'unload_damaged', typeId: e.key,
            from: Holder.location(v['location_id'] as String, 'empty'), to: Holder.location(warehouseId, 'damaged'),
            qty: e.value, by: actor.userId, date: d);
      }
      ctx.audit(actor, 'vehicle.unload', entity: 'vehicle', entityId: vehicleId);
      return id;
    });
  }

  /// Damaged stock found on the vehicle (moved to damaged bin).
  String vehicleDamage(Actor actor, {required String vehicleId, required String productId, required int baseQty,
      required String reason, Actor? approver}) {
    return stock.adjust(actor, locationId: locationOf(vehicleId), kind: 'damaged', reason: reason,
        lines: [(productId: productId, baseQty: baseQty, batchId: null)], approver: approver);
  }

  // ---------------- daily closing ----------------

  static const _inTypes = {
    'loading': 'loaded', 'loading_additional': 'additional_loading', 'sales_return': 'customer_returns',
    'invoice_cancel': 'cancelled_back', 'transfer': 'transfer_in', 'adjust_found': 'found',
  };
  static const _outTypes = {
    'sale': 'delivered', 'free_goods': 'free', 'adjust_damaged': 'damaged', 'adjust_expired': 'expired',
    'adjust_missing': 'missing', 'adjust_write_off': 'written_off', 'unload': 'returned_to_warehouse',
    'replacement': 'replacement', 'transfer': 'transfer_out',
  };

  /// Builds the full reconciliation for one vehicle and date. [counted]
  /// (product id → physical base qty) is optional and gives shortages.
  Map<String, Object?> computeClosing(String vehicleId, String date, {Map<String, int>? counted}) {
    final v = get(vehicleId);
    final loc = v['location_id'] as String;
    final products = <String, Map<String, Object?>>{};
    Map<String, Object?> p(String pid) => products.putIfAbsent(pid, () {
          final pr = db.one('SELECT name, name_ur, base_unit FROM products WHERE id = ?', [pid])!;
          return {'product_id': pid, 'name': pr['name'], 'name_ur': pr['name_ur'], 'unit': pr['base_unit'], 'opening': 0};
        });
    for (final r in db.query(
        'SELECT product_id, SUM(CASE WHEN to_location_id = ? THEN qty ELSE 0 END) - SUM(CASE WHEN from_location_id = ? THEN qty ELSE 0 END) q '
        'FROM stock_movements WHERE (to_location_id = ? OR from_location_id = ?) AND date < ? GROUP BY product_id',
        [loc, loc, loc, loc, date])) {
      if ((r['q'] as int) != 0) p(r['product_id'] as String)['opening'] = r['q'];
    }
    for (final r in db.query(
        'SELECT product_id, txn_type, CASE WHEN to_location_id = ? THEN 1 ELSE 0 END inbound, SUM(qty) q FROM stock_movements '
        'WHERE (to_location_id = ? OR from_location_id = ?) AND date = ? GROUP BY product_id, txn_type, inbound',
        [loc, loc, loc, date])) {
      final row = p(r['product_id'] as String);
      final inbound = r['inbound'] == 1;
      final t = r['txn_type'] as String;
      final key = inbound ? (_inTypes[t] ?? 'other_in') : (_outTypes[t] ?? 'other_out');
      row[key] = ((row[key] as int?) ?? 0) + (r['q'] as int);
    }
    var stockOk = true;
    for (final row in products.values) {
      var expected = row['opening'] as int;
      for (final k in _inTypes.values.followedBy(['other_in'])) {
        expected += (row[k] as int?) ?? 0;
      }
      for (final k in _outTypes.values.followedBy(['other_out'])) {
        expected -= (row[k] as int?) ?? 0;
      }
      row['expected_closing'] = expected;
      // Cross-check with the live balance when closing today.
      if (date == ctx.today()) {
        row['system_balance'] = stock.onHand(row['product_id'] as String, loc);
      }
      if (counted != null) {
        final c = counted[row['product_id']] ?? 0;
        row['counted'] = c;
        row['difference'] = c - expected;
        if (c != expected) stockOk = false;
      }
    }
    // Containers moved by this vehicle today.
    final cont = <String, Map<String, int>>{};
    for (final r in db.query(
        'SELECT container_type_id t, from_holder_type fh, from_holder_id fid, to_holder_type th, to_holder_id tid, from_state fs, to_state ts, SUM(qty) q '
        'FROM container_movements WHERE date = ? AND ((from_holder_type = \'location\' AND from_holder_id = ?) OR (to_holder_type = \'location\' AND to_holder_id = ?)) '
        'GROUP BY 1,2,3,4,5,6,7',
        [date, loc, loc])) {
      final m = cont.putIfAbsent(r['t'] as String, () => {});
      final q = r['q'] as int;
      if (r['fh'] == 'location' && r['fid'] == loc && r['th'] == 'customer') m['full_delivered'] = (m['full_delivered'] ?? 0) + q;
      if (r['th'] == 'location' && r['tid'] == loc && r['fh'] == 'customer') m['empty_collected'] = (m['empty_collected'] ?? 0) + q;
      if (r['fh'] == 'location' && r['fid'] == loc && r['th'] == 'location' && r['fs'] == 'empty') {
        m['empty_returned'] = (m['empty_returned'] ?? 0) + q;
      }
    }
    // Cash on the vehicle's own cash account.
    final cashAcc = v['cash_account_id'] as String;
    int sumR(String kind, {bool cash = true}) => db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM receipts WHERE vehicle_id = ? AND date = ? AND kind = ? AND status = 'posted' "
        "AND method ${cash ? "= 'cash'" : "NOT IN ('cash','prepaid')"}",
        [vehicleId, date, kind]);
    final cashSales = sumR('sale_payment');
    final recovery = sumR('recovery');
    final advances = sumR('advance');
    final deposits = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM customer_deposits WHERE vehicle_id = ? AND date = ? AND kind = 'received' AND method = 'cash'",
        [vehicleId, date]);
    final depositRefunds = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM customer_deposits WHERE vehicle_id = ? AND date = ? AND kind = 'refunded' AND method = 'cash'",
        [vehicleId, date]);
    final refunds = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM customer_refunds WHERE vehicle_id = ? AND date = ? AND method = 'cash'", [vehicleId, date]);
    final expenses = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM expenses WHERE vehicle_id = ? AND date = ? AND method = 'cash' AND status = 'posted'",
        [vehicleId, date]);
    final pendingExpenses = db.intOf(
        "SELECT COUNT(*) FROM expenses WHERE vehicle_id = ? AND date = ? AND status = 'pending'", [vehicleId, date]);
    final openingCash = ledger.balance(cashAcc, toDate: Clock.dateKey(DateTime.parse(date).subtract(const Duration(days: 1))));
    final expectedCash = openingCash + cashSales + recovery + advances + deposits - depositRefunds - refunds - expenses;
    final ledgerCash = ledger.balance(cashAcc, toDate: date);
    final digital = <String, int>{};
    for (final r in db.query(
        "SELECT method, SUM(amount) a FROM receipts WHERE vehicle_id = ? AND date = ? AND method NOT IN ('cash','prepaid') AND status = 'posted' GROUP BY method",
        [vehicleId, date])) {
      digital[r['method'] as String] = r['a'] as int;
    }
    final inv = db.one(
        "SELECT COALESCE(SUM(total),0) total, COALESCE(SUM(total - paid_at_sale),0) credit, COUNT(*) n FROM invoices "
        "WHERE vehicle_id = ? AND date = ? AND status = 'posted'",
        [vehicleId, date])!;
    final nonCashPaidAtSale = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM receipts WHERE vehicle_id = ? AND date = ? AND kind = 'sale_payment' AND method NOT IN ('cash','prepaid') AND status = 'posted'",
        [vehicleId, date]);
    return {
      'vehicle_id': vehicleId, 'vehicle_no': v['number'], 'date': date,
      'stock': products.values.toList(), 'stock_reconciled': stockOk,
      'containers': cont,
      'sales_total': inv['total'], 'invoice_count': inv['n'], 'cash_sales': cashSales,
      'digital_sales': nonCashPaidAtSale, 'credit_sales': inv['credit'], 'recovery': recovery,
      'advances': advances, 'deposits': deposits, 'deposit_refunds': depositRefunds, 'refunds': refunds,
      'expenses': expenses, 'pending_expenses': pendingExpenses, 'opening_cash': openingCash,
      'expected_cash': expectedCash, 'ledger_cash': ledgerCash, 'digital': digital,
    };
  }

  /// Salesman/driver submits the day with cash handed over.
  String submitClosing(Actor actor, {required String vehicleId, required String date, required int handedCash,
      String? explanation, Map<String, int>? counted}) {
    actor.require(Perm.closingSubmit);
    ctx.guardWrite();
    final existing = db.one('SELECT * FROM vehicle_closings WHERE vehicle_id = ? AND date = ?', [vehicleId, date]);
    require(existing == null || existing['status'] != 'approved', 'closing_locked', 'Closing already approved');
    final data = computeClosing(vehicleId, date, counted: counted);
    final expected = data['expected_cash'] as int;
    final diff = handedCash - expected;
    if (diff != 0 || data['stock_reconciled'] == false) {
      require(explanation != null && explanation.trim().length >= 3, 'explanation_required',
          'Please explain the cash or stock difference');
    }
    return db.tx(() {
      final id = existing?['id'] as String? ?? Ids.newId();
      final row = {
        'status': 'submitted', 'data': jsonEncode(data), 'expected_cash': expected, 'handed_cash': handedCash,
        'difference': diff, 'explanation': explanation, 'submitted_by': actor.userId,
      };
      if (existing == null) {
        db.insert('vehicle_closings', {'id': id, 'vehicle_id': vehicleId, 'date': date, ...row, 'created_at': ctx.now()});
      } else {
        db.update('vehicle_closings', row, 'id = ?', [id]);
      }
      ctx.audit(actor, 'closing.submit', entity: 'closing', entityId: id,
          details: {'expected': expected, 'handed': handedCash, 'difference': diff});
      return id;
    });
  }

  /// Supervisor approval: recomputes, posts the cash hand-over (vehicle
  /// cash → main cash, shortage/excess) and locks the day.
  void approveClosing(Actor actor, String closingId, {String? note}) {
    actor.require(Perm.closingApprove);
    ctx.guardWrite();
    final c = db.one('SELECT * FROM vehicle_closings WHERE id = ?', [closingId]);
    require(c != null && c['status'] == 'submitted', 'not_submitted', 'Closing must be submitted first');
    final vehicleId = c!['vehicle_id'] as String;
    final date = c['date'] as String;
    final fresh = computeClosing(vehicleId, date);
    require(fresh['pending_expenses'] == 0, 'pending_expenses', 'Approve or reject this vehicle\'s pending expenses first');
    final expected = fresh['ledger_cash'] as int;
    require(expected == fresh['expected_cash'], 'cash_mismatch',
        'Vehicle cash ledger does not match the day\'s transactions; check unclassified entries');
    final prev = jsonDecode(c['data'] as String) as Map<String, Object?>;
    require(prev['expected_cash'] == expected, 'changed_since_submit',
        'Transactions changed after submission; please submit again');
    final handed = c['handed_cash'] as int;
    final v = get(vehicleId);
    final staff = v['salesman_id'] as String? ?? v['driver_id'] as String?;
    db.tx(() {
      final diff = handed - expected;
      final jl = <JLine>[
        if (handed > 0) JLine.dr(Acc.cash, handed),
        if (diff < 0) JLine.dr(Acc.cashShortage, -diff, vehicleId: vehicleId, staffId: staff),
        if (expected > 0) JLine.cr(v['cash_account_id'] as String, expected, vehicleId: vehicleId),
        if (expected < 0) JLine.dr(v['cash_account_id'] as String, -expected, vehicleId: vehicleId),
        if (diff > 0) JLine.cr(Acc.cashExcess, diff, vehicleId: vehicleId, staffId: staff),
      ];
      String? jid;
      if (jl.isNotEmpty) {
        jid = ledger.post(date: date, sourceType: 'closing', sourceId: closingId, sourceKey: 'closing:$closingId',
            memo: 'Daily closing ${v['number']} $date', createdBy: actor.userId, lines: jl);
      }
      db.update('vehicle_closings', {
        'status': 'approved', 'approved_by': actor.userId, 'approved_at': ctx.now(), 'journal_id': jid,
        'data': jsonEncode({...fresh, 'approval_note': note}),
      }, 'id = ?', [closingId]);
      ctx.audit(actor, 'closing.approve', entity: 'closing', entityId: closingId, details: {'difference': diff});
    });
  }

  void rejectClosing(Actor actor, String closingId, String reason) {
    actor.require(Perm.closingApprove);
    db.exec("UPDATE vehicle_closings SET status = 'draft', explanation = COALESCE(explanation,'') || ? WHERE id = ? AND status = 'submitted'",
        ['\nReturned: $reason', closingId]);
    ctx.audit(actor, 'closing.reject', entity: 'closing', entityId: closingId, details: {'reason': reason});
  }

  /// Correction after approval: an authorised adjusting entry, never an
  /// edit. Positive [amount] = more cash found (reduces shortage).
  String adjustClosing(Actor actor, String closingId, {required int amount, required String reason}) {
    actor.require(Perm.closingApprove);
    actor.require(Perm.accountingPost);
    ctx.guardWrite();
    require(amount != 0, 'amount_required', 'Amount required');
    require(reason.trim().length >= 5, 'reason_required', 'Detailed reason required');
    final c = db.one('SELECT * FROM vehicle_closings WHERE id = ?', [closingId]);
    require(c != null && c['status'] == 'approved', 'not_approved', 'Only approved closings are adjusted');
    return db.tx(() {
      final id = Ids.newId();
      final jl = amount > 0
          ? [JLine.dr(Acc.cash, amount), JLine.cr(Acc.cashShortage, amount, vehicleId: c!['vehicle_id'] as String)]
          : [JLine.dr(Acc.cashShortage, -amount, vehicleId: c!['vehicle_id'] as String), JLine.cr(Acc.cash, -amount)];
      final jid = ledger.post(date: ctx.today(), sourceType: 'closing_adjustment', sourceId: id,
          sourceKey: 'closing_adj:$id', memo: 'Closing correction: $reason', createdBy: actor.userId, lines: jl);
      db.insert('closing_adjustments', {
        'id': id, 'closing_id': closingId, 'amount': amount, 'reason': reason, 'journal_id': jid,
        'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'closing.adjust', entity: 'closing', entityId: closingId, details: {'amount': amount, 'reason': reason});
      return id;
    });
  }

  Row? closing(String vehicleId, String date) =>
      db.one('SELECT * FROM vehicle_closings WHERE vehicle_id = ? AND date = ?', [vehicleId, date]);

  /// Profit by vehicle from ledger lines tagged with the vehicle.
  Map<String, int> profitability(String vehicleId, {required String from, required String to}) {
    int sum(String type) => db.intOf(
        'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id '
        'JOIN accounts a ON a.id = l.account_id WHERE l.vehicle_id = ? AND a.type = ? AND e.date BETWEEN ? AND ?',
        [vehicleId, type, from, to]);
    final income = -sum('income');
    final expense = sum('expense');
    return {'income': income, 'expense': expense, 'profit': income - expense};
  }
}

/// Expenses with categories, attachments and approval.
class ExpenseService {
  final Ctx ctx;
  final Ledger ledger;
  ExpenseService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  static const defaultCategories = <List<String>>[
    ['Fuel', 'پیٹرول', '6300'], ['Vehicle maintenance', 'گاڑی مرمت', '6310'], ['Salaries', 'تنخواہیں', '6200'],
    ['Loading labour', 'لوڈنگ مزدوری', '6320'], ['Electricity', 'بجلی', '6330'], ['Rent', 'کرایہ', '6340'],
    ['Transport', 'ٹرانسپورٹ', '6350'], ['Office expenses', 'دفتری اخراجات', '6360'], ['Marketing', 'مارکیٹنگ', '6370'],
    ['Repairs', 'مرمت', '6380'], ['Other expenses', 'دیگر اخراجات', '6390'],
  ];

  void seedCategories() {
    for (final c in defaultCategories) {
      if (db.one('SELECT 1 FROM expense_categories WHERE name = ?', [c[0]]) != null) continue;
      db.insert('expense_categories', {'id': Ids.newId(), 'name': c[0], 'name_ur': c[1], 'account_id': ledger.id(c[2])});
    }
  }

  String addCategory(Actor actor, String name, {String? nameUr, String? accountCode}) {
    actor.require(Perm.settingsManage);
    final code = accountCode ?? '6390';
    final id = Ids.newId();
    db.insert('expense_categories', {'id': id, 'name': name, 'name_ur': nameUr, 'account_id': ledger.id(code)});
    return id;
  }

  List<Row> categories() => db.query('SELECT * FROM expense_categories WHERE active = 1 ORDER BY name');

  String categoryId(String name) =>
      db.scalar<String>('SELECT id FROM expense_categories WHERE name = ?', [name]) ??
      (throw ValidationError('category_missing', 'Expense category $name not found'));

  /// Users with approval permission post immediately; others create a
  /// pending expense that an approver posts or rejects.
  String create(Actor actor, {String? id, required String categoryId, required int amount, String method = 'cash',
      String? vehicleId, String? routeId, String? warehouseId, String? staffId, String? description,
      String? attachmentPath, String? date, String? deviceId}) {
    actor.require(Perm.expensesCreate);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    final eid = id ?? Ids.newId();
    final ex = db.one('SELECT amount, category_id FROM expenses WHERE id = ?', [eid]);
    if (ex != null) {
      if (ex['amount'] == amount && ex['category_id'] == categoryId) return eid;
      throw ValidationError('conflict', 'Expense already exists with different details');
    }
    final d = date ?? ctx.today();
    ctx.ensureVehicleDayOpen(vehicleId, d);
    return db.tx(() {
      db.insert('expenses', {
        'id': eid, 'expense_no': ctx.docNo('expense', 'EXP-'), 'date': d, 'category_id': categoryId, 'amount': amount,
        'method': method, 'account_id': ledger.accountForMethod(method, vehicleId: vehicleId), 'vehicle_id': vehicleId,
        'route_id': routeId, 'warehouse_id': warehouseId, 'staff_id': staffId ?? actor.staffId,
        'description': description, 'attachment_path': attachmentPath, 'status': 'pending',
        'device_id': deviceId ?? actor.deviceId, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      if (actor.can(Perm.expensesApprove)) approve(actor, eid);
      ctx.audit(actor, 'expense.create', entity: 'expense', entityId: eid, details: {'amount': amount});
      return eid;
    });
  }

  void approve(Actor actor, String expenseId) {
    actor.require(Perm.expensesApprove);
    ctx.guardWrite();
    final e = db.one('SELECT * FROM expenses WHERE id = ?', [expenseId]);
    require(e != null && e['status'] == 'pending', 'not_pending', 'Expense is not pending');
    db.tx(() {
      final cat = db.one('SELECT * FROM expense_categories WHERE id = ?', [e!['category_id']])!;
      final jid = ledger.post(date: e['date'] as String, sourceType: 'expense', sourceId: expenseId,
          sourceKey: 'expense:$expenseId', memo: '${cat['name']}: ${e['description'] ?? ''}', createdBy: actor.userId,
          lines: [
            JLine.dr(cat['account_id'] as String, e['amount'] as int, vehicleId: e['vehicle_id'] as String?,
                routeId: e['route_id'] as String?, staffId: e['staff_id'] as String?),
            JLine.cr(e['account_id'] as String, e['amount'] as int, vehicleId: e['vehicle_id'] as String?),
          ]);
      db.exec("UPDATE expenses SET status = 'posted', approved_by = ?, journal_id = ? WHERE id = ?", [actor.userId, jid, expenseId]);
      ctx.audit(actor, 'expense.approve', entity: 'expense', entityId: expenseId);
    });
  }

  void reject(Actor actor, String expenseId, String reason) {
    actor.require(Perm.expensesApprove);
    db.exec("UPDATE expenses SET status = 'rejected', description = COALESCE(description,'') || ? WHERE id = ? AND status = 'pending'",
        [' (rejected: $reason)', expenseId]);
    ctx.audit(actor, 'expense.reject', entity: 'expense', entityId: expenseId, details: {'reason': reason});
  }

  /// Cancels a posted expense by a reversal entry (a pending one is rejected).
  void cancel(Actor actor, String expenseId, String reason) {
    actor.require(Perm.expensesApprove);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final e = db.one('SELECT * FROM expenses WHERE id = ?', [expenseId]);
    require(e != null && (e['status'] == 'posted' || e['status'] == 'pending'), 'not_found', 'Expense not found or already cancelled');
    if (e!['status'] == 'pending') return reject(actor, expenseId, reason);
    ctx.ensureVehicleDayOpen(e['vehicle_id'] as String?, e['date'] as String);
    db.tx(() {
      ledger.reverse(e['journal_id'] as String, date: ctx.today(), reason: reason, createdBy: actor.userId);
      if (ledger.beforeProfitStart(e['date'] as String, e['created_at'] as String?)) {
        ledger.keepOldProfit(e['journal_id'] as String, createdBy: actor.userId);
      }
      db.exec("UPDATE expenses SET status = 'cancelled' WHERE id = ?", [expenseId]);
      ctx.audit(actor, 'expense.cancel', entity: 'expense', entityId: expenseId, details: {'no': e['expense_no'], 'amount': e['amount'], 'reason': reason});
    });
  }

  List<Row> list({String? from, String? to, String? status, String? vehicleId}) => db.query(
      'SELECT e.*, c.name category, c.name_ur category_ur FROM expenses e JOIN expense_categories c ON c.id = e.category_id WHERE 1=1 '
      '${from == null ? '' : 'AND e.date >= ? '}${to == null ? '' : 'AND e.date <= ? '}${status == null ? '' : 'AND e.status = ? '}'
      '${vehicleId == null ? '' : 'AND e.vehicle_id = ? '}ORDER BY e.date DESC',
      [?from, ?to, ?status, ?vehicleId]);

  /// Totals grouped by 'vehicle_id', 'route_id', 'warehouse_id', 'staff_id' or 'category'.
  List<Row> report({required String groupBy, required String from, required String to}) {
    final col = switch (groupBy) {
      'vehicle' => 'e.vehicle_id',
      'route' => 'e.route_id',
      'warehouse' => 'e.warehouse_id',
      'staff' => 'e.staff_id',
      _ => 'c.name',
    };
    return db.query(
        "SELECT $col grp, COUNT(*) n, SUM(e.amount) total FROM expenses e JOIN expense_categories c ON c.id = e.category_id "
        "WHERE e.status = 'posted' AND e.date BETWEEN ? AND ? GROUP BY $col ORDER BY total DESC",
        [from, to]);
  }
}
