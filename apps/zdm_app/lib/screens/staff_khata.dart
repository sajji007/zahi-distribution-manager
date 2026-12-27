import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'money.dart' show canSettle, settleDialog;
import 'purchase_detail.dart' show askReason;

/// "we owe Rs 500", "took Rs 500 in advance" or "khata clear".
String staffBalanceText(int b) => b == 0 ? 'khata clear' : b > 0 ? 'we owe ${rs(b)}' : 'took ${rs(-b)} in advance';

Widget _methodField(BuildContext context, String method, ValueChanged<String> onChanged) => DropdownButtonFormField<String>(
      initialValue: method,
      decoration: const InputDecoration(labelText: 'Paid from'),
      items: [for (final m in Ledger.methods) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, AppScope.read(context).lang)))],
      onChanged: (v) => onChanged(v!),
    );

/// Money given to a staff member during the month.
Future<bool> giveMoneyDialog(BuildContext context, String staffId) async {
  final app = AppScope.read(context);
  final staff = app.core.staff;
  final amount = TextEditingController(), note = TextEditingController();
  var method = 'cash';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text('Give money: ${staff.get(staffId)['name']}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Now: ${staffBalanceText(staff.khataBalance(staffId))}. It is cut from the salary by itself.'),
            MoneyField(key: const Key('give_amount'), controller: amount, label: context.tr('amount'), required: true),
            _methodField(context, method, (v) => set(() => method = v)),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('give_save'),
            onPressed: () {
              final r = guarded(c, () => staff.giveMoney(app.actor!, staffId: staffId, amount: paisa(amount), method: method, note: note.text.trim()));
              if (r != null) Navigator.pop(c, true);
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// Month-end salary: salary, less money already taken, is what is left to pay.
Future<bool> paySalaryDialog(BuildContext context, String staffId) async {
  final app = AppScope.read(context);
  final core = app.core;
  final s = core.staff.get(staffId);
  final today = DateTime.parse(core.ctx.today());
  final months = [for (var i = 0; i < 4; i++) Clock.dateKey(DateTime(today.year, today.month - i, 1)).substring(0, 7)];
  // In the first days of a month the salary is usually for the month before.
  var month = today.day <= 10 && '${s['created_at']}'.substring(0, 7).compareTo(months[1]) <= 0 ? months[1] : months[0];
  final salary = TextEditingController(), paid = TextEditingController(), note = TextEditingController();
  var method = 'cash';
  final before = core.staff.khataBalance(staffId);
  int due() {
    final d = paisa(salary) + before;
    return d > 0 ? d : 0;
  }

  void fillPaid() => paid.text = Money.format(due(), symbol: false);
  void fill() {
    final left = (s['salary_monthly'] as int) - core.staff.salaryRecorded(staffId, month);
    salary.text = Money.format(left > 0 ? left : 0, symbol: false);
    fillPaid();
  }

  fill();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final done = core.staff.salaryRecorded(staffId, month);
      final absent = app.db.intOf("SELECT COUNT(*) FROM attendance WHERE staff_id = ? AND status = 'absent' AND date LIKE ?", [staffId, '$month-%']);
      final after = paisa(salary) + before - paisa(paid);
      return ZDialog(
        title: Text('Pay salary: ${s['name']}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DropdownButtonFormField<String>(
                initialValue: month,
                decoration: const InputDecoration(labelText: 'Month'),
                items: [for (final m in months) DropdownMenuItem(value: m, child: Text(m))],
                onChanged: (v) => set(() {
                  month = v!;
                  fill();
                }),
              ),
              if (done > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Salary already recorded for $month: ${rs(done)}', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                ),
              if (absent > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Absent $absent day(s) this month: lower the salary below if you cut for it.')),
              MoneyField(key: const Key('sal_salary'), controller: salary, label: 'Salary for this month', onChanged: (_) => set(fillPaid)),
              const SizedBox(height: 10),
              if (before < 0) Text('Already taken: - ${rs(-before)}'),
              if (before > 0) Text('Left from before: + ${rs(before)}'),
              Text('Left to pay: ${rs(due())}', key: const Key('sal_due'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              MoneyField(key: const Key('sal_paid'), controller: paid, label: 'Giving now', onChanged: (_) => set(() {})),
              _methodField(context, method, (v) => set(() => method = v)),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
              const SizedBox(height: 10),
              Text('After this: ${staffBalanceText(after)}'),
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('sal_save'),
            onPressed: () {
              final r = guarded(c, () => core.staff.paySalary(app.actor!, staffId: staffId, period: month, salary: paisa(salary), paid: paisa(paid),
                  method: method, note: note.text.trim()));
              if (r != null) Navigator.pop(c, true);
            },
            child: Text(context.tr('save')),
          ),
        ],
      );
    }),
  );
  return ok ?? false;
}

/// One staff member's khata: salary earned, money given, balance.
class StaffKhataScreen extends StatefulWidget {
  final String staffId;
  const StaffKhataScreen({super.key, required this.staffId});
  @override
  State<StaffKhataScreen> createState() => _StaffKhataScreenState();
}

class _StaffKhataScreenState extends State<StaffKhataScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final staff = app.core.staff;
    final s = staff.get(widget.staffId);
    final bal = staff.khataBalance(widget.staffId);
    final owner = app.can(Perm.setup) && app.can(Perm.accountingReverse);
    Future<void> then(Future<bool> done) async {
      if (await done && mounted) setState(() {});
    }

    return PageFrame(
      title: '${s['name']}: ${context.tr('khata')}',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        HeroBanner(
          label: bal < 0 ? 'Taken in advance' : 'We owe',
          value: rs(bal.abs()),
          minis: [('Monthly salary', rs(s['salary_monthly']))],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(key: const Key('staff_pay_salary'), icon: const Icon(Icons.payments), label: const Text('Pay salary'),
                onPressed: () => then(paySalaryDialog(context, widget.staffId))),
            OutlinedButton.icon(key: const Key('staff_give'), icon: const Icon(Icons.account_balance_wallet), label: const Text('Give money'),
                onPressed: () => then(giveMoneyDialog(context, widget.staffId))),
            if (canSettle(app))
              OutlinedButton.icon(key: const Key('staff_settle'), icon: const Icon(Icons.balance_rounded), label: const Text('Settlement'),
                  onPressed: () => then(settleDialog(context, name: '${s['name']}', balance: bal, up: 'We owe', down: 'Taken in advance',
                      save: (b, why) => app.core.settle.settleStaff(app.actor!, widget.staffId, b, why)))),
          ]),
        ),
        if (owner) const Padding(padding: EdgeInsets.all(4), child: Text('Tap an entry to delete it if it is wrong.')),
        RowsTable(
          rows: staff.statement(widget.staffId).reversed.take(500).toList(),
          columns: const ['date', 'memo', 'earned', 'given', 'balance'],
          headers: const {'date': 'Date', 'memo': 'Details', 'earned': 'Earned', 'given': 'Given', 'balance': 'Balance'},
          money: const {'earned', 'given', 'balance'},
          onTap: owner
              ? (r) async {
                  if (r['can_delete'] != true) return toast(context, 'This entry cannot be deleted here.');
                  final why = await askReason(context, 'Delete "${r['memo']}"?', action: 'Delete', 
                      note: r['source_type'] == 'settlement' ? 'The khata goes back as it was.' : 'The money goes back to cash or bank.');
                  if (why == null || !context.mounted) return;
                  final ok = guarded(context, () {
                    r['source_type'] == 'settlement'
                        ? app.core.settle.delete(app.actor!, r['id'] as String, why)
                        : staff.cancelEntry(app.actor!, r['id'] as String, why);
                    return true;
                  }, success: 'Deleted.');
                  if (ok == true) setState(() {});
                }
              : null,
        ),
      ]),
    );
  }
}
