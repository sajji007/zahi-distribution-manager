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
        return r.stockReport(a);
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
    final money = {for (final c in cols) if (_isMoney(c)) c};
    return PageFrame(
      title: context.tr('reports'),
      actions: [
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
        ZCard(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          DropdownButton<_Report>(
            value: report,
            items: [for (final r in allowed) DropdownMenuItem(value: r, child: Text(r.title))],
            onChanged: (r) => setState(() {
              report = r!;
              group = r.groups?.first;
            }),
          ),
          if (report.groups != null)
            DropdownButton<String>(
              value: group,
              items: [for (final g in report.groups!) DropdownMenuItem(value: g, child: Text('by $g'))],
              onChanged: (g) => setState(() => group = g),
            ),
          if (report.dates) ...[
            _DateButton(label: 'From', value: from, onChanged: (d) => setState(() => from = d)),
            _DateButton(label: 'To', value: to, onChanged: (d) => setState(() => to = d)),
          ],
          if (report.dates)
            QuickDates(from: from, to: to, onChanged: (f, t) => setState(() {
                  from = f;
                  to = t;
                })),
        ])),
        const SizedBox(height: 8),
        if (error != null) Text(error, key: const Key('report_error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (error == null)
          RowsTable(
            rows: rows,
            columns: cols,
            money: money,
            headers: {for (final c in cols) c: _head(c)},
          ),
      ]),
    );
  }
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
