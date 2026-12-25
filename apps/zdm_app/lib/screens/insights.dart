import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';

/// Business insights at a glance, like a trading board: sales trend,
/// best and slowest items, stock that is not moving, low stock and
/// stock value by category.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int days = 30;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final a = app.actor!;
    final to = core.ctx.today();
    final from = Clock.dateKey(DateTime.parse(to).subtract(Duration(days: days - 1)));
    final trend = core.reports.dailySales(a, days: days > 14 ? 14 : days);
    final top = core.reports.itemRanking(a, from: from, to: to, limit: 10);
    final slow = core.reports.itemRanking(a, from: from, to: to, slow: true, limit: 10);
    final dead = core.reports.deadStock(a, since: from);
    final low = core.stock.lowStock();
    final summary = core.stock.stockSummary();
    final value = StockService.valueOf(summary);
    final total = trend.fold<int>(0, (s, r) => s + (r['amount'] as int));
    final maxDay = trend.fold<int>(1, (m, r) => (r['amount'] as int) > m ? r['amount'] as int : m);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    Widget panel(String title, IconData icon, Widget child) => ZCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(icon, size: 20, color: Z.g2), const SizedBox(width: 8), Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))]),
            const SizedBox(height: 10),
            child,
          ]),
        );

    Widget rank(List<DbRow> rows, {required bool good}) => Column(children: [
          if (rows.isEmpty) Text(context.tr('no_data'), style: TextStyle(color: Z.sub(context))),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 22, child: Text('${i + 1}', style: TextStyle(color: Z.sub(context)))),
                Expanded(child: Text('${rows[i]['product']}', overflow: TextOverflow.ellipsis)),
                Text('${core.products.qtyText(rows[i]['product_id'], rows[i]['qty'] as int)} • ${rs(rows[i]['amount'])}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: good ? Z.g2 : Z.o2)),
              ]),
            ),
        ]);

    final trendBars = SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final r in trend)
          Expanded(
            child: Tooltip(
              message: '${r['date']}: ${rs(r['amount'])}',
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 4 + 110 * ((r['amount'] as int) / maxDay),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Z.g2, Z.o2], begin: Alignment.bottomCenter, end: Alignment.topCenter),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 4),
                Text('${r['date']}'.substring(8), style: TextStyle(fontSize: 10, color: Z.sub(context))),
              ]),
            ),
          ),
      ]),
    );

    final topCust = core.reports.topCustomers(a, from: from, to: to, limit: 10);
    final payers = core.reports.topPayers(a, from: from, to: to, limit: 10);
    final methods = core.reports.paymentsByMethod(a, from: from, to: to);
    Widget list(List<DbRow> rows, String name, String Function(DbRow) right, {String Function(DbRow)? sub}) => Column(children: [
          if (rows.isEmpty) Text(context.tr('no_data'), style: TextStyle(color: Z.sub(context))),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 22, child: Text('${i + 1}', style: TextStyle(color: Z.sub(context)))),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${rows[i][name]}', overflow: TextOverflow.ellipsis),
                    if (sub != null) Text(sub(rows[i]), style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
                  ]),
                ),
                Text(right(rows[i]), style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
        ]);
    final cards = <Widget>[
      panel('Sales, last ${trend.length} days: ${rs(total)}', Icons.show_chart, trendBars),
      panel('Best sellers ($days days)', Icons.trending_up, rank(top, good: true)),
      panel('Slow sellers ($days days)', Icons.trending_down, rank(slow, good: false)),
      panel('Top customers ($days days)', Icons.emoji_events_outlined,
          list(topCust, 'customer', (r) => rs(r['amount']), sub: (r) => '${r['bills']} bills • paid ${rs(r['paid'])}${r['balance'] == null ? '' : ' • owes ${rs(r['balance'])}'}')),
      panel('Top payments ($days days)', Icons.payments_outlined, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final m in methods) Chip(label: Text('${PrintLabels.of(m['method'] as String, app.lang)}: ${rs(m['amount'])}')),
        ]),
        const SizedBox(height: 6),
        list(payers, 'customer', (r) => rs(r['amount']), sub: (r) => '${r['payments']} payments • cash ${rs(r['cash'])}'),
      ])),
      panel('Not sold in $days days, still in stock (${dead.length})', Icons.inventory_2_outlined, Column(children: [
        if (dead.isEmpty) Text('Everything in stock has sold.', style: TextStyle(color: Z.sub(context))),
        for (final r in dead.take(12))
          Row(children: [Expanded(child: Text('${r['product']}')), Text(core.products.qtyText(r['product_id'], r['in_stock'] as int), style: const TextStyle(fontWeight: FontWeight.w700))]),
      ])),
      panel('Low stock (${low.length})', Icons.warning_amber_rounded, Column(children: [
        if (low.isEmpty) Text('No product is below its minimum.', style: TextStyle(color: Z.sub(context))),
        for (final r in low.take(12))
          Row(children: [
            Expanded(child: Text('${r['name']}')),
            Text('${core.products.qtyText(r['id'], r['qty'] as int)} / min ${core.products.qtyText(r['id'], r['min_stock'] as int)}', style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.red)),
          ]),
      ])),
      if (app.can(Perm.pricesView))
        panel('Stock value by category', Icons.pie_chart_outline, Column(children: [
          for (final r in core.reports.stockByCategory(a))
            Row(children: [
              Expanded(child: Text('${r['category']} (${r['items']})')),
              Text('${rs(r['cost_value'])} • sale ${rs(r['sale_value'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
        ])),
    ];

    return PageFrame(
      title: 'Insights',
      actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {}))],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final d in [7, 30, 90]) ZPill('$d days', selected: days == d, onTap: () => setState(() => days = d)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 10, children: [
          StatCard(icon: Icons.payments, label: 'Sales (${trend.length} days)', value: rs(total), width: 220),
          if (app.can(Perm.pricesView)) StatCard(icon: Icons.inventory, label: 'Stock at cost', value: rs(value.cost), width: 220, tone: 1),
          if (app.can(Perm.pricesView)) StatCard(icon: Icons.sell, label: 'Stock at sale price', value: rs(value.sale), width: 220, tone: 2),
          StatCard(icon: Icons.warning, label: 'Low stock items', value: '${low.length}', width: 220, color: Colors.red),
        ]),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, c) {
          final cols = wide ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final card in cards) SizedBox(width: w, child: card)]);
        }),
      ]),
    );
  }
}
