import 'dart:convert';

import '../accounting/ledger.dart';
import '../containers/containers.dart';
import '../context.dart';
import '../db/database.dart';
import '../inventory/products.dart';
import '../inventory/stock.dart';
import '../parties/parties.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import 'schemes.dart';

class SaleLineInput {
  final String productId;
  final String unitId;
  final int qty; // in unit
  final int? price; // per unit; null = price list / customer price
  final int discount; // manual discount on line
  final bool applyScheme;
  final String? batchId;
  final String? orderLineId;
  final String? lineId;
  SaleLineInput({required this.productId, required this.unitId, required this.qty, this.price, this.discount = 0,
      this.applyScheme = true, this.batchId, this.orderLineId, this.lineId});

  Map<String, Object?> toJson() => {
        'productId': productId, 'unitId': unitId, 'qty': qty, 'price': price, 'discount': discount,
        'applyScheme': applyScheme, 'batchId': batchId, 'orderLineId': orderLineId, 'lineId': lineId,
      };
  factory SaleLineInput.fromJson(Map<String, Object?> j) => SaleLineInput(
      productId: j['productId'] as String, unitId: j['unitId'] as String, qty: j['qty'] as int,
      price: j['price'] as int?, discount: (j['discount'] as int?) ?? 0, applyScheme: (j['applyScheme'] as bool?) ?? true,
      batchId: j['batchId'] as String?, orderLineId: j['orderLineId'] as String?, lineId: j['lineId'] as String?);
}

class PaymentInput {
  final String method;
  final int amount;
  final String? ref;
  final String? id;
  PaymentInput(this.method, this.amount, {this.ref, this.id});
  Map<String, Object?> toJson() => {'method': method, 'amount': amount, 'ref': ref, 'id': id};
  factory PaymentInput.fromJson(Map<String, Object?> j) =>
      PaymentInput(j['method'] as String, j['amount'] as int, ref: j['ref'] as String?, id: j['id'] as String?);
}

/// Priced line, before posting (used by UI previews and by posting).
class PricedLine {
  final SaleLineInput input;
  final Row product;
  final Row unit;
  final int baseQty;
  final int price;
  final int gross;
  final int discount; // manual + scheme
  final SchemeResult scheme;
  final int freeBaseQty;
  PricedLine(this.input, this.product, this.unit, this.baseQty, this.price, this.gross, this.discount, this.scheme,
      this.freeBaseQty);
  int get net => gross - discount;
}

class InvoiceDraft {
  final List<PricedLine> lines;
  final int subtotal; // sum of gross
  final int lineDiscounts;
  final int invoiceDiscount;
  final int taxExclusive;
  final int taxInclusive;
  final int total;
  final int previousBalance;
  final int creditLimit;
  InvoiceDraft(this.lines, this.subtotal, this.lineDiscounts, this.invoiceDiscount, this.taxExclusive,
      this.taxInclusive, this.total, this.previousBalance, this.creditLimit);
  int get discount => lineDiscounts + invoiceDiscount;
  int get tax => taxExclusive + taxInclusive;
}

class ConflictError extends ZdmException {
  ConflictError(String message) : super('conflict', message);
}

class SalesService {
  final Ctx ctx;
  final Ledger ledger;
  final ProductService products;
  final StockService stock;
  final CustomerService customers;
  final SchemeService schemes;
  final ContainerService containers;
  SalesService(this.ctx, this.ledger, this.products, this.stock, this.customers, this.schemes, this.containers);
  ZdmDatabase get db => ctx.db;

  /// The rate each product was last sold at to these customers, in the last
  /// year (his ask, 1.4.19): customer, product, price, unit name and date.
  List<Row> lastRates(List<String> customerIds) {
    final since = Clock.dateKey(DateTime.parse(ctx.today()).subtract(const Duration(days: 365)));
    return [
      for (final id in customerIds)
        // With MAX, SQLite takes the other columns from that newest bill.
        ...db.query('SELECT i.customer_id, l.product_id, l.price, l.unit_name, i.date, MAX(i.rowid) n FROM invoices i '
            "JOIN invoice_lines l ON l.invoice_id = i.id WHERE i.customer_id = ? AND i.status = 'posted' AND i.date >= ? AND l.price > 0 "
            'GROUP BY l.product_id', [id, since]),
    ];
  }

  /// Prices lines exactly as posting will. Safe to call for previews.
  /// Largest discount (percent of the bill) this person may give without
  /// approval, from Settings > Discount limits. Null = no limit (owner,
  /// administrator, or no limit set for the role).
  double? discountLimitPct(Actor a) {
    if (a.can(Perm.setup) || a.userId == Actor.system().userId) return null;
    final v = db.setting('discount_max:${a.roleName}') ?? db.setting('office_discount_max:${a.roleName}');
    final pct = double.tryParse(v ?? '');
    return pct == null || pct < 0 ? null : pct;
  }

  /// Checks the manual discount (line + bill discount, not schemes)
  /// against the limit of [actor], or of [approver] when one approved it.
  void checkDiscountLimit(Actor actor, {required int subtotal, required int manualDiscount, Actor? approver}) {
    if (manualDiscount <= 0 || subtotal <= 0) return;
    final limit = discountLimitPct(approver ?? actor);
    if (limit == null) return;
    final pct = manualDiscount * 100 / subtotal;
    if (pct > limit + 0.0001) {
      throw ValidationError('discount_limit',
          'Discount ${pct.toStringAsFixed(1)}% is more than the ${limit.toStringAsFixed(limit % 1 == 0 ? 0 : 1)}% allowed. Ask the owner or manager to approve.');
    }
  }

  InvoiceDraft price(Actor actor, {required String customerId, required List<SaleLineInput> lines,
      int invoiceDiscount = 0, String? date, Actor? approver}) {
    final c = customers.get(customerId);
    final d = date ?? ctx.today();
    final out = <PricedLine>[];
    for (final l in lines) {
      require(l.qty > 0, 'qty_positive', 'Quantity must be more than zero');
      require(l.discount >= 0, 'negative', 'Discount cannot be negative');
      final p = products.get(l.productId);
      require(p['active'] == 1, 'inactive_product', '${p['name']} is inactive');
      final u = products.unit(l.unitId);
      require(u['product_id'] == l.productId, 'unit_mismatch', 'Unit does not belong to product');
      require(u['allow_sale'] == 1, 'unit_not_saleable', '${u['name']} cannot be used for sales');
      final listPrice = products.priceFor(l.productId, l.unitId, customerId: customerId);
      var price = listPrice;
      if (l.price != null && l.price != listPrice) {
        actor.require(Perm.priceOverride);
        require(l.price! >= 0, 'negative', 'Price cannot be negative');
        price = l.price!;
      }
      if (l.discount > 0) actor.require(Perm.salesDiscount);
      final base = l.qty * (u['factor'] as int);
      final gross = l.qty * price;
      final sch = l.applyScheme
          ? schemes.apply(productId: l.productId, baseQty: base, lineValue: gross - l.discount,
              customerCategory: c['category'] as String?, date: d)
          : SchemeResult.none;
      final disc = l.discount + sch.discount;
      require(disc <= gross, 'discount_too_big', 'Discount more than line value for ${p['name']}');
      // Minimum rate lock: only an admin can sell below it.
      final minRate = (p['min_price'] as int? ?? 0) * (u['factor'] as int);
      if (minRate > 0 && gross - disc < minRate * l.qty && !actor.can(Perm.setup)) {
        throw ValidationError('below_min_rate', '${p['name']}: rate cannot go below ${Money.format(minRate)} per ${u['name']}');
      }
      out.add(PricedLine(l, p, u, base, price, gross, disc, sch, sch.freeBaseQty));
    }
    final subtotal = out.fold<int>(0, (a, l) => a + l.gross);
    final lineDisc = out.fold<int>(0, (a, l) => a + l.discount);
    if (invoiceDiscount > 0) actor.require(Perm.salesDiscount);
    require(invoiceDiscount >= 0 && invoiceDiscount <= subtotal - lineDisc, 'discount_too_big', 'Invoice discount too big');
    checkDiscountLimit(actor, subtotal: subtotal, approver: approver,
        manualDiscount: invoiceDiscount + lines.fold<int>(0, (a, l) => a + l.discount));
    final alloc = Money.allocate(invoiceDiscount, out.map((l) => l.net).toList());
    var taxEx = 0, taxIn = 0;
    for (var i = 0; i < out.length; i++) {
      final rate = out[i].product['tax_rate_bp'] as int;
      if (rate == 0) continue;
      final taxable = out[i].net - alloc[i];
      if (out[i].product['tax_inclusive'] == 1) {
        taxIn += Money.mulDiv(taxable, rate, 10000 + rate);
      } else {
        taxEx += Money.mulDiv(taxable, rate, 10000);
      }
    }
    final total = subtotal - lineDisc - invoiceDiscount + taxEx;
    return InvoiceDraft(out, subtotal, lineDisc, invoiceDiscount, taxEx, taxIn, total,
        customers.balance(customerId), c['credit_limit'] as int);
  }

  String _hash(Map<String, Object?> m) => sha256Hex(utf8.encode(canonicalJson(m)));

  /// Creates and posts a sales invoice (van, counter, direct or order
  /// delivery) with optional payments and container exchange, atomically.
  ///
  /// Idempotent: calling again with the same [id] and the same content
  /// returns the same invoice; same id with different content is a conflict
  /// and nothing is overwritten.
  String createInvoice(Actor actor, {
    String? id,
    required String customerId,
    required String kind, // van | counter | direct | order
    required String locationId,
    String? vehicleId,
    String? orderId,
    String? deliveryKey,
    required List<SaleLineInput> lines,
    int invoiceDiscount = 0,
    List<PaymentInput> payments = const [],
    Map<String, int> emptiesCollected = const {}, // containerTypeId -> qty
    String? notes,
    String? signaturePath,
    String? photoPath,
    Actor? creditApprover,
    String? date,
    String? invoiceNo,
    String? deviceId,
  }) {
    actor.require(Perm.salesCreate);
    ctx.guardWrite();
    require(['van', 'counter', 'direct', 'order'].contains(kind), 'bad_kind', 'Invalid sale type');
    require(lines.isNotEmpty, 'no_lines', 'Add at least one product');
    final iid = id ?? Ids.newId();
    final content = {
      'customerId': customerId, 'kind': kind, 'locationId': locationId, 'vehicleId': vehicleId, 'orderId': orderId,
      'lines': lines.map((l) => l.toJson()).toList(), 'invoiceDiscount': invoiceDiscount,
      'payments': payments.map((p) => p.toJson()).toList(), 'empties': emptiesCollected,
    };
    final hash = _hash(content);
    final existing = db.one('SELECT id, content_hash FROM invoices WHERE id = ? OR (delivery_key IS NOT NULL AND delivery_key = ?)',
        [iid, deliveryKey]);
    if (existing != null) {
      if (existing['content_hash'] == hash) return existing['id'] as String;
      throw ConflictError('Invoice already exists with different details; it was not changed');
    }
    final cust = customers.get(customerId);
    customers.checkAccess(actor, cust);
    require(cust['archived'] == 0, 'customer_archived', 'Customer is archived');
    final loc = stock.location(locationId);
    if (kind == 'van') require(loc['type'] == 'vehicle', 'van_needs_vehicle', 'Van sales must come from vehicle stock');
    if (loc['type'] == 'vehicle') vehicleId ??= loc['vehicle_id'] as String?;
    final d = date ?? ctx.today();
    ctx.ensureVehicleDayOpen(vehicleId, d);
    final draft = price(actor, customerId: customerId, lines: lines, invoiceDiscount: invoiceDiscount, date: d, approver: creditApprover);
    for (final p in payments) {
      require(p.amount > 0, 'amount_positive', 'Payment amounts must be more than zero');
      require(Ledger.methods.contains(p.method), 'bad_method', 'Invalid payment method');
    }
    // More paid than the bill: the bill is paid in full and the rest goes
    // to the customer's old balance (or stays as an advance).
    final offered = payments.fold<int>(0, (a, p) => a + p.amount);
    final extra = offered > draft.total ? offered - draft.total : 0;
    String? extraMethod;
    if (extra > 0) {
      require(actor.can(Perm.recoveryCreate), 'overpaid', 'Payment is more than the invoice. Record the extra as a recovery or advance.');
      extraMethod = payments.last.method;
      var left = draft.total;
      final capped = <PaymentInput>[];
      for (final p in payments) {
        if (left <= 0) break;
        final take = p.amount < left ? p.amount : left;
        capped.add(PaymentInput(p.method, take, ref: p.ref, id: p.id));
        left -= take;
      }
      payments = capped;
    }
    final paid = payments.fold<int>(0, (a, p) => a + p.amount);
    // Credit limit: balance after this invoice must stay within the limit.
    final newBalance = draft.previousBalance + draft.total - paid;
    String? overrideBy;
    if (draft.creditLimit > 0 && newBalance > draft.creditLimit && draft.total > paid) {
      final approver = creditApprover ?? actor;
      if (!approver.can(Perm.creditOverride)) {
        throw ValidationError('credit_limit',
            'Credit limit ${Money.format(draft.creditLimit)} exceeded${actor.can(Perm.balanceView) ? ' (balance would be ${Money.format(newBalance)})' : ''}');
      }
      overrideBy = approver.userId;
    }
    // Vehicle stock is controlled: never sell more than the vehicle holds.
    final allowNeg = loc['type'] == 'warehouse' && stock.negativeAllowed(actor);
    return db.tx(() {
      final no = invoiceNo ?? ctx.docNo('invoice', 'INV-');
      db.insert('invoices', {
        'id': iid, 'invoice_no': no, 'kind': kind, 'customer_id': customerId, 'order_id': orderId,
        'delivery_key': deliveryKey, 'vehicle_id': vehicleId, 'location_id': locationId,
        'salesman_id': actor.staffId ?? cust['salesman_id'], 'route_id': cust['route_id'], 'date': d,
        'subtotal': draft.subtotal, 'discount': draft.discount, 'tax': draft.tax, 'total': draft.total,
        'paid_at_sale': paid, 'signature_path': signaturePath, 'photo_path': photoPath, 'notes': notes,
        'credit_override_by': overrideBy, 'device_id': deviceId ?? actor.deviceId, 'content_hash': hash,
        'created_by': actor.userId, 'created_at': ctx.now(),
      });
      final alloc = Money.allocate(invoiceDiscount, draft.lines.map((l) => l.net).toList());
      var cogs = 0, promo = 0;
      final supplierClaims = <String, int>{};
      final containerFull = <String, int>{};
      for (var i = 0; i < draft.lines.length; i++) {
        final l = draft.lines[i];
        final r = stock.issue(txnId: iid, txnType: 'sale', productId: l.input.productId, locationId: locationId,
            qty: l.baseQty, batchId: l.input.batchId, allowNegative: allowNeg, by: actor.userId, date: d);
        cogs += r.cost;
        var freeCost = 0;
        if (l.freeBaseQty > 0) {
          final freePid = l.scheme.freeProductId ?? l.input.productId;
          final fr = stock.issue(txnId: iid, txnType: 'free_goods', productId: freePid, locationId: locationId,
              qty: l.freeBaseQty, allowNegative: allowNeg, by: actor.userId, date: d, reason: 'scheme');
          freeCost = fr.cost;
          if (l.scheme.supplierFunded) {
            supplierClaims[l.scheme.supplierId!] = (supplierClaims[l.scheme.supplierId!] ?? 0) + freeCost;
          } else {
            promo += freeCost;
          }
          final ct = db.scalar<String>('SELECT container_type_id FROM products WHERE id = ?', [freePid]);
          if (ct != null) containerFull[ct] = (containerFull[ct] ?? 0) + l.freeBaseQty;
        }
        final ct = l.product['container_type_id'] as String?;
        if (ct != null) containerFull[ct] = (containerFull[ct] ?? 0) + l.baseQty;
        final rate = l.product['tax_rate_bp'] as int;
        final taxable = l.net - alloc[i];
        final lineTax = rate == 0
            ? 0
            : l.product['tax_inclusive'] == 1
                ? Money.mulDiv(taxable, rate, 10000 + rate)
                : Money.mulDiv(taxable, rate, 10000);
        final lineTotal = taxable + (l.product['tax_inclusive'] == 1 ? 0 : lineTax);
        db.insert('invoice_lines', {
          'id': l.input.lineId ?? Ids.newId(), 'invoice_id': iid, 'order_line_id': l.input.orderLineId,
          'product_id': l.input.productId, 'unit_id': l.input.unitId, 'unit_name': l.unit['name'],
          'factor': l.unit['factor'], 'qty': l.input.qty, 'base_qty': l.baseQty, 'price': l.price,
          'discount': l.discount + alloc[i], 'free_base_qty': l.freeBaseQty, 'scheme_id': l.scheme.schemeId,
          'tax': lineTax, 'line_total': lineTotal, 'cogs': r.cost, 'free_cost': freeCost,
          'batch_alloc': jsonEncode(r.takes.map((t) => t.toJson()).toList()),
        });
        if (l.input.orderLineId != null) {
          db.exec('UPDATE order_lines SET delivered_base_qty = delivered_base_qty + ? WHERE id = ?',
              [l.baseQty, l.input.orderLineId]);
        }
      }
      // Containers: full out to customer, empties back to this location.
      final types = {...containerFull.keys, ...emptiesCollected.keys};
      for (final t in types) {
        containers.exchange(txnId: iid, typeId: t, locationId: locationId, customerId: customerId,
            fullDelivered: containerFull[t] ?? 0, emptyCollected: emptiesCollected[t] ?? 0, by: actor.userId, date: d);
      }
      final party = (partyType: 'customer', partyId: customerId);
      final revenue = draft.subtotal - draft.taxInclusive;
      final jl = <JLine>[
        JLine.dr(Acc.receivable, draft.total, partyType: party.partyType, partyId: party.partyId, vehicleId: vehicleId),
        if (draft.discount > 0) JLine.dr(Acc.salesDiscounts, draft.discount, vehicleId: vehicleId),
        JLine.cr(Acc.sales, revenue, vehicleId: vehicleId, routeId: cust['route_id'] as String?, staffId: actor.staffId),
        if (draft.tax > 0) JLine.cr(Acc.taxPayable, draft.tax),
        if (cogs > 0) JLine.dr(Acc.cogs, cogs, vehicleId: vehicleId),
        if (promo > 0) JLine.dr(Acc.promoCost, promo, vehicleId: vehicleId),
        for (final e in supplierClaims.entries)
          if (e.value > 0) JLine.dr(Acc.supplierAdvance, e.value, partyType: 'supplier', partyId: e.key),
        if (cogs + promo + supplierClaims.values.fold<int>(0, (a, b) => a + b) > 0)
          JLine.cr(Acc.inventory, cogs + promo + supplierClaims.values.fold<int>(0, (a, b) => a + b)),
      ];
      final jid = ledger.post(date: d, sourceType: 'invoice', sourceId: iid, sourceKey: 'invoice:$iid',
          memo: 'Sales invoice $no', createdBy: actor.userId, lines: jl);
      db.exec('UPDATE invoices SET journal_id = ? WHERE id = ?', [jid, iid]);
      for (final p in payments) {
        _receipt(actor, id: p.id, customerId: customerId, amount: p.amount, method: p.method, kind: 'sale_payment',
            invoiceId: iid, vehicleId: vehicleId, date: d, ref: p.ref, allocations: {iid: p.amount});
      }
      if (orderId != null) _refreshOrderStatus(orderId);
      if (extra > 0) {
        recordReceipt(actor, id: 'extra:$iid', customerId: customerId, amount: extra, method: extraMethod!, vehicleId: vehicleId, date: d);
      }
      ctx.audit(actor, 'invoice.create', entity: 'invoice', entityId: iid,
          details: {'no': no, 'total': draft.total, 'paid': paid, if (overrideBy != null) 'credit_override_by': overrideBy});
      return iid;
    });
  }

  void _refreshOrderStatus(String orderId) {
    final r = db.one('SELECT SUM(base_qty) o, SUM(delivered_base_qty) d FROM order_lines WHERE order_id = ?', [orderId])!;
    final o = (r['o'] as int?) ?? 0, dl = (r['d'] as int?) ?? 0;
    final status = dl == 0 ? null : (dl >= o ? 'delivered' : 'partially_delivered');
    if (status != null) {
      db.exec('UPDATE orders SET status = ?, updated_at = ?, delivered_at = CASE WHEN ? = \'delivered\' THEN ? ELSE delivered_at END, '
          'rev = rev + 1 WHERE id = ?', [status, ctx.now(), status, ctx.now(), orderId]);
    }
  }

  String _receipt(Actor actor, {String? id, required String customerId, required int amount, required String method,
      required String kind, String? invoiceId, String? vehicleId, String? date, String? ref, String? accountId,
      Map<String, int>? allocations, String? deviceId}) {
    final rid = id ?? Ids.newId();
    final acct = ledger.accountForMethod(method, vehicleId: vehicleId, accountId: accountId);
    final d = date ?? ctx.today();
    final no = ctx.docNo('receipt', 'RCP-');
    final jid = ledger.post(date: d, sourceType: 'receipt', sourceId: rid, sourceKey: 'receipt:$rid',
        memo: '${kind == 'sale_payment' ? 'Payment with invoice' : kind == 'advance' ? 'Advance' : 'Recovery'} $no',
        createdBy: actor.userId, lines: [
      JLine.dr(acct, amount, vehicleId: vehicleId),
      JLine.cr(Acc.receivable, amount, partyType: 'customer', partyId: customerId, vehicleId: vehicleId),
    ]);
    db.insert('receipts', {
      'id': rid, 'receipt_no': no, 'customer_id': customerId, 'date': d, 'amount': amount, 'method': method,
      'account_id': acct, 'kind': kind, 'invoice_id': invoiceId, 'vehicle_id': vehicleId,
      'salesman_id': actor.staffId, 'ref': ref, 'journal_id': jid, 'device_id': deviceId ?? actor.deviceId,
      'created_by': actor.userId, 'created_at': ctx.now(),
    });
    for (final e in (allocations ?? const <String, int>{}).entries) {
      if (e.value > 0) db.insert('receipt_allocations', {'receipt_id': rid, 'invoice_id': e.key, 'amount': e.value});
    }
    return rid;
  }

  /// Recovery of old balance (or advance). Never revenue: posts Dr cash /
  /// Cr receivable only. Allocated to oldest unpaid invoices (FIFO) unless
  /// [invoiceIds] are given. Any unallocated part is an advance.
  String recordReceipt(Actor actor, {String? id, required String customerId, required int amount,
      required String method, String? vehicleId, String? ref, String? accountId, List<String>? invoiceIds,
      String? date, String? deviceId}) {
    actor.require(Perm.recoveryCreate);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    require(Ledger.methods.contains(method), 'bad_method', 'Invalid payment method');
    if (id != null) {
      final ex = db.one('SELECT customer_id, amount, method FROM receipts WHERE id = ?', [id]);
      if (ex != null) {
        if (ex['customer_id'] == customerId && ex['amount'] == amount && ex['method'] == method) return id;
        throw ConflictError('Receipt already exists with different details; it was not changed');
      }
    }
    final cust = customers.get(customerId);
    customers.checkAccess(actor, cust);
    ctx.ensureVehicleDayOpen(vehicleId, date ?? ctx.today());
    return db.tx(() {
      var open = customers.openInvoices(customerId);
      if (invoiceIds != null) open = open.where((i) => invoiceIds.contains(i['id'])).toList();
      var left = amount;
      final alloc = <String, int>{};
      for (final i in open) {
        if (left == 0) break;
        final take = (i['due'] as int) < left ? i['due'] as int : left;
        alloc[i['id'] as String] = take;
        left -= take;
      }
      final balanceBefore = customers.balance(customerId);
      final kind = balanceBefore <= 0 ? 'advance' : 'recovery';
      final rid = _receipt(actor, id: id, customerId: customerId, amount: amount, method: method, kind: kind,
          vehicleId: vehicleId, ref: ref, accountId: accountId, allocations: alloc, date: date, deviceId: deviceId);
      ctx.audit(actor, 'receipt.create', entity: 'receipt', entityId: rid, details: {'amount': amount, 'kind': kind});
      return rid;
    });
  }

  /// Sales return against an invoice. Revenue and stock are reversed at
  /// the original line value and original cost. Good stock goes back to
  /// [locationId]; damaged/expired go to their bins.
  String salesReturn(Actor actor, {required String invoiceId, required List<({String invoiceLineId, int baseQty, String condition})> lines,
      required String reason, String settlement = 'credit_note', String? locationId, String refundMethod = 'cash',
      Actor? authorizer, String? id}) {
    actor.require(Perm.salesReturn);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Return reason required');
    require(['credit_note', 'cash_refund', 'replacement'].contains(settlement), 'bad_settlement', 'Invalid settlement');
    final approver = actor.can(Perm.returnAuthorize) ? actor : authorizer;
    if (approver == null || !approver.can(Perm.returnAuthorize)) {
      throw PermissionDenied(Perm.returnAuthorize);
    }
    if (settlement == 'cash_refund') (approver).require(Perm.refunds);
    final inv = db.one('SELECT * FROM invoices WHERE id = ?', [invoiceId]);
    require(inv != null && inv['status'] == 'posted', 'invoice_missing', 'Invoice not found or cancelled');
    customers.checkAccess(actor, customers.get(inv!['customer_id'] as String));
    final loc = locationId ?? inv['location_id'] as String;
    final rid = id ?? Ids.newId();
    if (db.one('SELECT 1 FROM sales_returns WHERE id = ?', [rid]) != null) return rid;
    if (db.one('SELECT 1 FROM journal_entries WHERE source_key = ?', ['sales_return:$rid']) != null) return rid; // deleted since
    return db.tx(() {
      var amount = 0, cost = 0, taxBack = 0;
      final vehicleId = stock.location(loc)['vehicle_id'] as String? ?? inv['vehicle_id'] as String?;
      final containerBack = <(String, String), int>{};
      for (final r in lines) {
        final il = db.one('SELECT * FROM invoice_lines WHERE id = ? AND invoice_id = ?', [r.invoiceLineId, invoiceId]);
        require(il != null, 'line_missing', 'Invoice line not found');
        require(['good', 'damaged', 'expired'].contains(r.condition), 'bad_condition', 'Invalid condition');
        final left = (il!['base_qty'] as int) - (il['returned_base_qty'] as int);
        require(r.baseQty > 0 && r.baseQty <= left, 'return_exceeds', 'Return is more than sold quantity ($left left)');
        final base = il['base_qty'] as int;
        final amt = Money.mulDiv(il['line_total'] as int, r.baseQty, base);
        // Goods of a bill from before the fresh start come back at today's cost.
        final c = ledger.beforeProfitStart(inv['date'] as String, inv['created_at'] as String?)
            ? stock.costOf(il['product_id'] as String, r.baseQty)
            : Money.mulDiv(il['cogs'] as int, r.baseQty, base);
        final tx = Money.mulDiv(il['tax'] as int, r.baseQty, base);
        amount += amt;
        cost += c;
        taxBack += tx;
        final to = r.condition == 'good' ? loc : stock.systemLocation(r.condition);
        final pid = il['product_id'] as String;
        stock.receive(txnId: rid, txnType: 'sales_return', productId: pid, locationId: to, qty: r.baseQty, value: c,
            reason: reason, by: actor.userId);
        if (settlement == 'replacement') {
          final iss = stock.issue(txnId: rid, txnType: 'replacement', productId: pid, locationId: loc, qty: r.baseQty,
              by: actor.userId);
          cost -= iss.cost; // net cost movement for replacement
        }
        db.exec('UPDATE invoice_lines SET returned_base_qty = returned_base_qty + ? WHERE id = ?', [r.baseQty, il['id']]);
        db.insert('sales_return_lines', {
          'id': Ids.newId(), 'return_id': rid, 'invoice_line_id': il['id'], 'product_id': pid, 'base_qty': r.baseQty,
          'condition': r.condition, 'amount': settlement == 'replacement' ? 0 : amt, 'cost': c,
        });
        final ct = db.scalar<String>('SELECT container_type_id FROM products WHERE id = ?', [pid]);
        if (ct != null && settlement != 'replacement') containerBack[(ct, to)] = (containerBack[(ct, to)] ?? 0) + r.baseQty;
      }
      final cust = inv['customer_id'] as String;
      for (final e in containerBack.entries) {
        // Returned full bottles come back with their containers.
        containers.move(txnId: rid, txnType: 'sales_return', typeId: e.key.$1, from: Holder.customer(cust),
            to: Holder.location(e.key.$2, 'full'), qty: e.value, by: actor.userId, allowNegative: true);
      }
      final jl = <JLine>[];
      if (settlement != 'replacement') {
        jl.add(JLine.dr(Acc.salesReturns, amount - taxBack, vehicleId: vehicleId));
        if (taxBack > 0) jl.add(JLine.dr(Acc.taxPayable, taxBack));
        if (settlement == 'credit_note') {
          jl.add(JLine.cr(Acc.receivable, amount, partyType: 'customer', partyId: cust));
        } else {
          jl.add(JLine.cr(ledger.accountForMethod(refundMethod, vehicleId: vehicleId), amount, vehicleId: vehicleId));
        }
      }
      if (cost > 0) {
        jl.addAll([JLine.dr(Acc.inventory, cost), JLine.cr(Acc.cogs, cost)]);
      } else if (cost < 0) {
        jl.addAll([JLine.dr(Acc.cogs, -cost), JLine.cr(Acc.inventory, -cost)]);
      }
      String? jid;
      if (jl.isNotEmpty) {
        jid = ledger.post(date: ctx.today(), sourceType: 'sales_return', sourceId: rid, sourceKey: 'sales_return:$rid',
            memo: 'Sales return ${inv['invoice_no']}: $reason', createdBy: actor.userId, lines: jl);
        // The profit of a bill from before "profit from" was set to 0 already.
        if (ledger.beforeProfitStart(inv['date'] as String, inv['created_at'] as String?)) {
          ledger.keepOldProfit(jid, createdBy: actor.userId, opposite: true);
        }
      }
      db.insert('sales_returns', {
        'id': rid, 'return_no': ctx.docNo('sreturn', 'SR-'), 'invoice_id': invoiceId, 'customer_id': cust,
        'date': ctx.today(), 'location_id': loc, 'reason': reason, 'settlement': settlement,
        'total': settlement == 'replacement' ? 0 : amount, 'journal_id': jid, 'authorized_by': approver.userId,
        'vehicle_id': vehicleId, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      if (settlement == 'credit_note') {
        db.insert('credit_notes', {
          'id': Ids.newId(), 'note_no': ctx.docNo('cnote', 'CN-'), 'customer_id': cust, 'date': ctx.today(),
          'amount': amount, 'reason': reason, 'source': 'sales_return', 'ref_id': rid, 'journal_id': jid,
          'created_by': actor.userId, 'created_at': ctx.now(),
        });
      }
      if (settlement == 'cash_refund') {
        db.insert('customer_refunds', {
          'id': Ids.newId(), 'refund_no': ctx.docNo('refund', 'RF-'), 'customer_id': cust, 'date': ctx.today(),
          'amount': amount, 'method': refundMethod, 'account_id': ledger.accountForMethod(refundMethod, vehicleId: vehicleId),
          'reason': reason, 'kind': 'sales_return', 'ref_id': rid, 'vehicle_id': vehicleId, 'journal_id': jid,
          'created_by': actor.userId, 'created_at': ctx.now(),
        });
      }
      ctx.audit(actor, 'sales.return', entity: 'sales_return', entityId: rid,
          details: {'invoice': inv['invoice_no'], 'amount': amount, 'settlement': settlement, 'authorized_by': approver.userId});
      return rid;
    });
  }

  /// Manual credit note (allowance) without goods coming back.
  String creditNote(Actor actor, {required String customerId, required int amount, required String reason, String? date}) {
    actor.require(Perm.returnAuthorize);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    return db.tx(() {
      final id = Ids.newId();
      final jid = ledger.post(date: date ?? ctx.today(), sourceType: 'credit_note', sourceId: id, sourceKey: 'credit_note:$id',
          memo: 'Credit note: $reason', createdBy: actor.userId, lines: [
        JLine.dr(Acc.salesReturns, amount),
        JLine.cr(Acc.receivable, amount, partyType: 'customer', partyId: customerId),
      ]);
      db.insert('credit_notes', {
        'id': id, 'note_no': ctx.docNo('cnote', 'CN-'), 'customer_id': customerId, 'date': date ?? ctx.today(),
        'amount': amount, 'reason': reason, 'source': 'manual', 'journal_id': jid, 'created_by': actor.userId,
        'created_at': ctx.now(),
      });
      ctx.audit(actor, 'credit_note', entity: 'customer', entityId: customerId, details: {'amount': amount});
      return id;
    });
  }

  /// Refund of a customer's advance (credit balance).
  String refundAdvance(Actor actor, {required String customerId, required int amount, String method = 'cash',
      required String reason, String? vehicleId, String? date}) {
    actor.require(Perm.refunds);
    ctx.guardWrite();
    final bal = customers.balance(customerId);
    require(amount > 0 && -bal >= amount, 'refund_exceeds', 'Customer advance is only ${Money.format(bal < 0 ? -bal : 0)}');
    return db.tx(() {
      final id = Ids.newId();
      final acct = ledger.accountForMethod(method, vehicleId: vehicleId);
      final jid = ledger.post(date: date ?? ctx.today(), sourceType: 'refund', sourceId: id, sourceKey: 'refund:$id',
          memo: 'Advance refund: $reason', createdBy: actor.userId, lines: [
        JLine.dr(Acc.receivable, amount, partyType: 'customer', partyId: customerId),
        JLine.cr(acct, amount, vehicleId: vehicleId),
      ]);
      db.insert('customer_refunds', {
        'id': id, 'refund_no': ctx.docNo('refund', 'RF-'), 'customer_id': customerId, 'date': date ?? ctx.today(),
        'amount': amount, 'method': method, 'account_id': acct, 'reason': reason, 'kind': 'advance',
        'vehicle_id': vehicleId, 'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'refund.advance', entity: 'customer', entityId: customerId, details: {'amount': amount});
      return id;
    });
  }

  /// Cancels an invoice by reversal entries. Only allowed when there are
  /// no returns and no later recoveries allocated to it; payments taken
  /// with the invoice are reversed too. The invoice row stays, marked.
  void cancelInvoice(Actor actor, String invoiceId, String reason, {Actor? approver}) {
    (approver ?? actor).require(Perm.accountingReverse);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final inv = db.one('SELECT * FROM invoices WHERE id = ?', [invoiceId]);
    require(inv != null && inv['status'] == 'posted', 'invoice_missing', 'Invoice not found or already cancelled');
    require(db.one('SELECT 1 FROM sales_returns WHERE invoice_id = ?', [invoiceId]) == null, 'has_returns',
        'Goods were returned on this bill. Delete the return first');
    require(db.one("SELECT 1 FROM receipt_allocations a JOIN receipts r ON r.id = a.receipt_id WHERE a.invoice_id = ? AND r.kind <> 'sale_payment'",
            [invoiceId]) == null,
        'has_recoveries', 'Recoveries are allocated to this invoice');
    require(db.one("SELECT 1 FROM vehicle_closings WHERE vehicle_id = ? AND date = ? AND status = 'approved'",
            [inv!['vehicle_id'], inv['date']]) == null,
        'closing_locked', 'Daily closing for this vehicle is approved and locked');
    db.tx(() {
      ledger.reverse(inv['journal_id'] as String, date: ctx.today(), reason: reason, createdBy: actor.userId);
      // A bill from before "profit from" had its profit set to 0 already.
      if (ledger.beforeProfitStart(inv['date'] as String, inv['created_at'] as String?)) {
        ledger.keepOldProfit(inv['journal_id'] as String, createdBy: actor.userId);
      }
      for (final r in db.query("SELECT * FROM receipts WHERE invoice_id = ? AND kind = 'sale_payment' AND status = 'posted'", [invoiceId])) {
        ledger.reverse(r['journal_id'] as String, date: ctx.today(), reason: reason, createdBy: actor.userId);
        db.exec("UPDATE receipts SET status = 'reversed' WHERE id = ?", [r['id']]);
        db.exec('DELETE FROM receipt_allocations WHERE receipt_id = ?', [r['id']]);
      }
      // Stock back to the original location at original cost.
      final loc = inv['location_id'] as String;
      for (final m in db.query("SELECT * FROM stock_movements WHERE txn_id = ? AND txn_type IN ('sale','free_goods')", [invoiceId])) {
        stock.receive(txnId: 'cancel:$invoiceId', txnType: 'invoice_cancel', productId: m['product_id'] as String,
            locationId: loc, qty: m['qty'] as int, value: m['value'] as int, batchId: m['batch_id'] as String,
            by: actor.userId, reason: reason);
      }
      for (final m in db.query('SELECT * FROM container_movements WHERE txn_id = ?', [invoiceId])) {
        containers.move(txnId: 'cancel:$invoiceId', txnType: 'invoice_cancel', typeId: m['container_type_id'] as String,
            from: Holder(m['to_holder_type'] as String, m['to_holder_id'] as String, m['to_state'] as String),
            to: Holder(m['from_holder_type'] as String, m['from_holder_id'] as String, m['from_state'] as String),
            qty: m['qty'] as int, by: actor.userId, allowNegative: true);
      }
      for (final l in db.query('SELECT * FROM invoice_lines WHERE invoice_id = ? AND order_line_id IS NOT NULL', [invoiceId])) {
        db.exec('UPDATE order_lines SET delivered_base_qty = delivered_base_qty - ? WHERE id = ?', [l['base_qty'], l['order_line_id']]);
      }
      db.exec("UPDATE invoices SET status = 'cancelled' WHERE id = ?", [invoiceId]);
      if (inv['order_id'] != null) {
        final dl = db.intOf('SELECT COALESCE(SUM(delivered_base_qty),0) FROM order_lines WHERE order_id = ?', [inv['order_id']]);
        if (dl == 0) db.exec("UPDATE orders SET status = 'loaded', rev = rev + 1 WHERE id = ?", [inv['order_id']]);
      }
      ctx.audit(actor, 'invoice.cancel', entity: 'invoice', entityId: invoiceId,
          details: {'no': inv['invoice_no'], 'amount': inv['total'], 'reason': reason, if (approver != null) 'approved_by': approver.displayName});
    });
  }

  /// Cancels a recovery or advance receipt by a reversal entry; the
  /// customer owes the amount again. Payments taken with an invoice are
  /// cancelled with the invoice.
  void cancelReceipt(Actor actor, String receiptId, String reason) {
    actor.require(Perm.accountingReverse);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final r = db.one('SELECT * FROM receipts WHERE id = ?', [receiptId]);
    require(r != null && r['status'] == 'posted', 'receipt_missing', 'Receipt not found or already cancelled');
    require(r!['kind'] != 'sale_payment', 'sale_payment', 'This payment was taken with an invoice; cancel the invoice instead');
    ctx.ensureVehicleDayOpen(r['vehicle_id'] as String?, r['date'] as String);
    db.tx(() {
      ledger.reverse(r['journal_id'] as String, date: ctx.today(), reason: reason, createdBy: actor.userId);
      db.exec("UPDATE receipts SET status = 'reversed' WHERE id = ?", [receiptId]);
      db.exec('DELETE FROM receipt_allocations WHERE receipt_id = ?', [receiptId]);
      ctx.audit(actor, 'receipt.cancel', entity: 'receipt', entityId: receiptId,
          details: {'no': r['receipt_no'], 'amount': r['amount'], 'reason': reason});
    });
  }

  // ---------- wrong entries deleted by the Owner/Admin (1.4.23) ----------
  // The entry is gone from every list; the change log keeps who, when and
  // how much.

  Row _wrong(Actor actor, String table, String id, String reason) {
    actor.require(Perm.setup);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final r = db.one('SELECT x.*, c.name customer FROM $table x JOIN customers c ON c.id = x.customer_id WHERE x.id = ?', [id]);
    require(r != null, 'not_found', 'Entry not found or already deleted');
    return r!;
  }

  void _logDelete(Actor actor, String what, Row r, String no, int amount, String reason, int? newAmount) =>
      ctx.audit(actor, '$what.${newAmount == null ? 'delete' : 'edit'}', entity: 'customer', entityId: r['customer_id'] as String,
          details: {'no': r[no], 'customer': r['customer'], 'amount': amount, 'new_amount': ?newAmount, 'reason': reason});

  /// Deletes a wrong Khata discount, or puts [newAmount] in its place.
  void deleteCreditNote(Actor actor, String id, String reason, {int? newAmount}) {
    final n = _wrong(actor, 'credit_notes', id, reason);
    require(n['source'] == 'manual', 'has_return', 'This belongs to a returned sale. Delete the return instead');
    final jid = n['journal_id'] as String;
    db.tx(() {
      final left = ledger.profitLeftOut(jid);
      ledger.takeBack(jid, reason: reason, createdBy: actor.userId);
      db.exec('DELETE FROM credit_notes WHERE id = ?', [id]);
      if (newAmount != null) {
        ledger.remake(jid, () {
          final now = creditNote(actor, customerId: n['customer_id'] as String, amount: newAmount, reason: n['reason'] as String, date: n['date'] as String);
          if (left) {
            ledger.keepOldProfit(db.one('SELECT journal_id FROM credit_notes WHERE id = ?', [now])!['journal_id'] as String,
                createdBy: actor.userId, opposite: true, date: n['date'] as String);
          }
        }, createdBy: actor.userId);
      }
      _logDelete(actor, 'khata_discount', n, 'note_no', n['amount'] as int, reason, newAmount);
    });
  }

  /// Deletes a wrong "Return advance", or puts [newAmount] in its place.
  void deleteRefund(Actor actor, String id, String reason, {int? newAmount}) {
    final n = _wrong(actor, 'customer_refunds', id, reason);
    require(n['kind'] == 'advance', 'has_return', 'This belongs to another entry. Delete that one instead');
    ctx.ensureVehicleDayOpen(n['vehicle_id'] as String?, n['date'] as String);
    final jid = n['journal_id'] as String;
    db.tx(() {
      ledger.takeBack(jid, reason: reason, createdBy: actor.userId);
      db.exec('DELETE FROM customer_refunds WHERE id = ?', [id]);
      if (newAmount != null) {
        ledger.remake(jid, () => refundAdvance(actor, customerId: n['customer_id'] as String, amount: newAmount, method: n['method'] as String,
            reason: n['reason'] as String, vehicleId: n['vehicle_id'] as String?, date: n['date'] as String), createdBy: actor.userId);
      }
      _logDelete(actor, 'return_advance', n, 'refund_no', n['amount'] as int, reason, newAmount);
    });
  }

  /// Deletes a wrong sale return: the khata (or the cash given back) and the
  /// bill are as before it, and the goods go out of stock again. Refused when
  /// those goods are no longer there.
  void deleteReturn(Actor actor, String id, String reason) {
    final r = _wrong(actor, 'sales_returns', id, reason);
    ctx.ensureVehicleDayOpen(r['vehicle_id'] as String?, r['date'] as String);
    final jid = r['journal_id'] as String?;
    final left = jid != null && ledger.profitLeftOut(jid);
    db.tx(() {
      final moves = db.query("SELECT rowid rid, * FROM stock_movements WHERE txn_id = ? AND txn_type IN ('sales_return','replacement') "
          "ORDER BY CASE txn_type WHEN 'replacement' THEN 0 ELSE 1 END, rowid", [id]);
      // What the return put into stock value, and what goes out of it now.
      var put = 0, out = 0;
      for (final m in moves) {
        final pid = m['product_id'] as String, n = m['qty'] as int, v = m['value'] as int, batch = m['batch_id'] as String;
        final back = m['txn_type'] == 'sales_return';
        put += back ? v : -v;
        // Stock set to 0 by a fresh start since then: these goods are out already.
        if (stock.clearedSince(pid, m['rid'] as int)) continue;
        if (!back) {
          stock.receive(txnId: 'rdelete:$id', txnType: 'return_delete', productId: pid, locationId: m['from_location_id'] as String,
              qty: n, value: v, batchId: batch, by: actor.userId, reason: reason);
          out -= v;
          continue;
        }
        final loc = m['to_location_id'] as String, have = stock.onHand(pid, loc, batchId: batch);
        if (have < n) {
          throw ValidationError('goods_gone', '${products.get(pid)['name']}: ${products.describeQty(pid, n)} came back with this return but only '
              '${products.describeQty(pid, have < 0 ? 0 : have)} is in stock now (the rest is sold or moved), so it cannot be deleted');
        }
        out += stock.issue(txnId: 'rdelete:$id', txnType: 'return_delete', productId: pid, locationId: loc, qty: n, batchId: batch,
            by: actor.userId, reason: reason).cost;
      }
      for (final m in db.query('SELECT * FROM container_movements WHERE txn_id = ?', [id])) {
        containers.move(txnId: 'rdelete:$id', txnType: 'return_delete', typeId: m['container_type_id'] as String,
            from: Holder(m['to_holder_type'] as String, m['to_holder_id'] as String, m['to_state'] as String),
            to: Holder(m['from_holder_type'] as String, m['from_holder_id'] as String, m['from_state'] as String),
            qty: m['qty'] as int, by: actor.userId, allowNegative: true);
      }
      if (jid != null) ledger.takeBack(jid, reason: reason, createdBy: actor.userId);
      // The average cost may have changed since: the books follow the stock.
      if (out != put) {
        final other = left ? Acc.openingEquity : Acc.cogs, d = out - put;
        ledger.post(date: ctx.today(), sourceType: 'return_cost', sourceId: id, sourceKey: 'return_cost:$id',
            memo: 'Stock cost of deleted return ${r['return_no']}', createdBy: actor.userId,
            lines: d > 0 ? [JLine.dr(other, d), JLine.cr(Acc.inventory, d)] : [JLine.dr(Acc.inventory, -d), JLine.cr(other, -d)]);
      }
      final lines = db.query('SELECT * FROM sales_return_lines WHERE return_id = ?', [id]);
      for (final l in lines) {
        db.exec('UPDATE invoice_lines SET returned_base_qty = returned_base_qty - ? WHERE id = ?', [l['base_qty'], l['invoice_line_id']]);
      }
      db.exec("DELETE FROM credit_notes WHERE ref_id = ? AND source = 'sales_return'", [id]);
      db.exec("DELETE FROM customer_refunds WHERE ref_id = ? AND kind = 'sales_return'", [id]);
      db.exec('DELETE FROM sales_return_lines WHERE return_id = ?', [id]);
      db.exec('DELETE FROM sales_returns WHERE id = ?', [id]);
      _logDelete(actor, 'sale_return', r, 'return_no', r['total'] as int, reason, null);
    });
  }

  Row invoice(String id) {
    final r = db.one('SELECT i.*, c.name customer_name, c.shop_name, c.mobile, c.address FROM invoices i '
        'JOIN customers c ON c.id = i.customer_id WHERE i.id = ?', [id]);
    if (r == null) throw ValidationError('invoice_missing', 'Invoice not found');
    return r;
  }

  List<Row> invoiceLines(String id) => db.query(
      'SELECT l.*, p.name product, p.name_ur product_ur FROM invoice_lines l JOIN products p ON p.id = l.product_id '
      'WHERE l.invoice_id = ?', [id]);

  List<Row> invoices({String? from, String? to, String? customerId, String? vehicleId, int limit = 1000}) => db.query(
      'SELECT i.*, c.name customer_name FROM invoices i JOIN customers c ON c.id = i.customer_id WHERE 1=1 '
      '${from == null ? '' : 'AND i.date >= ? '}${to == null ? '' : 'AND i.date <= ? '}'
      '${customerId == null ? '' : 'AND i.customer_id = ? '}${vehicleId == null ? '' : 'AND i.vehicle_id = ? '}'
      'ORDER BY i.date DESC, i.invoice_no DESC LIMIT ?',
      [?from, ?to, ?customerId, ?vehicleId, limit]);
}
