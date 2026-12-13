import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = app.core.reports.dashboard(app.actor!);
    int n(String k) => (d[k] as int?) ?? 0;
    final cards = <Widget>[
      StatCard(label: context.tr('today_sales'), value: rs(d['sales_today']), icon: Icons.point_of_sale),
      StatCard(label: context.tr('today_recovery'), value: rs(d['recovery_today']), icon: Icons.payments),
      StatCard(label: context.tr('today_expenses'), value: rs(d['expenses_today']), icon: Icons.receipt_long),
      if (d.containsKey('cash_in_hand')) StatCard(label: context.tr('cash_in_hand'), value: rs(d['cash_in_hand']), icon: Icons.account_balance_wallet),
      if (d.containsKey('receivables')) StatCard(label: context.tr('receivables'), value: rs(d['receivables']), icon: Icons.call_received),
      if (d.containsKey('payables')) StatCard(label: context.tr('payables'), value: rs(d['payables']), icon: Icons.call_made),
      if (d.containsKey('inventory_value')) StatCard(label: context.tr('stock_value'), value: rs(d['inventory_value']), icon: Icons.inventory),
      if (d.containsKey('net_profit_month')) StatCard(label: context.tr('net_profit_month'), value: rs(d['net_profit_month']), icon: Icons.trending_up),
      StatCard(label: context.tr('pending_orders'), value: '${n('orders_pending')}', icon: Icons.assignment),
      StatCard(label: context.tr('pending_closings'), value: '${n('closings_pending')}', icon: Icons.fact_check,
          color: n('closings_pending') > 0 ? Colors.orange : null),
      StatCard(label: context.tr('low_stock'), value: '${n('low_stock_items')}', icon: Icons.warning_amber,
          color: n('low_stock_items') > 0 ? Colors.orange : null),
      if (app.moduleOn('containers'))
        StatCard(label: context.tr('bottles_with_customers'), value: '${n('containers_with_customers')}', icon: Icons.water_drop),
      if (n('sync_conflicts') > 0)
        StatCard(label: context.tr('conflicts'), value: '${n('sync_conflicts')}', icon: Icons.sync_problem, color: Colors.red),
    ];
    final top = (d['top_products_today'] as List).cast<Map<String, Object?>>();
    return PageFrame(
      title: context.tr('dashboard'),
      actions: [IconButton(onPressed: () => setState(() {}), icon: const Icon(Icons.refresh))],
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${app.db.setting('business_name') ?? ''} — ${d['date']}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: cards),
        const SizedBox(height: 20),
        if (top.isNotEmpty) ...[
          Text('Top products today', style: Theme.of(context).textTheme.titleMedium),
          RowsTable(rows: top, columns: const ['name', 'qty', 'amount'], money: const {'amount'}),
        ],
      ]),
    );
  }
}
