import '../context.dart';
import '../db/database.dart';
import '../parties/parties.dart';
import '../sales/orders.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import '../vehicles/vehicles.dart';

/// Reasons an order booker can pick when a shop gives no order.
const noOrderReasons = <String>[
  'Shop closed',
  'Stock still available',
  'Owner not present',
  'Payment pending',
  'Rate issue',
  'Buying from another company',
  'Other',
];

/// Shop visits by order bookers and salesmen: one row per visit with the
/// outcome (order / sale / recovery / no order + reason) and GPS point.
class VisitService {
  final Ctx ctx;
  final CustomerService customers;
  VisitService(this.ctx, this.customers);
  ZdmDatabase get db => ctx.db;

  static const outcomes = ['order', 'sale', 'recovery', 'no_order'];

  /// Saves a visit. Idempotent on [id] (phones resend after a cut sync).
  String log(Actor actor, {String? id, required String customerId, required String outcome, String? reason,
      String? orderId, int amount = 0, String? notes, double? lat, double? lng, String? date, String? at, String? deviceId}) {
    actor.require(Perm.visitsCreate);
    ctx.guardWrite();
    final vid = id ?? Ids.newId();
    if (db.one('SELECT 1 FROM visits WHERE id = ?', [vid]) != null) return vid;
    require(outcomes.contains(outcome), 'bad_outcome', 'Unknown visit result');
    if (outcome == 'no_order') require((reason ?? '').trim().isNotEmpty, 'reason_required', 'Pick why there was no order');
    final c = customers.get(customerId);
    customers.checkAccess(actor, c);
    db.insert('visits', {
      'id': vid, 'customer_id': customerId, 'user_id': actor.userId, 'staff_id': actor.staffId,
      'device_id': deviceId ?? actor.deviceId, 'route_id': c['route_id'], 'date': date ?? ctx.today(), 'at': at ?? ctx.now(),
      'lat': lat, 'lng': lng, 'outcome': outcome, 'reason': reason?.trim(), 'order_id': orderId, 'amount': amount,
      'notes': notes, 'created_at': ctx.now(),
    });
    // The first visit with a location also marks the shop on the map.
    if (lat != null && lng != null && c['lat'] == null) {
      db.exec('UPDATE customers SET lat = ?, lng = ?, rev = rev + 1 WHERE id = ?', [lat, lng, customerId]);
    }
    return vid;
  }

  List<Row> forDate(String date, {String? userId}) => db.query(
      'SELECT v.*, c.name customer_name, c.shop_name, u.display_name user_name FROM visits v '
      'JOIN customers c ON c.id = v.customer_id LEFT JOIN users u ON u.id = v.user_id '
      'WHERE v.date = ? ${userId == null ? '' : 'AND v.user_id = ? '}ORDER BY v.at',
      [date, ?userId]);

  /// Today's plan for a booker: customers of their routes due today (by
  /// visit days) in visit order, with what already happened today.
  List<Map<String, Object?>> routePlan(Actor actor, String date) {
    final wd = DateTime.parse(date).weekday.toString();
    final routes = db.query('SELECT * FROM routes WHERE active = 1').where((r) {
      final d = r['visit_days'] as String;
      return d.isEmpty || d.split(',').contains(wd);
    }).map((r) => r['id'] as String).toSet();
    final mine = customers.listFor(actor).where((c) => c['route_id'] != null && routes.contains(c['route_id'])).toList()
      ..sort((a, b) {
        final r = '${a['route_id']}'.compareTo('${b['route_id']}');
        return r != 0 ? r : (a['visit_seq'] as int).compareTo(b['visit_seq'] as int);
      });
    final done = {
      for (final v in db.query('SELECT customer_id, outcome FROM visits WHERE date = ? ORDER BY at', [date]))
        v['customer_id'] as String: v['outcome'] as String,
    };
    return [for (final c in mine) {...c, 'visit': done[c['id']]}];
  }
}

/// Dispatch: approved orders → a vehicle and its driver, with one loading
/// (load sheet) that moves the goods onto the vehicle. Then the delivery
/// board shows where every order stands.
class DispatchService {
  final Ctx ctx;
  final VehicleService vehicles;
  final OrderService orders;
  DispatchService(this.ctx, this.vehicles, this.orders);
  ZdmDatabase get db => ctx.db;

  List<Row> readyOrders() => db.query(
      "SELECT o.*, c.name customer_name, c.shop_name, c.address, r.name route_name FROM orders o "
      "JOIN customers c ON c.id = o.customer_id LEFT JOIN routes r ON r.id = o.route_id "
      "WHERE o.status IN ('approved','packed') ORDER BY r.name, c.visit_seq, o.created_at");

  /// Product totals for a set of orders (what to load on the vehicle).
  List<Map<String, Object?>> loadSummary(List<String> orderIds) {
    final by = <String, int>{};
    for (final l in vehicles.linesFromOrders(orderIds)) {
      by[l.productId] = (by[l.productId] ?? 0) + l.qty;
    }
    return [
      for (final e in by.entries)
        {
          'product_id': e.key, 'name': db.scalar<String>('SELECT name FROM products WHERE id = ?', [e.key]),
          'base_qty': e.value,
        }
    ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  }

  /// Creates and confirms the loading for [orderIds] on [vehicleId]. The
  /// orders become "loaded" on that vehicle; its phone sees them as its
  /// deliveries on the next sync.
  String dispatch(Actor actor, {required List<String> orderIds, required String vehicleId, required String warehouseId,
      String? notes}) {
    actor.require(Perm.dispatchManage);
    actor.require(Perm.loadingManage);
    require(orderIds.isNotEmpty, 'no_orders', 'Pick at least one order');
    for (final id in orderIds) {
      final o = orders.get(id);
      require(['approved', 'packed'].contains(o['status']), 'bad_status', 'Order ${o['order_no']} is ${o['status']}; approve it first');
    }
    final lines = vehicles.linesFromOrders(orderIds);
    require(lines.isNotEmpty, 'nothing_to_load', 'These orders have nothing left to load');
    return db.tx(() {
      final ld = vehicles.createLoading(actor, vehicleId: vehicleId, warehouseId: warehouseId, lines: lines,
          kind: db.one("SELECT 1 FROM loadings WHERE vehicle_id = ? AND date = ? AND status = 'confirmed'", [vehicleId, ctx.today()]) == null
              ? 'initial'
              : 'additional',
          notes: notes ?? 'Dispatch of ${orderIds.length} orders');
      vehicles.confirmLoading(actor, ld);
      for (final id in orderIds) {
        db.exec('UPDATE orders SET loading_id = ?, dispatched_at = ? WHERE id = ?', [ld, ctx.now(), id]);
      }
      ctx.audit(actor, 'dispatch', entity: 'loading', entityId: ld, details: {'orders': orderIds.length, 'vehicle': vehicleId});
      return ld;
    });
  }

  /// Every order on the road or finished on [date], for the delivery board.
  List<Row> board(String date) => db.query(
      "SELECT o.id, o.order_no, o.status, o.total, o.vehicle_id, o.dispatched_at, o.delivered_at, c.name customer_name, "
      "c.shop_name, c.mobile, v.number vehicle_no, "
      "(SELECT reason FROM delivery_failures f WHERE f.order_id = o.id ORDER BY f.created_at DESC LIMIT 1) last_failure, "
      "(SELECT COALESCE(SUM(i.total),0) FROM invoices i WHERE i.order_id = o.id) delivered_value "
      "FROM orders o JOIN customers c ON c.id = o.customer_id LEFT JOIN vehicles v ON v.id = o.vehicle_id "
      "WHERE o.status IN ('loaded','out_for_delivery','partially_delivered') "
      "OR (o.status IN ('delivered','returned') AND substr(o.updated_at,1,10) = ?) "
      "ORDER BY v.number, o.status, c.name",
      [date]);

  Map<String, int> boardCounts(String date) {
    final out = <String, int>{'on_road': 0, 'partial': 0, 'delivered': 0, 'returned': 0, 'failed_today': 0, 'pending_approval': 0,
      'ready': 0};
    for (final r in board(date)) {
      final s = r['status'] as String;
      if (s == OrderStatus.loaded || s == OrderStatus.outForDelivery) out['on_road'] = out['on_road']! + 1;
      if (s == OrderStatus.partiallyDelivered) out['partial'] = out['partial']! + 1;
      if (s == OrderStatus.delivered) out['delivered'] = out['delivered']! + 1;
      if (s == OrderStatus.returned) out['returned'] = out['returned']! + 1;
    }
    out['failed_today'] = db.intOf('SELECT COUNT(DISTINCT order_id) FROM delivery_failures WHERE date = ?', [date]);
    out['pending_approval'] = db.intOf("SELECT COUNT(*) FROM orders WHERE status IN ('booked','draft')");
    out['ready'] = db.intOf("SELECT COUNT(*) FROM orders WHERE status IN ('approved','packed')");
    return out;
  }
}

/// What the field team did on a day, per user: visits, productive visits,
/// orders, sales, recovery, target and where/when they were last seen.
class TeamService {
  final Ctx ctx;
  TeamService(this.ctx);
  ZdmDatabase get db => ctx.db;

  List<Map<String, Object?>> today(Actor actor, String date) {
    actor.require(Perm.teamView);
    final users = db.query(
        "SELECT u.id, u.display_name, u.staff_id, r.name role, COALESCE(s.daily_sales_target,0) target FROM users u "
        "JOIN roles r ON r.id = u.role_id LEFT JOIN staff s ON s.id = u.staff_id WHERE u.active = 1 "
        "AND (r.name IN ('Salesman','Order Booker','Delivery Driver') OR u.id IN (SELECT user_id FROM devices WHERE status = 'active')) "
        "ORDER BY r.name, u.display_name");
    return [
      for (final u in users)
        () {
          final id = u['id'] as String;
          final visits = db.intOf('SELECT COUNT(*) FROM visits WHERE date = ? AND user_id = ?', [date, id]);
          final productive = db.intOf("SELECT COUNT(*) FROM visits WHERE date = ? AND user_id = ? AND outcome <> 'no_order'", [date, id]);
          final orders = db.one('SELECT COUNT(*) n, COALESCE(SUM(total),0) v FROM orders WHERE date = ? AND created_by = ?', [date, id])!;
          final sales = db.intOf("SELECT COALESCE(SUM(total),0) FROM invoices WHERE date = ? AND created_by = ? AND status = 'posted'", [date, id]);
          final delivered = db.intOf(
              "SELECT COUNT(DISTINCT order_id) FROM invoices WHERE date = ? AND created_by = ? AND order_id IS NOT NULL", [date, id]);
          final recovery = db.intOf('SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND created_by = ?', [date, id]);
          final dev = db.one(
              "SELECT name, last_seen, last_lat, last_lng, last_loc_at, via FROM devices WHERE user_id = ? AND status = 'active' "
              "ORDER BY last_seen DESC LIMIT 1", [id]);
          return <String, Object?>{
            'user_id': id, 'name': u['display_name'], 'role': u['role'], 'visits': visits, 'productive': productive,
            'orders': orders['n'], 'order_value': orders['v'], 'sales': sales, 'delivered': delivered, 'recovery': recovery,
            'target': u['target'], 'achieved': (orders['v'] as int) + sales,
            'device': dev?['name'], 'last_seen': dev?['last_seen'], 'lat': dev?['last_lat'], 'lng': dev?['last_lng'],
            'loc_at': dev?['last_loc_at'], 'via': dev?['via'],
          };
        }()
    ];
  }

  /// Google Maps link for a point (opened by the app, never fetched).
  /// Cash each staff member holds: cash they collected (sales and
  /// recoveries) minus cash expenses they paid and cash handed to the office.
  List<Map<String, Object?>> staffCash(Actor actor) {
    actor.require(Perm.teamView);
    final users = db.query('SELECT u.id, u.display_name, r.name role FROM users u JOIN roles r ON r.id = u.role_id ORDER BY u.display_name');
    final out = <Map<String, Object?>>[];
    for (final u in users) {
      final id = u['id'] as String;
      final collected = db.intOf("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE created_by = ? AND method = 'cash' AND status = 'posted'", [id]);
      final spent = db.intOf("SELECT COALESCE(SUM(amount),0) FROM expenses WHERE created_by = ? AND method = 'cash' AND status = 'posted'", [id]);
      final handed = db.intOf("SELECT COALESCE(SUM(amount),0) FROM cash_handovers WHERE user_id = ? AND status = 'posted'", [id]) +
          db.intOf("SELECT COALESCE(SUM(handed_cash),0) FROM vehicle_closings WHERE submitted_by = ? AND status = 'approved'", [id]);
      if (collected == 0 && spent == 0 && handed == 0) continue;
      final last = db.one("SELECT h.date, h.amount, ru.display_name received_by FROM cash_handovers h LEFT JOIN users ru ON ru.id = h.received_by "
          "WHERE h.user_id = ? AND h.status = 'posted' ORDER BY h.created_at DESC LIMIT 1", [id]);
      out.add({
        'user_id': id, 'name': u['display_name'], 'role': u['role'], 'collected': collected, 'spent': spent,
        'handed': handed, 'in_hand': collected - spent - handed,
        'last_handover': last == null ? null : '${last['date']}: ${last['amount']} to ${last['received_by'] ?? '-'}',
      });
    }
    return out;
  }

  /// The office receives cash from a staff member (who brought it in and who took it).
  String receiveCash(Actor actor, {required String userId, required int amount, String? note, String? date}) {
    actor.require(Perm.closingApprove);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Amount must be more than zero');
    final id = Ids.newId();
    db.insert('cash_handovers', {
      'id': id, 'user_id': userId, 'date': date ?? ctx.today(), 'amount': amount, 'received_by': actor.userId,
      'note': note, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'cash.handover', entity: 'user', entityId: userId, details: {'amount': amount});
    return id;
  }

  void cancelHandover(Actor actor, String id, String reason) {
    actor.require(Perm.closingApprove);
    ctx.guardWrite();
    require(reason.trim().length >= 3, 'reason_required', 'Reason required');
    final h = db.one('SELECT h.amount, u.display_name staff FROM cash_handovers h LEFT JOIN users u ON u.id = h.user_id WHERE h.id = ?', [id]);
    db.exec("UPDATE cash_handovers SET status = 'cancelled', note = COALESCE(note,'') || ? WHERE id = ? AND status = 'posted'",
        [' (cancelled: $reason)', id]);
    ctx.audit(actor, 'cash.handover_cancel', entity: 'cash_handover', entityId: id,
        details: {'staff': h?['staff'], 'amount': h?['amount'], 'reason': reason});
  }

  /// Every money and order activity in one list, newest first, with who did
  /// it. Deleted entries are not listed; the change log has them (1.4.23).
  List<Row> activity(Actor actor, {required String from, required String to, String? userId}) {
    actor.require(Perm.reportsView);
    final u = userId == null ? '' : ' AND x.created_by = ?';
    final args = <Object?>[];
    for (var i = 0; i < 11; i++) {
      args.addAll([from, to]);
      if (userId != null) args.add(userId);
    }
    return db.query('''
SELECT y.*, us.display_name by_name FROM (
  SELECT 'invoice' type, x.id, x.invoice_no no, x.date, c.name party, x.total amount, x.status, x.created_by, x.created_at
    FROM invoices x JOIN customers c ON c.id = x.customer_id WHERE x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT CASE x.kind WHEN 'sale_payment' THEN 'payment' ELSE 'recovery' END, x.id, x.receipt_no, x.date, c.name, x.amount,
    x.status, x.created_by, x.created_at FROM receipts x JOIN customers c ON c.id = x.customer_id WHERE x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT 'expense', x.id, x.expense_no, x.date, ec.name, x.amount, x.status, x.created_by, x.created_at
    FROM expenses x JOIN expense_categories ec ON ec.id = x.category_id WHERE x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT 'order', x.id, x.order_no, x.date, c.name, x.total, x.status, x.created_by, x.created_at
    FROM orders x JOIN customers c ON c.id = x.customer_id WHERE x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT 'cash_handover', x.id, '', x.date, us2.display_name, x.amount, x.status, x.received_by, x.created_at
    FROM cash_handovers x LEFT JOIN users us2 ON us2.id = x.user_id WHERE x.date BETWEEN ? AND ?${userId == null ? '' : ' AND x.user_id = ?'}
  UNION ALL
  SELECT 'supplier_payment', x.id, x.payment_no, x.date, s.name, x.amount, CASE WHEN je.reversed_by IS NULL THEN 'posted' ELSE 'cancelled' END,
    x.created_by, x.created_at FROM supplier_payments x JOIN suppliers s ON s.id = x.supplier_id LEFT JOIN journal_entries je ON je.id = x.journal_id
    WHERE x.date BETWEEN ? AND ?${ctx.sinceFreshStart('x', 'supplier_from_at')}$u
  UNION ALL
  SELECT 'bank_transfer', je.id, je.entry_no, je.date, je.memo, (SELECT SUM(debit) FROM journal_lines l WHERE l.entry_id = je.id),
    CASE WHEN je.reversed_by IS NULL THEN 'posted' ELSE 'cancelled' END, je.created_by, je.created_at FROM journal_entries je
    WHERE je.source_type = 'manual' AND je.memo LIKE 'Cash to bank%' AND je.date BETWEEN ? AND ?${u.replaceAll('x.', 'je.')}
  UNION ALL
  SELECT 'credit_note', x.id, x.note_no, x.date, c.name, x.amount, 'posted', x.created_by, x.created_at
    FROM credit_notes x JOIN customers c ON c.id = x.customer_id WHERE x.source = 'manual' AND x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT 'sales_return', x.id, x.return_no, x.date, c.name, x.total, 'posted', x.created_by, x.created_at
    FROM sales_returns x JOIN customers c ON c.id = x.customer_id WHERE x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT 'refund', x.id, x.refund_no, x.date, c.name, x.amount, 'posted', x.created_by, x.created_at
    FROM customer_refunds x JOIN customers c ON c.id = x.customer_id WHERE x.kind = 'advance' AND x.date BETWEEN ? AND ?$u
  UNION ALL
  SELECT je.source_type, je.id, je.entry_no, je.date,
    COALESCE((SELECT c.name FROM journal_lines l JOIN customers c ON c.id = l.party_id WHERE l.entry_id = je.id AND l.party_type = 'customer'),
      (SELECT s.name FROM journal_lines l JOIN staff s ON s.id = l.party_id WHERE l.entry_id = je.id AND l.party_type = 'staff' LIMIT 1), je.memo),
    (SELECT SUM(debit) FROM journal_lines l WHERE l.entry_id = je.id),
    CASE WHEN je.reversed_by IS NULL THEN 'posted' ELSE 'cancelled' END, je.created_by, je.created_at FROM journal_entries je
    WHERE je.source_type IN ('settlement'${actor.can(Perm.totalsView) ? ",'money_set'" : ''}) AND je.date BETWEEN ? AND ?${u.replaceAll('x.', 'je.')}
) y LEFT JOIN users us ON us.id = y.created_by WHERE y.status NOT IN ('cancelled','reversed') ORDER BY y.created_at DESC LIMIT 500''', args);
  }

  /// Who changed or cancelled what (the audit log), newest first.
  List<Row> changes(Actor actor, {int limit = 200}) {
    actor.require(Perm.auditView);
    return db.query("SELECT a.at, a.action, a.entity, a.details, u.display_name by_name FROM audit_log a "
        "LEFT JOIN users u ON u.id = a.user_id WHERE a.action NOT IN ('login') ORDER BY a.at DESC LIMIT ?", [limit]);
  }

  static String mapLink(double lat, double lng) => 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
}
