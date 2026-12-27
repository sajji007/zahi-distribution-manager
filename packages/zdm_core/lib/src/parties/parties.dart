import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

const customerCategories = [
  'retail', 'wholesale', 'home', 'office', 'restaurant', 'school', 'hospital', 'industrial', 'general',
];
const priceTiers = ['retail', 'wholesale', 'distributor'];

class CustomerInput {
  String name;
  String? shopName, mobile, whatsapp, address, areaId, cityId, routeId, salesmanId, notes;
  String category, priceTier, billingMode, deliveryDays;
  int creditLimit, paymentTermsDays, visitSeq;
  int business; // 1 or 2
  double? lat, lng;
  CustomerInput({
    required this.name,
    this.shopName,
    this.mobile,
    this.whatsapp,
    this.address,
    this.areaId,
    this.cityId,
    this.routeId,
    this.salesmanId,
    this.notes,
    this.category = 'general',
    this.priceTier = 'retail',
    this.billingMode = 'per_delivery',
    this.deliveryDays = '',
    this.creditLimit = 0,
    this.paymentTermsDays = 0,
    this.visitSeq = 0,
    this.business = 1,
    this.lat,
    this.lng,
  });

  Map<String, Object?> toJson() => {
        'name': name, 'shop_name': shopName, 'mobile': mobile, 'whatsapp': whatsapp, 'address': address,
        'area_id': areaId, 'city_id': cityId, 'route_id': routeId, 'salesman_id': salesmanId, 'notes': notes,
        'category': category, 'price_tier': priceTier, 'billing_mode': billingMode, 'delivery_days': deliveryDays,
        'credit_limit': creditLimit, 'payment_terms_days': paymentTermsDays, 'visit_seq': visitSeq, 'lat': lat, 'lng': lng,
        'business': business,
      };

  factory CustomerInput.fromJson(Map<String, Object?> j) => CustomerInput(
        business: j['business'] as int? ?? 1,
        name: j['name'] as String, shopName: j['shop_name'] as String?, mobile: j['mobile'] as String?,
        whatsapp: j['whatsapp'] as String?, address: j['address'] as String?, areaId: j['area_id'] as String?,
        cityId: j['city_id'] as String?, routeId: j['route_id'] as String?, salesmanId: j['salesman_id'] as String?,
        notes: j['notes'] as String?, category: j['category'] as String? ?? 'general',
        priceTier: j['price_tier'] as String? ?? 'retail', billingMode: j['billing_mode'] as String? ?? 'per_delivery',
        deliveryDays: j['delivery_days'] as String? ?? '', creditLimit: j['credit_limit'] as int? ?? 0,
        paymentTermsDays: j['payment_terms_days'] as int? ?? 0, visitSeq: j['visit_seq'] as int? ?? 0,
        lat: (j['lat'] as num?)?.toDouble(), lng: (j['lng'] as num?)?.toDouble());
}

class CustomerService {
  final Ctx ctx;
  final Ledger ledger;
  CustomerService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  /// Possible duplicates: same mobile number, or same name in same area.
  List<Row> findDuplicates(CustomerInput c, {String? excludeId}) {
    final out = <Row>[];
    final mob = _digits(c.mobile);
    if (mob.length >= 7) {
      out.addAll(db.query(
          "SELECT * FROM customers WHERE replace(replace(replace(mobile,'-',''),' ',''),'+92','0') LIKE ? AND id <> ?",
          ['%${mob.substring(mob.length - 7)}', excludeId ?? '']));
    }
    out.addAll(db.query(
        'SELECT * FROM customers WHERE lower(trim(name)) = lower(trim(?)) AND COALESCE(area_id,\'\') = COALESCE(?,\'\') AND id <> ?',
        [c.name, c.areaId, excludeId ?? '']));
    final seen = <Object?>{};
    return out.where((r) => seen.add(r['id'])).toList();
  }

  static String _digits(String? s) {
    if (s == null) return '';
    var d = s.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('92') && d.length == 12) d = '0${d.substring(2)}';
    return d;
  }

  String create(Actor actor, CustomerInput c, {int openingBalance = 0, String? id, bool allowDuplicate = false}) {
    actor.require(Perm.customersManage);
    ctx.guardWrite();
    _validate(c);
    if (!allowDuplicate) {
      final d = findDuplicates(c);
      if (d.isNotEmpty) {
        throw ValidationError('possible_duplicate',
            'A similar customer already exists: ${d.first['name']} (${d.first['code']})');
      }
    }
    final cid = id ?? Ids.newId();
    return db.tx(() {
      db.insert('customers', {
        'id': cid, 'code': ctx.docNo('customer', 'CUS-'), ..._row(c), 'created_at': ctx.now(),
      });
      if (openingBalance != 0) postOpening(actor, cid, openingBalance);
      ctx.audit(actor, 'customer.create', entity: 'customer', entityId: cid);
      return cid;
    });
  }

  /// Opening balance: positive = customer owes us, negative = advance.
  void postOpening(Actor actor, String customerId, int amount, {String? date}) {
    final n = db.intOf("SELECT COUNT(*) FROM journal_entries WHERE source_type = 'opening_customer' AND source_id = ?", [customerId]);
    final lines = amount > 0
        ? [JLine.dr(Acc.receivable, amount, partyType: 'customer', partyId: customerId), JLine.cr(Acc.openingEquity, amount)]
        : [JLine.dr(Acc.openingEquity, -amount), JLine.cr(Acc.receivable, -amount, partyType: 'customer', partyId: customerId)];
    ledger.post(date: date ?? ctx.today(), sourceType: 'opening_customer', sourceId: customerId,
        sourceKey: 'opening_customer:$customerId${n == 0 ? '' : ':$n'}', memo: 'Opening balance', createdBy: actor.userId, lines: lines);
  }

  /// The customer's opening balance entry, or null when there is none (or it
  /// was deleted). amount is minus for an advance.
  Row? opening(String customerId) => db.one(
      'SELECT e.id, e.date, l.debit - l.credit amount, u.display_name by_name FROM journal_entries e '
      "JOIN journal_lines l ON l.entry_id = e.id AND l.party_type = 'customer' LEFT JOIN users u ON u.id = e.created_by "
      "WHERE e.source_type = 'opening_customer' AND e.source_id = ? AND e.reversed_by IS NULL", [customerId]);

  /// Deletes a wrong opening balance, or puts [newAmount] in its place
  /// (Owner/Admin). Today's khata changes by the difference.
  void cancelOpening(Actor actor, String customerId, String reason, {int? newAmount}) {
    actor.require(Perm.setup);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final o = opening(customerId);
    require(o != null, 'not_found', 'Opening balance not found or already deleted');
    db.tx(() {
      ledger.takeBack(o!['id'] as String, reason: reason, createdBy: actor.userId);
      if (newAmount != null && newAmount != 0) {
        ledger.remake(o['id'] as String, () => postOpening(actor, customerId, newAmount, date: o['date'] as String), createdBy: actor.userId);
      }
      ctx.audit(actor, newAmount == null ? 'opening.delete' : 'opening.edit', entity: 'customer', entityId: customerId,
          details: {'customer': get(customerId)['name'], 'amount': o['amount'], 'new_amount': ?newAmount, 'reason': reason});
    });
  }

  void update(Actor actor, String id, CustomerInput c) {
    actor.require(Perm.customersManage);
    ctx.guardWrite();
    _validate(c);
    final old = get(id);
    checkAccess(actor, old);
    db.update('customers', {..._row(c), 'rev': (old['rev'] as int) + 1}, 'id = ?', [id]);
    ctx.audit(actor, 'customer.update', entity: 'customer', entityId: id,
        details: {'credit_limit': [old['credit_limit'], c.creditLimit]});
  }

  /// Deletes a customer with no history; one with sales, payments or
  /// orders is archived instead, so its khata stays. Returns true when
  /// the record was really deleted. Refused while the khata is not 0 (his
  /// ask, after 1.4.23), or its udhaar would stay in the total unseen.
  bool delete(Actor actor, String id) {
    actor.require(Perm.customersManage);
    ctx.guardWrite();
    final c = get(id), bal = balance(id);
    require(bal == 0, 'has_balance', bal > 0
        ? '${c['name']} still owes ${Money.format(bal)}. Receive the payment or delete the wrong entry first, then delete the customer'
        : '${c['name']} has an advance of ${Money.format(-bal)} with us. Return it first, then delete the customer');
    final used = db.one('SELECT 1 FROM invoices WHERE customer_id = ? UNION ALL SELECT 1 FROM receipts WHERE customer_id = ? '
        'UNION ALL SELECT 1 FROM orders WHERE customer_id = ? UNION ALL SELECT 1 FROM journal_lines WHERE party_id = ? LIMIT 1',
        [id, id, id, id]);
    if (used != null) {
      setArchived(actor, id, true);
      return false;
    }
    db.tx(() {
      for (final t in ['customer_prices', 'visits', 'm_last_lines', 'm_visits_done']) {
        try {
          db.exec('DELETE FROM $t WHERE customer_id = ?', [id]);
        } catch (_) {}
      }
      db.exec('DELETE FROM customers WHERE id = ?', [id]);
      ctx.audit(actor, 'customer.delete', entity: 'customer', entityId: id);
    });
    return true;
  }

  /// Archiving hides a customer from new transactions; history stays.
  void setArchived(Actor actor, String id, bool archived) {
    actor.require(Perm.customersManage);
    ctx.guardWrite();
    db.exec('UPDATE customers SET archived = ?, rev = rev + 1 WHERE id = ?', [archived ? 1 : 0, id]);
    ctx.audit(actor, archived ? 'customer.archive' : 'customer.unarchive', entity: 'customer', entityId: id);
  }

  void _validate(CustomerInput c) {
    require(c.name.trim().isNotEmpty, 'name_required', 'Customer name required');
    require(customerCategories.contains(c.category), 'bad_category', 'Invalid customer category');
    require(priceTiers.contains(c.priceTier), 'bad_tier', 'Invalid price tier');
    require(c.creditLimit >= 0, 'negative', 'Credit limit cannot be negative');
    require(['per_delivery', 'monthly'].contains(c.billingMode), 'bad_billing', 'Invalid billing mode');
    if (c.mobile != null && c.mobile!.isNotEmpty) {
      require(_digits(c.mobile).length >= 10, 'bad_mobile', 'Mobile number looks incomplete');
    }
  }

  Row _row(CustomerInput c) => {
        'name': c.name.trim(), 'shop_name': c.shopName, 'mobile': c.mobile, 'whatsapp': c.whatsapp,
        'address': c.address, 'area_id': c.areaId, 'city_id': c.cityId, 'route_id': c.routeId,
        'visit_seq': c.visitSeq, 'category': c.category, 'price_tier': c.priceTier, 'salesman_id': c.salesmanId,
        'credit_limit': c.creditLimit, 'payment_terms_days': c.paymentTermsDays, 'lat': c.lat, 'lng': c.lng,
        'delivery_days': c.deliveryDays, 'billing_mode': c.billingMode, 'notes': c.notes,
        'business': c.business == 2 ? 2 : 1,
      };

  Row get(String id) {
    final r = db.one('SELECT * FROM customers WHERE id = ?', [id]);
    if (r == null) throw ValidationError('customer_missing', 'Customer not found');
    return r;
  }

  /// Salesmen may only work with customers assigned to them directly or via
  /// their routes. Enforced here, not only in the UI.
  bool canAccess(Actor actor, Row customer) {
    if (!actor.scopeRestricted) return true;
    if (actor.staffId == null) return false;
    if (customer['salesman_id'] == actor.staffId) return true;
    final route = customer['route_id'];
    if (route == null) return false;
    return db.one('SELECT 1 FROM routes WHERE id = ? AND salesman_id = ?', [route, actor.staffId]) != null ||
        db.one('SELECT 1 FROM routes r JOIN vehicles v ON v.id = r.vehicle_id WHERE r.id = ? AND (v.salesman_id = ? OR v.driver_id = ?)',
                [route, actor.staffId, actor.staffId]) !=
            null;
  }

  void checkAccess(Actor actor, Row customer) {
    if (!canAccess(actor, customer)) throw PermissionDenied('customer not assigned to you');
  }

  List<Row> listFor(Actor actor, {String? q, String? routeId, bool includeArchived = false}) {
    actor.require(Perm.customersView);
    final where = <String>[];
    final args = <Object?>[];
    if (!includeArchived) where.add('archived = 0');
    if (q != null && q.trim().isNotEmpty) {
      where.add('(name LIKE ? OR shop_name LIKE ? OR mobile LIKE ? OR code LIKE ?)');
      final l = '%${q.trim()}%';
      args.addAll([l, l, l, l]);
    }
    if (routeId != null) {
      where.add('route_id = ?');
      args.add(routeId);
    }
    final rows = db.query(
        'SELECT * FROM customers ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY route_id, visit_seq, name',
        args);
    return rows.where((r) => canAccess(actor, r)).toList();
  }

  int balance(String customerId) => ledger.customerBalance(customerId);

  /// Ledger statement with running balance.
  List<Row> statement(String customerId, {String? from, String? to}) {
    // Deleted entries are not shown and not counted, whatever the dates.
    final all = Ledger.withoutDeleted(ledger.ledgerLines(Acc.receivable, partyType: 'customer', partyId: customerId));
    bool before(Row l) => from != null && (l['date'] as String).compareTo(from) < 0;
    final opening = all.where(before).fold<int>(0, (a, l) => a + (l['debit'] as int) - (l['credit'] as int));
    final lines = all.where((l) => !before(l) && (to == null || (l['date'] as String).compareTo(to) <= 0));
    var run = opening;
    final out = <Row>[
      {'date': from ?? '', 'entry_no': '', 'memo': 'Opening balance', 'debit': 0, 'credit': 0, 'balance': opening}
    ];
    for (final l in lines) {
      run += (l['debit'] as int) - (l['credit'] as int);
      out.add({...l, 'balance': run});
    }
    return out;
  }

  /// Outstanding invoices (FIFO allocation of payments) with age buckets.
  List<Row> openInvoices(String customerId) {
    final invs = db.query(
        "SELECT i.*, COALESCE((SELECT SUM(amount) FROM receipt_allocations a WHERE a.invoice_id = i.id),0) allocated, "
        "COALESCE((SELECT SUM(total) FROM sales_returns r WHERE r.invoice_id = i.id AND r.settlement = 'credit_note'),0) returned "
        "FROM invoices i WHERE i.customer_id = ? AND i.status = 'posted'${ctx.sinceFreshStart('i', 'udhaar_from_at')} ORDER BY i.date, i.invoice_no",
        [customerId]);
    return invs
        .map((i) => {...i, 'due': (i['total'] as int) - (i['allocated'] as int) - (i['returned'] as int)})
        .where((i) => (i['due'] as int) > 0)
        .toList();
  }

  /// Receivable aging (0-30, 31-60, 61-90, 90+) per customer, based on
  /// the oldest unpaid invoices first.
  List<Row> aging({String? asOf}) {
    final today = DateTime.parse(asOf ?? ctx.today());
    final out = <Row>[];
    for (final c in db.query('SELECT id, code, name, mobile FROM customers ORDER BY name')) {
      final bal = ledger.customerBalance(c['id'] as String);
      if (bal == 0) continue;
      final b = [0, 0, 0, 0];
      var left = bal;
      var oldest = 0;
      // Walk invoices newest first; whatever is left is the oldest debt.
      final invs = db.query("SELECT date, total FROM invoices WHERE customer_id = ? AND status = 'posted' ORDER BY date DESC",
          [c['id']]);
      for (final i in invs) {
        if (left <= 0) break;
        final amt = (i['total'] as int) < left ? i['total'] as int : left;
        final age = today.difference(DateTime.parse(i['date'] as String)).inDays;
        b[age <= 30 ? 0 : age <= 60 ? 1 : age <= 90 ? 2 : 3] += amt;
        if (age > oldest) oldest = age;
        left -= amt;
      }
      if (left > 0) {
        b[3] += left; // opening balances count as oldest
        if (oldest < 91) oldest = 91;
      }
      out.add({...c, 'balance': bal, 'd0_30': b[0], 'd31_60': b[1], 'd61_90': b[2], 'd90p': b[3], 'oldest_days': bal > 0 ? oldest : 0});
    }
    return out;
  }
}

class SupplierService {
  final Ctx ctx;
  final Ledger ledger;
  SupplierService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  String create(Actor actor, {required String name, String? contact, String? phone, String? whatsapp,
      String? address, String? city, int paymentTermsDays = 0, int openingBalance = 0, String? id}) {
    actor.require(Perm.suppliersManage);
    ctx.guardWrite();
    require(name.trim().isNotEmpty, 'name_required', 'Supplier name required');
    final sid = id ?? Ids.newId();
    return db.tx(() {
      db.insert('suppliers', {
        'id': sid, 'code': ctx.docNo('supplier', 'S-'), 'name': name.trim(), 'contact_person': contact,
        'phone': phone, 'whatsapp': whatsapp, 'address': address, 'city': city,
        'payment_terms_days': paymentTermsDays, 'created_at': ctx.now(),
      });
      if (openingBalance != 0) _postOpening(actor, sid, openingBalance);
      ctx.audit(actor, 'supplier.create', entity: 'supplier', entityId: sid);
      return sid;
    });
  }

  void _postOpening(Actor actor, String id, int amount, {String? date}) {
    final n = db.intOf("SELECT COUNT(*) FROM journal_entries WHERE source_type = 'opening_supplier' AND source_id = ?", [id]);
    ledger.post(date: date ?? ctx.today(), sourceType: 'opening_supplier', sourceId: id,
        sourceKey: 'opening_supplier:$id${n == 0 ? '' : ':$n'}', memo: 'Opening balance', createdBy: actor.userId,
        lines: amount > 0
            ? [JLine.dr(Acc.openingEquity, amount), JLine.cr(Acc.payable, amount, partyType: 'supplier', partyId: id)]
            : [JLine.dr(Acc.payable, -amount, partyType: 'supplier', partyId: id), JLine.cr(Acc.openingEquity, -amount)]);
  }

  /// The old balance counted in this supplier's khata now, or null. One a
  /// fresh start cleared does not count. Minus = our advance.
  Row? opening(String id) => db.query(
      'SELECT e.id, e.date, l.credit - l.debit amount FROM journal_entries e '
      "JOIN journal_lines l ON l.entry_id = e.id AND l.party_type = 'supplier' "
      "WHERE e.source_type = 'opening_supplier' AND e.source_id = ? AND e.reversed_by IS NULL ORDER BY e.rowid DESC",
      [id]).where((o) => !ledger.clearedByFreshStart(o['id'] as String, 'supplier')).firstOrNull;

  /// Sets what we owed from before the app (his ask, after 1.4.23); 0 takes it
  /// away. Bills and payments stay; cash, stock and profit do not change.
  void setOpening(Actor actor, String id, int amount) {
    actor.require(Perm.setup);
    actor.require(Perm.suppliersManage);
    ctx.guardWrite();
    final s = get(id), was = opening(id);
    if ((was?['amount'] as int? ?? 0) == amount) return;
    db.tx(() {
      if (was != null) ledger.takeBack(was['id'] as String, reason: 'Old balance changed', createdBy: actor.userId);
      if (amount != 0) _postOpening(actor, id, amount, date: was?['date'] as String?);
      ctx.audit(actor, 'supplier.old_balance', entity: 'supplier', entityId: id,
          details: {'supplier': s['name'], 'amount': was?['amount'] ?? 0, 'new_amount': amount});
    });
  }

  void update(Actor actor, String id, Row fields) {
    actor.require(Perm.suppliersManage);
    ctx.guardWrite();
    const allowed = {'name', 'contact_person', 'phone', 'whatsapp', 'address', 'city', 'payment_terms_days', 'notes', 'archived'};
    final f = {for (final e in fields.entries) if (allowed.contains(e.key)) e.key: e.value};
    db.update('suppliers', {...f, 'rev': (db.intOf('SELECT rev FROM suppliers WHERE id = ?', [id])) + 1}, 'id = ?', [id]);
    ctx.audit(actor, 'supplier.update', entity: 'supplier', entityId: id);
  }

  /// Deletes a supplier. One with purchases, returns, payments, orders or a
  /// balance is only hidden (archived), so its history stays; returns false
  /// then. Products linked to it keep working, without a supplier.
  bool delete(Actor actor, String id) {
    actor.require(Perm.suppliersManage);
    ctx.guardWrite();
    get(id);
    final used = db.one(
        'SELECT 1 FROM purchases WHERE supplier_id = ?1 UNION ALL SELECT 1 FROM purchase_returns WHERE supplier_id = ?1 '
        'UNION ALL SELECT 1 FROM supplier_payments WHERE supplier_id = ?1 UNION ALL SELECT 1 FROM purchase_orders WHERE supplier_id = ?1 '
        "UNION ALL SELECT 1 FROM journal_lines WHERE party_type = 'supplier' AND party_id = ?1 LIMIT 1",
        [id]);
    if (used != null) {
      update(actor, id, {'archived': 1});
      ctx.audit(actor, 'supplier.archive', entity: 'supplier', entityId: id);
      return false;
    }
    db.tx(() {
      db.exec('UPDATE products SET supplier_id = NULL, rev = rev + 1 WHERE supplier_id = ?', [id]);
      db.exec('DELETE FROM supplier_prices WHERE supplier_id = ?', [id]);
      db.exec('UPDATE schemes SET supplier_id = NULL WHERE supplier_id = ?', [id]);
      db.exec('DELETE FROM suppliers WHERE id = ?', [id]);
    });
    ctx.audit(actor, 'supplier.delete', entity: 'supplier', entityId: id);
    return true;
  }

  Row get(String id) {
    final r = db.one('SELECT * FROM suppliers WHERE id = ?', [id]);
    if (r == null) throw ValidationError('supplier_missing', 'Supplier not found');
    return r;
  }

  List<Row> all({bool includeArchived = false}) =>
      db.query('SELECT * FROM suppliers ${includeArchived ? '' : 'WHERE archived = 0'} ORDER BY name');

  int balance(String id) => ledger.supplierBalance(id);

  List<Row> statement(String supplierId) {
    final freshAt = db.setting('supplier_from_at');
    final lines = Ledger.withoutDeleted(db.query(
        'SELECT e.id, e.date, e.entry_no, e.memo, e.source_type, e.source_id, e.reversed_by, l.debit, l.credit FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id '
        "JOIN accounts a ON a.id = l.account_id WHERE l.party_type = 'supplier' AND l.party_id = ? AND a.code IN (?, ?) "
        // After a fresh start the khata starts empty (1.4.18).
        "${ctx.sinceFreshStart('e', 'supplier_from_at')} ${freshAt == null ? '' : "AND NOT (e.source_type = 'balances_reset' AND e.created_at = '$freshAt') "}"
        'ORDER BY e.date, e.created_at',
        [supplierId, Acc.payable, Acc.supplierAdvance]));
    var run = 0;
    return [
      for (final l in lines) {...l, 'balance': run += (l['credit'] as int) - (l['debit'] as int)}
    ];
  }

  /// Supplier payment: Dr Payable, Cr cash/bank.
  String pay(Actor actor, {required String supplierId, required int amount, required String method,
      String? accountId, String? purchaseId, String? ref, String? date}) {
    actor.require(Perm.supplierPay);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    get(supplierId);
    return db.tx(() {
      final id = Ids.newId();
      final acct = ledger.accountForMethod(method, accountId: accountId);
      final d = date ?? ctx.today();
      final jid = ledger.post(date: d, sourceType: 'supplier_payment', sourceId: id, sourceKey: 'supplier_payment:$id',
          memo: 'Payment to supplier${ref == null ? '' : ' ($ref)'}', createdBy: actor.userId, lines: [
        JLine.dr(Acc.payable, amount, partyType: 'supplier', partyId: supplierId),
        JLine.cr(acct, amount),
      ]);
      db.insert('supplier_payments', {
        'id': id, 'payment_no': ctx.docNo('spay', 'SP-'), 'supplier_id': supplierId, 'date': d, 'amount': amount,
        'method': method, 'account_id': acct, 'purchase_id': purchaseId, 'ref': ref, 'journal_id': jid,
        'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'supplier.pay', entity: 'supplier', entityId: supplierId, details: {'amount': amount});
      return id;
    });
  }

  /// Supplier payments, newest first. status is '' while active, 'cancelled' once reversed.
  List<Row> payments({String? supplierId, int limit = 300}) => db.query(
      "SELECT p.*, s.name supplier, CASE WHEN e.reversed_by IS NULL THEN '' ELSE 'cancelled' END status, u.display_name by_name "
      'FROM supplier_payments p JOIN suppliers s ON s.id = p.supplier_id LEFT JOIN journal_entries e ON e.id = p.journal_id '
      'LEFT JOIN users u ON u.id = p.created_by '
      "WHERE 1=1${ctx.sinceFreshStart('p', 'supplier_from_at')} ${supplierId == null ? '' : 'AND p.supplier_id = ? '}ORDER BY p.date DESC, p.created_at DESC LIMIT ?",
      [?supplierId, limit]);

  /// Cancels a supplier payment by a reversal entry; the record stays as cancelled.
  void cancelPayment(Actor actor, String paymentId, String reason) {
    actor.require(Perm.accountingReverse);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final p = db.one('SELECT * FROM supplier_payments WHERE id = ?', [paymentId]);
    require(p != null && p['journal_id'] != null, 'not_found', 'Payment not found');
    db.tx(() {
      ledger.reverse(p!['journal_id'] as String, date: ctx.today(), reason: reason, createdBy: actor.userId);
      // Paid with a purchase bill (1.4.15): the bill shows that much less paid.
      if (p['purchase_id'] != null) {
        db.exec('UPDATE purchases SET paid = MAX(paid - ?, 0) WHERE id = ?', [p['amount'], p['purchase_id']]);
      }
      ctx.audit(actor, 'supplier.pay_cancel', entity: 'supplier', entityId: p['supplier_id'] as String,
          details: {'payment': p['payment_no'], 'amount': p['amount'], 'reason': reason});
    });
  }
}

const staffKinds = ['salesman', 'driver', 'warehouse', 'accountant', 'cashier', 'manager', 'helper', 'other'];

class StaffService {
  final Ctx ctx;
  final Ledger ledger;
  StaffService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  String create(Actor actor, {required String name, required String kind, String? phone, int salary = 0,
      int salesCommissionBp = 0, int salesCommissionFixed = 0, int recoveryCommissionBp = 0,
      int dailySalesTarget = 0, int monthlySalesTarget = 0, int monthlyRecoveryTarget = 0, String? id}) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    require(name.trim().isNotEmpty, 'name_required', 'Name required');
    require(staffKinds.contains(kind), 'bad_kind', 'Invalid staff type');
    require(salesCommissionBp >= 0 && salesCommissionBp <= 10000 && recoveryCommissionBp >= 0 && recoveryCommissionBp <= 10000,
        'bad_commission', 'Commission must be 0 to 100%');
    final sid = id ?? Ids.newId();
    db.insert('staff', {
      'id': sid, 'name': name.trim(), 'phone': phone, 'kind': kind, 'salary_monthly': salary,
      'sales_commission_bp': salesCommissionBp, 'sales_commission_fixed': salesCommissionFixed,
      'recovery_commission_bp': recoveryCommissionBp, 'daily_sales_target': dailySalesTarget,
      'monthly_sales_target': monthlySalesTarget, 'monthly_recovery_target': monthlyRecoveryTarget,
      'created_at': ctx.now(),
    });
    ctx.audit(actor, 'staff.create', entity: 'staff', entityId: sid);
    return sid;
  }

  void update(Actor actor, String id, Row fields) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    const allowed = {
      'name', 'phone', 'kind', 'salary_monthly', 'sales_commission_bp', 'sales_commission_fixed',
      'recovery_commission_bp', 'daily_sales_target', 'monthly_sales_target', 'monthly_recovery_target', 'active'
    };
    final f = {for (final e in fields.entries) if (allowed.contains(e.key)) e.key: e.value};
    db.update('staff', {...f, 'rev': db.intOf('SELECT rev FROM staff WHERE id = ?', [id]) + 1}, 'id = ?', [id]);
    ctx.audit(actor, 'staff.update', entity: 'staff', entityId: id, details: f);
  }

  List<Row> all({String? kind}) =>
      db.query('SELECT * FROM staff WHERE active = 1 ${kind == null ? '' : 'AND kind = ?'} ORDER BY name', [?kind]);

  Row get(String id) {
    final r = db.one('SELECT * FROM staff WHERE id = ?', [id]);
    if (r == null) throw ValidationError('staff_missing', 'Staff member not found');
    return r;
  }

  void markAttendance(Actor actor, String staffId, String date, String status, {String? note}) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    require(['present', 'absent', 'leave', 'half_day'].contains(status), 'bad_status', 'Invalid attendance status');
    db.exec('INSERT INTO attendance(id, staff_id, date, status, note) VALUES (?,?,?,?,?) '
        'ON CONFLICT(staff_id, date) DO UPDATE SET status = excluded.status, note = excluded.note',
        [Ids.newId(), staffId, date, status, note]);
  }

  /// Salary paid, advance given, advance recovered, commission paid.
  String transaction(Actor actor, {required String staffId, required String kind, required int amount,
      String method = 'cash', String? period, String? note, String? date}) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    final d = date ?? ctx.today();
    return db.tx(() {
      final id = Ids.newId();
      final acct = ledger.accountForMethod(method);
      final List<JLine> lines;
      switch (kind) {
        case 'salary':
        case 'bonus':
          lines = [JLine.dr(Acc.salaries, amount, staffId: staffId), JLine.cr(acct, amount)];
        case 'advance':
          lines = [JLine.dr(Acc.staffAdvances, amount, partyType: 'staff', partyId: staffId, staffId: staffId), JLine.cr(acct, amount)];
        case 'advance_recovery':
          lines = [JLine.dr(acct, amount), JLine.cr(Acc.staffAdvances, amount, partyType: 'staff', partyId: staffId, staffId: staffId)];
        case 'commission':
          // Pays commission previously accrued as payable.
          lines = [JLine.dr(Acc.staffPayable, amount, partyType: 'staff', partyId: staffId, staffId: staffId), JLine.cr(acct, amount)];
        default:
          throw ValidationError('bad_kind', 'Invalid staff transaction');
      }
      final jid = ledger.post(date: d, sourceType: 'staff_$kind', sourceId: id, sourceKey: 'staff:$id',
          memo: '${kind.replaceAll('_', ' ')} ${period ?? ''}'.trim(), createdBy: actor.userId, lines: lines);
      db.insert('staff_transactions', {
        'id': id, 'txn_no': ctx.docNo('staff_txn', 'ST-'), 'staff_id': staffId, 'date': d, 'kind': kind,
        'amount': amount, 'period': period, 'method': method, 'account_id': acct, 'note': note, 'journal_id': jid,
        'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'staff.$kind', entity: 'staff', entityId: staffId, details: {'amount': amount});
      return id;
    });
  }

  int advanceBalance(String staffId) => ledger.balance(Acc.staffAdvances, partyType: 'staff', partyId: staffId);

  /// Salary or commission still owed to the staff member.
  int payable(String staffId) => -ledger.balance(Acc.staffPayable, partyType: 'staff', partyId: staffId);

  /// Staff khata: positive = we owe them, negative = they took it in advance.
  int khataBalance(String staffId) => payable(staffId) - advanceBalance(staffId);

  /// Salary already recorded for a month ([period] e.g. '2026-12').
  int salaryRecorded(String staffId, String period) => db.intOf(
      'SELECT COALESCE(SUM(t.amount),0) FROM staff_transactions t JOIN journal_entries e ON e.id = t.journal_id '
      "WHERE t.staff_id = ? AND t.kind = 'salary' AND t.period = ? AND e.reversed_by IS NULL",
      [staffId, period]);

  /// Money given during the month. It first clears what we owe; the rest is
  /// an advance that [paySalary] takes off by itself.
  String giveMoney(Actor actor, {required String staffId, required int amount, String method = 'cash', String? note}) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    get(staffId);
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    return db.tx(() {
      final owed = payable(staffId);
      final clears = owed <= 0 ? 0 : owed < amount ? owed : amount;
      return _staffEntry(actor, staffId, 'advance', amount, method, null, note, 'Money given', [
        JLine.dr(Acc.staffPayable, clears, partyType: 'staff', partyId: staffId, staffId: staffId),
        JLine.dr(Acc.staffAdvances, amount - clears, partyType: 'staff', partyId: staffId, staffId: staffId),
        JLine.cr(ledger.accountForMethod(method), amount),
      ]);
    });
  }

  /// Month-end salary. Money already taken is cut by itself, [paid] is given
  /// now, and anything left (either way) stays in the staff khata.
  String paySalary(Actor actor, {required String staffId, required String period, required int salary, required int paid,
      String method = 'cash', String? note}) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    get(staffId);
    require(RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(period), 'bad_period', 'Choose the month');
    require(salary > 0, 'amount_positive', 'Salary must be more than zero');
    require(paid >= 0, 'negative', 'Amount cannot be negative');
    return db.tx(() {
      final owed = payable(staffId), advance = advanceBalance(staffId);
      final due = salary + owed - advance;
      require(paid <= (due > 0 ? due : 0), 'too_much', 'Only ${Money.format(due > 0 ? due : 0)} is left to pay');
      final cut = advance <= 0 ? 0 : advance < salary + owed ? advance : salary + owed;
      final change = salary - cut - paid; // added to (or taken off) what we owe
      return _staffEntry(actor, staffId, 'salary', salary, method, period, note, 'Salary $period', [
        JLine.dr(Acc.salaries, salary, staffId: staffId),
        JLine.cr(Acc.staffAdvances, cut, partyType: 'staff', partyId: staffId, staffId: staffId),
        JLine.cr(ledger.accountForMethod(method), paid),
        if (change >= 0)
          JLine.cr(Acc.staffPayable, change, partyType: 'staff', partyId: staffId, staffId: staffId)
        else
          JLine.dr(Acc.staffPayable, -change, partyType: 'staff', partyId: staffId, staffId: staffId),
      ]);
    });
  }

  String _staffEntry(Actor actor, String staffId, String kind, int amount, String method, String? period, String? note,
      String memo, List<JLine> lines) {
    final id = Ids.newId();
    final jid = ledger.post(date: ctx.today(), sourceType: 'staff_$kind', sourceId: id, sourceKey: 'staff:$id',
        memo: note == null || note.isEmpty ? memo : '$memo: $note', createdBy: actor.userId, lines: lines);
    db.insert('staff_transactions', {
      'id': id, 'txn_no': ctx.docNo('staff_txn', 'ST-'), 'staff_id': staffId, 'date': ctx.today(), 'kind': kind,
      'amount': amount, 'period': period, 'method': method, 'account_id': ledger.accountForMethod(method), 'note': note,
      'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'staff.$kind', entity: 'staff', entityId: staffId, details: {'amount': amount, 'period': ?period});
    return id;
  }

  /// Staff khata, oldest first: earned, given and the running balance.
  List<Row> statement(String staffId) {
    final rows = Ledger.withoutDeleted(db.query(
        'SELECT e.id, e.date, e.memo, e.source_type, e.source_id, e.reversed_by, o.source_type original, '
        "COALESCE(SUM(CASE WHEN l.party_type = 'staff' AND l.party_id = ?1 THEN l.credit - l.debit END),0) change, "
        "COALESCE(SUM(CASE WHEN a.subtype IN ('cash','bank','wallet') THEN l.credit - l.debit END),0) cash "
        'FROM journal_entries e JOIN journal_lines l ON l.entry_id = e.id JOIN accounts a ON a.id = l.account_id '
        'LEFT JOIN journal_entries o ON o.id = e.reversal_of '
        "WHERE e.id IN (SELECT entry_id FROM journal_lines WHERE party_type = 'staff' AND party_id = ?1 "
        "UNION SELECT journal_id FROM staff_transactions WHERE staff_id = ?1 "
        'UNION SELECT r.reversed_by FROM journal_entries r JOIN staff_transactions t ON t.journal_id = r.id '
        'WHERE t.staff_id = ?1 AND r.reversed_by IS NOT NULL) '
        'GROUP BY e.id ORDER BY e.date, e.created_at, e.rowid',
        [staffId]));
    var run = 0;
    return [
      for (final r in rows)
        () {
          final own = '${r['original'] ?? r['source_type']}'.startsWith('staff_');
          final given = own ? r['cash'] as int : 0;
          return {
            'id': r['id'], 'date': r['date'], 'memo': r['memo'], 'earned': (r['change'] as int) + given, 'given': given,
            'balance': run += r['change'] as int,
            'source_type': r['source_type'],
            'can_delete': ('${r['source_type']}'.startsWith('staff_') || r['source_type'] == 'settlement') && r['reversed_by'] == null,
          };
        }(),
    ];
  }

  /// Takes back a wrong salary or payment (an entry id from [statement]).
  void cancelEntry(Actor actor, String entryId, String reason) {
    actor.require(Perm.staffManage);
    actor.require(Perm.accountingReverse);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Write a reason (3+ letters)');
    final t = db.one('SELECT t.*, e.date, e.created_at made FROM staff_transactions t JOIN journal_entries e ON e.id = t.journal_id '
        'WHERE t.journal_id = ? AND e.reversed_by IS NULL', [entryId]);
    require(t != null, 'not_found', 'Entry not found or already deleted');
    require(!ledger.beforeProfitStart(t!['date'] as String, t['made'] as String?), 'before_fresh_start',
        'This entry is from before the fresh start and cannot be changed');
    final sid = t['staff_id'] as String;
    db.tx(() {
      ledger.reverse(entryId, date: ctx.today(), reason: reason, createdBy: actor.userId);
      if (advanceBalance(sid) < 0 || payable(sid) < 0) {
        throw ValidationError('used_later', 'A later salary or payment already counted this. Delete that one first');
      }
      ctx.audit(actor, 'staff.cancel', entity: 'staff', entityId: sid, details: {'entry': t['txn_no'], 'amount': t['amount'], 'reason': reason});
    });
  }
}

/// Cities, zones, areas and routes (offline; no paid maps required).
class RouteService {
  final Ctx ctx;
  RouteService(this.ctx);
  ZdmDatabase get db => ctx.db;

  String city(Actor actor, String name) {
    actor.require(Perm.routesManage);
    final r = db.one('SELECT id FROM cities WHERE name = ?', [name.trim()]);
    if (r != null) return r['id'] as String;
    final id = Ids.newId();
    db.insert('cities', {'id': id, 'name': name.trim()});
    return id;
  }

  String zone(Actor actor, String name, {String? cityId}) {
    actor.require(Perm.routesManage);
    final r = db.one('SELECT id FROM zones WHERE name = ?', [name.trim()]);
    if (r != null) return r['id'] as String;
    final id = Ids.newId();
    db.insert('zones', {'id': id, 'name': name.trim(), 'city_id': cityId});
    return id;
  }

  String area(Actor actor, String name, {String? cityId, String? zoneId}) {
    actor.require(Perm.routesManage);
    final r = db.one('SELECT id FROM areas WHERE name = ? AND COALESCE(city_id,\'\') = COALESCE(?,\'\')', [name.trim(), cityId]);
    if (r != null) return r['id'] as String;
    final id = Ids.newId();
    db.insert('areas', {'id': id, 'name': name.trim(), 'city_id': cityId, 'zone_id': zoneId});
    return id;
  }

  /// [visitDays]: comma list of ISO weekdays 1=Mon..7=Sun, e.g. "1,4".
  String createRoute(Actor actor, {required String name, String? zoneId, String? areaId, String? salesmanId,
      String? vehicleId, String visitDays = '', int dailyTarget = 0, int monthlyTarget = 0, int recoveryTarget = 0,
      String? id}) {
    actor.require(Perm.routesManage);
    ctx.guardWrite();
    require(name.trim().isNotEmpty, 'name_required', 'Route name required');
    require(RegExp(r'^([1-7](,[1-7])*)?$').hasMatch(visitDays), 'bad_days', 'Visit days must be like 1,3,5');
    final rid = id ?? Ids.newId();
    db.insert('routes', {
      'id': rid, 'name': name.trim(), 'zone_id': zoneId, 'area_id': areaId, 'salesman_id': salesmanId,
      'vehicle_id': vehicleId, 'visit_days': visitDays, 'daily_sales_target': dailyTarget,
      'monthly_sales_target': monthlyTarget, 'monthly_recovery_target': recoveryTarget, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'route.create', entity: 'route', entityId: rid);
    return rid;
  }

  void updateRoute(Actor actor, String id, Row fields) {
    actor.require(Perm.routesManage);
    ctx.guardWrite();
    const allowed = {
      'name', 'zone_id', 'area_id', 'salesman_id', 'vehicle_id', 'visit_days', 'daily_sales_target',
      'monthly_sales_target', 'monthly_recovery_target', 'active'
    };
    final f = {for (final e in fields.entries) if (allowed.contains(e.key)) e.key: e.value};
    db.update('routes', {...f, 'rev': db.intOf('SELECT rev FROM routes WHERE id = ?', [id]) + 1}, 'id = ?', [id]);
  }

  /// Sets the manual visit order of customers on a route.
  void setVisitSequence(Actor actor, String routeId, List<String> customerIdsInOrder) {
    actor.require(Perm.routesManage);
    ctx.guardWrite();
    db.tx(() {
      // Shops taken off the list leave the route.
      final keep = customerIdsInOrder.toSet();
      for (final r in db.query('SELECT id FROM customers WHERE route_id = ?', [routeId])) {
        if (!keep.contains(r['id'])) {
          db.exec('UPDATE customers SET route_id = NULL, visit_seq = 0, rev = rev + 1 WHERE id = ?', [r['id']]);
        }
      }
      for (var i = 0; i < customerIdsInOrder.length; i++) {
        db.exec('UPDATE customers SET route_id = ?, visit_seq = ?, rev = rev + 1 WHERE id = ?',
            [routeId, i + 1, customerIdsInOrder[i]]);
      }
    });
  }

  List<Row> routes() => db.query('SELECT * FROM routes WHERE active = 1 ORDER BY name');

  /// Routes due on [date] by their visit days (daily plan). Weekly plan is
  /// this for each day of the week.
  List<Row> plannedFor(String date) {
    final wd = DateTime.parse(date).weekday.toString();
    return routes().where((r) {
      final d = (r['visit_days'] as String);
      return d.isEmpty || d.split(',').contains(wd);
    }).toList();
  }

  Map<int, List<Row>> weeklyPlan() => {
        for (var wd = 1; wd <= 7; wd++)
          wd: routes().where((r) {
            final d = r['visit_days'] as String;
            return d.isEmpty || d.split(',').contains('$wd');
          }).toList()
      };

  List<Row> routeCustomers(String routeId) =>
      db.query('SELECT * FROM customers WHERE route_id = ? AND archived = 0 ORDER BY visit_seq, name', [routeId]);
}
