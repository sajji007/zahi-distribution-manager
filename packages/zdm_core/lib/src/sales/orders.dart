import 'dart:convert';

import '../context.dart';
import '../db/database.dart';
import '../inventory/stock.dart';
import '../parties/parties.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import 'sales.dart';

abstract class OrderStatus {
  static const draft = 'draft';
  static const booked = 'booked';
  static const approved = 'approved';
  static const packed = 'packed';
  static const loaded = 'loaded';
  static const outForDelivery = 'out_for_delivery';
  static const partiallyDelivered = 'partially_delivered';
  static const delivered = 'delivered';
  static const returned = 'returned';
  static const cancelled = 'cancelled';
  static const all = [
    draft, booked, approved, packed, loaded, outForDelivery, partiallyDelivered, delivered, returned, cancelled
  ];
}

/// Pre-sales order booking. Approval reserves warehouse stock; loading
/// moves it to a vehicle; delivery creates exactly one invoice per
/// delivery key, so an order cannot be invoiced twice for the same goods.
class OrderService {
  final Ctx ctx;
  final SalesService sales;
  final StockService stock;
  final CustomerService customers;
  OrderService(this.ctx, this.sales, this.stock, this.customers);
  ZdmDatabase get db => ctx.db;

  String create(Actor actor, {String? id, required String customerId, required List<SaleLineInput> lines,
      String? deliveryDate, String? notes, bool book = true, Actor? creditApprover, String? orderNo, String? deviceId}) {
    actor.require(Perm.ordersCreate);
    ctx.guardWrite();
    final oid = id ?? Ids.newId();
    if (db.one('SELECT 1 FROM orders WHERE id = ?', [oid]) != null) return oid; // idempotent
    require(lines.isNotEmpty, 'no_lines', 'Add at least one product');
    final cust = customers.get(customerId);
    customers.checkAccess(actor, cust);
    require(cust['archived'] == 0, 'customer_archived', 'Customer is archived');
    final draft = sales.price(actor, customerId: customerId, lines: lines, approver: creditApprover);
    String? override;
    if (draft.creditLimit > 0 && draft.previousBalance + draft.total > draft.creditLimit) {
      final a = creditApprover ?? actor;
      if (!a.can(Perm.creditOverride)) {
        throw ValidationError('credit_limit',
            'Credit limit ${Money.format(draft.creditLimit)} would be exceeded${actor.can(Perm.balanceView) ? ' (balance ${Money.format(draft.previousBalance)} + order ${Money.format(draft.total)})' : ''}');
      }
      override = a.userId;
    }
    return db.tx(() {
      db.insert('orders', {
        'id': oid, 'order_no': orderNo ?? ctx.docNo('order', 'ORD-'), 'customer_id': customerId,
        'salesman_id': actor.staffId ?? cust['salesman_id'], 'route_id': cust['route_id'], 'date': ctx.today(),
        'delivery_date': deliveryDate, 'status': book ? OrderStatus.booked : OrderStatus.draft, 'notes': notes,
        'subtotal': draft.subtotal, 'discount': draft.discount, 'total': draft.total, 'credit_override_by': override,
        'device_id': deviceId ?? actor.deviceId, 'created_by': actor.userId, 'created_at': ctx.now(), 'updated_at': ctx.now(),
      });
      for (final l in draft.lines) {
        db.insert('order_lines', {
          'id': l.input.lineId ?? Ids.newId(), 'order_id': oid, 'product_id': l.input.productId, 'unit_id': l.input.unitId,
          'unit_name': l.unit['name'], 'factor': l.unit['factor'], 'qty': l.input.qty, 'base_qty': l.baseQty,
          'price': l.price, 'discount': l.input.discount, 'free_base_qty': l.freeBaseQty, 'scheme_id': l.scheme.schemeId,
        });
      }
      ctx.audit(actor, 'order.create', entity: 'order', entityId: oid, details: {'total': draft.total});
      return oid;
    });
  }

  Row get(String id) {
    final r = db.one('SELECT o.*, c.name customer_name FROM orders o JOIN customers c ON c.id = o.customer_id WHERE o.id = ?', [id]);
    if (r == null) throw ValidationError('order_missing', 'Order not found');
    return r;
  }

  List<Row> lines(String orderId) => db.query(
      'SELECT l.*, p.name product FROM order_lines l JOIN products p ON p.id = l.product_id WHERE order_id = ?', [orderId]);

  void _status(Actor actor, String id, String to, List<String> fromAllowed) {
    final o = get(id);
    require(fromAllowed.contains(o['status']), 'bad_status', 'Order is ${o['status']}; cannot change to $to');
    db.exec('UPDATE orders SET status = ?, updated_at = ?, rev = rev + 1 WHERE id = ?', [to, ctx.now(), id]);
    ctx.audit(actor, 'order.$to', entity: 'order', entityId: id);
  }

  void book(Actor actor, String id) {
    actor.require(Perm.ordersCreate);
    _status(actor, id, OrderStatus.booked, [OrderStatus.draft]);
  }

  /// Approves and reserves stock (including free goods) in [warehouseId].
  void approve(Actor actor, String id, String warehouseId) {
    actor.require(Perm.ordersApprove);
    ctx.guardWrite();
    db.tx(() {
      _status(actor, id, OrderStatus.approved, [OrderStatus.booked, OrderStatus.draft]);
      final needs = <String, int>{};
      for (final l in lines(id)) {
        needs[l['product_id'] as String] = (needs[l['product_id']] ?? 0) + (l['base_qty'] as int) + (l['free_base_qty'] as int);
      }
      for (final e in needs.entries) {
        stock.reserve(id, e.key, warehouseId, e.value, allowNegative: stock.negativeAllowed(actor));
      }
    });
  }

  void pack(Actor actor, String id) {
    actor.require(Perm.loadingManage);
    _status(actor, id, OrderStatus.packed, [OrderStatus.approved]);
  }

  void outForDelivery(Actor actor, String id) {
    actor.require(Perm.salesCreate);
    _status(actor, id, OrderStatus.outForDelivery, [OrderStatus.loaded]);
  }

  void cancel(Actor actor, String id, String reason) {
    actor.require(Perm.ordersApprove);
    ctx.guardWrite();
    require(reason.trim().isNotEmpty, 'reason_required', 'Reason required');
    db.tx(() {
      _status(actor, id, OrderStatus.cancelled,
          [OrderStatus.draft, OrderStatus.booked, OrderStatus.approved, OrderStatus.packed]);
      stock.releaseReservations(id);
      db.exec('UPDATE orders SET notes = COALESCE(notes,\'\') || ? WHERE id = ?', ['\nCancelled: $reason', id]);
    });
  }

  /// Delivery of a loaded order from the vehicle. [delivered] maps order
  /// line id → delivered base qty (missing = full line). Creates one
  /// invoice; [deliveryKey] (from the device) blocks double processing.
  String deliver(Actor actor, String orderId, {required String locationId, Map<String, int>? delivered,
      List<PaymentInput> payments = const [], Map<String, int> emptiesCollected = const {}, String? deliveryKey,
      String? invoiceId, String? signaturePath, String? photoPath, Actor? creditApprover}) {
    actor.require(Perm.salesCreate);
    final o = get(orderId);
    final key = deliveryKey ?? 'order:$orderId:${db.intOf('SELECT COUNT(*) FROM invoices WHERE order_id = ?', [orderId]) + 1}';
    final prior = db.one('SELECT id FROM invoices WHERE delivery_key = ?', [key]);
    if (prior != null) return prior['id'] as String;
    require([OrderStatus.loaded, OrderStatus.outForDelivery, OrderStatus.partiallyDelivered, OrderStatus.approved,
          OrderStatus.packed].contains(o['status']),
        'bad_status', 'Order is ${o['status']} and cannot be delivered');
    final ls = <SaleLineInput>[];
    for (final l in lines(orderId)) {
      final remaining = (l['base_qty'] as int) - (l['delivered_base_qty'] as int);
      if (remaining <= 0) continue;
      final want = delivered == null ? remaining : (delivered[l['id']] ?? 0);
      if (want <= 0) continue;
      require(want <= remaining, 'over_delivery', 'Delivering more than ordered for ${l['product']}');
      final factor = l['factor'] as int;
      // Deliver in the ordered unit when it divides evenly, else in base unit.
      final useUnit = want % factor == 0;
      final unitId = useUnit ? l['unit_id'] as String : db.scalar<String>(
          'SELECT id FROM product_units WHERE product_id = ? AND is_base = 1', [l['product_id']])!;
      final qty = useUnit ? want ~/ factor : want;
      final unitPrice = useUnit ? l['price'] as int : (l['price'] as int) ~/ factor;
      ls.add(SaleLineInput(productId: l['product_id'] as String, unitId: unitId, qty: qty, price: unitPrice,
          discount: Money.mulDiv(l['discount'] as int, want, l['base_qty'] as int), orderLineId: l['id'] as String));
    }
    require(ls.isNotEmpty, 'nothing_to_deliver', 'Nothing left to deliver on this order');
    // Order prices were approved at booking; delivery keeps them.
    final pricing = Actor(
        userId: actor.userId, displayName: actor.displayName, roleName: actor.roleName,
        permissions: {...actor.permissions, Perm.priceOverride, Perm.salesDiscount, Perm.setup}, staffId: actor.staffId,
        deviceId: actor.deviceId);
    return db.tx(() {
      final iid = sales.createInvoice(pricing, id: invoiceId, customerId: o['customer_id'] as String, kind: 'order',
          locationId: locationId, orderId: orderId, deliveryKey: key, lines: ls, payments: payments,
          emptiesCollected: emptiesCollected, signaturePath: signaturePath, photoPath: photoPath,
          creditApprover: creditApprover ?? (o['credit_override_by'] != null ? Actor.system() : null));
      // Only what was delivered leaves the reservation; the rest of a
      // partly delivered order stays reserved.
      final byProduct = <String, int>{};
      for (final l in lines(orderId)) {
        final now = db.intOf('SELECT COALESCE(SUM(base_qty),0) FROM invoice_lines WHERE invoice_id = ? AND order_line_id = ?',
            [iid, l['id']]);
        if (now > 0) byProduct[l['product_id'] as String] = (byProduct[l['product_id'] as String] ?? 0) + now;
      }
      byProduct.forEach((pid, q) => stock.consumeReservation(orderId, pid, q));
      if (lines(orderId).every((l) => (l['delivered_base_qty'] as int) >= (l['base_qty'] as int))) {
        stock.releaseReservations(orderId, status: 'consumed');
      }
      return iid;
    });
  }

  /// Office edits a booked order before billing: new lines replace the old.
  void updateLines(Actor actor, String id, List<SaleLineInput> newLines) {
    actor.require(Perm.ordersApprove);
    ctx.guardWrite();
    final o = get(id);
    require([OrderStatus.draft, OrderStatus.booked].contains(o['status']), 'bad_status', 'Only a booked order can be edited');
    require(newLines.isNotEmpty, 'no_lines', 'Add at least one product');
    final draft = sales.price(actor, customerId: o['customer_id'] as String, lines: newLines);
    db.tx(() {
      db.exec('DELETE FROM order_lines WHERE order_id = ?', [id]);
      for (final l in draft.lines) {
        db.insert('order_lines', {
          'id': Ids.newId(), 'order_id': id, 'product_id': l.input.productId, 'unit_id': l.input.unitId,
          'unit_name': l.unit['name'], 'factor': l.unit['factor'], 'qty': l.input.qty, 'base_qty': l.baseQty,
          'price': l.price, 'discount': l.input.discount, 'free_base_qty': l.freeBaseQty, 'scheme_id': l.scheme.schemeId,
        });
      }
      db.exec('UPDATE orders SET subtotal = ?, discount = ?, total = ?, updated_at = ?, rev = rev + 1 WHERE id = ?',
          [draft.subtotal, draft.discount, draft.total, ctx.now(), id]);
      ctx.audit(actor, 'order.edit', entity: 'order', entityId: id, details: {'total': [o['total'], draft.total]});
    });
  }

  /// Office finalizes: every picked booked order becomes a bill from
  /// [warehouseId] in one go. Returns the new invoice ids; an order that
  /// fails (no stock, credit limit) is skipped and listed in [failed].
  List<String> billAll(Actor actor, List<String> orderIds, String warehouseId, {Map<String, String>? failed}) {
    actor.require(Perm.ordersApprove);
    actor.require(Perm.salesCreate);
    final out = <String>[];
    for (final id in orderIds) {
      try {
        db.tx(() {
          final o = get(id);
          if ([OrderStatus.draft, OrderStatus.booked].contains(o['status'])) approve(actor, id, warehouseId);
          out.add(deliver(actor, id, locationId: warehouseId));
        });
      } on ZdmException catch (e) {
        failed?[id] = e.message;
      }
    }
    return out;
  }

  void deliveryFailed(Actor actor, String orderId, String reason) {
    actor.require(Perm.salesCreate);
    require(reason.trim().isNotEmpty, 'reason_required', 'Reason required');
    db.insert('delivery_failures', {
      'id': Ids.newId(), 'order_id': orderId, 'date': ctx.today(), 'reason': reason, 'created_by': actor.userId,
      'created_at': ctx.now(),
    });
    ctx.audit(actor, 'order.delivery_failed', entity: 'order', entityId: orderId, details: {'reason': reason});
  }

  /// Marks the rest of an order as returned (goods stay on the vehicle and
  /// come back to the warehouse at unloading).
  void markReturned(Actor actor, String orderId, String reason) {
    actor.require(Perm.salesCreate);
    deliveryFailed(actor, orderId, reason);
    _status(actor, orderId, OrderStatus.returned,
        [OrderStatus.loaded, OrderStatus.outForDelivery, OrderStatus.partiallyDelivered]);
  }

  List<Row> list({String? status, String? date, String? customerId}) => db.query(
      'SELECT o.*, c.name customer_name FROM orders o JOIN customers c ON c.id = o.customer_id WHERE 1=1 '
      '${status == null ? '' : 'AND o.status = ? '}${date == null ? '' : 'AND (o.delivery_date = ? OR o.date = ?) '}'
      '${customerId == null ? '' : 'AND o.customer_id = ? '}ORDER BY o.created_at DESC',
      [?status, ?date, if (date != null) date, ?customerId]);

  String summary(String id) => jsonEncode(get(id));
}
