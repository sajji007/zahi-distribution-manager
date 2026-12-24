import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../inventory/products.dart';
import '../inventory/stock.dart';
import '../security/permissions.dart';
import '../util/common.dart';

class PurchaseLineInput {
  final String productId;
  final String unitId;
  final int qty; // in unit
  final int price; // per unit
  final int discount; // line discount amount
  final int freeQty; // free units of the same unit (scheme)
  final String? batchNo;
  final String? mfgDate;
  final String? expiryDate;
  final String? poLineId;
  PurchaseLineInput({required this.productId, required this.unitId, required this.qty, required this.price,
      this.discount = 0, this.freeQty = 0, this.batchNo, this.mfgDate, this.expiryDate, this.poLineId});
}

class PurchaseService {
  final Ctx ctx;
  final Ledger ledger;
  final ProductService products;
  final StockService stock;
  PurchaseService(this.ctx, this.ledger, this.products, this.stock);
  ZdmDatabase get db => ctx.db;

  String createPO(Actor actor, {required String supplierId, required List<PurchaseLineInput> lines,
      String? expectedDate, String? notes}) {
    actor.require(Perm.purchasesManage);
    ctx.guardWrite();
    require(lines.isNotEmpty, 'no_lines', 'Add at least one product');
    return db.tx(() {
      final id = Ids.newId();
      var total = 0;
      db.insert('purchase_orders', {
        'id': id, 'po_no': ctx.docNo('po', 'PO-'), 'supplier_id': supplierId, 'date': ctx.today(),
        'expected_date': expectedDate, 'notes': notes, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      for (final l in lines) {
        final base = products.toBase(l.productId, l.unitId, l.qty);
        total += l.qty * l.price;
        db.insert('purchase_order_lines', {
          'id': Ids.newId(), 'po_id': id, 'product_id': l.productId, 'unit_id': l.unitId, 'qty': l.qty,
          'base_qty': base, 'price': l.price,
        });
      }
      db.exec('UPDATE purchase_orders SET total = ? WHERE id = ?', [total, id]);
      ctx.audit(actor, 'po.create', entity: 'purchase_order', entityId: id);
      return id;
    });
  }

  /// Purchase orders for everything at or below its minimum stock, one
  /// per supplier, filled up to the maximum (or twice the minimum).
  /// Products with no supplier are returned so the owner can add one.
  ({List<String> orders, List<String> noSupplier}) reorderLowStock(Actor actor) {
    actor.require(Perm.purchasesManage);
    final bySupplier = <String, List<PurchaseLineInput>>{};
    final noSupplier = <String>[];
    for (final r in stock.lowStock()) {
      final p = products.get(r['id'] as String);
      final max = (r['max_stock'] as int) > 0 ? r['max_stock'] as int : (r['min_stock'] as int) * 2;
      final need = max - (r['qty'] as int);
      if (need <= 0) continue;
      final sup = p['supplier_id'] as String?;
      if (sup == null) {
        noSupplier.add(p['name'] as String);
        continue;
      }
      // Already on an open order: skip it.
      if (db.one("SELECT 1 FROM purchase_order_lines l JOIN purchase_orders o ON o.id = l.po_id "
          "WHERE l.product_id = ? AND o.status IN ('open','partial')", [p['id']]) != null) {
        continue;
      }
      final unit = products.baseUnit(p['id'] as String)['id'] as String;
      bySupplier.putIfAbsent(sup, () => []).add(
          PurchaseLineInput(productId: p['id'] as String, unitId: unit, qty: need, price: p['purchase_price'] as int));
    }
    final ids = [
      for (final e in bySupplier.entries)
        createPO(actor, supplierId: e.key, lines: e.value, notes: 'Made for low stock'),
    ];
    return (orders: ids, noSupplier: noSupplier);
  }

  /// What is owed to each supplier and when it is due (oldest unpaid
  /// purchase + the supplier's payment days). Soonest first.
  List<Row> supplierDues(Actor actor) {
    actor.require(Perm.purchasesManage);
    final today = DateTime.parse(ctx.today());
    final out = <Row>[];
    for (final s in db.query('SELECT id, name, phone, payment_terms_days FROM suppliers ORDER BY name')) {
      final bal = ledger.supplierBalance(s['id'] as String);
      if (bal <= 0) continue;
      // Oldest purchase still unpaid: walk purchases newest first.
      var left = bal;
      String? oldest;
      for (final p in db.query("SELECT date, total FROM purchases WHERE supplier_id = ? AND status = 'posted' ORDER BY date DESC", [s['id']])) {
        if (left <= 0) break;
        oldest = p['date'] as String;
        left -= p['total'] as int;
      }
      final from = oldest == null ? today : DateTime.parse(oldest);
      final due = from.add(Duration(days: s['payment_terms_days'] as int));
      out.add({'supplier': s['name'], 'phone': s['phone'], 'balance': bal, 'oldest_purchase': oldest ?? '-',
        'due_date': Clock.dateKey(due), 'days_left': due.difference(today).inDays});
    }
    out.sort((a, b) => (a['days_left'] as int).compareTo(b['days_left'] as int));
    return out;
  }

  void cancelPO(Actor actor, String poId) {
    actor.require(Perm.purchasesManage);
    db.exec("UPDATE purchase_orders SET status = 'cancelled' WHERE id = ? AND status IN ('open','partial')", [poId]);
    ctx.audit(actor, 'po.cancel', entity: 'purchase_order', entityId: poId);
  }

  /// Goods received + supplier invoice in one atomic posting.
  ///
  /// Landed costs (transport, other) are allocated to lines by line value
  /// and capitalised into inventory. Free stock enters at zero cost,
  /// lowering the average. Paid part is posted as a supplier payment.
  /// The same supplier invoice number cannot be entered twice.
  String post(Actor actor, {required String supplierId, required String supplierInvoiceNo, required String warehouseId,
      required List<PurchaseLineInput> lines, int invoiceDiscount = 0, int transport = 0, int otherCosts = 0,
      int tax = 0, int paid = 0, String paidMethod = 'cash', String? poId, String? notes, String? date, String? id, String? purchaseNo}) {
    actor.require(Perm.purchasesManage);
    ctx.guardWrite();
    require(supplierInvoiceNo.trim().isNotEmpty, 'invoice_no_required', 'Supplier invoice number required');
    require(lines.isNotEmpty, 'no_lines', 'Add at least one product');
    require(invoiceDiscount >= 0 && transport >= 0 && otherCosts >= 0 && tax >= 0 && paid >= 0, 'negative',
        'Amounts cannot be negative');
    final dup = db.one('SELECT purchase_no FROM purchases WHERE supplier_id = ? AND supplier_invoice_no = ?',
        [supplierId, supplierInvoiceNo.trim()]);
    if (dup != null) {
      throw ValidationError('duplicate_purchase', 'Supplier invoice already entered as ${dup['purchase_no']}');
    }
    require(stock.location(warehouseId)['type'] == 'warehouse', 'not_warehouse', 'Goods must be received into a warehouse');
    final d = date ?? ctx.today();
    return db.tx(() {
      final pid = id ?? Ids.newId();
      final lineNet = <int>[];
      for (final l in lines) {
        require(l.qty > 0 && l.price >= 0 && l.discount >= 0 && l.freeQty >= 0, 'bad_line', 'Invalid line');
        final gross = l.qty * l.price;
        require(l.discount <= gross, 'discount_too_big', 'Discount more than line value');
        lineNet.add(gross - l.discount);
      }
      final subtotal = lineNet.fold<int>(0, (a, b) => a + b);
      require(invoiceDiscount <= subtotal, 'discount_too_big', 'Discount more than invoice value');
      final discAlloc = Money.allocate(invoiceDiscount, lineNet);
      final landed = transport + otherCosts;
      final netAfterDisc = [for (var i = 0; i < lines.length; i++) lineNet[i] - discAlloc[i]];
      final landedAlloc = Money.allocate(landed, netAfterDisc);
      final total = subtotal - invoiceDiscount + transport + otherCosts + tax;
      require(paid <= total, 'overpaid', 'Paid amount more than invoice total');
      var invValue = 0;
      db.insert('purchases', {
        'id': pid, 'purchase_no': purchaseNo ?? ctx.docNo('purchase', 'P-'), 'supplier_id': supplierId,
        'supplier_invoice_no': supplierInvoiceNo.trim(), 'date': d, 'warehouse_id': warehouseId, 'po_id': poId,
        'subtotal': subtotal, 'discount': invoiceDiscount, 'transport': transport, 'other_costs': otherCosts,
        'tax': tax, 'total': total, 'paid': paid, 'notes': notes, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final base = products.toBase(l.productId, l.unitId, l.qty);
        final freeBase = products.toBase(l.productId, l.unitId, l.freeQty);
        final value = netAfterDisc[i] + landedAlloc[i];
        invValue += value;
        final p = products.get(l.productId);
        var batchId = '';
        if (p['track_batch'] == 1) {
          require(l.batchNo != null && l.batchNo!.isNotEmpty, 'batch_required', 'Batch number required for ${p['name']}');
          if (p['track_expiry'] == 1) {
            require(l.expiryDate != null, 'expiry_required', 'Expiry date required for ${p['name']}');
          }
          batchId = products.batch(l.productId, l.batchNo!, mfgDate: l.mfgDate, expiryDate: l.expiryDate);
        }
        stock.receive(txnId: pid, txnType: 'purchase', productId: l.productId, locationId: warehouseId,
            qty: base + freeBase, value: value, batchId: batchId, by: actor.userId, date: d);
        db.insert('purchase_lines', {
          'id': Ids.newId(), 'purchase_id': pid, 'product_id': l.productId, 'unit_id': l.unitId, 'qty': l.qty,
          'base_qty': base, 'free_base_qty': freeBase, 'price': l.price, 'discount': l.discount + discAlloc[i],
          'landed_alloc': landedAlloc[i], 'inventory_value': value, 'batch_id': batchId,
        });
        if (l.poLineId != null) {
          db.exec('UPDATE purchase_order_lines SET received_base_qty = received_base_qty + ? WHERE id = ?', [base, l.poLineId]);
        }
      }
      final jl = <JLine>[
        JLine.dr(Acc.inventory, invValue),
        if (tax > 0) JLine.dr(Acc.taxPayable, tax),
        JLine.cr(Acc.payable, total, partyType: 'supplier', partyId: supplierId),
      ];
      final jid = ledger.post(date: d, sourceType: 'purchase', sourceId: pid, sourceKey: 'purchase:$pid',
          memo: 'Purchase invoice $supplierInvoiceNo', createdBy: actor.userId, lines: jl);
      db.exec('UPDATE purchases SET journal_id = ? WHERE id = ?', [jid, pid]);
      if (paid > 0) {
        final acct = ledger.accountForMethod(paidMethod);
        final payId = Ids.newId();
        final pj = ledger.post(date: d, sourceType: 'supplier_payment', sourceId: payId, sourceKey: 'supplier_payment:$payId',
            memo: 'Paid with purchase $supplierInvoiceNo', createdBy: actor.userId, lines: [
          JLine.dr(Acc.payable, paid, partyType: 'supplier', partyId: supplierId),
          JLine.cr(acct, paid),
        ]);
        db.insert('supplier_payments', {
          'id': payId, 'payment_no': ctx.docNo('spay', 'SP-'), 'supplier_id': supplierId, 'date': d, 'amount': paid,
          'method': paidMethod, 'account_id': acct, 'purchase_id': pid, 'journal_id': pj, 'created_by': actor.userId,
          'created_at': ctx.now(),
        });
      }
      if (poId != null) _refreshPoStatus(poId);
      ctx.audit(actor, 'purchase.post', entity: 'purchase', entityId: pid,
          details: {'supplier_invoice': supplierInvoiceNo, 'total': total});
      return pid;
    });
  }

  Row purchase(String id) {
    final r = db.one('SELECT p.*, s.name supplier, l.name warehouse, u.display_name by_name FROM purchases p '
        'JOIN suppliers s ON s.id = p.supplier_id LEFT JOIN locations l ON l.id = p.warehouse_id '
        'LEFT JOIN users u ON u.id = p.created_by WHERE p.id = ?', [id]);
    if (r == null) throw ValidationError('purchase_missing', 'Purchase bill not found');
    return r;
  }

  /// Payments made with this bill that are still active.
  List<Row> billPayments(String purchaseId) => db.query(
      'SELECT p.* FROM supplier_payments p JOIN journal_entries e ON e.id = p.journal_id '
      'WHERE p.purchase_id = ? AND e.reversed_by IS NULL', [purchaseId]);

  /// Deletes a purchase bill entered by mistake: stock, the supplier's khata
  /// and money paid with it go back. The record stays as cancelled. Refused
  /// when its goods are no longer in the warehouse.
  void cancelPurchase(Actor actor, String purchaseId, String reason) {
    final p = _checkChange(actor, purchaseId, reason);
    db.tx(() => _replace(actor, p, reason, null));
    ctx.audit(actor, 'purchase.cancel', entity: 'purchase', entityId: purchaseId,
        details: {'no': p['purchase_no'], 'total': p['total'], 'reason': reason});
  }

  /// Corrects a purchase bill (rate, quantity, items, supplier, paid ...).
  /// The new bill keeps the number and date; the old one stays as cancelled.
  /// Goods already sold are fine as long as the new quantity covers them:
  /// their cost is corrected in cost of goods sold. Returns the new id.
  String editPurchase(Actor actor, String purchaseId, {required String reason, required String supplierId,
      required String supplierInvoiceNo, required String warehouseId, required List<PurchaseLineInput> lines,
      int invoiceDiscount = 0, int transport = 0, int otherCosts = 0, int paid = 0, String paidMethod = 'cash'}) {
    final p = _checkChange(actor, purchaseId, reason);
    final id = db.tx(() => _replace(actor, p, reason, (no) {
          final poId = p['po_id'] as String?;
          final used = <String>{};
          return post(actor,
              supplierId: supplierId, supplierInvoiceNo: supplierInvoiceNo, warehouseId: warehouseId,
              lines: [
                for (final l in lines)
                  PurchaseLineInput(productId: l.productId, unitId: l.unitId, qty: l.qty, price: l.price, discount: l.discount,
                      freeQty: l.freeQty, batchNo: l.batchNo, mfgDate: l.mfgDate, expiryDate: l.expiryDate,
                      poLineId: poId != null && used.add(l.productId) ? _poLine(poId, l.productId) : null),
              ],
              invoiceDiscount: invoiceDiscount, transport: transport, otherCosts: otherCosts, tax: p['tax'] as int, paid: paid,
              paidMethod: paidMethod, poId: poId, notes: p['notes'] as String?, date: p['date'] as String, purchaseNo: no);
        }))!;
    ctx.audit(actor, 'purchase.edit', entity: 'purchase', entityId: id,
        details: {'no': p['purchase_no'], 'old_total': p['total'], 'replaces': purchaseId, 'reason': reason});
    return id;
  }

  Row _checkChange(Actor actor, String purchaseId, String reason) {
    actor.require(Perm.purchasesManage);
    actor.require(Perm.accountingReverse);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Write a reason (3+ letters)');
    final p = purchase(purchaseId);
    require(p['status'] == 'posted', 'purchase_cancelled', 'This purchase bill is already cancelled');
    require(db.one('SELECT 1 FROM purchase_returns WHERE purchase_id = ?1 UNION ALL '
            'SELECT 1 FROM purchase_lines WHERE purchase_id = ?1 AND returned_base_qty > 0', [purchaseId]) == null,
        'has_returns', 'Goods of this bill were returned to the supplier, so it cannot be changed');
    require(!ledger.beforeProfitStart(p['date'] as String, p['created_at'] as String?) &&
        (p['created_at'] as String).compareTo(db.setting('fresh_at') ?? '') >= 0, 'before_fresh_start',
        'This bill is from before the fresh start and cannot be changed');
    return p;
  }

  String? _poLine(String poId, String productId) =>
      db.one('SELECT id FROM purchase_order_lines WHERE po_id = ? AND product_id = ?', [poId, productId])?['id'] as String?;

  /// Takes bill [p] out and, when [repost] is given, puts the corrected one
  /// in its place, then sets stock cost to what it would have been.
  String? _replace(Actor actor, Row p, String reason, String Function(String no)? repost) {
    final old = p['id'] as String, no = p['purchase_no'] as String, today = ctx.today();
    List<Row> goods(String id) => db.query(
        "SELECT product_id, batch_id, to_location_id loc, SUM(qty) qty, SUM(value) value FROM stock_movements "
        "WHERE txn_id = ? AND txn_type = 'purchase' GROUP BY product_id, batch_id, to_location_id", [id]);
    final oldGoods = goods(old);
    final before = {for (final g in oldGoods) g['product_id'] as String: (stock.cost(g['product_id'] as String), stock.replayCost(g['product_id'] as String))};
    // Pool of products that only the corrected bill has.
    final all = db.query('SELECT product_id, qty, value FROM product_costs');
    final onHand = {for (final g in oldGoods) (g['product_id'], g['batch_id'], g['loc']): stock.onHand(g['product_id'] as String, g['loc'] as String, batchId: g['batch_id'] as String)};

    ledger.reverse(p['journal_id'] as String, date: repost == null ? today : p['date'] as String, reason: reason, createdBy: actor.userId);
    for (final pay in billPayments(old)) {
      ledger.reverse(pay['journal_id'] as String, date: repost == null ? today : pay['date'] as String, reason: reason, createdBy: actor.userId);
    }
    stock.undoPurchase(old, by: actor.userId, reason: reason);
    final poId = p['po_id'] as String?;
    if (poId != null) {
      final used = <String>{};
      for (final l in lines(old)) {
        final pl = used.add(l['product_id'] as String) ? _poLine(poId, l['product_id'] as String) : null;
        if (pl != null) {
          db.exec('UPDATE purchase_order_lines SET received_base_qty = MAX(received_base_qty - ?, 0) WHERE id = ?', [l['base_qty'], pl]);
        }
      }
      _refreshPoStatus(poId);
    }
    // The supplier's bill number (and ours, on an edit) is free again.
    final n = db.intOf("SELECT COUNT(*) FROM purchases WHERE purchase_no LIKE ? || '-C%'", [no]) + 1;
    final oldNo = repost == null ? no : '$no-C$n';
    db.exec("UPDATE purchases SET status = 'cancelled', paid = 0, purchase_no = ?, supplier_invoice_no = ? WHERE id = ?",
        [oldNo, '${p['supplier_invoice_no']} (cancelled $oldNo)', old]);

    final newId = repost?.call(no);
    final newGoods = newId == null ? const <Row>[] : goods(newId);
    if (newId != null) {
      // In the old bill's place in time, so later costs are worked out right.
      db.exec('UPDATE purchases SET created_at = ? WHERE id = ?', [p['created_at'], newId]);
      db.exec('UPDATE stock_movements SET created_at = ? WHERE txn_id = ?', [p['created_at'], newId]);
    }
    for (final e in onHand.entries) {
      final (pid, batch, loc) = e.key;
      final now = stock.onHand(pid as String, loc as String, batchId: batch as String);
      if (now < 0 && now < e.value) {
        throw ValidationError('goods_gone', '${products.get(pid)['name']}: only ${products.describeQty(pid, e.value < 0 ? 0 : e.value)} of this '
            "bill's goods are left here (the rest is sold or moved). ${repost == null ? 'Edit the bill or return the goods instead.' : 'The new quantity is too small.'}");
      }
    }
    int sum(List<Row> g, String pid, String k) => g.where((r) => r['product_id'] == pid).fold(0, (a, r) => a + (r[k] as int));
    var adjust = 0;
    for (final pid in {for (final g in [...oldGoods, ...newGoods]) g['product_id'] as String}) {
      final now = stock.replayCost(pid);
      final v0 = sum(oldGoods, pid, 'value'), v1 = sum(newGoods, pid, 'value');
      final b = before[pid];
      final int q, was, delta;
      if (b != null) {
        q = b.$1.qty - sum(oldGoods, pid, 'qty') + sum(newGoods, pid, 'qty');
        was = b.$1.value;
        delta = now.value - b.$2.value;
      } else {
        final r = all.where((r) => r['product_id'] == pid).firstOrNull;
        was = r?['value'] as int? ?? 0;
        q = (r?['qty'] as int? ?? 0) + sum(newGoods, pid, 'qty');
        delta = v1;
      }
      final v = q == 0 ? 0 : q > 0 && was + delta < 0 ? 0 : was + delta;
      stock.setCost(pid, qty: q, value: v, lastMilli: q > 0 ? Money.mulDiv(v, 1000, q) : now.lastMilli);
      adjust += (v - was) - (v1 - v0);
    }
    if (adjust != 0) {
      ledger.post(date: today, sourceType: 'purchase_fix', sourceId: old, sourceKey: 'purchase_fix:$old',
          memo: 'Cost of goods already sold, corrected with purchase $no', createdBy: actor.userId,
          lines: adjust > 0
              ? [JLine.dr(Acc.inventory, adjust), JLine.cr(Acc.cogs, adjust)]
              : [JLine.dr(Acc.cogs, -adjust), JLine.cr(Acc.inventory, -adjust)]);
    }
    return newId;
  }

  void _refreshPoStatus(String poId) {
    if (db.one("SELECT 1 FROM purchase_orders WHERE id = ? AND status = 'cancelled'", [poId]) != null) return;
    final r = db.one('SELECT SUM(base_qty) o, SUM(received_base_qty) r FROM purchase_order_lines WHERE po_id = ?', [poId])!;
    final o = (r['o'] as int?) ?? 0, rec = (r['r'] as int?) ?? 0;
    final status = rec == 0 ? 'open' : rec >= o ? 'received' : 'partial';
    db.exec('UPDATE purchase_orders SET status = ? WHERE id = ?', [status, poId]);
  }

  /// Return goods to the supplier. Stock leaves at current average cost;
  /// the supplier is debited with the agreed return amount; any difference
  /// goes to purchase price variance. Settlement: credit_note (reduces
  /// payable) or cash (supplier refunds us).
  String returnToSupplier(Actor actor, {required String supplierId, required String locationId,
      required List<({String productId, int baseQty, int amount, String? purchaseLineId, String? batchId})> lines,
      required String reason, String settlement = 'credit_note', String refundMethod = 'cash', String? purchaseId}) {
    actor.require(Perm.purchasesManage);
    ctx.guardWrite();
    require(reason.trim().isNotEmpty, 'reason_required', 'Return reason required');
    require(['credit_note', 'cash'].contains(settlement), 'bad_settlement', 'Invalid settlement');
    return db.tx(() {
      final id = Ids.newId();
      var total = 0, cost = 0;
      for (final l in lines) {
        if (l.purchaseLineId != null) {
          final pl = db.one('SELECT * FROM purchase_lines WHERE id = ?', [l.purchaseLineId])!;
          final left = (pl['base_qty'] as int) + (pl['free_base_qty'] as int) - (pl['returned_base_qty'] as int);
          require(l.baseQty <= left, 'return_exceeds', 'Return is more than purchased quantity');
          db.exec('UPDATE purchase_lines SET returned_base_qty = returned_base_qty + ? WHERE id = ?', [l.baseQty, l.purchaseLineId]);
        }
        final r = stock.issue(txnId: id, txnType: 'purchase_return', productId: l.productId, locationId: locationId,
            qty: l.baseQty, batchId: l.batchId, by: actor.userId, skipExpired: false);
        db.insert('purchase_return_lines', {
          'id': Ids.newId(), 'return_id': id, 'purchase_line_id': l.purchaseLineId, 'product_id': l.productId,
          'base_qty': l.baseQty, 'amount': l.amount, 'cost': r.cost, 'batch_id': l.batchId ?? '',
        });
        total += l.amount;
        cost += r.cost;
      }
      final variance = total - cost;
      final debitAcct = settlement == 'cash' ? ledger.accountForMethod(refundMethod) : ledger.id(Acc.payable);
      final jid = ledger.post(date: ctx.today(), sourceType: 'purchase_return', sourceId: id, sourceKey: 'purchase_return:$id',
          memo: 'Return to supplier: $reason', createdBy: actor.userId, lines: [
        settlement == 'cash'
            ? JLine.dr(debitAcct, total)
            : JLine.dr(Acc.payable, total, partyType: 'supplier', partyId: supplierId),
        JLine.cr(Acc.inventory, cost),
        if (variance > 0) JLine.cr(Acc.purchaseVariance, variance),
        if (variance < 0) JLine.dr(Acc.purchaseVariance, -variance),
      ]);
      db.insert('purchase_returns', {
        'id': id, 'return_no': ctx.docNo('preturn', 'PR-'), 'purchase_id': purchaseId, 'supplier_id': supplierId,
        'date': ctx.today(), 'location_id': locationId, 'total': total, 'reason': reason, 'settlement': settlement,
        'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'purchase.return', entity: 'purchase_return', entityId: id, details: {'total': total});
      return id;
    });
  }

  /// Purchase bills, newest first; cancelled ones only when asked for.
  List<Row> purchases({String? from, String? to, String? supplierId, bool withCancelled = false}) => db.query(
      'SELECT p.*, s.name supplier FROM purchases p JOIN suppliers s ON s.id = p.supplier_id WHERE 1=1 '
      "${withCancelled ? '' : "AND p.status = 'posted' "}"
      '${from == null ? '' : 'AND p.date >= ? '}${to == null ? '' : 'AND p.date <= ? '}'
      '${supplierId == null ? '' : 'AND p.supplier_id = ? '}ORDER BY p.date DESC, p.purchase_no DESC',
      [?from, ?to, ?supplierId]);

  List<Row> lines(String purchaseId) => db.query(
      'SELECT l.*, p.name product, u.name unit, b.batch_no, b.expiry_date FROM purchase_lines l JOIN products p ON p.id = l.product_id '
      'JOIN product_units u ON u.id = l.unit_id LEFT JOIN batches b ON b.id = l.batch_id WHERE l.purchase_id = ? ORDER BY l.rowid',
      [purchaseId]);
}
