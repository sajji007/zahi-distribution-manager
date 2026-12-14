import 'package:material_ui/material_ui.dart';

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
        if (d.vehicleId == null)
          const Card(child: ListTile(leading: Icon(Icons.info), title: Text('This phone has no vehicle. Ask the office to pair it with a vehicle.'))),
        Wrap(spacing: 8, runSpacing: 8, children: [
          StatCard(icon: Icons.point_of_sale, label: context.tr('sales'), value: rs(s['sales'])),
          StatCard(icon: Icons.payments, label: 'Cash', value: rs(s['cash'])),
          StatCard(icon: Icons.phone_android, label: 'Digital', value: rs(s['digital'])),
          StatCard(icon: Icons.savings, label: context.tr('recovery'), value: rs(s['recovery'])),
          StatCard(icon: Icons.receipt_long, label: context.tr('expenses'), value: rs(s['expense'])),
          StatCard(icon: Icons.cloud_upload, label: 'Not synced yet', value: '${s['pending']}'),
        ]),
        const SizedBox(height: 16),
        Text('Stock in my vehicle', style: Theme.of(context).textTheme.titleMedium),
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
