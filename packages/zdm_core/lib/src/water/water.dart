import 'dart:convert';

import '../accounting/ledger.dart';
import '../containers/containers.dart';
import '../context.dart';
import '../db/database.dart';
import '../inventory/products.dart';
import '../inventory/stock.dart';
import '../parties/parties.dart';
import '../sales/orders.dart';
import '../sales/sales.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Mineral water / home delivery: subscriptions, prepaid packages,
/// dispenser rentals, monthly bills and bottle filling.
///
/// Accounting: revenue is recognised at delivery. Prepaid packages are an
/// unearned-revenue liability (2150) drawn down per delivery. Security
/// deposits are a liability (2200), never revenue. Monthly bills are a
/// statement plus rental charges, issued once per customer per month.
class WaterService {
  final Ctx ctx;
  final Ledger ledger;
  final StockService stock;
  final ProductService products;
  final ContainerService containers;
  final SalesService sales;
  final OrderService orders;
  final CustomerService customers;
  WaterService(this.ctx, this.ledger, this.stock, this.products, this.containers, this.sales, this.orders, this.customers);
  ZdmDatabase get db => ctx.db;

  // ---------------- subscriptions ----------------

  /// [days]: weekly → weekdays "1,4" (Mon=1..Sun=7); monthly → dates "1,15".
  String subscribe(Actor actor, {required String customerId, required String productId, required String unitId,
      required int qty, required String frequency, String days = '', String? startDate, String? endDate}) {
    actor.require(Perm.waterManage);
    ctx.guardWrite();
    require(qty > 0, 'qty_positive', 'Quantity must be more than zero');
    require(['daily', 'weekly', 'monthly'].contains(frequency), 'bad_frequency', 'Invalid frequency');
    if (frequency != 'daily') require(_days(days).isNotEmpty, 'days_required', 'Select delivery days');
    products.toBase(productId, unitId, qty);
    final id = Ids.newId();
    db.insert('subscriptions', {
      'id': id, 'customer_id': customerId, 'product_id': productId, 'unit_id': unitId, 'qty': qty,
      'frequency': frequency, 'days': days, 'start_date': startDate ?? ctx.today(), 'end_date': endDate,
      'created_at': ctx.now(),
    });
    ctx.audit(actor, 'subscription.create', entity: 'subscription', entityId: id);
    return id;
  }

  void endSubscription(Actor actor, String id, {String? endDate}) {
    actor.require(Perm.waterManage);
    db.exec('UPDATE subscriptions SET active = 0, end_date = ? WHERE id = ?', [endDate ?? ctx.today(), id]);
    ctx.audit(actor, 'subscription.end', entity: 'subscription', entityId: id);
  }

  static Set<int> _days(String s) =>
      s.split(',').map((e) => int.tryParse(e.trim())).whereType<int>().toSet();

  bool isDue(Row s, String date) {
    if (s['active'] != 1) return false;
    if ((s['start_date'] as String).compareTo(date) > 0) return false;
    final end = s['end_date'] as String?;
    if (end != null && end.compareTo(date) < 0) return false;
    final d = DateTime.parse(date);
    return switch (s['frequency']) {
      'daily' => true,
      'weekly' => _days(s['days'] as String).contains(d.weekday),
      _ => _days(s['days'] as String).contains(d.day),
    };
  }

  List<Row> dueOn(String date) => [
        for (final s in db.query(
            'SELECT s.*, c.name customer, c.address, c.mobile, p.name product FROM subscriptions s '
            'JOIN customers c ON c.id = s.customer_id JOIN products p ON p.id = s.product_id WHERE s.active = 1 ORDER BY c.name'))
          if (isDue(s, date)) s,
      ];

  /// Books one order per due subscription. Idempotent per subscription+date.
  List<String> generateOrders(Actor actor, String date) {
    final out = <String>[];
    for (final s in dueOn(date)) {
      final oid = sha256Hex(utf8.encode('sub:${s['id']}:$date')).substring(0, 32);
      out.add(orders.create(actor, id: oid, customerId: s['customer_id'] as String, deliveryDate: date,
          notes: 'Subscription', lines: [
            SaleLineInput(productId: s['product_id'] as String, unitId: s['unit_id'] as String, qty: s['qty'] as int)
          ]));
    }
    return out;
  }

  // ---------------- prepaid packages ----------------

  String sellPackage(Actor actor, {required String customerId, required String productId, required String name,
      required int totalBaseQty, required int amount, String method = 'cash', String? vehicleId, String? date, String? id}) {
    actor.require(Perm.waterManage);
    ctx.guardWrite();
    require(totalBaseQty > 0 && amount > 0, 'bad_package', 'Package quantity and amount must be more than zero');
    final pid = id ?? Ids.newId();
    if (db.one('SELECT 1 FROM prepaid_packages WHERE id = ?', [pid]) != null) return pid;
    final d = date ?? ctx.today();
    ctx.ensureVehicleDayOpen(vehicleId, d);
    return db.tx(() {
      final jid = ledger.post(date: d, sourceType: 'package', sourceId: pid, sourceKey: 'package:$pid',
          memo: 'Prepaid package $name', createdBy: actor.userId, lines: [
        JLine.dr(ledger.accountForMethod(method, vehicleId: vehicleId), amount, vehicleId: vehicleId),
        JLine.cr(Acc.unearned, amount, partyType: 'customer', partyId: customerId),
      ]);
      db.insert('prepaid_packages', {
        'id': pid, 'package_no': ctx.docNo('package', 'PKG-'), 'customer_id': customerId, 'product_id': productId,
        'name': name, 'total_base_qty': totalBaseQty, 'amount': amount, 'date': d, 'method': method,
        'journal_id': jid, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'package.sell', entity: 'package', entityId: pid, details: {'amount': amount});
      return pid;
    });
  }

  Row package(String id) => db.one('SELECT * FROM prepaid_packages WHERE id = ?', [id]) ??
      (throw ValidationError('package_missing', 'Package not found'));

  int unearnedFor(String customerId) => -ledger.balance(Acc.unearned, partyType: 'customer', partyId: customerId);

  /// Delivers from a package: an invoice at the package rate settled by
  /// drawing down unearned revenue. Rounding is exact: the package's last
  /// unit absorbs any remainder, so total recognised == package amount.
  String deliverFromPackage(Actor actor, {required String packageId, required int baseQty, required String locationId,
      String? vehicleId, Map<String, int> emptiesCollected = const {}, String? date, String? id}) {
    actor.require(Perm.salesCreate);
    ctx.guardWrite();
    final pk = package(packageId);
    require(pk['status'] == 'active', 'package_closed', 'Package is not active');
    final used = pk['used_base_qty'] as int;
    final total = pk['total_base_qty'] as int;
    require(baseQty > 0 && used + baseQty <= total, 'package_exhausted', 'Only ${total - used} left in package');
    final amount = pk['amount'] as int;
    final recognized = pk['recognized_amount'] as int;
    final portion = Money.mulDiv(amount, used + baseQty, total) - recognized;
    final pid = pk['product_id'] as String;
    final unit = products.baseUnit(pid)['id'] as String;
    final p = portion ~/ baseQty;
    final r = portion - p * baseQty;
    final elevated = Actor(userId: actor.userId, displayName: actor.displayName, roleName: actor.roleName,
        permissions: {...actor.permissions, Perm.priceOverride, Perm.creditOverride}, staffId: actor.staffId,
        deviceId: actor.deviceId);
    final custId = pk['customer_id'] as String;
    return db.tx(() {
      final iid = sales.createInvoice(elevated, id: id, customerId: custId, kind: 'direct', locationId: locationId,
          vehicleId: vehicleId, date: date, emptiesCollected: emptiesCollected, notes: 'Package ${pk['package_no']}',
          lines: [
            if (baseQty - r > 0) SaleLineInput(productId: pid, unitId: unit, qty: baseQty - r, price: p, applyScheme: false),
            if (r > 0) SaleLineInput(productId: pid, unitId: unit, qty: r, price: p + 1, applyScheme: false),
          ]);
      final d = date ?? ctx.today();
      final rid = Ids.newId();
      final jid = ledger.post(date: d, sourceType: 'package_use', sourceId: rid, sourceKey: 'package_use:$iid',
          memo: 'Package ${pk['package_no']} used', createdBy: actor.userId, lines: [
        JLine.dr(Acc.unearned, portion, partyType: 'customer', partyId: custId),
        JLine.cr(Acc.receivable, portion, partyType: 'customer', partyId: custId),
      ]);
      db.insert('receipts', {
        'id': rid, 'receipt_no': ctx.docNo('receipt', 'RCP-'), 'customer_id': custId, 'date': d, 'amount': portion,
        'method': 'prepaid', 'account_id': ledger.id(Acc.unearned), 'kind': 'sale_payment', 'invoice_id': iid,
        'vehicle_id': vehicleId, 'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      db.insert('receipt_allocations', {'receipt_id': rid, 'invoice_id': iid, 'amount': portion});
      db.exec('UPDATE invoices SET paid_at_sale = paid_at_sale + ? WHERE id = ?', [portion, iid]);
      final newUsed = used + baseQty;
      db.exec('UPDATE prepaid_packages SET used_base_qty = ?, recognized_amount = ?, status = ? WHERE id = ?',
          [newUsed, recognized + portion, newUsed == total ? 'used' : 'active', packageId]);
      return iid;
    });
  }

  /// Refunds the unused part of a package (liability back to cash).
  String refundPackage(Actor actor, String packageId, {String method = 'cash', required String reason}) {
    actor.require(Perm.refunds);
    ctx.guardWrite();
    final pk = package(packageId);
    require(pk['status'] == 'active', 'package_closed', 'Package is not active');
    final left = (pk['amount'] as int) - (pk['recognized_amount'] as int);
    require(left > 0, 'nothing_left', 'Nothing left to refund');
    return db.tx(() {
      final id = Ids.newId();
      final acct = ledger.accountForMethod(method);
      final jid = ledger.post(date: ctx.today(), sourceType: 'package_refund', sourceId: id, sourceKey: 'package_refund:$packageId',
          memo: 'Package refund: $reason', createdBy: actor.userId, lines: [
        JLine.dr(Acc.unearned, left, partyType: 'customer', partyId: pk['customer_id'] as String),
        JLine.cr(acct, left),
      ]);
      db.insert('customer_refunds', {
        'id': id, 'refund_no': ctx.docNo('refund', 'RF-'), 'customer_id': pk['customer_id'], 'date': ctx.today(),
        'amount': left, 'method': method, 'account_id': acct, 'reason': reason, 'kind': 'package', 'ref_id': packageId,
        'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      db.exec("UPDATE prepaid_packages SET status = 'refunded' WHERE id = ?", [packageId]);
      ctx.audit(actor, 'package.refund', entity: 'package', entityId: packageId, details: {'amount': left});
      return id;
    });
  }

  // ---------------- dispensers ----------------

  String rentDispenser(Actor actor, {required String customerId, required String serial, required int monthlyRent,
      String? startDate, String? notes}) {
    actor.require(Perm.waterManage);
    ctx.guardWrite();
    require(serial.trim().isNotEmpty, 'serial_required', 'Dispenser serial required');
    require(db.one('SELECT 1 FROM dispenser_rentals WHERE serial = ? AND active = 1', [serial.trim()]) == null,
        'dispenser_in_use', 'This dispenser is already with a customer');
    final id = Ids.newId();
    db.insert('dispenser_rentals', {
      'id': id, 'customer_id': customerId, 'serial': serial.trim(), 'monthly_rent': monthlyRent,
      'start_date': startDate ?? ctx.today(), 'notes': notes, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'dispenser.rent', entity: 'dispenser', entityId: id);
    return id;
  }

  void returnDispenser(Actor actor, String rentalId, {String? endDate}) {
    actor.require(Perm.waterManage);
    db.exec('UPDATE dispenser_rentals SET active = 0, end_date = ? WHERE id = ?', [endDate ?? ctx.today(), rentalId]);
    ctx.audit(actor, 'dispenser.return', entity: 'dispenser', entityId: rentalId);
  }

  List<Row> dispensers({String? customerId}) => db.query(
      'SELECT * FROM dispenser_rentals WHERE active = 1 ${customerId == null ? '' : 'AND customer_id = ?'} ORDER BY serial',
      [?customerId]);

  // ---------------- monthly billing ----------------

  static String _monthEnd(String month) {
    final y = int.parse(month.substring(0, 4));
    final m = int.parse(month.substring(5, 7));
    final last = DateTime.utc(y, m + 1, 0).day;
    return '$month-${last.toString().padLeft(2, '0')}';
  }

  /// Issues the monthly bill (statement + rental) once per customer-month.
  /// [month] is 'YYYY-MM'. Returns the bill id (existing one if repeated).
  String monthlyBill(Actor actor, String customerId, String month) {
    actor.require(Perm.waterManage);
    ctx.guardWrite();
    require(RegExp(r'^\d{4}-\d{2}$').hasMatch(month), 'bad_month', 'Month must be YYYY-MM');
    final ex = db.one('SELECT id FROM monthly_bills WHERE customer_id = ? AND month = ?', [customerId, month]);
    if (ex != null) return ex['id'] as String;
    final from = '$month-01';
    final to = _monthEnd(month);
    return db.tx(() {
      final rentals = db.query(
          "SELECT * FROM dispenser_rentals WHERE customer_id = ? AND start_date <= ? AND (end_date IS NULL OR end_date >= ?)",
          [customerId, to, from]);
      final rent = rentals.fold<int>(0, (a, r) => a + (r['monthly_rent'] as int));
      final id = Ids.newId();
      String? jid;
      if (rent > 0) {
        jid = ledger.post(date: to, sourceType: 'rental', sourceId: id, sourceKey: 'rental:$customerId:$month',
            memo: 'Dispenser rent $month', createdBy: actor.userId, lines: [
          JLine.dr(Acc.receivable, rent, partyType: 'customer', partyId: customerId),
          JLine.cr(Acc.rentalIncome, rent, partyType: 'customer', partyId: customerId),
        ]);
      }
      final prevDay = Clock.dateKey(DateTime.parse(from).subtract(const Duration(days: 1)));
      final opening = ledger.customerBalance(customerId, toDate: prevDay);
      final closing = ledger.customerBalance(customerId, toDate: to);
      final deliveries = db.query(
          "SELECT i.date, i.invoice_no, l.product_id, p.name, SUM(l.base_qty) qty, SUM(l.line_total) amount FROM invoices i "
          "JOIN invoice_lines l ON l.invoice_id = i.id JOIN products p ON p.id = l.product_id "
          "WHERE i.customer_id = ? AND i.status = 'posted' AND i.date BETWEEN ? AND ? GROUP BY i.id, l.product_id ORDER BY i.date",
          [customerId, from, to]);
      final paid = db.intOf(
          "SELECT COALESCE(SUM(amount),0) FROM receipts WHERE customer_id = ? AND status = 'posted' AND date BETWEEN ? AND ?",
          [customerId, from, to]);
      final ct = db.query('SELECT id, name FROM container_types WHERE active = 1');
      final data = {
        'month': month, 'deliveries': deliveries,
        'delivered_qty': deliveries.fold<int>(0, (a, r) => a + (r['qty'] as int)),
        'delivered_amount': deliveries.fold<int>(0, (a, r) => a + (r['amount'] as int)),
        'rent': rent, 'dispensers': [for (final r in rentals) r['serial']], 'payments': paid,
        'containers': {for (final t in ct) t['name'] as String: containers.customerBalance(customerId, t['id'] as String)},
        'deposit': ledger.customerDeposit(customerId), 'prepaid_balance': unearnedFor(customerId),
      };
      db.insert('monthly_bills', {
        'id': id, 'bill_no': ctx.docNo('bill', 'BILL-'), 'customer_id': customerId, 'month': month,
        'data': jsonEncode(data), 'opening_balance': opening, 'closing_balance': closing, 'rental_journal_id': jid,
        'created_at': ctx.now(),
      });
      ctx.audit(actor, 'bill.issue', entity: 'bill', entityId: id, details: {'month': month});
      return id;
    });
  }

  /// Bills every customer that had deliveries, rentals or a subscription.
  List<String> monthlyBillsForAll(Actor actor, String month) {
    final from = '$month-01';
    final to = _monthEnd(month);
    final ids = db.query(
        "SELECT DISTINCT customer_id FROM invoices WHERE date BETWEEN ? AND ? UNION "
        "SELECT customer_id FROM dispenser_rentals WHERE start_date <= ? AND (end_date IS NULL OR end_date >= ?) UNION "
        "SELECT customer_id FROM subscriptions WHERE active = 1",
        [from, to, to, from]);
    return [for (final r in ids) monthlyBill(actor, r['customer_id'] as String, month)];
  }

  Row bill(String id) => db.one('SELECT * FROM monthly_bills WHERE id = ?', [id])!;

  // ---------------- filling / production ----------------

  /// Fills empty bottles into full product: consumes empty containers at
  /// the location and adds product stock. [unitCost] (paisa per unit) is
  /// capitalised from production costs already expensed.
  String fill(Actor actor, {required String productId, required String locationId, required int qty, int unitCost = 0,
      String? batchNo, String? expiry, String? note}) {
    actor.require(Perm.stockManage);
    ctx.guardWrite();
    require(qty > 0, 'qty_positive', 'Quantity must be more than zero');
    final ct = db.scalar<String>('SELECT container_type_id FROM products WHERE id = ?', [productId]);
    return db.tx(() {
      final id = Ids.newId();
      final batchId = batchNo == null ? '' : products.batch(productId, batchNo, expiryDate: expiry);
      if (ct != null) {
        containers.move(txnId: id, txnType: 'production', typeId: ct, from: Holder.location(locationId, 'empty'),
            to: Holder.location(locationId, 'full'), qty: qty, by: actor.userId, note: note);
      }
      final value = unitCost * qty;
      stock.receive(txnId: id, txnType: 'production', productId: productId, locationId: locationId, qty: qty,
          value: value, batchId: batchId, by: actor.userId, reason: note);
      if (value > 0) {
        ledger.post(date: ctx.today(), sourceType: 'production', sourceId: id, sourceKey: 'production:$id',
            memo: 'Filling $qty', createdBy: actor.userId,
            lines: [JLine.dr(Acc.inventory, value), JLine.cr(Acc.productionAbsorbed, value)]);
      }
      db.insert('production_runs', {
        'id': id, 'run_no': ctx.docNo('production', 'PRD-'), 'date': ctx.today(), 'product_id': productId,
        'location_id': locationId, 'base_qty': qty, 'unit_cost': unitCost, 'empties_used': ct == null ? 0 : qty,
        'notes': note, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'production.fill', entity: 'production', entityId: id, details: {'qty': qty});
      return id;
    });
  }
}
