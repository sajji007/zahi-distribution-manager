import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/widgets.dart';
import 'activity.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  String? status;
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final rows = [for (final e in core.expenses.list(status: status)) if (e['status'] != 'cancelled') e];
    return PageFrame(
      title: context.tr('expenses'),
      fab: app.can(Perm.expensesCreate)
          ? FloatingActionButton.extended(
              key: const Key('add_expense'),
              onPressed: () async {
                if (await expenseForm(context)) setState(() {});
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('add')))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in [null, 'pending', 'posted', 'rejected'])
              ChoiceChip(label: Text(s == null ? 'All' : s == 'posted' ? 'Approved' : s[0].toUpperCase() + s.substring(1)), selected: status == s, onSelected: (_) => setState(() => status = s)),
          ]),
        ),
        Expanded(
          child: rows.isEmpty
              ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
              : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 90), children: [
                  for (final e in rows)
                    ZCard(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.symmetric(vertical: 4), child: ListTile(
                      leading: Chip3D(icon: Icons.receipt_long_rounded, colors: Z.chip(Z.hash('${e['category']}')), size: 42),
                      title: Text('${e['category']} • ${rs(e['amount'])}'),
                      subtitle: Text('${e['date']} • ${e['expense_no']} • ${e['status']}${e['description'] == null ? '' : '\n${e['description']}'}'),
                      trailing: e['status'] == 'pending' && app.can(Perm.expensesApprove)
                          ? Wrap(children: [
                              IconButton(
                                  tooltip: context.tr('approve'),
                                  icon: const Icon(Icons.check, color: Colors.green),
                                  onPressed: () {
                                    guarded(context, () {
                                      core.expenses.approve(app.actor!, e['id'] as String);
                                      return true;
                                    });
                                    setState(() {});
                                  }),
                              IconButton(
                                  tooltip: context.tr('reject'),
                                  icon: const Icon(Icons.close, color: Colors.red),
                                  onPressed: () {
                                    guarded(context, () {
                                      core.expenses.reject(app.actor!, e['id'] as String, 'Rejected by office');
                                      return true;
                                    });
                                    setState(() {});
                                  }),
                            ])
                          : null,
                      // Owner/Admin: tap to edit or delete (the change log keeps the reason).
                      onTap: app.can(Perm.setup) && (e['status'] == 'posted' || e['status'] == 'pending')
                          ? () async {
                              if (await editEntry(context, {
                                'type': 'expense', 'id': e['id'], 'status': '', 'amount': e['amount'], 'no': e['expense_no'],
                                'party': e['category'], 'date': e['date'], 'by_name': null,
                              })) setState(() {});
                            }
                          : null,
                    )),
                ]),
        ),
      ]),
    );
  }
}

/// New expense. On a paired phone it is queued for the office; in the
/// office it is approved straight away when the user may approve.
Future<bool> expenseForm(BuildContext context) async {
  final app = AppScope.read(context);
  final cats = app.core.expenses.categories();
  if (cats.isEmpty) {
    toast(context, 'No expense categories yet', error: true);
    return false;
  }
  String cat = cats.first['id'] as String;
  String method = 'cash';
  String? vehicleId = app.isFieldDevice ? app.device.vehicleId : null;
  final amount = TextEditingController();
  final desc = TextEditingController();
  final form = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text('${context.tr('add')} ${context.tr('expenses')}'),
        content: Form(
          key: form,
          child: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: cat,
                decoration: InputDecoration(labelText: context.tr('category')),
                items: [
                  for (final k in cats)
                    DropdownMenuItem(value: k['id'] as String,
                        child: Text(app.lang == 'ur' && k['name_ur'] != null ? k['name_ur'] as String : k['name'] as String)),
                ],
                onChanged: (v) => set(() => cat = v!),
              ),
              MoneyField(key: const Key('e_amount'), controller: amount, label: context.tr('amount'), required: true),
              if (!app.isFieldDevice) ...[
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: InputDecoration(labelText: context.tr('method')),
                  items: [for (final m in ['cash', 'bank', 'jazzcash', 'easypaisa']) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
                  onChanged: (v) => set(() => method = v!),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: vehicleId,
                  decoration: InputDecoration(labelText: '${context.tr('vehicle')} (paid from vehicle cash)'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('-')),
                    for (final v in app.core.vehicles.all()) DropdownMenuItem(value: v['id'] as String, child: Text(v['number'] as String)),
                  ],
                  onChanged: (v) => set(() => vehicleId = v),
                ),
              ],
              TextField(controller: desc, decoration: InputDecoration(labelText: context.tr('notes'))),
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('e_save'),
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final d = desc.text.trim().isEmpty ? null : desc.text.trim();
              final r = guarded(c, () => app.isFieldDevice
                  ? app.device.expense(app.actor!, categoryId: cat, amount: paisa(amount), description: d)
                  : app.core.expenses.create(app.actor!, categoryId: cat, amount: paisa(amount), method: method, vehicleId: vehicleId, description: d));
              if (r != null) Navigator.pop(c, true);
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  if (ok == true && context.mounted) toast(context, context.tr('saved'));
  return ok ?? false;
}
