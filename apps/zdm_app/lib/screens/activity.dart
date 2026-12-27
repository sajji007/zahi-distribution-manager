import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;
import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'returns.dart';

/// Every sale, payment, recovery, expense, order and cash handover in one
/// list with who did it. An admin taps a row to edit or delete it; every
/// change is kept in the change log with the reason.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  String? from, to, userId;
  bool showLog = false;
  String q = '';


  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    // A search by bill number or name looks through every day.
    final searching = q.trim().isNotEmpty;
    final f = searching ? '2000-01-01' : from ?? today(context), t = searching ? today(context) : to ?? today(context);
    final needle = q.trim().toLowerCase();
    final users = core.users.users();
    final rows = [
      for (final r in core.team.activity(app.actor!, from: f, to: t, userId: userId))
        if (!searching || '${r['no'] ?? ''} ${r['party'] ?? ''}'.toLowerCase().contains(needle))
        {...r, 'type_label': entryLabels[r['type']] ?? r['type'], 'status': r['status'] == 'posted' ? '' : r['status']},
    ];
    return PageFrame(
      title: 'Activity',
      actions: [
        IconButton(
          tooltip: context.tr('date'),
          icon: const Icon(Icons.date_range),
          onPressed: () async {
            final p = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(),
                initialDateRange: DateTimeRange(start: DateTime.parse(f), end: DateTime.parse(t)));
            if (p != null) {
              setState(() {
                from = p.start.toIso8601String().substring(0, 10);
                to = p.end.toIso8601String().substring(0, 10);
              });
            }
          },
        ),
        IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(() {})),
      ],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          // 1.4.15 (his ask): day by day: previous day, pick a day or dates, next day.
          if (searching)
            Text('All days', style: Theme.of(context).textTheme.titleMedium)
          else
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                key: const Key('act_prev_day'),
                tooltip: 'Previous day',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => setState(() => from = to = _shift(f, -1)),
              ),
              OutlinedButton.icon(
                key: const Key('act_pick_dates'),
                icon: const Icon(Icons.calendar_month_rounded, size: 18),
                label: Text(f == t ? f : '$f to $t'),
                onPressed: () async {
                  final p = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(),
                      initialDateRange: DateTimeRange(start: DateTime.parse(f), end: DateTime.parse(t)));
                  if (p != null) {
                    setState(() {
                      from = p.start.toIso8601String().substring(0, 10);
                      to = p.end.toIso8601String().substring(0, 10);
                    });
                  }
                },
              ),
              IconButton(
                key: const Key('act_next_day'),
                tooltip: 'Next day',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: t.compareTo(today(context)) >= 0 ? null : () => setState(() => from = to = _shift(t, 1)),
              ),
            ]),
          SizedBox(
            width: 240,
            child: TextField(
              key: const Key('act_search'),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Bill no. or customer'),
              onChanged: (v) => setState(() => q = v),
            ),
          ),
          if (!searching)
            QuickDates(from: f, to: t, onChanged: (a, b) => setState(() {
                  from = a;
                  to = b;
                })),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String?>(
              initialValue: userId,
              decoration: InputDecoration(labelText: context.tr('user')),
              items: [
                const DropdownMenuItem(value: null, child: Text('Everyone')),
                for (final u in users) DropdownMenuItem(value: u['id'] as String, child: Text('${u['display_name']}')),
              ],
              onChanged: (v) => setState(() => userId = v),
            ),
          ),
          if (app.can(Perm.auditView))
            FilterChip(label: const Text('Change log'), selected: showLog, onSelected: (v) => setState(() => showLog = v)),
        ]),
        const SizedBox(height: 8),
        if (!showLog) ...[
          Text(rows.isEmpty
              ? 'Nothing on ${searching ? 'any day' : f == t ? f : '$f to $t'}. Use the arrows or the date to see another day.'
              : 'Tap a row to print, send, edit or delete it.'),
          RowsTable(
            rows: rows,
            columns: const ['type_label', 'no', 'date', 'party', 'amount', 'by_name', 'status'],
            money: const {'amount'},
            headers: const {'type_label': 'Type', 'no': 'No', 'date': 'Date', 'party': 'Customer / item', 'amount': 'Amount',
              'by_name': 'By', 'status': 'Status'},
            onTap: (r) async {
              if (await editEntry(context, r)) setState(() {});
            },
          ),
        ] else
          RowsTable(
            rows: [
              for (final c in core.team.changes(app.actor!))
                {...c, 'at': '${c['at']}'.replaceFirst('T', ' ').substring(0, 16), 'details': _details(c['details'] as String?)},
            ],
            columns: const ['at', 'by_name', 'action', 'details'],
            headers: const {'at': 'When', 'by_name': 'Who', 'action': 'What', 'details': 'Details'},
          ),
      ]),
    );
  }

  static String _shift(String day, int days) => Clock.dateKey(DateTime.parse(day).add(Duration(days: days)));

  String _details(String? json) {
    if (json == null) return '';
    try {
      final m = jsonDecode(json) as Map;
      return m.entries.map((e) => '${e.key}: ${const {'amount', 'new_amount', 'total', 'old_total'}.contains(e.key) && e.value is int ? rs(e.value) : e.value}').join(', ');
    } catch (_) {
      return json;
    }
  }
}

const entryLabels = {
  'invoice': 'Sale', 'payment': 'Payment with sale', 'recovery': 'Recovery', 'expense': 'Expense',
  'order': 'Order', 'cash_handover': 'Cash to office', 'supplier_payment': 'Supplier payment', 'bank_transfer': 'Cash to bank',
  'credit_note': 'Khata discount', 'sales_return': 'Sale return', 'refund': 'Return advance', 'opening': 'Opening balance',
  'settlement': 'Settlement', 'money_set': 'Cash/bank set',
};

/// Edit or delete one entry (Activity, Expenses, Recovery and other screens).
/// `r` needs type, id, status ('' when active), amount, no, party, date, by_name. Returns true when something changed.
Future<bool> editEntry(BuildContext context, Map<String, Object?> r) async {
  final app = AppScope.read(context);
  final core = app.core;
  final type = r['type'] as String;
  final id = r['id'] as String;
  // Reprint any bill or receipt, also an old or cancelled one.
  if ((type == 'invoice' || type == 'recovery' || type == 'payment') && r['status'] != '') {
    await showDocument(context, (l) => type == 'invoice' ? core.printing.invoice(app.actor!, id, lang: l) : core.printing.receipt(app.actor!, id, lang: l),
        fileName: '${r['no']}');
    return false;
  }
  if (r['status'] != '') {
    toast(context, 'This entry is already ${r['status']}.');
    return false;
  }
  // Money entries are changed only by the Owner/Admin (his rule).
  final owner = app.can(Perm.setup);
  final canDelete = switch (type) {
    'invoice' => app.can(Perm.accountingReverse) || app.can(Perm.salesCreate),
    'order' => app.can(Perm.ordersApprove),
    'recovery' || 'expense' || 'cash_handover' || 'supplier_payment' || 'bank_transfer' ||
    'credit_note' || 'sales_return' || 'refund' || 'opening' || 'settlement' || 'money_set' => owner,
    _ => false,
  };
  // Amount edit for money entries. A sale or a return is deleted and made again.
  final canEdit = canDelete && !const {'invoice', 'order', 'sales_return', 'settlement', 'money_set'}.contains(type);
  final canPrint = type == 'invoice' || type == 'recovery' || type == 'payment';
  if (!canDelete && !canPrint) {
    toast(context, 'You cannot change this entry.');
    return false;
  }
  final amount = TextEditingController(text: Money.format(r['amount'] as int, symbol: false));
  final reason = TextEditingController();
  final choice = await showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: Text('${entryLabels[type]} ${r['no'] ?? ''}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r['party']} • ${rs(r['amount'])} • ${r['date']} • by ${r['by_name'] ?? '-'}'),
          if (type == 'invoice') ...[const SizedBox(height: 8), BillItems(core.printing.billFor(id))],
          if (type == 'invoice')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('To change a sale, delete it here and make it again. Stock and the customer balance go back.'),
            ),
          if (type == 'sales_return')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text([
                for (final l in core.db.query('SELECT product_id, base_qty FROM sales_return_lines WHERE return_id = ?', [id]))
                  '${core.products.get(l['product_id'] as String)['name']}: ${core.products.describeQty(l['product_id'] as String, l['base_qty'] as int)}',
                'If you delete this return, the bill and the khata are as before it and the goods go out of stock again.',
              ].join('\n')),
            ),
          if (canEdit) TextField(key: const Key('act_amount'), controller: amount, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'New amount (for edit)')),
          TextField(key: const Key('act_reason'), controller: reason, decoration: InputDecoration(labelText: context.tr('reason'))),
        ])),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        if (canPrint)
          OutlinedButton.icon(key: const Key('act_whatsapp'), icon: const Icon(Icons.chat), onPressed: () => Navigator.pop(c, 'wa'),
              label: const Text('WhatsApp')),
        if (canPrint)
          OutlinedButton.icon(key: const Key('act_print'), icon: const Icon(Icons.print), onPressed: () => Navigator.pop(c, 'print'),
              label: Text(context.tr('print'))),
        if (type == 'invoice' && app.can(Perm.salesReturn))
          OutlinedButton.icon(key: const Key('act_return'), icon: const Icon(Icons.assignment_return_rounded), onPressed: () => Navigator.pop(c, 'return'),
              label: Text(context.tr('return_sale'))),
        if (canDelete)
        OutlinedButton(
          key: const Key('act_delete'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          onPressed: () => Navigator.pop(c, 'delete'),
          child: const Text('Delete'),
        ),
        if (canEdit) FilledButton(key: const Key('act_edit'), onPressed: () => Navigator.pop(c, 'edit'), child: const Text('Save edit')),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  if (choice == 'return') {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: SalesReturnScreen(invoiceId: id))));
    return true;
  }
  if (choice == 'wa') {
    final cust = core.db.one(
        'SELECT c.whatsapp, c.mobile FROM customers c JOIN ${type == 'invoice' ? 'invoices' : 'receipts'} x ON x.customer_id = c.id WHERE x.id = ?', [id]);
    await sendDocOnWhatsApp(context,
        phone: cust?['whatsapp'] as String? ?? cust?['mobile'] as String?,
        build: (l) => type == 'invoice' ? core.printing.invoice(app.actor!, id, lang: l) : core.printing.receipt(app.actor!, id, lang: l),
        fileName: '${r['no']}');
    return false;
  }
  if (choice == 'print') {
    await showDocument(context, (l) => type == 'invoice' ? core.printing.invoice(app.actor!, id, lang: l) : core.printing.receipt(app.actor!, id, lang: l),
        fileName: '${r['no']}');
    return false;
  }
  final why = reason.text.trim();
  final newAmount = paisa(amount);
  // A bill is deleted only by the owner/manager, or with their approval.
  Actor? approver;
  if (type == 'invoice' && !app.can(Perm.accountingReverse)) {
    approver = await askApproval(context, perm: Perm.accountingReverse, what: 'Delete bill ${r['no'] ?? ''}');
    if (approver == null || !context.mounted) return false;
  }
  final ok = guarded(context, () => core.db.tx(() {
        if (choice == 'edit') {
          if (newAmount <= 0) throw ValidationError('amount_positive', 'Amount must be more than zero');
          if (why.length < 3) throw ValidationError('reason_required', 'Write a reason (3+ letters)');
        }
        switch (type) {
          case 'invoice':
            core.sales.cancelInvoice(app.actor!, id, why, approver: approver);
          case 'recovery':
            final rc = core.db.one('SELECT * FROM receipts WHERE id = ?', [id])!;
            core.sales.cancelReceipt(app.actor!, id, why);
            if (choice == 'edit') {
              core.ledger.remake(rc['journal_id'] as String, () => core.sales.recordReceipt(app.actor!, customerId: rc['customer_id'] as String, amount: newAmount,
                  method: rc['method'] as String, vehicleId: rc['vehicle_id'] as String?, ref: rc['ref'] as String?,
                  date: rc['date'] as String));
            }
          case 'expense':
            final e = core.db.one('SELECT * FROM expenses WHERE id = ?', [id])!;
            core.expenses.cancel(app.actor!, id, why);
            if (choice == 'edit') {
              core.ledger.remake(e['journal_id'] as String, () => core.expenses.create(app.actor!, categoryId: e['category_id'] as String, amount: newAmount,
                  method: e['method'] as String, vehicleId: e['vehicle_id'] as String?, routeId: e['route_id'] as String?,
                  warehouseId: e['warehouse_id'] as String?, staffId: e['staff_id'] as String?,
                  description: e['description'] as String?, date: e['date'] as String));
            }
          case 'order':
            core.orders.cancel(app.actor!, id, why);
          case 'supplier_payment':
            final p = core.db.one('SELECT * FROM supplier_payments WHERE id = ?', [id])!;
            core.suppliers.cancelPayment(app.actor!, id, why);
            if (choice == 'edit') {
              core.ledger.remake(p['journal_id'] as String, () => core.suppliers.pay(app.actor!, supplierId: p['supplier_id'] as String, amount: newAmount,
                  method: p['method'] as String, accountId: p['account_id'] as String?, ref: p['ref'] as String?, date: p['date'] as String));
            }
          case 'bank_transfer':
            final e = core.db.one('SELECT * FROM journal_entries WHERE id = ?', [id])!;
            final lines = core.db.query('SELECT * FROM journal_lines WHERE entry_id = ?', [id]);
            core.ledger.reverseManual(app.actor!, id, why);
            if (choice == 'edit') {
              core.ledger.remake(id, () => core.ledger.manualJournal(app.actor!, date: e['date'] as String, memo: e['memo'] as String, lines: [
                for (final l in lines)
                  JLine(l['account_id'] as String,
                      debit: (l['debit'] as int) > 0 ? newAmount : 0, credit: (l['credit'] as int) > 0 ? newAmount : 0),
              ]));
            }
          case 'credit_note':
            core.sales.deleteCreditNote(app.actor!, id, why, newAmount: choice == 'edit' ? newAmount : null);
          case 'refund':
            core.sales.deleteRefund(app.actor!, id, why, newAmount: choice == 'edit' ? newAmount : null);
          case 'settlement' || 'money_set':
            core.settle.delete(app.actor!, id, why);
          case 'sales_return':
            core.sales.deleteReturn(app.actor!, id, why);
          case 'opening':
            // An advance (we owe the shop) stays an advance.
            final was = core.customers.opening(id)?['amount'] as int? ?? 0;
            core.customers.cancelOpening(app.actor!, id, why, newAmount: choice != 'edit' ? null : was < 0 ? -newAmount : newAmount);
          case 'cash_handover':
            final h = core.db.one('SELECT * FROM cash_handovers WHERE id = ?', [id])!;
            core.team.cancelHandover(app.actor!, id, why);
            if (choice == 'edit') {
              core.team.receiveCash(app.actor!, userId: h['user_id'] as String, amount: newAmount,
                  note: h['note'] as String?, date: h['date'] as String);
            }
        }
        return true;
      }));
  if (ok == true && context.mounted) toast(context, choice == 'edit' ? 'Saved.' : 'Deleted.');
  return ok == true;
}
