import 'dart:convert';

import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../inventory/stock.dart';
import '../parties/parties.dart';
import '../security/permissions.dart';
import '../staff/commission.dart';
import '../util/common.dart';

/// Read-only reports. Each method returns plain rows so the UI, PDF and
/// CSV exporters share the same figures.
class ReportService {
  final Ctx ctx;
  final Ledger ledger;
  final StockService stock;
  final CustomerService customers;
  final CommissionService commissions;
  ReportService(this.ctx, this.ledger, this.stock, this.customers, this.commissions);
  ZdmDatabase get db => ctx.db;

  /// Sales, recovery and expenses from before the last fresh start are left
  /// out of the totals (his ask, 1.4.18); the customer's khata keeps them.
  String _new(String alias) => ctx.sinceFreshStart(alias);

  /// Owner dashboard for one day. Financial figures need reportsFinancial.
  Map<String, Object?> dashboard(Actor actor, {String? date}) {
    actor.require(Perm.reportsView);
    final d = date ?? ctx.today();
    final month = d.substring(0, 7);
    int q(String sql, [List<Object?> a = const []]) => db.intOf(sql, a);
    final out = <String, Object?>{
      'date': d,
      'sales_today': q("SELECT COALESCE(SUM(total),0) FROM invoices WHERE date = ? AND status = 'posted'${_new('invoices')}", [d]),
      'invoices_today': q("SELECT COUNT(*) FROM invoices WHERE date = ? AND status = 'posted'${_new('invoices')}", [d]),
      'cash_sales_today': q("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND kind = 'sale_payment' AND method = 'cash' AND status = 'posted'${_new('receipts')}", [d]),
      'credit_sales_today': q("SELECT COALESCE(SUM(total - paid_at_sale),0) FROM invoices WHERE date = ? AND status = 'posted'${_new('invoices')}", [d]),
      'recovery_today': q("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND kind = 'recovery' AND status = 'posted'${_new('receipts')}", [d]),
      'expenses_today': q("SELECT COALESCE(SUM(amount),0) FROM expenses WHERE date = ? AND status = 'posted'${_new('expenses')}", [d]),
      'sales_month': q("SELECT COALESCE(SUM(total),0) FROM invoices WHERE substr(date,1,7) = ? AND status = 'posted'${_new('invoices')}", [month]),
      'orders_pending': q("SELECT COUNT(*) FROM orders WHERE status IN ('booked','approved','packed','loaded','out_for_delivery')"),
      // 1.4.8: orders still not delivered two days or more after booking.
      'orders_late': q("SELECT COUNT(*) FROM orders WHERE status IN ('booked','approved','packed','loaded','out_for_delivery') AND date <= ?",
          [DateTime.parse(d).subtract(const Duration(days: 2)).toIso8601String().substring(0, 10)]),
      'orders_today': q('SELECT COUNT(*) FROM orders WHERE date = ?', [d]),
      'deliveries_failed_today': q('SELECT COUNT(*) FROM delivery_failures WHERE date = ?', [d]),
      'vehicles_out': q("SELECT COUNT(DISTINCT vehicle_id) FROM loadings WHERE date = ? AND status = 'confirmed'", [d]),
      'closings_pending': q("SELECT COUNT(*) FROM vehicle_closings WHERE status = 'submitted'"),
      'expenses_pending': q("SELECT COUNT(*) FROM expenses WHERE status = 'pending'"),
      'low_stock_items': stock.lowStock().length,
      // 1.4.11: shops whose udhaar is above their credit limit.
      'over_limit_shops': db
          .query('SELECT id, credit_limit FROM customers WHERE archived = 0 AND credit_limit > 0')
          .where((c) => customers.balance(c['id'] as String) > (c['credit_limit'] as int))
          .length,
      'expiring_items': stock.expiring().length,
      'sync_conflicts': q("SELECT COUNT(*) FROM sync_conflicts WHERE status = 'open'"),
      'below_cost_today': q("SELECT COUNT(*) FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
          "WHERE i.date = ? AND i.status = 'posted'${_new('i')} AND l.line_total < l.cogs", [d]),
      'customers_active': q('SELECT COUNT(*) FROM customers WHERE archived = 0'),
      'containers_with_customers': q("SELECT COALESCE(SUM(qty),0) FROM container_balances WHERE holder_type = 'customer'"),
      'top_products_today': db.query(
          "SELECT p.id product_id, p.name, p.name_ur, SUM(l.base_qty) qty, SUM(l.line_total) amount FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
          "JOIN products p ON p.id = l.product_id WHERE i.date = ? AND i.status = 'posted'${_new('i')} GROUP BY p.id ORDER BY amount DESC LIMIT 5", [d]),
    };
    if (actor.can(Perm.reportsFinancial)) {
      if (actor.can(Perm.totalsView)) out['receivables'] = ledger.balance(Acc.receivable);
      out['payables'] = -ledger.balance(Acc.payable);
      out['cash_in_hand'] = ledger.balanceBySubtype('cash');
      // Money in the bank and wallets: a company total, so Owner/Admin only.
      if (actor.can(Perm.totalsView)) {
        out['bank_balance'] = ledger.balance(Acc.bank);
        out['wallets_balance'] = ledger.balance(Acc.jazzcash) + ledger.balance(Acc.easypaisa);
        out['bank_and_wallets'] = (out['bank_balance'] as int) + (out['wallets_balance'] as int);
      }
      out['inventory_value'] = stock.inventoryValue();
      out['deposits_held'] = -ledger.balance(Acc.deposits);
      final pl = ledger.profitLoss(from: '$month-01', to: d);
      out['gross_profit_month'] = pl.grossProfit;
      out['net_profit_month'] = pl.netProfit;
    }
    return out;
  }

  static const salesGroups = {
    'day': 'i.date', 'month': 'substr(i.date,1,7)', 'customer': 'c.name', 'salesman': 's.name',
    'route': 'r.name', 'vehicle': 'v.number', 'product': 'p.name', 'category': "COALESCE(p.category,'-')",
    'kind': 'i.kind', 'business': "CASE c.business WHEN 2 THEN 'Business 2' ELSE 'Business 1' END",
  };

  /// Sales grouped by one dimension. Product/category groups use line
  /// totals; other groups use invoice totals.
  List<Row> sales(Actor actor, {required String groupBy, required String from, required String to}) {
    actor.require(Perm.reportsView);
    final col = salesGroups[groupBy] ?? (throw ValidationError('bad_group', 'Unknown grouping'));
    if (groupBy == 'product' || groupBy == 'category') {
      return db.query(
          "SELECT $col grp, ${groupBy == 'product' ? 'CASE WHEN COUNT(DISTINCT p.id) = 1 THEN MIN(p.id) END product_id,' : ''} SUM(l.base_qty) qty, SUM(l.free_base_qty) free_qty, SUM(l.returned_base_qty) returned_qty, "
          "SUM(l.line_total) amount ${actor.can(Perm.pricesView) ? ', SUM(l.cogs) cost, SUM(l.line_total - l.cogs) margin' : ''} "
          "FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id JOIN products p ON p.id = l.product_id "
          "WHERE i.status = 'posted'${_new('i')} AND i.date BETWEEN ? AND ? GROUP BY $col ORDER BY amount DESC",
          [from, to]);
    }
    return db.query(
        "SELECT $col grp, COUNT(*) invoices, SUM(i.total) amount, SUM(i.paid_at_sale) paid, SUM(i.total - i.paid_at_sale) credit, "
        "SUM(i.discount) discount ${actor.can(Perm.pricesView) ? ", SUM(ic.cost) cost, SUM(i.total - i.tax - ic.cost) profit" : ''} "
        "FROM invoices i JOIN customers c ON c.id = i.customer_id "
        "JOIN (SELECT invoice_id, SUM(cogs + free_cost) cost FROM invoice_lines GROUP BY invoice_id) ic ON ic.invoice_id = i.id "
        "LEFT JOIN staff s ON s.id = i.salesman_id LEFT JOIN routes r ON r.id = i.route_id LEFT JOIN vehicles v ON v.id = i.vehicle_id "
        "WHERE i.status = 'posted'${_new('i')} AND i.date BETWEEN ? AND ? GROUP BY $col ORDER BY amount DESC",
        [from, to]);
  }

  /// Profit check (1.4.13): per product, units sold and free, sale, the cost
  /// the app used per unit, the product's purchase rate now and profit.
  /// [check] is "Cost differs" when the cost used is more than 2% away from
  /// the purchase rate. Bills from before profit was set to 0 are left out.
  List<Row> profitCheck(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsFinancial);
    final rows = db.query(
        "SELECT p.name product, SUM(l.base_qty) sold, SUM(l.free_base_qty) free, SUM(l.line_total) sale, "
        "SUM(l.cogs) cost, SUM(l.free_cost) free_cost, p.purchase_price, p.id pid "
        "FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id JOIN products p ON p.id = l.product_id "
        "WHERE i.status = 'posted'${_new('i')} AND i.date BETWEEN ? AND ? AND i.created_at >= ? GROUP BY p.id ORDER BY sale DESC",
        [from, to, db.setting('profit_from_at') ?? '']);
    return [
      for (final r in rows)
        () {
          final sold = r['sold'] as int, cost = r['cost'] as int, rate = r['purchase_price'] as int;
          final unitCost = sold == 0 ? 0 : (cost / sold).round();
          final profit = (r['sale'] as int) - cost - (r['free_cost'] as int);
          final off = rate > 0 && (unitCost - rate).abs() * 50 > rate;
          return <String, Object?>{
            'product_id': r['pid'], 'product': r['product'], 'qty': sold, 'free_qty': r['free'], 'sale': r['sale'],
            'sale_rate': sold == 0 ? 0 : ((r['sale'] as int) / sold).round(),
            'cost_used': unitCost, 'purchase_rate': rate, 'cost': cost + (r['free_cost'] as int), 'profit': profit,
            'profit_each': sold == 0 ? 0 : (profit / sold).round(),
            'check': rate == 0 ? 'No purchase rate' : off ? 'Cost differs' : 'OK',
          };
        }(),
    ];
  }

  /// Products ranked by sale in the period: [slow] puts the least sold
  /// first, including products that did not sell at all.
  List<Row> itemRanking(Actor actor, {required String from, required String to, bool slow = false, int limit = 20}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT p.id product_id, p.name product, COALESCE(p.category,'-') category, COALESCE(SUM(l.base_qty),0) qty, COALESCE(SUM(l.line_total),0) amount, "
        "COALESCE((SELECT SUM(qty) FROM stock_balances s JOIN locations lo ON lo.id = s.location_id "
        "WHERE s.product_id = p.id AND lo.type IN ('warehouse','vehicle')),0) in_stock "
        "FROM products p LEFT JOIN invoice_lines l ON l.product_id = p.id AND l.invoice_id IN "
        "(SELECT id FROM invoices WHERE status = 'posted'${_new('invoices')} AND date BETWEEN ? AND ?) "
        "WHERE p.active = 1 GROUP BY p.id ORDER BY amount ${slow ? 'ASC' : 'DESC'}, qty ${slow ? 'ASC' : 'DESC'}, p.name LIMIT ?",
        [from, to, limit]);
  }

  /// Customers ranked by what they bought in the period, with what they
  /// paid and what they still owe.
  List<Row> topCustomers(Actor actor, {required String from, required String to, int limit = 20}) {
    actor.require(Perm.reportsView);
    return [
      for (final r in db.query(
          "SELECT c.id, c.name customer, COUNT(i.id) bills, COALESCE(SUM(i.total),0) amount, "
          "(SELECT COALESCE(SUM(amount),0) FROM receipts r WHERE r.customer_id = c.id AND r.status = 'posted'${_new('r')} AND r.date BETWEEN ? AND ?) paid "
          "FROM customers c JOIN invoices i ON i.customer_id = c.id AND i.status = 'posted'${_new('i')} AND i.date BETWEEN ? AND ? "
          "GROUP BY c.id ORDER BY amount DESC LIMIT ?",
          [from, to, from, to, limit]))
        {...r, if (actor.can(Perm.balanceView)) 'balance': customers.balance(r['id'] as String)}..remove('id'),
    ];
  }

  /// Customers ranked by what they paid in the period (cash, bank, wallets).
  List<Row> topPayers(Actor actor, {required String from, required String to, int limit = 20}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT c.name customer, COUNT(*) payments, SUM(r.amount) amount, "
        "SUM(CASE WHEN r.method = 'cash' THEN r.amount ELSE 0 END) cash, SUM(CASE WHEN r.method <> 'cash' THEN r.amount ELSE 0 END) other "
        "FROM receipts r JOIN customers c ON c.id = r.customer_id WHERE r.status = 'posted'${_new('r')} AND r.date BETWEEN ? AND ? "
        "GROUP BY c.id ORDER BY amount DESC LIMIT ?",
        [from, to, limit]);
  }

  /// Payments in the period by method (cash, JazzCash, bank...).
  List<Row> paymentsByMethod(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT method, COUNT(*) payments, SUM(amount) amount FROM receipts WHERE status = 'posted'${_new('receipts')} AND date BETWEEN ? AND ? "
        "GROUP BY method ORDER BY amount DESC", [from, to]);
  }

  /// Stock that did not sell at all since [since] (dead stock).
  List<Row> deadStock(Actor actor, {required String since}) => [
        for (final r in itemRanking(actor, from: since, to: '9999-12-31', slow: true, limit: 1000))
          if (r['qty'] == 0 && (r['in_stock'] as int) > 0) {'product_id': r['product_id'], 'product': r['product'], 'category': r['category'], 'in_stock': r['in_stock']},
      ];

  /// Sales per day for the last [days] days (for the trend bars).
  List<Row> dailySales(Actor actor, {required int days}) {
    actor.require(Perm.reportsView);
    final to = ctx.today();
    final from = Clock.dateKey(DateTime.parse(to).subtract(Duration(days: days - 1)));
    final got = {
      for (final r in db.query("SELECT date, SUM(total) amount, COUNT(*) n FROM invoices WHERE status = 'posted'${_new('invoices')} AND date BETWEEN ? AND ? GROUP BY date",
          [from, to]))
        r['date']: r,
    };
    return [
      for (var i = 0; i < days; i++)
        () {
          final d = Clock.dateKey(DateTime.parse(from).add(Duration(days: i)));
          return <String, Object?>{'date': d, 'amount': got[d]?['amount'] ?? 0, 'invoices': got[d]?['n'] ?? 0};
        }(),
    ];
  }

  /// Stock value by category (at cost and at sale price).
  List<Row> stockByCategory(Actor actor) {
    actor.require(Perm.pricesView);
    final by = <String, List<Row>>{};
    for (final r in stock.stockSummary()) {
      by.putIfAbsent((r['category'] as String?) ?? '-', () => []).add(r);
    }
    return [
      for (final e in by.entries)
        {'category': e.key, 'items': e.value.length, 'cost_value': StockService.valueOf(e.value).cost, 'sale_value': StockService.valueOf(e.value).sale},
    ]..sort((a, b) => (b['cost_value'] as int).compareTo(a['cost_value'] as int));
  }

  List<Row> recovery(Actor actor, {required String from, required String to, String groupBy = 'salesman'}) {
    actor.require(Perm.reportsView);
    final col = switch (groupBy) { 'day' => 'r.date', 'method' => 'r.method', 'vehicle' => 'v.number', 'customer' => 'c.name', _ => 's.name' };
    return db.query(
        "SELECT $col grp, COUNT(*) n, SUM(r.amount) amount FROM receipts r JOIN customers c ON c.id = r.customer_id "
        "LEFT JOIN staff s ON s.id = r.salesman_id LEFT JOIN vehicles v ON v.id = r.vehicle_id "
        "WHERE r.kind = 'recovery' AND r.status = 'posted'${_new('r')} AND r.date BETWEEN ? AND ? GROUP BY $col ORDER BY amount DESC",
        [from, to]);
  }

  List<Row> receivables(Actor actor, {String? asOf}) {
    actor.require(Perm.reportsView);
    actor.require(Perm.balanceView);
    return customers.aging(asOf: asOf);
  }

  List<Row> stockReport(Actor actor, {String? locationId}) {
    actor.require(Perm.stockView);
    final rows = stock.stockSummary(locationId: locationId);
    if (actor.can(Perm.pricesView)) return rows;
    return [for (final r in rows) {...r}..removeWhere((k, _) => k.contains('cost') || k.contains('value'))];
  }

  List<Row> containerReport(Actor actor) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT t.name type, b.holder_type, b.state, SUM(b.qty) qty FROM container_balances b JOIN container_types t ON t.id = b.container_type_id "
        "WHERE b.qty <> 0 AND b.holder_type <> 'void' GROUP BY t.id, b.holder_type, b.state ORDER BY t.name, b.holder_type");
  }

  List<Row> productMovement(Actor actor, String productId, {required String from, required String to}) {
    actor.require(Perm.stockView);
    return db.query(
        "SELECT m.date, m.txn_type, fl.name from_loc, tl.name to_loc, m.qty, m.reason FROM stock_movements m "
        "LEFT JOIN locations fl ON fl.id = m.from_location_id LEFT JOIN locations tl ON tl.id = m.to_location_id "
        "WHERE m.product_id = ? AND m.date BETWEEN ? AND ? ORDER BY m.date, m.created_at", [productId, from, to]);
  }

  List<Row> dailyClosings(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT c.date, v.number vehicle, s.name salesman, c.status, c.expected_cash, c.handed_cash, c.difference, c.explanation FROM vehicle_closings c "
        "JOIN vehicles v ON v.id = c.vehicle_id LEFT JOIN staff s ON s.id = v.salesman_id "
        "WHERE c.date BETWEEN ? AND ? ORDER BY c.date DESC, v.number", [from, to]);
  }

  /// Profit month by month between [from] and [to] (inclusive months),
  /// with a year total line at the end.
  List<Row> profitByMonth(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsFinancial);
    final out = <Row>[];
    var m = DateTime.utc(int.parse(from.substring(0, 4)), int.parse(from.substring(5, 7)));
    final end = DateTime.utc(int.parse(to.substring(0, 4)), int.parse(to.substring(5, 7)));
    final tot = <String, int>{};
    while (!m.isAfter(end)) {
      final next = DateTime.utc(m.year, m.month + 1);
      final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      final pl = ledger.profitLoss(from: '$key-01', to: Clock.dateKey(next.subtract(const Duration(days: 1)))).toMap();
      final row = {'net_sales': pl['netSales']!, 'goods_cost': pl['cogs']!, 'gross_profit': pl['grossProfit']!,
        'expenses': pl['expenses']!, 'net_profit': pl['netProfit']!};
      row.forEach((k, v) => tot[k] = (tot[k] ?? 0) + v);
      out.add({'month': key, ...row});
      m = next;
    }
    if (out.length > 1) out.add({'month': 'TOTAL', ...tot});
    return out;
  }

  /// Items sold for less than they cost (after discounts).
  List<Row> belowCost(Actor actor, {required String from, required String to}) {
    actor.require(Perm.pricesView);
    return db.query(
        "SELECT i.date, i.invoice_no, c.name customer, s.name salesman, p.id product_id, p.name product, l.base_qty qty, l.line_total sold, "
        "l.cogs cost, l.cogs - l.line_total loss FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
        "JOIN customers c ON c.id = i.customer_id JOIN products p ON p.id = l.product_id LEFT JOIN staff s ON s.id = i.salesman_id "
        "WHERE i.status = 'posted'${_new('i')} AND i.date BETWEEN ? AND ? AND l.line_total < l.cogs ORDER BY i.date DESC, loss DESC", [from, to]);
  }

  /// Who changed which product rate, and when.
  List<Row> rateChanges(Actor actor, {required String from, required String to}) {
    actor.require(Perm.pricesView);
    final out = <Row>[];
    for (final a in db.query(
        "SELECT a.at, COALESCE(u.display_name, u.username, a.user_id) user, p.name product, a.details FROM audit_log a "
        "LEFT JOIN users u ON u.id = a.user_id LEFT JOIN products p ON p.id = a.entity_id "
        "WHERE a.action = 'product.update' AND a.at >= ? AND a.at <= ? ORDER BY a.at DESC", ['${from}T00:00:00', '${to}T23:59:59'])) {
      final d = jsonDecode(a['details'] as String? ?? '{}') as Map;
      final o = (d['old_prices'] as List?) ?? const [], n = (d['new_prices'] as List?) ?? const [];
      if (o.length < 2 || n.length < 2 || (o[0] == n[0] && o[1] == n[1])) continue;
      out.add({'at': (a['at'] as String).replaceFirst('T', ' ').substring(0, 16), 'user': a['user'], 'product': a['product'],
        'old_cost': o[0], 'new_cost': n[0], 'old_rate': o[1], 'new_rate': n[1]});
    }
    return out;
  }

  /// Shops to collect from: every customer with udhaar, oldest debt first.
  /// [salesmanId] limits it to one salesman's shops.
  /// Days without a payment before a shop is on the late list.
  int get lateDays => int.tryParse(db.setting('late_days') ?? '') ?? 15;

  /// Shops with udhaar that paid nothing for [days] days or more (his ask,
  /// after 1.4.23), longest first. The days count from the last payment, or
  /// from when the udhaar began if that is later.
  List<Row> latePayers(Actor actor, {int? days, String? salesmanId}) {
    actor.require(Perm.reportsView);
    actor.require(Perm.balanceView);
    final today = DateTime.parse(ctx.today()), min = days ?? lateDays;
    final lines = <String, List<Row>>{};
    for (final l in db.query(
        'SELECT l.party_id pid, e.id, e.date, e.source_type, e.source_id, e.reversed_by, l.debit, l.credit FROM journal_lines l '
        "JOIN journal_entries e ON e.id = l.entry_id WHERE l.account_id = ?1 AND l.party_type = 'customer' AND l.party_id IN "
        "(SELECT party_id FROM journal_lines WHERE account_id = ?1 AND party_type = 'customer' GROUP BY party_id HAVING SUM(debit - credit) > 0) "
        'ORDER BY e.date, e.created_at, e.rowid', [ledger.id(Acc.receivable)])) {
      (lines[l['pid'] as String] ??= []).add(l);
    }
    final out = <Row>[];
    for (final c in db.query('SELECT c.id, c.name customer, c.mobile, c.salesman_id, r.name route, s.name salesman FROM customers c '
        'LEFT JOIN routes r ON r.id = c.route_id LEFT JOIN staff s ON s.id = c.salesman_id WHERE c.archived = 0')) {
      final own = lines[c['id']];
      if (own == null || (salesmanId != null && c['salesman_id'] != salesmanId)) continue;
      var run = 0;
      String? since, paid;
      for (final l in Ledger.withoutDeleted(own)) {
        final before = run;
        run += (l['debit'] as int) - (l['credit'] as int);
        if (before <= 0 && run > 0) since = l['date'] as String;
        if (l['source_type'] == 'receipt' && (l['credit'] as int) > 0) paid = since = l['date'] as String;
      }
      if (run <= 0 || since == null) continue;
      final n = today.difference(DateTime.parse(since)).inDays;
      if (n >= min) out.add({...c, 'balance': run, 'days': n, 'last_paid': paid});
    }
    out.sort((x, y) {
      final d = (y['days'] as int).compareTo(x['days'] as int);
      return d != 0 ? d : (y['balance'] as int).compareTo(x['balance'] as int);
    });
    return out;
  }

  List<Row> recoveryList(Actor actor, {String? salesmanId}) {
    actor.require(Perm.reportsView);
    actor.require(Perm.balanceView);
    final info = {
      for (final c in db.query('SELECT c.id, c.salesman_id, c.shop_name, r.name route, s.name salesman FROM customers c '
          'LEFT JOIN routes r ON r.id = c.route_id LEFT JOIN staff s ON s.id = c.salesman_id WHERE c.archived = 0'))
        c['id']: c,
    };
    final rows = [
      for (final a in customers.aging())
        if ((a['balance'] as int) > 0 && info[a['id']] != null && (salesmanId == null || info[a['id']]!['salesman_id'] == salesmanId))
          {
            'id': a['id'], 'customer': a['name'], 'shop': info[a['id']]!['shop_name'], 'mobile': a['mobile'], 'route': info[a['id']]!['route'],
            'salesman': info[a['id']]!['salesman'], 'oldest_days': a['oldest_days'], 'balance': a['balance'],
          },
    ];
    rows.sort((x, y) {
      final d = (y['oldest_days'] as int).compareTo(x['oldest_days'] as int);
      return d != 0 ? d : (y['balance'] as int).compareTo(x['balance'] as int);
    });
    return rows;
  }

  /// Sales and recoveries recorded more than [meters] away from the shop's
  /// map point (both need a location). For checking field staff.
  /// Route sheet: the route's shops in visit order with each shop's own
  /// balance and last bill (a salesman gets only shops he may see).
  List<Row> routeSheet(Actor actor, String routeId) {
    actor.require(Perm.customersView);
    final mine = {for (final c in customers.listFor(actor)) c['id']};
    return [
      for (final c in db.query('SELECT id, name, mobile, address, visit_seq FROM customers WHERE route_id = ? AND archived = 0 ORDER BY visit_seq, name', [routeId]))
        if (mine.contains(c['id']))
          () {
            final last = db.one(
                "SELECT date, total FROM invoices WHERE customer_id = ? AND status = 'posted' ORDER BY date DESC, created_at DESC LIMIT 1", [c['id']]);
            return <String, Object?>{
              'seq': c['visit_seq'], 'shop': c['name'], 'mobile': c['mobile'], 'address': c['address'],
              if (actor.can(Perm.balanceView)) 'balance': customers.balance(c['id'] as String),
              'last_bill': last?['date'], 'last_amount': last?['total'],
            };
          }()
    ];
  }

  /// Route visits on [date]: every shop on the routes due that day, visited
  /// (and what came of it) or missed, with the no-order reason.
  List<Row> routeVisits(Actor actor, {required String date}) {
    actor.require(Perm.reportsView);
    final wd = DateTime.parse(date).weekday.toString();
    final out = <Row>[];
    for (final r in db.query('SELECT r.id, r.name, s.name salesman, r.visit_days FROM routes r LEFT JOIN staff s ON s.id = r.salesman_id WHERE r.active = 1 ORDER BY r.name')) {
      final days = r['visit_days'] as String;
      if (days.isNotEmpty && !days.split(',').contains(wd)) continue;
      for (final c in db.query('SELECT id, name FROM customers WHERE route_id = ? AND archived = 0 ORDER BY visit_seq, name', [r['id']])) {
        final v = db.one('SELECT outcome, reason, amount FROM visits WHERE customer_id = ? AND date = ? ORDER BY at DESC LIMIT 1', [c['id'], date]);
        final sold = v == null && db.intOf("SELECT COUNT(*) FROM invoices WHERE customer_id = ? AND date = ? AND status = 'posted'", [c['id'], date]) > 0;
        out.add({
          'route': r['name'], 'salesman': r['salesman'], 'shop': c['name'],
          'result': v?['outcome'] ?? (sold ? 'sale' : 'missed'), 'reason': v?['reason'], 'amount': v?['amount'] ?? 0,
        });
      }
    }
    return out;
  }

  /// Shops with no bill for [days] days or more (or never), by route.
  List<Row> dormantShops(Actor actor, {int days = 15}) {
    actor.require(Perm.customersView);
    final cut = DateTime.parse(ctx.today()).subtract(Duration(days: days)).toIso8601String().substring(0, 10);
    final rows = <Row>[];
    for (final c in customers.listFor(actor)) {
      final last = db.scalar<String>("SELECT MAX(date) FROM invoices WHERE customer_id = ? AND status = 'posted'", [c['id']]);
      if (last != null && last.compareTo(cut) > 0) continue;
      final route = c['route_id'] == null ? null : db.scalar<String>('SELECT name FROM routes WHERE id = ?', [c['route_id']]);
      rows.add({
        'route': route ?? 'General', 'shop': c['name'], 'mobile': c['mobile'], 'last_bill': last ?? 'never',
        'days': last == null ? null : DateTime.parse(ctx.today()).difference(DateTime.parse(last)).inDays,
        if (actor.can(Perm.balanceView)) 'balance': customers.balance(c['id'] as String),
      });
    }
    rows.sort((a, b) => '${a['route']}'.compareTo('${b['route']}'));
    return rows;
  }

  List<Row> farFromShop(Actor actor, {required String from, required String to, int meters = 300}) {
    actor.require(Perm.reportsView);
    final rows = <Row>[];
    void add(String type, Row r) {
      final d = distanceMeters((r['lat'] as num).toDouble(), (r['lng'] as num).toDouble(),
          (r['clat'] as num).toDouble(), (r['clng'] as num).toDouble());
      if (d > meters) {
        rows.add({'date': r['date'], 'type': type, 'number': r['no'], 'customer': r['customer'], 'salesman': r['salesman'],
          'distance_m': d.round(), 'amount': r['amount']});
      }
    }
    for (final r in db.query(
        "SELECT i.date, i.invoice_no no, c.name customer, s.name salesman, i.total amount, i.lat, i.lng, c.lat clat, c.lng clng "
        "FROM invoices i JOIN customers c ON c.id = i.customer_id LEFT JOIN staff s ON s.id = i.salesman_id "
        "WHERE i.status = 'posted'${_new('i')} AND i.date BETWEEN ? AND ? AND i.lat IS NOT NULL AND c.lat IS NOT NULL", [from, to])) {
      add('sale', r);
    }
    for (final r in db.query(
        "SELECT r.date, r.receipt_no no, c.name customer, s.name salesman, r.amount, r.lat, r.lng, c.lat clat, c.lng clng "
        "FROM receipts r JOIN customers c ON c.id = r.customer_id LEFT JOIN staff s ON s.id = r.salesman_id "
        "WHERE r.status = 'posted'${_new('r')} AND r.kind = 'recovery' AND r.date BETWEEN ? AND ? AND r.lat IS NOT NULL AND c.lat IS NOT NULL", [from, to])) {
      add('recovery', r);
    }
    rows.sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
    return rows;
  }

  /// This month so far for each salesman who has a monthly target
  /// (Staff > target): sales and recovery against the target. Dashboard.
  List<Row> salesmanTargets(Actor actor, {String? date}) {
    actor.require(Perm.reportsView);
    final d = date ?? ctx.today();
    final from = '${d.substring(0, 7)}-01';
    return [
      for (final st in db.query("SELECT id, name FROM staff WHERE kind = 'salesman' AND active = 1 ORDER BY name"))
        () {
          final c = commissions.compute(st['id'] as String, from: from, to: d);
          return <String, Object?>{
            'salesman': st['name'], 'sales': c['net_sales'], 'sales_target': c['monthly_sales_target'],
            'recovery': c['recovery'], 'recovery_target': c['monthly_recovery_target'],
          };
        }(),
    ].where((r) => (r['sales_target'] as int) > 0 || (r['recovery_target'] as int) > 0).toList();
  }

  /// Each salesman: sales, recovery, monthly targets, how much of the
  /// target is done, commission and cash short/extra at closings.
  List<Row> salesmanPerformance(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsView);
    return [
      for (final st in db.query("SELECT id, name FROM staff WHERE kind = 'salesman' ORDER BY name"))
        () {
          final c = commissions.compute(st['id'] as String, from: from, to: to);
          final t = c['monthly_sales_target']!, rt = c['monthly_recovery_target']!;
          final shortage = db.intOf(
              'SELECT COALESCE(SUM(c.difference),0) FROM vehicle_closings c JOIN vehicles v ON v.id = c.vehicle_id '
              'WHERE v.salesman_id = ? AND c.date BETWEEN ? AND ?', [st['id'], from, to]);
          return <String, Object?>{
            'salesman': st['name'], 'sales': c['net_sales'], 'sales_target': t,
            'sales_done_pct': t == 0 ? '-' : '${(c['net_sales']! * 100 / t).round()}%',
            'recovery': c['recovery'], 'recovery_target': rt,
            'recovery_done_pct': rt == 0 ? '-' : '${(c['recovery']! * 100 / rt).round()}%',
            'commission': actor.can(Perm.reportsFinancial) ? c['total'] : null,
            'cash_short_extra': shortage,
          }..removeWhere((k, v) => v == null);
        }(),
    ];
  }

  List<Row> auditTrail(Actor actor, {String? from, String? to, String? userId, int limit = 1000}) {
    actor.require(Perm.auditView);
    return db.query(
        "SELECT a.at, COALESCE(u.username, a.user_id) user, a.device_id, a.action, a.entity, a.entity_id, a.details "
        "FROM audit_log a LEFT JOIN users u ON u.id = a.user_id WHERE 1=1 "
        "${from == null ? '' : 'AND a.at >= ? '}${to == null ? '' : 'AND a.at <= ? '}${userId == null ? '' : 'AND a.user_id = ? '}"
        "ORDER BY a.at DESC LIMIT $limit", [?from, ?to, ?userId]);
  }

  List<Row> trialBalance(Actor actor, {String? toDate}) {
    actor.require(Perm.reportsFinancial);
    return ledger.trialBalance(toDate: toDate);
  }

  Map<String, int> profitLoss(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsFinancial);
    return ledger.profitLoss(from: from, to: to).toMap();
  }
}

/// RFC 4180 CSV with a UTF-8 BOM so Excel shows Urdu correctly.
class CsvExport {
  static String cell(Object? v) {
    final s = v == null ? '' : v.toString();
    // Prevent formula injection when opened in Excel.
    final safe = s.isNotEmpty && '=+-@'.contains(s[0]) && double.tryParse(s) == null ? "'$s" : s;
    if (safe.contains(RegExp('[",\n\r]'))) return '"${safe.replaceAll('"', '""')}"';
    return safe;
  }

  /// [moneyColumns] are written in rupees with 2 decimals.
  static String fromRows(List<Row> rows, {List<String>? columns, Set<String> moneyColumns = const {}}) {
    final cols = columns ?? (rows.isEmpty ? <String>[] : rows.first.keys.toList());
    final b = StringBuffer('﻿')..writeln(cols.map(cell).join(','));
    for (final r in rows) {
      b.writeln(cols.map((c) {
        final v = r[c];
        if (moneyColumns.contains(c) && v is int) return cell((v / 100).toStringAsFixed(2));
        return cell(v);
      }).join(','));
    }
    return b.toString();
  }

  static List<int> bytes(String csv) => utf8.encode(csv);
}
