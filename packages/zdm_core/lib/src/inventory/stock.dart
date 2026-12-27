import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Portion of an issue taken from one batch.
class BatchTake {
  final String batchId;
  final int qty;
  BatchTake(this.batchId, this.qty);
  Map<String, Object> toJson() => {'b': batchId, 'q': qty};
}

/// Inventory engine.
///
/// Costing method: perpetual WEIGHTED AVERAGE COST, company-wide per product.
/// Receipts add quantity and value; every issue is costed at
/// value × qty / onHandQty (integer, rounded half away from zero), and when
/// the last unit leaves, the remaining value leaves with it, so no rounding
/// residue is ever left in stock. Transfers between locations (warehouse,
/// vehicle, damaged) do not change cost.
class StockService {
  final Ctx ctx;
  final Ledger ledger;
  StockService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  /// 1.4.11: stock and sales that went in with no purchase rate (cost 0)
  /// get the product's purchase rate now on file. What it would change:
  /// products, stock value added, sold lines and cost added to old sales.
  Map<String, int> zeroCostCheck() {
    var products = 0, stockValue = 0, lines = 0, salesCost = 0;
    for (final p in db.query('SELECT id, purchase_price FROM products WHERE purchase_price > 0')) {
      final rate = p['purchase_price'] as int;
      final pool = db.one('SELECT qty, value FROM product_costs WHERE product_id = ?', [p['id']]);
      final sv = pool != null && (pool['qty'] as int) > 0 && (pool['value'] as int) == 0 ? (pool['qty'] as int) * rate : 0;
      final sold = db.one("SELECT COUNT(*) n, COALESCE(SUM(l.base_qty),0) q FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
          "WHERE l.product_id = ? AND l.cogs = 0 AND l.base_qty > 0 AND i.status = 'posted'", [p['id']])!;
      if (sv > 0 || (sold['n'] as int) > 0) products++;
      stockValue += sv;
      lines += sold['n'] as int;
      salesCost += (sold['q'] as int) * rate;
    }
    return {'products': products, 'stock_value': stockValue, 'lines': lines, 'sales_cost': salesCost};
  }

  /// Applies [zeroCostCheck]: remaining stock with no cost gets the purchase
  /// rate (stock value goes up), and old sold lines with no cost get it as
  /// their cost (their profit goes down to the true figure, in the month of
  /// the sale). The other side is "opening balance", as that stock came in
  /// without a cost. Owner/Admin only; take a backup first. Safe to run again:
  /// only lines and stock still at cost 0 are touched.
  Map<String, int> fixZeroCost(Actor actor) {
    actor.require(Perm.setup);
    ctx.guardWrite();
    final r = zeroCostCheck();
    db.tx(() {
      final now = ctx.now();
      var stockTotal = 0;
      final byDate = <String, int>{};
      for (final p in db.query('SELECT id, purchase_price FROM products WHERE purchase_price > 0')) {
        final rate = p['purchase_price'] as int;
        final pool = db.one('SELECT qty, value FROM product_costs WHERE product_id = ?', [p['id']]);
        if (pool != null && (pool['qty'] as int) > 0 && (pool['value'] as int) == 0) {
          final v = (pool['qty'] as int) * rate;
          db.exec('UPDATE product_costs SET value = ? WHERE product_id = ?', [v, p['id']]);
          stockTotal += v;
        }
        for (final l in db.query("SELECT l.id, l.base_qty, i.date FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
            "WHERE l.product_id = ? AND l.cogs = 0 AND l.base_qty > 0 AND i.status = 'posted'", [p['id']])) {
          final c = (l['base_qty'] as int) * rate;
          db.exec('UPDATE invoice_lines SET cogs = ? WHERE id = ?', [c, l['id']]);
          byDate[l['date'] as String] = (byDate[l['date']] ?? 0) + c;
        }
      }
      if (stockTotal > 0) {
        ledger.post(date: ctx.today(), sourceType: 'cost_fix', sourceKey: 'cost_fix_stock:$now', memo: 'Stock cost from purchase rates',
            createdBy: actor.userId, lines: [JLine.dr(Acc.inventory, stockTotal), JLine.cr(Acc.openingEquity, stockTotal)]);
      }
      for (final e in byDate.entries) {
        ledger.post(date: e.key, sourceType: 'cost_fix', sourceKey: 'cost_fix_sales:${e.key}:$now', memo: 'Cost of old sales from purchase rates',
            createdBy: actor.userId, lines: [JLine.dr(Acc.cogs, e.value), JLine.cr(Acc.openingEquity, e.value)]);
      }
      ctx.audit(actor, 'cost.fix', details: r);
    });
    return r;
  }

  /// 1.4.11 (his ask): profit counts only from now. Every sale made so far
  /// gets its cost set equal to its sale amount, so its profit is 0 (ledger
  /// adjusted in the month of each sale, against opening balance), and stock
  /// still at cost 0 gets the product's purchase rate, so new sales show true
  /// profit. Owner/Admin only; take a backup first. Returns what changed.
  Map<String, int> startProfitFromNow(Actor actor) {
    actor.require(Perm.setup);
    ctx.guardWrite();
    final out = {'lines': 0, 'profit_removed': 0, 'stock_value': 0};
    db.tx(() {
      final now = ctx.now();
      final byDate = <String, int>{};
      for (final l in db.query("SELECT l.id, l.line_total, l.cogs, l.free_cost, i.date FROM invoice_lines l "
          "JOIN invoices i ON i.id = l.invoice_id WHERE i.status = 'posted'")) {
        final target = (l['line_total'] as int) - (l['free_cost'] as int);
        final newCogs = target < 0 ? 0 : target;
        final diff = newCogs - (l['cogs'] as int);
        if (diff == 0) continue;
        db.exec('UPDATE invoice_lines SET cogs = ? WHERE id = ?', [newCogs, l['id']]);
        byDate[l['date'] as String] = (byDate[l['date']] ?? 0) + diff;
        out['lines'] = out['lines']! + 1;
        out['profit_removed'] = out['profit_removed']! + diff;
      }
      for (final e in byDate.entries) {
        if (e.value == 0) continue;
        final lines = e.value > 0
            ? [JLine.dr(Acc.cogs, e.value), JLine.cr(Acc.openingEquity, e.value)]
            : [JLine.dr(Acc.openingEquity, -e.value), JLine.cr(Acc.cogs, -e.value)];
        ledger.post(date: e.key, sourceType: 'profit_start', sourceKey: 'profit_start:${e.key}:$now',
            memo: 'Profit starts from ${ctx.today()}: old sales set to no profit', createdBy: actor.userId, lines: lines);
      }
      var stockTotal = 0;
      for (final p in db.query('SELECT id, purchase_price FROM products WHERE purchase_price > 0')) {
        final pool = db.one('SELECT qty, value FROM product_costs WHERE product_id = ?', [p['id']]);
        if (pool != null && (pool['qty'] as int) > 0 && (pool['value'] as int) == 0) {
          final v = (pool['qty'] as int) * (p['purchase_price'] as int);
          db.exec('UPDATE product_costs SET value = ? WHERE product_id = ?', [v, p['id']]);
          stockTotal += v;
        }
      }
      if (stockTotal > 0) {
        ledger.post(date: ctx.today(), sourceType: 'cost_fix', sourceKey: 'cost_fix_stock:$now', memo: 'Stock cost from purchase rates',
            createdBy: actor.userId, lines: [JLine.dr(Acc.inventory, stockTotal), JLine.cr(Acc.openingEquity, stockTotal)]);
      }
      out['stock_value'] = stockTotal;
      db.setSetting('profit_from', ctx.today());
      db.setSetting('profit_from_at', now);
      ctx.audit(actor, 'profit.start', details: out);
    });
    return out;
  }

  /// Fresh start with a choice of what goes to zero (his ask, 1.4.18).
  /// Products always stay. [customers] hides the customer list (the old
  /// bills keep their names). Unless [stock] is ticked
  /// the stock on hand stays with its cost, so its profit shows when it is
  /// sold; unless [udhaar] is ticked every shop still owes the same.
  /// [sales] clears sale totals, profit and expenses; old bills stay in the
  /// customer's khata. Back up first.
  Map<String, int> freshStart(Actor actor, {bool sales = true, bool supplier = true, bool cash = true, bool staff = true,
      bool stock = false, bool udhaar = false, bool customers = false}) {
    actor.require(Perm.licenseManage); // owner only
    ctx.guardWrite();
    require(sales || supplier || cash || staff || stock || udhaar, 'nothing_ticked', 'Tick at least one thing to clear');
    require(!customers || udhaar, 'udhaar_first', 'To clear the customer list, tick customer udhaar too');
    final out = <String, int>{'products': 0, 'stock_value': 0, 'days': 0, 'balances': 0};
    db.tx(() {
      final now = ctx.now(), today = ctx.today();
      if (!stock) {
        // Stock that came in with no purchase rate takes the rate on file now.
        for (final p in db.query('SELECT c.product_id id, c.qty, p.purchase_price rate FROM product_costs c '
            'JOIN products p ON p.id = c.product_id WHERE c.qty > 0 AND c.value = 0 AND p.purchase_price > 0')) {
          final rate = p['rate'] as int, q = p['qty'] as int;
          setCost(p['id'] as String, qty: q, value: q * rate, lastMilli: rate * 1000);
        }
      }
      _restartStock(now, today, actor.userId, keep: !stock);
      if (stock) {
        db.exec('UPDATE stock_balances SET qty = 0');
        // Cost pools empty; a sale before the next purchase uses the purchase rate.
        db.exec('UPDATE product_costs SET qty = 0, value = 0, '
            'last_unit_cost_milli = COALESCE((SELECT purchase_price * 1000 FROM products p WHERE p.id = product_costs.product_id), 0)');
      }
      out['products'] = db.intOf('SELECT COUNT(*) FROM product_costs WHERE qty > 0');
      out['stock_value'] = inventoryValue();
      // The books show the same stock value.
      final diff = inventoryValue() - ledger.balance(Acc.inventory);
      if (diff != 0) {
        ledger.post(date: today, sourceType: 'stock_reset', sourceKey: 'stock_reset:$now', memo: 'Stock value at the fresh start',
            createdBy: actor.userId,
            lines: diff > 0
                ? [JLine.dr(Acc.inventory, diff), JLine.cr(Acc.openingEquity, diff)]
                : [JLine.dr(Acc.openingEquity, -diff), JLine.cr(Acc.inventory, -diff)]);
      }
      out['balances'] = ledger.clearBalances({
        if (supplier) 'supplier', if (cash) 'cash', if (staff) 'staff', if (udhaar) 'udhaar',
      }, date: today, at: now, createdBy: actor.userId);
      if (sales) {
        out['days'] = ledger.closeProfitUpTo(today, createdBy: actor.userId, key: now);
        db.setSetting('profit_from', today);
        db.setSetting('profit_from_at', now);
        db.setSetting('sales_from_at', now);
      }
      if (supplier) db.setSetting('supplier_from_at', now);
      if (udhaar) db.setSetting('udhaar_from_at', now);
      if (customers) db.exec('UPDATE customers SET archived = 1, rev = rev + 1 WHERE archived = 0');
      db.setSetting('fresh_at', now);
      ctx.audit(actor, 'fresh_start.choose', details: {
        ...out, 'cleared': [if (sales) 'sales', if (supplier) 'supplier', if (cash) 'cash', if (staff) 'staff', if (stock) 'stock', if (udhaar) 'udhaar', if (customers) 'customers'],
      });
    });
    return out;
  }

  /// Writes the stock on hand as taken out and, with [keep], put back at its
  /// cost, so the cost history starts here.
  void _restartStock(String now, String today, String by, {required bool keep}) {
    void move(Row b, String type, bool into, int value) => db.insert('stock_movements', {
          'id': Ids.newId(), 'txn_id': 'stock_reset:$now', 'txn_type': type, 'date': today,
          'product_id': b['product_id'], 'batch_id': b['batch_id'],
          'from_location_id': into ? null : b['location_id'], 'to_location_id': into ? b['location_id'] : null,
          'qty': (b['qty'] as int).abs(), 'value': value, 'reason': keep ? 'Stock kept with its cost (fresh start)' : 'Stock set to 0 (fresh start)',
          'created_by': by, 'created_at': now,
        });
    final byProduct = <String, List<Row>>{};
    for (final b in db.query('SELECT * FROM stock_balances WHERE qty <> 0 ORDER BY qty DESC')) {
      byProduct.putIfAbsent(b['product_id'] as String, () => []).add(b);
    }
    for (final e in byProduct.entries) {
      final pool = cost(e.key);
      for (final b in e.value) {
        move(b, 'stock_reset', (b['qty'] as int) < 0, 0);
      }
      if (!keep) continue;
      for (final b in e.value) {
        final q = b['qty'] as int;
        move(b, 'stock_kept', q > 0, pool.qty > 0 ? Money.mulDiv(pool.value, q.abs(), pool.qty) : 0);
      }
    }
  }

  /// Set by the core: mirrors stock movements of container-linked products
  /// (e.g. filled 19L bottles) into the container ledger as `full`
  /// containers. Arguments: txnId, txnType, containerTypeId, fromLocation,
  /// toLocation (null = outside the business), qty.
  void Function(String txnId, String txnType, String typeId, String? from, String? to, int qty)? containerHook;

  /// Movement types whose container side is recorded explicitly by the
  /// calling service (sales exchange, returns, production, cancellation).
  static const _explicitContainerTypes = {
    'sale', 'free_goods', 'replacement', 'sales_return', 'production', 'invoice_cancel',
  };

  void _mirror(String txnId, String txnType, String productId, String? from, String? to, int qty) {
    if (containerHook == null || _explicitContainerTypes.contains(txnType)) return;
    final ct = db.scalar<String>('SELECT container_type_id FROM products WHERE id = ?', [productId]);
    if (ct != null) containerHook!(txnId, txnType, ct, from, to, qty);
  }

  // ---------- locations ----------
  String createWarehouse(Actor actor, String name, {String? address, String? id}) {
    actor.require(Perm.stockManage);
    ctx.guardWrite();
    require(name.trim().isNotEmpty, 'name_required', 'Warehouse name required');
    final lid = id ?? Ids.newId();
    db.insert('locations', {
      'id': lid, 'type': 'warehouse', 'name': name.trim(), 'address': address, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'warehouse.create', entity: 'location', entityId: lid);
    return lid;
  }

  /// Special system locations (damaged / expired stock bins).
  String systemLocation(String type) {
    final r = db.one('SELECT id FROM locations WHERE type = ? ORDER BY created_at LIMIT 1', [type]);
    if (r != null) return r['id'] as String;
    final id = Ids.newId();
    db.insert('locations', {
      'id': id, 'type': type, 'name': type == 'damaged' ? 'Damaged Stock' : 'Expired Stock',
      'created_at': ctx.now(),
    });
    return id;
  }

  List<Row> warehouses() => db.query("SELECT * FROM locations WHERE type = 'warehouse' AND active = 1 ORDER BY name");

  Row location(String id) {
    final r = db.one('SELECT * FROM locations WHERE id = ?', [id]);
    if (r == null) throw ValidationError('location_missing', 'Location not found');
    return r;
  }

  // ---------- balances ----------
  int onHand(String productId, String locationId, {String? batchId}) => db.intOf(
      'SELECT COALESCE(SUM(qty),0) FROM stock_balances WHERE product_id = ? AND location_id = ?'
      '${batchId == null ? '' : ' AND batch_id = ?'}',
      [productId, locationId, ?batchId]);

  int reserved(String productId, String locationId) => db.intOf(
      "SELECT COALESCE(SUM(qty),0) FROM stock_reservations WHERE product_id = ? AND location_id = ? AND status = 'active'",
      [productId, locationId]);

  int available(String productId, String locationId) =>
      onHand(productId, locationId) - reserved(productId, locationId);

  int totalOnHand(String productId) =>
      db.intOf('SELECT COALESCE(SUM(qty),0) FROM stock_balances WHERE product_id = ?', [productId]);

  /// Inventory value per product from the cost pool.
  ({int qty, int value}) cost(String productId) {
    final r = db.one('SELECT qty, value FROM product_costs WHERE product_id = ?', [productId]);
    if (r == null) return (qty: 0, value: 0);
    return (qty: r['qty'] as int, value: r['value'] as int);
  }

  int inventoryValue() => db.intOf('SELECT COALESCE(SUM(value),0) FROM product_costs');

  /// Cost of issuing [qty] base units right now (does not change anything).
  int costOf(String productId, int qty) {
    final r = db.one('SELECT * FROM product_costs WHERE product_id = ?', [productId]);
    if (r == null || qty == 0) return 0;
    final q = r['qty'] as int, v = r['value'] as int;
    if (q > 0 && qty >= q) {
      // Last units take all remaining value; beyond that use the average.
      return v + Money.mulDiv(r['last_unit_cost_milli'] as int, qty - q, 1000);
    }
    if (q > 0) return Money.mulDiv(v, qty, q);
    return Money.mulDiv(r['last_unit_cost_milli'] as int, qty, 1000);
  }

  void _addBalance(String productId, String locationId, String batchId, int delta) {
    db.exec(
        'INSERT INTO stock_balances(product_id, location_id, batch_id, qty) VALUES (?,?,?,?) '
        'ON CONFLICT(product_id, location_id, batch_id) DO UPDATE SET qty = qty + excluded.qty',
        [productId, locationId, batchId, delta]);
  }

  void _poolAdd(String productId, int qty, int value) {
    final r = db.one('SELECT * FROM product_costs WHERE product_id = ?', [productId]);
    if (r == null) {
      db.insert('product_costs', {'product_id': productId, 'qty': 0, 'value': 0, 'last_unit_cost_milli': 0});
    }
    final q = (r?['qty'] as int? ?? 0) + qty;
    final v = (r?['value'] as int? ?? 0) + value;
    final lastMilli = q > 0 ? Money.mulDiv(v, 1000, q) : (r?['last_unit_cost_milli'] as int? ?? 0);
    db.exec('UPDATE product_costs SET qty = ?, value = ?, last_unit_cost_milli = ? WHERE product_id = ?',
        [q, q == 0 ? 0 : v, lastMilli, productId]);
  }

  /// Picks batches to issue [qty] from [locationId]. FEFO (first expiry,
  /// first out) for expiry-tracked products; oldest batch first otherwise.
  /// Throws when stock is short unless [allowNegative].
  List<BatchTake> pick(String productId, String locationId, int qty,
      {String? batchId, bool allowNegative = false, bool skipExpired = true, bool respectReservations = false}) {
    require(qty > 0, 'qty_positive', 'Quantity must be more than zero');
    if (batchId != null) {
      final have = onHand(productId, locationId, batchId: batchId);
      if (have < qty && !allowNegative) {
        throw ValidationError('insufficient_stock', 'Not enough stock in batch (have $have, need $qty)');
      }
      return [BatchTake(batchId, qty)];
    }
    final today = ctx.today();
    final rows = db.query(
        'SELECT s.batch_id, s.qty, b.expiry_date, b.created_at FROM stock_balances s '
        'LEFT JOIN batches b ON b.id = s.batch_id WHERE s.product_id = ? AND s.location_id = ? AND s.qty > 0 '
        "ORDER BY CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, b.expiry_date, b.created_at, s.batch_id",
        [productId, locationId]);
    var need = qty;
    final out = <BatchTake>[];
    var usable = 0;
    for (final r in rows) {
      final exp = r['expiry_date'] as String?;
      if (skipExpired && exp != null && exp.compareTo(today) < 0) continue;
      usable += r['qty'] as int;
    }
    if (respectReservations) usable -= reserved(productId, locationId);
    if (usable < qty && !allowNegative) {
      throw ValidationError('insufficient_stock',
          'Not enough stock for ${_pname(productId)} (available ${usable < 0 ? 0 : usable}, need $qty)');
    }
    for (final r in rows) {
      if (need == 0) break;
      final exp = r['expiry_date'] as String?;
      if (skipExpired && exp != null && exp.compareTo(today) < 0) continue;
      final take = need < (r['qty'] as int) ? need : r['qty'] as int;
      out.add(BatchTake(r['batch_id'] as String, take));
      need -= take;
    }
    if (need > 0) out.add(BatchTake('', need)); // only reachable with allowNegative
    return out;
  }

  String _pname(String productId) => db.scalar<String>('SELECT name FROM products WHERE id = ?', [productId]) ?? productId;

  void _movement(String txnId, String txnType, String productId, String batchId, String? from, String? to, int qty,
      int value, {String? reason, String? note, String? by, String? date}) {
    db.insert('stock_movements', {
      'id': Ids.newId(), 'txn_id': txnId, 'txn_type': txnType, 'date': date ?? ctx.today(),
      'product_id': productId, 'batch_id': batchId, 'from_location_id': from, 'to_location_id': to,
      'qty': qty, 'value': value, 'reason': reason, 'note': note, 'created_by': by, 'created_at': ctx.now(),
    });
  }

  /// Stock coming in with its cost (purchase, opening stock, production,
  /// return). Returns nothing; caller posts accounting.
  void receive({required String txnId, required String txnType, required String productId,
      required String locationId, required int qty, required int value, String batchId = '',
      String? reason, String? by, String? date}) {
    require(qty > 0, 'qty_positive', 'Quantity must be more than zero');
    require(value >= 0, 'value_negative', 'Value cannot be negative');
    _addBalance(productId, locationId, batchId, qty);
    _poolAdd(productId, qty, value);
    _movement(txnId, txnType, productId, batchId, null, locationId, qty, value, reason: reason, by: by, date: date);
    _mirror(txnId, txnType, productId, null, locationId, qty);
  }

  /// True when a fresh start set this product's stock to 0 after the
  /// movement with this [rowid] (not when it kept the stock).
  bool clearedSince(String productId, int rowid) => db.one(
      "SELECT 1 FROM stock_movements r WHERE r.product_id = ? AND r.txn_type = 'stock_reset' AND r.rowid > ? AND NOT EXISTS "
      "(SELECT 1 FROM stock_movements k WHERE k.txn_id = r.txn_id AND k.txn_type = 'stock_kept')", [productId, rowid]) != null;

  /// Works out the cost pool of a product again from its stock movements
  /// (since the last stock reset), leaving out cancelled purchases. Used to
  /// find how much the pool changes when a purchase bill is corrected.
  ({int qty, int value, int lastMilli}) replayCost(String productId) {
    var q = 0, v = 0;
    var last = db.intOf('SELECT purchase_price FROM products WHERE id = ?', [productId]) * 1000;
    for (final m in db.query(
        'SELECT m.from_location_id f, m.to_location_id t, m.qty, m.value FROM stock_movements m WHERE m.product_id = ?1 '
        "AND m.rowid > COALESCE((SELECT MAX(r.rowid) FROM stock_movements r WHERE r.product_id = ?1 AND r.txn_type = 'stock_reset'), 0) "
        "AND NOT EXISTS (SELECT 1 FROM purchases p WHERE p.status = 'cancelled' AND (m.txn_id = p.id OR m.txn_id = 'pcancel:' || p.id)) "
        'ORDER BY m.created_at, m.rowid',
        [productId])) {
      final n = m['qty'] as int;
      if (m['f'] != null && m['t'] != null) continue; // moved inside the business
      if (m['f'] == null) {
        q += n;
        v += m['value'] as int;
      } else {
        // The same rule as [costOf].
        v -= q > 0
            ? (n >= q ? v + Money.mulDiv(last, n - q, 1000) : Money.mulDiv(v, n, q))
            : Money.mulDiv(last, n, 1000);
        q -= n;
      }
      if (q == 0) v = 0;
      if (q > 0) last = Money.mulDiv(v, 1000, q);
    }
    return (qty: q, value: v, lastMilli: last);
  }

  /// Takes a purchase's goods out again where they came in. The cost pool is
  /// set afterwards with [setCost].
  void undoPurchase(String purchaseId, {String? by, String? reason}) {
    for (final m in db.query("SELECT * FROM stock_movements WHERE txn_id = ? AND txn_type = 'purchase'", [purchaseId])) {
      final pid = m['product_id'] as String, loc = m['to_location_id'] as String, n = m['qty'] as int;
      _addBalance(pid, loc, m['batch_id'] as String, -n);
      _movement('pcancel:$purchaseId', 'purchase_cancel', pid, m['batch_id'] as String, loc, null, n, m['value'] as int,
          reason: reason, by: by);
      _mirror('pcancel:$purchaseId', 'purchase_cancel', pid, loc, null, n);
    }
  }

  void setCost(String productId, {required int qty, required int value, required int lastMilli}) => db.exec(
      'UPDATE product_costs SET qty = ?, value = ?, last_unit_cost_milli = ? WHERE product_id = ?', [qty, value, lastMilli, productId]);

  /// Stock leaving the business (sale, free goods, write-off, supplier
  /// return). Returns total cost removed and the batches used.
  ({int cost, List<BatchTake> takes}) issue({required String txnId, required String txnType,
      required String productId, required String locationId, required int qty, String? batchId,
      bool allowNegative = false, String? reason, String? by, String? date, bool skipExpired = true}) {
    final takes = pick(productId, locationId, qty, batchId: batchId, allowNegative: allowNegative,
        skipExpired: skipExpired);
    var total = 0;
    for (final t in takes) {
      final c = costOf(productId, t.qty);
      _addBalance(productId, locationId, t.batchId, -t.qty);
      _poolAdd(productId, -t.qty, -c);
      _movement(txnId, txnType, productId, t.batchId, locationId, null, t.qty, c, reason: reason, by: by, date: date);
      total += c;
    }
    _mirror(txnId, txnType, productId, locationId, null, qty);
    return (cost: total, takes: takes);
  }

  /// Moves stock between two locations (warehouse ↔ vehicle, to damaged
  /// bin, etc). Value is unchanged.
  List<BatchTake> transfer({required String txnId, required String txnType, required String productId,
      required String from, required String to, required int qty, String? batchId, bool allowNegative = false,
      String? reason, String? by, String? date, bool skipExpired = false, bool respectReservations = false}) {
    require(from != to, 'same_location', 'Source and destination are the same');
    final takes = pick(productId, from, qty, batchId: batchId, allowNegative: allowNegative,
        skipExpired: skipExpired, respectReservations: respectReservations);
    for (final t in takes) {
      _addBalance(productId, from, t.batchId, -t.qty);
      _addBalance(productId, to, t.batchId, t.qty);
      _movement(txnId, txnType, productId, t.batchId, from, to, t.qty, costOf(productId, t.qty),
          reason: reason, by: by, date: date);
    }
    _mirror(txnId, txnType, productId, from, to, qty);
    return takes;
  }

  bool negativeAllowed(Actor actor) => ctx.settingBool('allow_negative_stock') && actor.can(Perm.stockNegative);

  // ---------- user-level operations ----------

  /// Opening stock for a product at a warehouse, posted against opening equity.
  void openingStock(Actor actor, {required String productId, required String locationId, required int baseQty,
      required int unitCost, int? totalCost, String? batchNo, String? expiry}) {
    actor.require(Perm.stockManage);
    ctx.guardWrite();
    require(baseQty > 0, 'qty_positive', 'Quantity must be more than zero');
    db.tx(() {
      final txn = Ids.newId();
      final batchId = batchNo == null ? '' : _batch(productId, batchNo, expiry);
      final value = totalCost ?? baseQty * unitCost;
      receive(txnId: txn, txnType: 'opening', productId: productId, locationId: locationId, qty: baseQty,
          value: value, batchId: batchId, by: actor.userId);
      if (value > 0) {
        ledger.post(date: ctx.today(), sourceType: 'opening_stock', sourceId: txn, sourceKey: 'opening_stock:$txn',
            memo: 'Opening stock', createdBy: actor.userId,
            lines: [JLine.dr(Acc.inventory, value), JLine.cr(Acc.openingEquity, value)]);
      }
      ctx.audit(actor, 'stock.opening', entity: 'product', entityId: productId, details: {'qty': baseQty});
    });
  }

  /// Old godown stock (his ask, after 1.4.23): puts each product at what is
  /// really there, [realQty] in pieces. The difference goes against the
  /// opening balance, so cash, supplier khata and profit do not change. A wrong
  /// figure is put right by saving the right one. Goods that are added need
  /// their purchase rate: [rate] for every [per] pieces (a carton or 1).
  int setOpeningStock(Actor actor, {required String locationId,
      required List<({String productId, int realQty, int rate, int per})> lines}) {
    actor.require(Perm.setup);
    ctx.guardWrite();
    var changed = 0;
    db.tx(() {
      for (final l in lines) {
        final name = _pname(l.productId);
        require(l.realQty >= 0 && l.rate >= 0 && l.per > 0, 'negative', '$name: quantity and rate cannot be negative');
        final have = onHand(l.productId, locationId), diff = l.realQty - have;
        if (diff == 0) continue;
        if (diff > 0) {
          require(l.rate > 0, 'rate_required', '$name: enter the purchase rate, or the profit will be wrong');
          openingStock(actor, productId: l.productId, locationId: locationId, baseQty: diff,
              unitCost: 0, totalCost: Money.mulDiv(l.rate, diff, l.per));
        } else {
          final txn = Ids.newId();
          final cost = issue(txnId: txn, txnType: 'opening_fix', productId: l.productId, locationId: locationId, qty: -diff,
              reason: 'Opening stock corrected', by: actor.userId, skipExpired: false).cost;
          if (cost > 0) {
            ledger.post(date: ctx.today(), sourceType: 'opening_stock', sourceId: txn, sourceKey: 'opening_stock:$txn',
                memo: 'Opening stock corrected', createdBy: actor.userId,
                lines: [JLine.dr(Acc.openingEquity, cost), JLine.cr(Acc.inventory, cost)]);
          }
          ctx.audit(actor, 'stock.opening', entity: 'product', entityId: l.productId, details: {'qty': diff, 'before': have});
        }
        changed++;
      }
    });
    return changed;
  }

  String _batch(String productId, String batchNo, String? expiry) {
    final r = db.one('SELECT id FROM batches WHERE product_id = ? AND batch_no = ?', [productId, batchNo]);
    if (r != null) return r['id'] as String;
    final id = Ids.newId();
    db.insert('batches', {'id': id, 'product_id': productId, 'batch_no': batchNo, 'expiry_date': expiry,
      'created_at': ctx.now()});
    return id;
  }

  /// Warehouse-to-warehouse (or bin) transfer with a transfer note.
  String transferNote(Actor actor, {required String from, required String to, required List<({String productId, int baseQty, String? batchId})> lines, String? note}) {
    actor.require(Perm.stockManage);
    ctx.guardWrite();
    require(lines.isNotEmpty, 'no_lines', 'Nothing to transfer');
    return db.tx(() {
      final id = Ids.newId();
      final no = ctx.docNo('transfer', 'TRN-');
      db.insert('stock_transfers', {
        'id': id, 'transfer_no': no, 'date': ctx.today(), 'from_location_id': from, 'to_location_id': to,
        'kind': 'warehouse', 'note': note, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      for (final l in lines) {
        transfer(txnId: id, txnType: 'transfer', productId: l.productId, from: from, to: to, qty: l.baseQty,
            batchId: l.batchId, allowNegative: negativeAllowed(actor), by: actor.userId, respectReservations: true);
      }
      ctx.audit(actor, 'stock.transfer', entity: 'transfer', entityId: id, details: {'no': no});
      return id;
    });
  }

  /// Adjustment kinds: damaged (moves to damaged bin), expired (moves to
  /// expired bin), missing / write_off (leaves stock, expense), found
  /// (enters stock at current average cost). A reason is mandatory.
  String adjust(Actor actor, {required String locationId, required String kind, required String reason,
      required List<({String productId, int baseQty, String? batchId})> lines, Actor? approver}) {
    actor.require(Perm.stockAdjust);
    // Damaged, expired, missing or written-off stock is a loss: the owner,
    // administrator or manager approves it.
    if (kind != 'found' && !(approver ?? actor).can(Perm.stockLossApprove)) {
      throw ValidationError('needs_approval', 'Taking stock off as $kind needs the owner or manager to approve');
    }
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Please write the reason for this adjustment');
    require(['damaged', 'expired', 'missing', 'write_off', 'found'].contains(kind), 'bad_kind', 'Invalid adjustment');
    require(lines.isNotEmpty, 'no_lines', 'Nothing to adjust');
    return db.tx(() {
      final id = Ids.newId();
      final no = ctx.docNo('adjust', 'ADJ-');
      var loss = 0, gain = 0;
      for (final l in lines) {
        switch (kind) {
          case 'damaged':
          case 'expired':
            transfer(txnId: id, txnType: 'adjust_$kind', productId: l.productId, from: locationId,
                to: systemLocation(kind), qty: l.baseQty, batchId: l.batchId, reason: reason, by: actor.userId);
          case 'missing':
          case 'write_off':
            loss += issue(txnId: id, txnType: 'adjust_$kind', productId: l.productId, locationId: locationId,
                    qty: l.baseQty, batchId: l.batchId, reason: reason, by: actor.userId, skipExpired: false,
                    allowNegative: negativeAllowed(actor))
                .cost;
          case 'found':
            final v = costOf(l.productId, l.baseQty);
            receive(txnId: id, txnType: 'adjust_found', productId: l.productId, locationId: locationId,
                qty: l.baseQty, value: v, batchId: l.batchId ?? '', reason: reason, by: actor.userId);
            gain += v;
        }
      }
      String? jid;
      if (loss > 0) {
        jid = ledger.post(date: ctx.today(), sourceType: 'stock_adjust', sourceId: id, sourceKey: 'adjust:$id',
            memo: 'Stock $kind: $reason', createdBy: actor.userId,
            lines: [JLine.dr(Acc.inventoryLoss, loss), JLine.cr(Acc.inventory, loss)]);
      } else if (gain > 0) {
        jid = ledger.post(date: ctx.today(), sourceType: 'stock_adjust', sourceId: id, sourceKey: 'adjust:$id',
            memo: 'Stock found: $reason', createdBy: actor.userId,
            lines: [JLine.dr(Acc.inventory, gain), JLine.cr(Acc.inventoryLoss, gain)]);
      }
      db.insert('stock_adjustments', {
        'id': id, 'adj_no': no, 'date': ctx.today(), 'location_id': locationId, 'kind': kind, 'reason': reason,
        'created_by': actor.userId, 'journal_id': jid, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'stock.adjust', entity: 'adjustment', entityId: id,
          details: {'kind': kind, 'reason': reason, 'lines': lines.length, 'loss': loss, 'gain': gain,
            if (approver != null) 'approved_by': approver.displayName});
      return id;
    });
  }

  /// Physical stock count: records counted quantities, then posts the
  /// differences as missing/found adjustments.
  String startCount(Actor actor, String locationId) {
    actor.require(Perm.stockAdjust);
    ctx.guardWrite();
    return db.tx(() {
      final id = Ids.newId();
      db.insert('stock_counts', {
        'id': id, 'count_no': ctx.docNo('count', 'CNT-'), 'date': ctx.today(), 'location_id': locationId,
        'created_by': actor.userId, 'created_at': ctx.now(),
      });
      return id;
    });
  }

  void recordCount(Actor actor, String countId, String productId, int countedBaseQty, {String batchId = ''}) {
    actor.require(Perm.stockAdjust);
    final c = db.one('SELECT * FROM stock_counts WHERE id = ?', [countId]);
    require(c != null && c['status'] == 'open', 'count_closed', 'Count is not open');
    require(countedBaseQty >= 0, 'neg_qty', 'Counted quantity cannot be negative');
    db.tx(() {
      db.exec('DELETE FROM stock_count_lines WHERE count_id = ? AND product_id = ? AND batch_id = ?',
          [countId, productId, batchId]);
      db.insert('stock_count_lines', {
        'id': Ids.newId(), 'count_id': countId, 'product_id': productId, 'batch_id': batchId,
        'system_qty': onHand(productId, c!['location_id'] as String, batchId: batchId), 'counted_qty': countedBaseQty,
      });
    });
  }

  void postCount(Actor actor, String countId, String reason, {Actor? approver}) {
    actor.require(Perm.stockAdjust);
    ctx.guardWrite();
    final c = db.one('SELECT * FROM stock_counts WHERE id = ?', [countId]);
    require(c != null && c['status'] == 'open', 'count_closed', 'Count is not open');
    final loc = c!['location_id'] as String;
    db.tx(() {
      final lines = db.query('SELECT * FROM stock_count_lines WHERE count_id = ?', [countId]);
      final missing = <({String productId, int baseQty, String? batchId})>[];
      final found = <({String productId, int baseQty, String? batchId})>[];
      for (final l in lines) {
        final sys = onHand(l['product_id'] as String, loc, batchId: l['batch_id'] as String);
        final diff = (l['counted_qty'] as int) - sys;
        final rec = (productId: l['product_id'] as String, baseQty: diff.abs(), batchId: l['batch_id'] as String);
        if (diff < 0) missing.add(rec);
        if (diff > 0) found.add(rec);
      }
      String? adj;
      if (missing.isNotEmpty) adj = adjust(actor, locationId: loc, kind: 'missing', reason: 'Stock count: $reason', lines: missing, approver: approver);
      if (found.isNotEmpty) adj = adjust(actor, locationId: loc, kind: 'found', reason: 'Stock count: $reason', lines: found);
      db.exec("UPDATE stock_counts SET status = 'posted', posted_adjustment_id = ? WHERE id = ?", [adj, countId]);
    });
  }

  // ---------- reservations ----------
  void reserve(String orderId, String productId, String locationId, int qty, {bool allowNegative = false}) {
    if (!allowNegative) {
      final avail = available(productId, locationId);
      if (avail < qty) {
        throw ValidationError('insufficient_stock',
            'Cannot reserve ${_pname(productId)}: available $avail, need $qty');
      }
    }
    db.insert('stock_reservations', {
      'id': Ids.newId(), 'order_id': orderId, 'product_id': productId, 'location_id': locationId, 'qty': qty,
      'created_at': ctx.now(),
    });
  }

  /// Uses up [qty] base units of an order's active reservation for one
  /// product (a partial delivery). The rest stays reserved for the next
  /// delivery of the same order.
  void consumeReservation(String orderId, String productId, int qty) {
    var left = qty;
    for (final r in db.query(
        "SELECT id, qty FROM stock_reservations WHERE order_id = ? AND product_id = ? AND status = 'active' ORDER BY created_at, id",
        [orderId, productId])) {
      if (left <= 0) break;
      final q = r['qty'] as int;
      if (q <= left) {
        db.exec("UPDATE stock_reservations SET status = 'consumed' WHERE id = ?", [r['id']]);
        left -= q;
      } else {
        db.exec('UPDATE stock_reservations SET qty = ? WHERE id = ?', [q - left, r['id']]);
        left = 0;
      }
    }
  }

  void releaseReservations(String orderId, {String status = 'released'}) {
    db.exec("UPDATE stock_reservations SET status = ? WHERE order_id = ? AND status = 'active'", [status, orderId]);
  }

  // ---------- reports ----------
  List<Row> stockSummary({String? locationId}) => db.query(
      'SELECT p.id, p.name, p.name_ur, p.sku, p.base_unit, p.min_stock, p.max_stock, p.retail_price, p.purchase_price, p.category, '
      'COALESCE((SELECT SUM(qty) FROM stock_balances s WHERE s.product_id = p.id '
      '${locationId == null ? "AND s.location_id IN (SELECT id FROM locations WHERE type IN ('warehouse','vehicle'))" : 'AND s.location_id = ?'}),0) qty, '
      'c.qty pool_qty, c.value pool_value FROM products p LEFT JOIN product_costs c ON c.product_id = p.id '
      'WHERE p.active = 1 ORDER BY p.name',
      [?locationId]);

  /// Stock value of [rows] (from [stockSummary]): at cost (average cost,
  /// or the purchase price when no cost is known) and at sale price.
  static ({int cost, int sale}) valueOf(List<Row> rows) {
    var cost = 0, sale = 0;
    for (final r in rows) {
      final q = r['qty'] as int;
      if (q <= 0) continue;
      final pq = (r['pool_qty'] as int?) ?? 0, pv = (r['pool_value'] as int?) ?? 0;
      final unitCost = pq > 0 && pv > 0 ? pv / pq : ((r['purchase_price'] as int?) ?? 0).toDouble();
      cost += (unitCost * q).round();
      sale += q * ((r['retail_price'] as int?) ?? 0);
    }
    return (cost: cost, sale: sale);
  }

  List<Row> lowStock() => stockSummary().where((r) => (r['qty'] as int) <= (r['min_stock'] as int) && (r['min_stock'] as int) > 0).toList();

  List<Row> expiring({int withinDays = 30}) {
    final limit = Clock.dateKey(ctx.clock.nowPkt().add(Duration(days: withinDays)));
    return db.query(
        'SELECT p.id product_id, p.name, p.sku, b.batch_no, b.expiry_date, l.name location, s.qty FROM stock_balances s '
        'JOIN batches b ON b.id = s.batch_id JOIN products p ON p.id = s.product_id '
        'JOIN locations l ON l.id = s.location_id WHERE s.qty > 0 AND b.expiry_date IS NOT NULL '
        'AND b.expiry_date <= ? ORDER BY b.expiry_date',
        [limit]);
  }

  List<Row> movements({String? productId, String? from, String? to, int limit = 500}) => db.query(
      'SELECT m.*, p.name product, lf.name from_name, lt.name to_name FROM stock_movements m '
      'JOIN products p ON p.id = m.product_id LEFT JOIN locations lf ON lf.id = m.from_location_id '
      'LEFT JOIN locations lt ON lt.id = m.to_location_id WHERE 1=1 '
      '${productId == null ? '' : 'AND m.product_id = ? '}${from == null ? '' : 'AND m.date >= ? '}'
      '${to == null ? '' : 'AND m.date <= ? '}ORDER BY m.created_at DESC LIMIT ?',
      [?productId, ?from, ?to, limit]);

  /// Inventory valuation by product. Pool value equals the Inventory
  /// account in the ledger (checked by tests).
  List<Row> valuation() => db.query(
      'SELECT p.name, p.sku, c.qty, c.value, CASE WHEN c.qty > 0 THEN c.value * 1.0 / c.qty ELSE 0 END avg_cost '
      'FROM product_costs c JOIN products p ON p.id = c.product_id WHERE c.qty <> 0 OR c.value <> 0 ORDER BY p.name');
}
