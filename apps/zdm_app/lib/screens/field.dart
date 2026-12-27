import 'package:material_ui/material_ui.dart';

import 'package:zdm_core/zdm_core.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'expenses.dart';

/// Phone screens for salesmen and drivers. Everything here is recorded on
/// the phone and goes to the office on the next sync; the office decides.

class FieldTodayScreen extends StatefulWidget {
  const FieldTodayScreen({super.key});
  @override
  State<FieldTodayScreen> createState() => _FieldTodayScreenState();
}

class _FieldTodayScreenState extends State<FieldTodayScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final d = app.device;
    final date = today(context);
    final s = d.daySummary(date);
    final stock = [
      for (final p in core.products.all(activeOnly: true))
        if (d.allocation(p['id'] as String) != 0 || d.available(p['id'] as String) != 0) p,
    ];
    final company = core.setup.company();
    return PageFrame(
      title: context.tr('dashboard'),
      actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {}))],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text('${company['business_name'] ?? ''} • $date', style: Theme.of(context).textTheme.titleMedium),
        if (app.license.readOnly)
          Card(color: Colors.red.shade50, child: ListTile(leading: const Icon(Icons.lock), title: Text(app.license.message))),
        if (app.can(Perm.totalsView) && d.ownerView() != null) ..._owner(context, d.ownerView()!),
        if (d.vehicleId == null && !app.can(Perm.totalsView))
          const Card(child: ListTile(leading: Icon(Icons.info), title: Text('This phone has no vehicle. Ask the office to pair it with a vehicle.'))),
        if (app.can(Perm.totalsView)) Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text('My work today', style: Theme.of(context).textTheme.titleSmall)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          StatCard(icon: Icons.point_of_sale, label: context.tr('sales'), value: rs(s['sales'])),
          StatCard(icon: Icons.payments, label: 'Cash', value: rs(s['cash'])),
          StatCard(icon: Icons.phone_android, label: 'Digital', value: rs(s['digital'])),
          StatCard(icon: Icons.savings, label: context.tr('recovery'), value: rs(s['recovery'])),
          StatCard(icon: Icons.receipt_long, label: context.tr('expenses'), value: rs(s['expense'])),
          StatCard(icon: Icons.cloud_upload, label: 'Not synced yet', value: '${s['pending']}'),
        ]),
        const SizedBox(height: 16),
        Text(d.vehicleId == null ? 'Stock' : 'Stock in my vehicle', style: Theme.of(context).textTheme.titleMedium),
        if (stock.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(context.tr('no_data'))),
        for (final p in stock)
          ListTile(
            dense: true,
            title: Text(p['name'] as String),
            subtitle: Text('Loaded: ${core.products.describeQty(p['id'] as String, d.allocation(p['id'] as String))}'),
            trailing: Text(core.products.describeQty(p['id'] as String, d.available(p['id'] as String)),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
      ]),
    );
  }
}

/// Company summary from the office's last sync, for owner/admin phones.
List<Widget> _owner(BuildContext context, Map<String, Object?> o) {
  final dash = (o['dash'] as Map).cast<String, Object?>();
  final due = ((o['top_due'] as List?) ?? const []).cast<Map>();
  final men = ((o['by_salesman'] as List?) ?? const []).cast<Map>();
  final at = (o['at'] as String? ?? '').replaceFirst('T', ' ');
  Widget tile(IconData i, String label, Object? v, {bool money = true}) => SizedBox(
        width: 160,
        child: StatCard(icon: i, label: label, value: money ? rs(v) : '${v ?? 0}'),
      );
  return [
    const SizedBox(height: 8),
    Text('Office summary', style: Theme.of(context).textTheme.titleSmall),
    Text('Updated ${at.length > 16 ? at.substring(0, 16) : at}. Sync for latest.', style: TextStyle(color: Z.sub(context), fontSize: 12)),
    const SizedBox(height: 6),
    Wrap(key: const Key('owner_view'), spacing: 8, runSpacing: 8, children: [
      tile(Icons.point_of_sale, context.tr('sales'), dash['sales_today']),
      tile(Icons.savings, context.tr('recovery'), dash['recovery_today']),
      tile(Icons.calendar_month, context.tr('sales_month'), dash['sales_month']),
      if (dash['receivables'] != null) tile(Icons.account_balance_wallet, context.tr('receivables'), dash['receivables']),
      if (dash['cash_in_hand'] != null) tile(Icons.payments, context.tr('cash_in_hand'), dash['cash_in_hand']),
      if (dash['bank_and_wallets'] != null)
        tile(Icons.account_balance, context.tr((dash['wallets_balance'] ?? 0) == 0 ? 'bank' : 'bank_wallets'), dash['bank_and_wallets']),
      if (dash['net_profit_month'] != null) tile(Icons.trending_up, context.tr('net_profit_month'), dash['net_profit_month']),
      tile(Icons.assignment, context.tr('orders'), dash['orders_pending'], money: false),
    ]),
    if (men.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text('Sales by salesman today', style: Theme.of(context).textTheme.titleSmall),
      for (final m in men)
        ListTile(dense: true, visualDensity: VisualDensity.compact, title: Text('${m['grp'] ?? '-'}'), trailing: Text(rs(m['amount']))),
    ],
    if (due.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text('Highest balances', style: Theme.of(context).textTheme.titleSmall),
      for (final c in due)
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          title: Text('${c['name']}'),
          subtitle: Text([c['shop_name'], c['route']].where((x) => x != null && '$x'.isNotEmpty).join(' • ')),
          trailing: Text(rs(c['balance']), style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
    ],
  ];
}

class FieldExpenseScreen extends StatefulWidget {
  const FieldExpenseScreen({super.key});
  @override
  State<FieldExpenseScreen> createState() => _FieldExpenseScreenState();
}

class _FieldExpenseScreenState extends State<FieldExpenseScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.db.query("SELECT event_id, status, payload, created_at FROM outbox WHERE type = 'expense.create' ORDER BY seq DESC");
    return PageFrame(
      title: context.tr('expenses'),
      fab: FloatingActionButton.extended(
        key: const Key('add_expense'),
        onPressed: () async {
          if (await expenseForm(context)) setState(() {});
        },
        icon: const Icon(Icons.add),
        label: Text(context.tr('add')),
      ),
      body: rows.isEmpty
          ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
          : ListView(children: [
              for (final r in rows)
                ListTile(
                  leading: Icon(r['status'] == 'applied' ? Icons.cloud_done : r['status'] == 'rejected' ? Icons.block : Icons.cloud_upload),
                  title: Text('${r['created_at']}'.substring(0, 10)),
                  subtitle: Text('${r['status']}'),
                ),
            ]),
    );
  }
}

class FieldClosingScreen extends StatefulWidget {
  const FieldClosingScreen({super.key});
  @override
  State<FieldClosingScreen> createState() => _FieldClosingScreenState();
}

class _FieldClosingScreenState extends State<FieldClosingScreen> {
  final handed = TextEditingController();
  final note = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final date = today(context);
    final s = app.device.daySummary(date);
    final expected = (s['cash'] ?? 0) + 0 - (s['expense'] ?? 0);
    final submitted = app.db.query("SELECT status FROM outbox WHERE type = 'closing.submit' AND event_id LIKE ? ORDER BY seq DESC LIMIT 1",
        ['%']).firstOrNull;
    return PageFrame(
      title: context.tr('closing'),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(date, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          StatCard(icon: Icons.payments, label: 'Cash sales', value: rs(s['cash'])),
          StatCard(icon: Icons.savings, label: context.tr('recovery'), value: rs(s['recovery'])),
          StatCard(icon: Icons.receipt_long, label: context.tr('expenses'), value: rs(s['expense'])),
        ]),
        const SizedBox(height: 8),
        Text('Cash this phone recorded, minus cash expenses: ${rs(expected + (s['recovery'] ?? 0))}'),
        const Text('The office counts the final expected cash, including opening cash and stock, when it approves the closing.'),
        const SizedBox(height: 12),
        MoneyField(controller: handed, label: 'Cash I am handing over', required: true),
        TextField(controller: note, maxLines: 2, decoration: const InputDecoration(labelText: 'Explanation (needed if cash is short or extra)')),
        const SizedBox(height: 12),
        if (submitted != null) Text('Last closing sent: ${submitted['status']}'),
        FilledButton.icon(
          key: const Key('submit_closing'),
          onPressed: () async {
            if (handed.text.trim().isEmpty) return toast(context, 'Enter the cash you are handing over', error: true);
            if (!await confirm(context, 'Send closing for $date with ${rs(paisa(handed))}?')) return;
            if (!context.mounted) return;
            guarded(context, () => app.device.submitClosing(app.actor!, date: date, handedCash: paisa(handed), explanation: note.text.trim().isEmpty ? null : note.text.trim()),
                success: 'Closing saved. Sync to send it to the office.');
            setState(() {});
          },
          icon: const Icon(Icons.send),
          label: Text(context.tr('submit')),
        ),
      ]),
    );
  }
}
