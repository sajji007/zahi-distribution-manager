import 'dart:convert';

import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../inventory/stock.dart';
import '../parties/parties.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Read-only reports. Each method returns plain rows so the UI, PDF and
/// CSV exporters share the same figures.
class ReportService {
  final Ctx ctx;
  final Ledger ledger;
  final StockService stock;
  final CustomerService customers;
  ReportService(this.ctx, this.ledger, this.stock, this.customers);
  ZdmDatabase get db => ctx.db;

  /// Owner dashboard for one day. Financial figures need reportsFinancial.
  Map<String, Object?> dashboard(Actor actor, {String? date}) {
    actor.require(Perm.reportsView);
    final d = date ?? ctx.today();
    final month = d.substring(0, 7);
    int q(String sql, [List<Object?> a = const []]) => db.intOf(sql, a);
    final out = <String, Object?>{
      'date': d,
      'sales_today': q("SELECT COALESCE(SUM(total),0) FROM invoices WHERE date = ? AND status = 'posted'", [d]),
      'invoices_today': q("SELECT COUNT(*) FROM invoices WHERE date = ? AND status = 'posted'", [d]),
      'cash_sales_today': q("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND kind = 'sale_payment' AND method = 'cash' AND status = 'posted'", [d]),
      'credit_sales_today': q("SELECT COALESCE(SUM(total - paid_at_sale),0) FROM invoices WHERE date = ? AND status = 'posted'", [d]),
      'recovery_today': q("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND kind = 'recovery' AND status = 'posted'", [d]),
      'expenses_today': q("SELECT COALESCE(SUM(amount),0) FROM expenses WHERE date = ? AND status = 'posted'", [d]),
      'sales_month': q("SELECT COALESCE(SUM(total),0) FROM invoices WHERE substr(date,1,7) = ? AND status = 'posted'", [month]),
      'orders_pending': q("SELECT COUNT(*) FROM orders WHERE status IN ('booked','approved','packed','loaded','out_for_delivery')"),
      'orders_today': q('SELECT COUNT(*) FROM orders WHERE date = ?', [d]),
      'deliveries_failed_today': q('SELECT COUNT(*) FROM delivery_failures WHERE date = ?', [d]),
      'vehicles_out': q("SELECT COUNT(DISTINCT vehicle_id) FROM loadings WHERE date = ? AND status = 'confirmed'", [d]),
      'closings_pending': q("SELECT COUNT(*) FROM vehicle_closings WHERE status = 'submitted'"),
      'expenses_pending': q("SELECT COUNT(*) FROM expenses WHERE status = 'pending'"),
      'low_stock_items': stock.lowStock().length,
      'expiring_items': stock.expiring().length,
      'sync_conflicts': q("SELECT COUNT(*) FROM sync_conflicts WHERE status = 'open'"),
      'customers_active': q('SELECT COUNT(*) FROM customers WHERE archived = 0'),
      'containers_with_customers': q("SELECT COALESCE(SUM(qty),0) FROM container_balances WHERE holder_type = 'customer'"),
      'top_products_today': db.query(
          "SELECT p.name, p.name_ur, SUM(l.base_qty) qty, SUM(l.line_total) amount FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
          "JOIN products p ON p.id = l.product_id WHERE i.date = ? AND i.status = 'posted' GROUP BY p.id ORDER BY amount DESC LIMIT 5", [d]),
    };
    if (actor.can(Perm.reportsFinancial)) {
      out['receivables'] = ledger.balance(Acc.receivable);
      out['payables'] = -ledger.balance(Acc.payable);
      out['cash_in_hand'] = ledger.balanceBySubtype('cash');
      out['bank_and_wallets'] = ledger.balance(Acc.bank) + ledger.balance(Acc.jazzcash) + ledger.balance(Acc.easypaisa);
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
          "SELECT $col grp, SUM(l.base_qty) qty, SUM(l.free_base_qty) free_qty, SUM(l.returned_base_qty) returned_qty, "
          "SUM(l.line_total) amount ${actor.can(Perm.pricesView) ? ', SUM(l.cogs) cost, SUM(l.line_total - l.cogs) margin' : ''} "
          "FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id JOIN products p ON p.id = l.product_id "
          "WHERE i.status = 'posted' AND i.date BETWEEN ? AND ? GROUP BY $col ORDER BY amount DESC",
          [from, to]);
    }
    return db.query(
        "SELECT $col grp, COUNT(*) invoices, SUM(i.total) amount, SUM(i.paid_at_sale) paid, SUM(i.total - i.paid_at_sale) credit, "
        "SUM(i.discount) discount FROM invoices i JOIN customers c ON c.id = i.customer_id "
        "LEFT JOIN staff s ON s.id = i.salesman_id LEFT JOIN routes r ON r.id = i.route_id LEFT JOIN vehicles v ON v.id = i.vehicle_id "
        "WHERE i.status = 'posted' AND i.date BETWEEN ? AND ? GROUP BY $col ORDER BY amount DESC",
        [from, to]);
  }

  /// Products ranked by sale in the period: [slow] puts the least sold
  /// first, including products that did not sell at all.
  List<Row> itemRanking(Actor actor, {required String from, required String to, bool slow = false, int limit = 20}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT p.name product, COALESCE(p.category,'-') category, COALESCE(SUM(l.base_qty),0) qty, COALESCE(SUM(l.line_total),0) amount, "
        "COALESCE((SELECT SUM(qty) FROM stock_balances s JOIN locations lo ON lo.id = s.location_id "
        "WHERE s.product_id = p.id AND lo.type IN ('warehouse','vehicle')),0) in_stock "
        "FROM products p LEFT JOIN invoice_lines l ON l.product_id = p.id AND l.invoice_id IN "
        "(SELECT id FROM invoices WHERE status = 'posted' AND date BETWEEN ? AND ?) "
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
          "(SELECT COALESCE(SUM(amount),0) FROM receipts r WHERE r.customer_id = c.id AND r.status = 'posted' AND r.date BETWEEN ? AND ?) paid "
          "FROM customers c JOIN invoices i ON i.customer_id = c.id AND i.status = 'posted' AND i.date BETWEEN ? AND ? "
          "GROUP BY c.id ORDER BY amount DESC LIMIT ?",
          [from, to, from, to, limit]))
        {...r, 'balance': customers.balance(r['id'] as String)}..remove('id'),
    ];
  }

  /// Customers ranked by what they paid in the period (cash, bank, wallets).
  List<Row> topPayers(Actor actor, {required String from, required String to, int limit = 20}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT c.name customer, COUNT(*) payments, SUM(r.amount) amount, "
        "SUM(CASE WHEN r.method = 'cash' THEN r.amount ELSE 0 END) cash, SUM(CASE WHEN r.method <> 'cash' THEN r.amount ELSE 0 END) other "
        "FROM receipts r JOIN customers c ON c.id = r.customer_id WHERE r.status = 'posted' AND r.date BETWEEN ? AND ? "
        "GROUP BY c.id ORDER BY amount DESC LIMIT ?",
        [from, to, limit]);
  }

  /// Payments in the period by method (cash, JazzCash, bank...).
  List<Row> paymentsByMethod(Actor actor, {required String from, required String to}) {
    actor.require(Perm.reportsView);
    return db.query(
        "SELECT method, COUNT(*) payments, SUM(amount) amount FROM receipts WHERE status = 'posted' AND date BETWEEN ? AND ? "
        "GROUP BY method ORDER BY amount DESC", [from, to]);
  }

  /// Stock that did not sell at all since [since] (dead stock).
  List<Row> deadStock(Actor actor, {required String since}) => [
        for (final r in itemRanking(actor, from: since, to: '9999-12-31', slow: true, limit: 1000))
          if (r['qty'] == 0 && (r['in_stock'] as int) > 0) {'product': r['product'], 'category': r['category'], 'in_stock': r['in_stock']},
      ];

  /// Sales per day for the last [days] days (for the trend bars).
  List<Row> dailySales(Actor actor, {required int days}) {
    actor.require(Perm.reportsView);
    final to = ctx.today();
    final from = Clock.dateKey(DateTime.parse(to).subtract(Duration(days: days - 1)));
    final got = {
      for (final r in db.query("SELECT date, SUM(total) amount, COUNT(*) n FROM invoices WHERE status = 'posted' AND date BETWEEN ? AND ? GROUP BY date",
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
        "WHERE r.kind = 'recovery' AND r.status = 'posted' AND r.date BETWEEN ? AND ? GROUP BY $col ORDER BY amount DESC",
        [from, to]);
  }

  List<Row> receivables(Actor actor, {String? asOf}) {
    actor.require(Perm.reportsView);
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
        "SELECT c.date, v.number vehicle, c.status, c.expected_cash, c.handed_cash, c.difference, c.explanation FROM vehicle_closings c "
        "JOIN vehicles v ON v.id = c.vehicle_id WHERE c.date BETWEEN ? AND ? ORDER BY c.date DESC, v.number", [from, to]);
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
