import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';

class _Report {
  final String key;
  final String title;
  final String perm;
  final bool dates;
  final List<String>? groups;
  const _Report(this.key, this.title, this.perm, {this.dates = true, this.groups});
}

const _reports = [
  _Report('sales', 'Sales', Perm.reportsView, groups: ['day', 'month', 'customer', 'salesman', 'route', 'vehicle', 'product', 'category', 'kind', 'business']),
  _Report('credit_day', 'Credit (udhaar) day by day', Perm.reportsView),
  _Report('recovery', 'Recovery', Perm.reportsView, groups: ['salesman', 'day', 'method', 'vehicle', 'customer']),
  _Report('receivables', 'Receivables (customer balances)', Perm.reportsView, dates: false),
  _Report('outstanding_route', 'Market outstanding by route', Perm.reportsView, dates: false),
  _Report('aging', 'Receivables by age', Perm.reportsView, dates: false),
  _Report('stock', 'Stock', Perm.reportsView, dates: false),
  _Report('top_items', 'Best selling items', Perm.reportsView),
  _Report('slow_items', 'Slow selling items', Perm.reportsView),
  _Report('dead_stock', 'Stock not sold in the period', Perm.reportsView),
  _Report('top_customers', 'Top customers', Perm.reportsView),
  _Report('top_payers', 'Top payments by customer', Perm.reportsView),
  _Report('pay_methods', 'Payments by method', Perm.reportsView),
  _Report('stock_category', 'Stock value by category', Perm.pricesView, dates: false),
  _Report('containers', 'Bottles and containers', Perm.reportsView, dates: false),
  _Report('closings', 'Daily closings', Perm.reportsView),
  _Report('expenses', 'Expenses', Perm.reportsView),
  _Report('pl', 'Profit and loss', Perm.reportsFinancial),
  _Report('profit_month', 'Profit month by month (pick the year)', Perm.reportsFinancial),
  _Report('salesman_perf', 'Salesman performance and targets', Perm.reportsView),
  _Report('below_cost', 'Sold below cost (loss alert)', Perm.pricesView),
  _Report('rate_changes', 'Rate changes (who and when)', Perm.pricesView),
  _Report('far_from_shop', 'Sales and recovery away from the shop', Perm.reportsView),
  _Report('route_visits', 'Route visits on the "to" date: visited, missed, reasons', Perm.reportsView),
  _Report('dormant_15', 'Shops with no bill for 15 days', Perm.reportsView, dates: false),
  _Report('dormant_30', 'Shops with no bill for 30 days', Perm.reportsView, dates: false),
  _Report('tb', 'Trial balance', Perm.reportsFinancial, dates: false),
  _Report('bs', 'Balance sheet (up to the "to" date)', Perm.reportsFinancial),
  _Report('cf', 'Cash flow (cash, bank, wallets)', Perm.reportsFinancial),
  _Report('purchases', 'Purchases', Perm.reportsView),
  _Report('returns', 'Sales returns', Perm.reportsView),
  _Report('damaged', 'Damaged, expired and missing stock', Perm.reportsView),
  _Report('deposits', 'Security deposits held', Perm.reportsFinancial, dates: false),
  _Report('commission', 'Salesman commission', Perm.reportsFinancial),
  _Report('vehicle_profit', 'Vehicle profitability', Perm.reportsFinancial),
  _Report('audit', 'Audit trail', Perm.auditView),
];

const _icons = <String, IconData>{
  'sales': Icons.point_of_sale_rounded, 'credit_day': Icons.account_balance_wallet_rounded, 'recovery': Icons.savings_rounded,
  'receivables': Icons.people_alt_rounded, 'outstanding_route': Icons.alt_route_rounded, 'aging': Icons.hourglass_bottom_rounded,
  'stock': Icons.warehouse_rounded, 'top_items': Icons.trending_up_rounded, 'slow_items': Icons.trending_down_rounded,
  'dead_stock': Icons.inventory_rounded, 'top_customers': Icons.star_rounded, 'top_payers': Icons.payments_rounded,
  'pay_methods': Icons.credit_card_rounded, 'stock_category': Icons.category_rounded, 'containers': Icons.water_drop_rounded,
  'closings': Icons.fact_check_rounded, 'expenses': Icons.receipt_long_rounded, 'pl': Icons.query_stats_rounded,
  'tb': Icons.balance_rounded, 'bs': Icons.account_balance_rounded, 'cf': Icons.currency_exchange_rounded,
  'purchases': Icons.shopping_cart_rounded, 'returns': Icons.assignment_return_rounded, 'damaged': Icons.broken_image_rounded,
  'deposits': Icons.lock_rounded, 'commission': Icons.percent_rounded, 'vehicle_profit': Icons.local_shipping_rounded,
  'audit': Icons.history_rounded, 'profit_month': Icons.calendar_month_rounded, 'salesman_perf': Icons.emoji_events_rounded,
  'below_cost': Icons.warning_amber_rounded, 'rate_changes': Icons.price_change_rounded, 'far_from_shop': Icons.wrong_location_rounded,
  'route_visits': Icons.fact_check_rounded, 'dormant_15': Icons.bedtime_rounded, 'dormant_30': Icons.bedtime_off_rounded,
};

/// 1.4.11 (his ask): reports in groups on the side, the main sale ones first.
const _groups = <(String, IconData, List<String>)>[
  ('Main (sale)', Icons.star_rounded, ['sales', 'credit_day', 'recovery', 'receivables', 'top_items', 'pl', 'profit_month']),
  ('Udhaar and recovery', Icons.account_balance_wallet_rounded,
      ['receivables', 'aging', 'outstanding_route', 'recovery', 'credit_day', 'top_payers', 'pay_methods', 'deposits']),
  ('Stock and items', Icons.warehouse_rounded,
      ['stock', 'stock_category', 'top_items', 'slow_items', 'dead_stock', 'damaged', 'containers', 'purchases', 'returns']),
  ('Customers and routes', Icons.alt_route_rounded,
      ['top_customers', 'route_visits', 'dormant_15', 'dormant_30', 'far_from_shop', 'outstanding_route']),
  ('Salesman and vehicles', Icons.emoji_events_rounded, ['salesman_perf', 'commission', 'closings', 'vehicle_profit']),
  ('Profit and accounts', Icons.query_stats_rounded,
      ['pl', 'profit_month', 'below_cost', 'rate_changes', 'expenses', 'tb', 'bs', 'cf']),
  ('Other', Icons.more_horiz_rounded, ['audit']),
];

class ReportsScreen extends StatefulWidget {
  /// Report to open first, by key (used by tests and dashboard links).
  final String? initialReport;
  const ReportsScreen({super.key, this.initialReport});

  static List<String> get keys => [for (final r in _reports) r.key];
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late _Report report;
  late String from;
  late String to;
  String? group;
  int side = 0; // which report group is open on the side (PC)

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    final t = app.core.ctx.today();
    from = '${t.substring(0, 8)}01';
    to = t;
    report = _reports.firstWhere((r) => app.can(r.perm) && (widget.initialReport == null || r.key == widget.initialReport),
        orElse: () => _reports.first);
    group = report.groups?.first;
    side = _groups.indexWhere((g) => g.$3.contains(report.key)).clamp(0, _groups.length - 1);
  }

  List<DbRow> _rows(AppState app) {
    final r = app.core.reports;
    final a = app.actor!;
    switch (report.key) {
      case 'credit_day':
        return [
          for (final x in r.sales(a, groupBy: 'day', from: from, to: to)..sort((p, q) => '${q['grp']}'.compareTo('${p['grp']}')))
            {'day': x['grp'], 'bills': x['invoices'], 'sales': x['amount'], 'cash': x['paid'], 'credit': x['credit']},
        ];
      case 'sales':
        return r.sales(a, groupBy: group!, from: from, to: to);
      case 'recovery':
        return r.recovery(a, from: from, to: to, groupBy: group!);
      case 'receivables':
        return r.receivables(a);
      case 'outstanding_route':
        a.require(Perm.reportsView);
        final by = <String, int>{};
        final routes = {for (final x in app.core.routes.routes()) x['id']: x['name'] as String};
        for (final c in app.core.customers.listFor(a)) {
          final b = app.core.customers.balance(c['id'] as String);
          if (b == 0) continue;
          final k = routes[c['route_id']] ?? 'No route';
          by[k] = (by[k] ?? 0) + b;
        }
        return [for (final e in by.entries) {'route': e.key, 'outstanding': e.value}];
      case 'aging':
        a.require(Perm.reportsView);
        return app.core.customers.aging();
      case 'stock':
        // Item, quantity and its value at cost and at sale price, with totals at the bottom.
        final prices = app.can(Perm.pricesView);
        return [
          for (final x in r.stockReport(a))
            {
              'product': x['name'], 'sku': x['sku'], 'category': x['category'] ?? '-',
              'qty': app.core.products.describeQty(x['id'] as String, x['qty'] as int? ?? 0),
              if (prices) 'cost_value': StockService.valueOf([x]).cost,
              if (prices) 'sale_value': StockService.valueOf([x]).sale,
            },
        ];
      case 'top_items':
        return r.itemRanking(a, from: from, to: to, limit: 100);
      case 'slow_items':
        return r.itemRanking(a, from: from, to: to, slow: true, limit: 100);
      case 'dead_stock':
        return r.deadStock(a, since: from);
      case 'top_customers':
        return r.topCustomers(a, from: from, to: to, limit: 100);
      case 'top_payers':
        return r.topPayers(a, from: from, to: to, limit: 100);
      case 'pay_methods':
        return r.paymentsByMethod(a, from: from, to: to);
      case 'stock_category':
        return r.stockByCategory(a);
      case 'containers':
        return r.containerReport(a);
      case 'closings':
        return r.dailyClosings(a, from: from, to: to);
      case 'expenses':
        a.require(Perm.reportsView);
        return app.core.expenses.list(from: from, to: to);
      case 'pl':
        return [for (final e in r.profitLoss(a, from: from, to: to).entries) {'line': e.key, 'amount': e.value}];
      case 'tb':
        return r.trialBalance(a);
      case 'audit':
        return r.auditTrail(a, from: '${from}T00:00:00', to: '${to}T23:59:59');
      case 'bs':
        a.require(Perm.reportsFinancial);
        final bs = app.core.ledger.balanceSheet(date: to);
        return [
          for (final l in bs.lines)
            {'code': l['code'], 'account': l['name'], 'type': l['type'], 'balance': l['type'] == 'asset' ? l['bal'] : -(l['bal'] as int)},
          {'code': '', 'account': 'Profit not yet closed', 'type': 'equity', 'balance': bs.retainedProfit},
          {'code': '', 'account': 'TOTAL ASSETS', 'type': '', 'balance': bs.assets},
          {'code': '', 'account': 'TOTAL LIABILITIES + EQUITY', 'type': bs.balanced ? 'balanced' : 'NOT BALANCED', 'balance': bs.liabilities + bs.equity + bs.retainedProfit},
        ];
      case 'cf':
        a.require(Perm.reportsFinancial);
        final cf = app.core.ledger.cashFlow(from: from, to: to);
        return [
          {'line': 'Opening cash, bank and wallets', 'amount': cf.opening},
          for (final e in cf.byCounterAccount.entries) {'line': e.key, 'amount': e.value},
          {'line': 'Net change', 'amount': cf.net},
          {'line': 'Closing', 'amount': cf.closing},
        ];
      case 'purchases':
        a.require(Perm.reportsView);
        return app.core.purchases.purchases(from: from, to: to);
      case 'returns':
        a.require(Perm.reportsView);
        return app.db.query(
            'SELECT r.date, r.return_no, c.name customer, r.reason, r.settlement, r.total FROM sales_returns r '
            'JOIN customers c ON c.id = r.customer_id WHERE r.date BETWEEN ? AND ? ORDER BY r.date DESC', [from, to]);
      case 'damaged':
        a.require(Perm.reportsView);
        return app.db.query(
            "SELECT m.date, p.name product, m.txn_type, m.qty, m.reason FROM stock_movements m "
            "JOIN products p ON p.id = m.product_id JOIN locations l ON l.id = m.to_location_id "
            "WHERE l.type IN ('damaged','expired') AND m.date BETWEEN ? AND ? ORDER BY m.date DESC", [from, to]);
      case 'deposits':
        a.require(Perm.reportsFinancial);
        return app.core.containers.depositBalances();
      case 'profit_month':
        return r.profitByMonth(a, from: from, to: to);
      case 'salesman_perf':
        return r.salesmanPerformance(a, from: from, to: to);
      case 'below_cost':
        return r.belowCost(a, from: from, to: to);
      case 'rate_changes':
        return r.rateChanges(a, from: from, to: to);
      case 'far_from_shop':
        return r.farFromShop(a, from: from, to: to);
      case 'route_visits':
        return r.routeVisits(a, date: to);
      case 'dormant_15':
        return r.dormantShops(a, days: 15);
      case 'dormant_30':
        return r.dormantShops(a, days: 30);
      case 'commission':
        a.require(Perm.reportsFinancial);
        return [
          for (final st in app.core.staff.all(kind: 'salesman'))
            {'salesman': st['name'], ...app.core.commissions.compute(st['id'] as String, from: from, to: to)},
        ];
      case 'vehicle_profit':
        a.require(Perm.reportsFinancial);
        return app.db.query(
            "SELECT v.number vehicle, "
            "COALESCE((SELECT SUM(i.total - i.tax) FROM invoices i WHERE i.vehicle_id = v.id AND i.status = 'posted' AND i.date BETWEEN ?1 AND ?2),0) net_sales, "
            "COALESCE((SELECT SUM(l.cogs + l.free_cost) FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id WHERE i.vehicle_id = v.id AND i.status = 'posted' AND i.date BETWEEN ?1 AND ?2),0) goods_cost, "
            "COALESCE((SELECT SUM(e.amount) FROM expenses e WHERE e.vehicle_id = v.id AND e.status = 'posted' AND e.date BETWEEN ?1 AND ?2),0) vehicle_expense "
            "FROM vehicles v ORDER BY v.number", [from, to]).map((r) => {...r,
              'profit': (r['net_sales'] as int) - (r['goods_cost'] as int) - (r['vehicle_expense'] as int)}).toList();
    }
    return const [];
  }

  static bool _isMoney(String col) => const [
        'total', 'amount', 'outstanding', 'cost_value', 'sale_value', 'cash', 'other', 'balance', 'debit', 'credit', 'sales', 'paid', 'value', 'cost', 'profit', 'expected_cash', 'handed_cash',
        'difference', 'recovery', 'commission', 'expense', 'bal', 'deposit', 'net', 'discount', 'tax', 'current', 'd30', 'd60', 'd90', 'over90', 'held', 'gross',
        'margin', 'loss', 'sold', 'rate', 'target', 'expenses', 'extra', 'd0', 'd31', 'd61', 'd90p',
      ].any((m) => col == m || col.endsWith('_$m') || col.startsWith('${m}_'));

  static String _head(String c) {
    if (c == 'grp') return 'Group';
    final t = c.replaceAll('_', ' ');
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final allowed = _reports.where((r) => app.can(r.perm)).toList();
    List<DbRow> rows = const [];
    String? error;
    try {
      rows = _rows(app);
      if (group == 'day' || group == 'month' || group == 'week') {
        rows = [...rows]..sort((a, b) => '${b['grp']}'.compareTo('${a['grp']}'));
      }
    } catch (e) {
      error = errorText(e);
    }
    final cols = rows.isEmpty ? <String>[] : rows.first.keys.where((k) => k != 'id' && !k.endsWith('_id') && k != 'data').toList();
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final money = {for (final c in cols) if (_isMoney(c)) c};
    return PageFrame(
      title: context.tr('reports'),
      actions: [
        // 1.4.11 (his ask): purchase rates came in late, so profit starts from today.
        if (app.can(Perm.setup) && !app.isFieldDevice)
          TextButton.icon(
            key: const Key('profit_from_today'),
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(app.db.setting('profit_from') == null ? 'Start profit from today' : 'Profit from ${app.db.setting('profit_from')}'),
            onPressed: () => _startProfit(context),
          ),
        if (app.can(Perm.exportData))
          IconButton(
            tooltip: context.tr('export_csv'),
            icon: const Icon(Icons.download),
            onPressed: rows.isEmpty
                ? null
                : () => saveOrShareFile(context, CsvExport.bytes(CsvExport.fromRows(rows, columns: cols, moneyColumns: money)),
                    'ZDM-${report.key}-$from-$to.csv'),
          ),
      ],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        // Dates for every report: quick buttons or any day.
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          QuickDates(from: from, to: to, onChanged: (f, t) => setState(() {
                from = f;
                to = t;
              })),
          _DateButton(label: 'From', value: from, onChanged: (d) => setState(() => from = d)),
          _DateButton(label: 'To', value: to, onChanged: (d) => setState(() => to = d)),
        ]),
        const SizedBox(height: 12),
        _kpis(app),
        const SizedBox(height: 12),
        // PC: report groups on the side, the chosen report beside them.
        if (wide) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 270, child: _side(context, allowed)),
            const SizedBox(width: 12),
            Expanded(child: _open(context, report, rows, cols, money, error)),
          ]),
        ]
        else ...[
          ZCard(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: DropdownButton<_Report>(
              value: report,
              isExpanded: true,
              underline: const SizedBox(),
              items: [for (final r in allowed) DropdownMenuItem(value: r, child: Text(r.title))],
              onChanged: (r) => setState(() {
                report = r!;
                group = r.groups?.first;
              }),
            ),
          ),
          const SizedBox(height: 8),
          _open(context, report, rows, cols, money, error),
        ],
      ]),
    );
  }

  /// Old sales get profit 0 and profit counts only from new sales; stock with
  /// no cost gets the purchase rates now on file. Backup first.
  Future<void> _startProfit(BuildContext context) async {
    final app = AppScope.read(context);
    final ok = await confirm(
        context,
        'Profit will start from now:\n'
        '- every sale made so far will show profit 0 (sale amounts and balances do not change)\n'
        '- stock that came in without a purchase rate gets the purchase rate now on each product\n'
        '- new sales from now show their real profit\n'
        'Enter purchase rates on all products first. A backup is saved before this. Go ahead?');
    if (!ok || !context.mounted) return;
    final r = await guardedAsync(context, () async {
      await app.core.backups.create(Actor.system(), await app.backupDir(), kind: 'auto');
      return app.core.stock.startProfitFromNow(app.actor!);
    });
    if (r != null && context.mounted) {
      toast(context, 'Done: ${r['lines']} old sale line(s) set to no profit. Profit now counts from new sales.');
      setState(() {});
    }
  }

  /// The period at a glance: sale, cash, credit, recovery and profit.
  Widget _kpis(AppState app) {
    final a = app.actor!;
    var sale = 0, cash = 0, credit = 0, bills = 0, recovery = 0;
    int? profit;
    try {
      for (final x in app.core.reports.sales(a, groupBy: 'day', from: from, to: to)) {
        sale += x['amount'] as int? ?? 0;
        cash += x['paid'] as int? ?? 0;
        credit += x['credit'] as int? ?? 0;
        bills += x['invoices'] as int? ?? 0;
      }
      for (final x in app.core.reports.recovery(a, from: from, to: to, groupBy: 'day')) {
        recovery += x['amount'] as int? ?? 0;
      }
      if (app.can(Perm.reportsFinancial)) profit = app.core.reports.profitLoss(a, from: from, to: to)['netProfit'];
    } catch (_) {}
    final items = [
      ('Sale ($bills bills)', rs(sale), Icons.trending_up_rounded, const Color(0xFF4F46E5)),
      ('Cash', rs(cash), Icons.payments_rounded, const Color(0xFF16A34A)),
      ('Credit (udhaar)', rs(credit), Icons.account_balance_wallet_rounded, const Color(0xFFF59E0B)),
      ('Recovery', rs(recovery), Icons.savings_rounded, const Color(0xFF0284C7)),
      if (profit != null) ('Profit', rs(profit), Icons.query_stats_rounded, const Color(0xFF7C3AED)),
    ];
    return LayoutBuilder(builder: (context, c) {
      // Phones: two boxes a row; PC: all in one row.
      final per = c.maxWidth < 700 ? 2 : items.length;
      final w = (c.maxWidth - 10 * (per - 1)) / per;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        for (final x in items) StatCard(label: x.$1, value: x.$2, icon: x.$3, color: x.$4, width: w),
      ]);
    });
  }

  /// Report groups as side tabs; the open group lists its reports.
  Widget _side(BuildContext context, List<_Report> allowed) {
    final byKey = {for (final r in allowed) r.key: r};
    final listed = {for (final g in _groups) ...g.$3};
    final groups = [
      for (final g in _groups) (g.$1, g.$2, [for (final k in g.$3) if (byKey[k] != null) byKey[k]!]),
    ];
    final extra = [for (final r in allowed) if (!listed.contains(r.key)) r];
    if (extra.isNotEmpty) groups.add(('More', Icons.more_horiz_rounded, extra));
    final shown = [for (final g in groups) if (g.$3.isNotEmpty) g];
    final open = side.clamp(0, shown.length - 1);
    return ZCard(
      padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < shown.length; i++) ...[
          Material(
            color: i == open ? Z.softOf(context) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: Key('repgroup_$i'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => side = i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                child: Row(children: [
                  Icon(shown[i].$2, size: 18, color: i == open ? Z.g2 : Z.sub(context)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(shown[i].$1, style: TextStyle(fontWeight: i == open ? FontWeight.w800 : FontWeight.w600, fontSize: 13.5))),
                  Icon(i == open ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 18, color: Z.sub(context)),
                ]),
              ),
            ),
          ),
          if (i == open)
            for (final r in shown[i].$3)
              InkWell(
                key: Key('rep_${r.key}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() {
                  report = r;
                  group = r.groups?.first;
                }),
                child: Container(
                  margin: const EdgeInsets.only(left: 16, top: 2, bottom: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: r == report ? Z.g2.withValues(alpha: .12) : null,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    Icon(_icons[r.key] ?? Icons.bar_chart_rounded, size: 16, color: r == report ? Z.g2 : Z.sub(context)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: r == report ? FontWeight.w700 : FontWeight.w500))),
                  ]),
                ),
              ),
        ],
      ]),
    );
  }

  /// The chosen report: its grouping and table.
  Widget _open(BuildContext context, _Report rep, List<DbRow> rows, List<String> cols, Set<String> money, String? error) => ZCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(rep.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            if (rep.groups != null)
              DropdownButton<String>(
                value: group,
                items: [for (final g in rep.groups!) DropdownMenuItem(value: g, child: Text('by $g'))],
                onChanged: (g) => setState(() => group = g),
              ),
            if (!rep.dates) Text('(as of today)', style: TextStyle(color: Z.sub(context))),
          ]),
          const SizedBox(height: 8),
          if (error != null) Text(error, key: const Key('report_error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (error == null)
            RowsTable(
              rows: rows,
              columns: cols,
              money: money,
              headers: {for (final c in cols) c: _head(c)},
              // Balance sheet and trial balance already end with their own totals; balances by date don't add up.
              total: !const {'tb', 'bs', 'pl', 'cf', 'profit_month', 'rate_changes'}.contains(rep.key) && !cols.contains('balance') || rep.key == 'receivables',
            ),
        ]),
      );
}

class _DateButton extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  const _DateButton({required this.label, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () async {
          final d = await showDatePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime(2100), initialDate: DateTime.parse(value));
          if (d != null) onChanged(Clock.dateKey(d));
        },
        icon: const Icon(Icons.calendar_month),
        label: Text('$label $value'),
      );
}
