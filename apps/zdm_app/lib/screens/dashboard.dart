import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' show Perm;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/send_list.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'customers.dart' show receivePayment;
import 'money.dart';
import 'purchases.dart' show PurchaseForm, pickAndPaySupplier;
import 'recovery_list.dart';
import 'shell.dart' show ShellNav;

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String _greeting(BuildContext context) {
    final h = DateTime.now().hour;
    return context.tr(h < 12 ? 'good_morning' : h < 17 ? 'good_afternoon' : 'good_evening');
  }

  /// Choose a customer, then take the payment.
  Future<void> _receive() async {
    final app = AppScope.read(context);
    final c = await pickRow(context, context.tr('receive_payment'), app.core.customers.listFor(app.actor!), (r) => r['name'] as String,
        subtitle: (r) => [r['shop_name'], r['mobile'], if (app.seesBalance) rs(app.core.customers.balance(r['id'] as String))].where((e) => e != null && e != '').join(' • '));
    if (c != null && mounted) await receivePayment(context, c['id'] as String);
  }

  /// Daily sales totals for the 7 days ending on [date].
  List<(String, int)> _week(AppState app, String date) {
    final end = DateTime.parse(date);
    final days = [for (var i = 6; i >= 0; i--) end.subtract(Duration(days: i))];
    String iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final rows = app.core.reports.sales(app.actor!, groupBy: 'day', from: iso(days.first), to: iso(days.last));
    final by = {for (final r in rows) '${r['grp']}': (r['amount'] as int?) ?? 0};
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return [for (final d in days) (names[d.weekday - 1], by[iso(d)] ?? 0)];
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = app.core.reports.dashboard(app.actor!);
    final nav = ShellNav.of(context);
    void go(String k) => nav?.go(k);
    int n(String k) => (d[k] as int?) ?? 0;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    bool has(String k) => nav?.has(k) ?? false;
    Future<void> then(Future<void> f) async {
      await f;
      if (mounted) setState(() {});
    }

    // His pick (A): the main jobs in front, one tap each.
    final edit = !app.viewOnly;
    final actions = <(String, IconData, int, bool, VoidCallback)>[
      ('new_sale', Icons.add_shopping_cart_rounded, 2, has('new_sale'), () => go('new_sale')),
      ('receive_payment', Icons.call_received_rounded, 0, edit && has('customers') && app.can(Perm.recoveryCreate), () => then(_receive())),
      ('customers', Icons.people_alt_rounded, 1, has('customers'), () => go('customers')),
      ('orders', Icons.assignment_rounded, 4, has('orders'), () => go('orders')),
      ('add_purchase', Icons.shopping_bag_rounded, 3, edit && has('purchases'), () => then(Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => AppScope(state: app, child: const PurchaseForm()))))),
      ('suppliers', Icons.factory_rounded, 5, has('suppliers'), () => go('suppliers')),
      ('pay_supplier', Icons.payments_rounded, 6, edit && has('suppliers') && app.can(Perm.supplierPay), () => then(pickAndPaySupplier(context))),
      ('stock', Icons.warehouse_rounded, 5, has('stock'), () => go('stock')),
      ('products', Icons.inventory_2_rounded, 1, has('products'), () => go('products')),
      ('expenses', Icons.receipt_long_rounded, 6, has('expenses'), () => go('expenses')),
      ('staff_salary', Icons.badge_rounded, 4, has('staff_pay'), () => go('staff_pay')),
      ('reports', Icons.bar_chart_rounded, 7, has('reports'), () => go('reports')),
    ].where((a) => a.$4).toList();

    final stats = <Widget>[
      if (d.containsKey('receivables'))
        _stat(context, 'receivables', rs(d['receivables']), Icons.call_received_rounded, 1, wide, () => go('customers')),
      if (d.containsKey('payables')) _stat(context, 'payables', rs(d['payables']), Icons.call_made_rounded, 3, wide, () => go('purchases')),
      if (d.containsKey('inventory_value')) _stat(context, 'stock_value', rs(d['inventory_value']), Icons.inventory_rounded, 5, wide, () => go('stock')),
      if (d.containsKey('net_profit_month')) _stat(context, 'net_profit_month', rs(d['net_profit_month']), Icons.trending_up_rounded, 0, wide, () => go('reports')),
      _stat(context, 'pending_orders', '${n('orders_pending')}', Icons.assignment_rounded, 4, wide, () => go('orders')),
      _stat(context, 'pending_closings', '${n('closings_pending')}', Icons.fact_check_rounded, n('closings_pending') > 0 ? 2 : 7, wide, () => go('vehicles')),
      _stat(context, 'low_stock', '${n('low_stock_items')}', Icons.warning_amber_rounded, n('low_stock_items') > 0 ? 6 : 7, wide, () => go('stock')),
      if (app.moduleOn('containers'))
        _stat(context, 'bottles_with_customers', '${n('containers_with_customers')}', Icons.water_drop_rounded, 5, wide, () => go('water')),
      if (n('sync_conflicts') > 0) _stat(context, 'conflicts', '${n('sync_conflicts')}', Icons.sync_problem_rounded, 6, wide, () => go('sync')),
    ];
    final top = (d['top_products_today'] as List).cast<Map<String, Object?>>();
    final week = _week(app, '${d['date']}');

    final header = Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_greeting(context)}, ${app.actor!.displayName} 👋',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 13.5, fontWeight: FontWeight.w500)),
          Text(app.businessName.isEmpty ? context.tr('dashboard') : app.businessName,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: Z.compact ? 18 : 22, fontWeight: FontWeight.w800)),
        ]),
      ),
      if (app.featureOn('day_summary_whatsapp')) ...[
        SquareIconButton(
            key: const Key('day_summary_whatsapp'),
            icon: Icons.share_rounded,
            tooltip: "Today's summary on WhatsApp",
            onTap: () => openWhatsApp(context, null, daySummaryText(app, d))),
        const SizedBox(width: 8),
      ],
      SquareIconButton(icon: Icons.refresh_rounded, tooltip: 'Refresh', onTap: () => setState(() {})),
    ]);
    // Alerts only when something needs a look, so the page stays light.
    final dues = app.can(Perm.purchasesManage) && app.featureOn('supplier_dues')
        ? app.core.purchases.supplierDues(app.actor!).where((r) => (r['days_left'] as int) <= 3).toList()
        : const <Map<String, Object?>>[];
    // 1.4.11: owner/admin alerts (also on the owner phone's Office screen).
    final owner = app.can(Perm.totalsView);
    final targets = owner ? app.core.reports.salesmanTargets(app.actor!) : const <Map<String, Object?>>[];
    final late = owner && app.seesBalance && app.featureOn('late_payers')
        ? app.core.reports.latePayers(app.actor!)
        : const <Map<String, Object?>>[];
    final alerts = <Widget>[
      if (owner && n('low_stock_items') > 0)
        _alert(context, Icons.inventory_2_outlined, '${n('low_stock_items')} item(s) low in stock: add a purchase', () => go('stock')),
      if (owner && n('over_limit_shops') > 0)
        _alert(context, Icons.credit_card_off_outlined, '${n('over_limit_shops')} shop(s) above their credit limit', () => go('customers')),
      if (late.isNotEmpty)
        _alert(context, Icons.hourglass_bottom_rounded,
            '${late.length} shop(s) paid nothing for ${app.core.reports.lateDays} days or more', () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const RecoveryListScreen(late: true))))
                .then((_) { if (mounted) setState(() {}); }), key: const Key('late_shops')),
      if (n('below_cost_today') > 0 && app.can(Perm.pricesView))
        _alert(context, Icons.warning_amber_rounded, '${n('below_cost_today')} item(s) sold below cost today', () => go('reports')),
      if (n('orders_late') > 0)
        _alert(context, Icons.schedule_rounded, '${n('orders_late')} order(s) waiting 2 days or more, not delivered yet', () => go('orders')),
      if (dues.isNotEmpty)
        _alert(context, Icons.event_note_rounded,
            '${dues.length} supplier payment(s) due soon: ${dues.map((r) => r['supplier']).take(3).join(', ')}', () => go('supplier_dues')),
    ];

    // Cash and bank open one page to put a difference right (his ask, after 1.4.23).
    final money = canOpenMoney(app) ? () => openMoney(context, () { if (mounted) setState(() {}); }) : null;
    final bank = d.containsKey('bank_and_wallets') && app.featureOn('bank_card');
    final hero = HeroBanner(
      taps: [null, null, if (d.containsKey('cash_in_hand')) money, if (bank) money],
      label: '${context.tr('today_sales')} • ${d['date']}',
      value: rs(d['sales_today']),
      badge: const Icon(Icons.trending_up_rounded, color: Colors.white),
      minis: [
        (context.tr('recovery'), rs(d['recovery_today'])),
        (context.tr('expenses'), rs(d['expenses_today'])),
        if (d.containsKey('cash_in_hand')) (context.tr('cash_in_hand'), rs(d['cash_in_hand'])),
        // His ask, after 1.4.23: bank, JazzCash and Easypaisa together, beside the cash.
        if (bank) (context.tr('cash_in_bank'), rs(d['bank_and_wallets'])),
      ],
    );

    final quick = actions.isEmpty
        ? const SizedBox.shrink()
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle(context.tr('quick_actions')),
            LayoutBuilder(builder: (context, c) {
              final cols = c.maxWidth > 1000 ? 6 : 4;
              final w = (c.maxWidth - (cols - 1) * 10) / cols;
              return Wrap(spacing: 10, runSpacing: wide ? 10 : 14, children: [
                for (final a in actions)
                  SizedBox(
                    width: w,
                    child: wide
                        ? ZCard(
                            key: Key('quick_${a.$1}'),
                            padding: const EdgeInsets.all(12),
                            onTap: a.$5,
                            child: Row(children: [
                              Chip3D(icon: a.$2, colors: Z.chip(a.$3), size: 42, solid: true),
                              const SizedBox(width: 10),
                              Expanded(child: Text(context.tr(a.$1), maxLines: 2, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                            ]),
                          )
                        : InkWell(
                            key: Key('quick_${a.$1}'),
                            borderRadius: BorderRadius.circular(18),
                            onTap: a.$5,
                            child: Column(children: [
                              Chip3D(icon: a.$2, colors: Z.chip(a.$3), size: 58, solid: true),
                              const SizedBox(height: 6),
                              Text(context.tr(a.$1),
                                  textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ]),
                          ),
                  ),
              ]);
            }),
          ]);

    final chart = ZCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('last_7_days'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
        const SizedBox(height: 12),
        BarChartZ(bars: week, height: wide ? 170 : 130),
      ]),
    );

    final topCard = ZCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('top_products_today'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
        const SizedBox(height: 4),
        if (top.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(child: Text(context.tr('no_data'), style: TextStyle(color: Z.sub(context)))),
          ),
        for (var i = 0; i < top.length; i++)
          ZRow(
            leading: ProductThumb(name: '${top[i]['name']}', size: 44, radius: 14),
            title: '${top[i]['name']}',
            subtitle: '${context.tr('qty')}: ${app.core.products.qtyText(top[i]['product_id'], top[i]['qty'] as int)}',
            trailing: Text(rs(top[i]['amount']), style: TextStyle(fontWeight: FontWeight.w800, color: Z.accent(context))),
            divider: i < top.length - 1,
          ),
      ]),
    );

    final statGrid = LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 1000 ? 4 : c.maxWidth > 560 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final s in stats) SizedBox(width: w, child: s)]);
    });

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => setState(() {}),
          child: ListView(
            padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 12, wide ? 24 : 16, 24),
            children: [
              header,
              const SizedBox(height: 16),
              for (final a in alerts) Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
              hero,
              quick,
              if (targets.isNotEmpty) ...[
                const SectionTitle('Salesman targets (this month)'),
                for (final t in targets) _target(context, t),
                const SizedBox(height: 8),
              ],
              SectionTitle(context.tr('todays_summary')),
              statGrid,
              const SizedBox(height: 16),
              if (wide)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 6, child: chart),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: topCard),
                ])
              else ...[chart, const SizedBox(height: 14), topCard],
            ],
          ),
        ),
      ),
    );
  }

  /// One salesman: sales and recovery so far this month against the target.
  Widget _target(BuildContext context, Map<String, Object?> t) {
    Widget bar(String label, int done, int target) {
      if (target <= 0) return const SizedBox.shrink();
      final pct = done / target;
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          SizedBox(width: 64, child: Text(label, style: TextStyle(color: Z.sub(context), fontSize: 12))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct.clamp(0, 1).toDouble(),
                minHeight: 8,
                color: pct >= 1 ? Colors.green : pct >= .5 ? Colors.orange : Colors.red,
                backgroundColor: Z.sub(context).withValues(alpha: .15),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('${rs(done)} / ${rs(target)} (${(pct * 100).round()}%)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      );
    }

    return ZCard(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${t['salesman']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        bar('Sales', t['sales'] as int, t['sales_target'] as int),
        bar('Recovery', t['recovery'] as int, t['recovery_target'] as int),
      ]),
    );
  }

  Widget _alert(BuildContext context, IconData icon, String text, VoidCallback onTap, {Key? key}) => Material(
        key: key,
        color: Colors.amber.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: ShellNav.of(context) == null ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(icon, color: Colors.orange.shade800, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: TextStyle(color: Z.compact || Z.isDark(context) ? Colors.orange.shade900 : const Color(0xFF7C2D12), fontWeight: FontWeight.w600, fontSize: 13))),
              Icon(Icons.chevron_right_rounded, color: Colors.orange.shade800),
            ]),
          ),
        ),
      );

  Widget _stat(BuildContext context, String key, String value, IconData icon, int tone, bool wide, VoidCallback onTap) => StatCard(
        label: context.tr(key),
        value: value,
        icon: icon,
        tone: tone,
        width: double.infinity,
        onTap: ShellNav.of(context) == null ? null : onTap,
      );
}
