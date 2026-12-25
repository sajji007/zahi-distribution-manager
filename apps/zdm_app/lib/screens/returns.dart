import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'customers.dart' show customerBalance;

/// Return sale: find the customer or the bill number on top, pick the bill,
/// enter what came back. Good stock goes back to the location it was sold
/// from; damaged or expired stock goes to its own place. The customer's
/// khata is credited, or money is refunded, or the goods are replaced.
class SalesReturnScreen extends StatefulWidget {
  final String? customerId;
  final String? invoiceId;
  const SalesReturnScreen({super.key, this.customerId, this.invoiceId});
  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  final search = TextEditingController();
  String? customerId;
  String? invoiceId;
  final qty = <String, TextEditingController>{};
  final unit = <String, String>{};
  final condition = <String, String>{};
  final reason = TextEditingController(text: 'Goods returned');
  String settlement = 'credit_note';
  String refundMethod = 'cash';

  @override
  void initState() {
    super.initState();
    customerId = widget.customerId;
    invoiceId = widget.invoiceId;
  }

  @override
  void dispose() {
    for (final c in [search, reason, ...qty.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _pickBill(DbRow? b) => setState(() {
        invoiceId = b?['id'] as String?;
        if (b != null) customerId = b['customer_id'] as String;
        qty.clear();
        unit.clear();
        condition.clear();
      });

  static const _bills =
      'SELECT i.id, i.invoice_no, i.date, i.total, i.customer_id, c.name customer, '
      '(SELECT SUM(l.base_qty) FROM invoice_lines l WHERE l.invoice_id = i.id) sold, '
      '(SELECT SUM(l.returned_base_qty) FROM invoice_lines l WHERE l.invoice_id = i.id) back, '
      "(SELECT GROUP_CONCAT(l.qty || ' ' || l.unit_name || ' ' || p.name, ', ') FROM invoice_lines l JOIN products p ON p.id = l.product_id WHERE l.invoice_id = i.id) items "
      "FROM invoices i JOIN customers c ON c.id = i.customer_id WHERE i.status = 'posted'";

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final bill = invoiceId == null ? null : app.db.one('$_bills AND i.id = ?', [invoiceId]);
    return PageFrame(
      title: context.tr('return_sale'),
      body: ListView(padding: EdgeInsets.all(Z.compact ? 10 : 20), children: [
        if (bill != null) ..._billView(app, bill) else ..._find(app),
      ]),
    );
  }

  // ---- Step 1: customer or bill number ----

  List<Widget> _find(AppState app) {
    final q = search.text.trim().toLowerCase();
    // A salesman finds only his own shops (listFor).
    final mine = app.core.customers.listFor(app.actor!);
    final ids = {for (final c in mine) c['id']};
    final chosen = customerId == null ? null : app.core.customers.get(customerId!);
    final digits = q.replaceAll(RegExp(r'[^0-9]'), '');
    final people = chosen != null || q.isEmpty
        ? const <DbRow>[]
        : mine.where((r) {
            final text = '${r['name']} ${r['shop_name'] ?? ''} ${r['code']}'.toLowerCase();
            final phone = '${r['mobile'] ?? ''}${r['whatsapp'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), '');
            return text.contains(q) || digits.length >= 3 && phone.contains(digits);
          }).take(8).toList();
    var bills = app.db.query(
            '$_bills ${chosen == null ? '' : 'AND i.customer_id = ? '}${q.isEmpty ? '' : 'AND LOWER(i.invoice_no) LIKE ? '}'
            'ORDER BY i.date DESC, i.created_at DESC LIMIT 200',
            [if (chosen != null) customerId, if (q.isNotEmpty) '%$q%'])
        .where((b) => ids.contains(b['customer_id'])).toList();
    // "12" shows bill 012 first, then 112, 120 ...
    final n = int.tryParse(q);
    if (n != null) {
      bool exact(DbRow b) => int.tryParse(RegExp(r'(\d+)$').firstMatch('${b['invoice_no']}')?[1] ?? '') == n;
      bills = [...bills.where(exact), ...bills.where((b) => !exact(b))];
    }
    bills = bills.take(chosen == null && q.isEmpty ? 20 : 60).toList();
    return [
      if (chosen != null)
        ZCard(
          child: Row(children: [
            LetterAvatar(chosen['name'] as String, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(chosen['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                if (app.seesBalance) Text('${context.tr('balance')}: ${rs(customerBalance(app, customerId!))}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              ]),
            ),
            if (widget.customerId == null)
              IconButton(key: const Key('return_customer_clear'), tooltip: 'Change customer', icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                        customerId = null;
                        search.clear();
                      })),
          ]),
        ),
      if (chosen != null) const SizedBox(height: 10),
      TextField(
        key: const Key('return_search'),
        controller: search,
        autofocus: !Z.compact,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          hintText: chosen == null ? 'Customer name, mobile or bill number' : 'Bill number',
        ),
        onChanged: (_) => setState(() {}),
      ),
      if (people.isNotEmpty) SectionTitle(context.tr('customers')),
      for (final c in people)
        ZCard(
          key: Key('return_customer_${c['code']}'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          onTap: () => setState(() {
            customerId = c['id'] as String;
            search.clear();
          }),
          child: Row(children: [
            LetterAvatar(c['name'] as String, size: 36),
            const SizedBox(width: 10),
            Expanded(child: Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700))),
            if (app.seesBalance) Text(rs(customerBalance(app, c['id'] as String)), style: TextStyle(color: Z.sub(context), fontWeight: FontWeight.w600)),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      SectionTitle(chosen == null && q.isEmpty ? 'Latest bills' : 'Bills'),
      if (bills.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(people.isEmpty ? 'No bill found.' : 'Pick the customer above to see the bills.')),
      for (final b in bills) _billTile(b, chosen == null),
    ];
  }

  Widget _billTile(DbRow b, bool withName) {
    final back = b['back'] as int? ?? 0, all = back >= (b['sold'] as int? ?? 0);
    return ZCard(
      key: Key('return_bill_${b['invoice_no']}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      onTap: all ? () => toast(context, 'All goods of this bill are already returned.') : () => _pickBill(b),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${b['invoice_no']}${withName ? ' • ${b['customer']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${b['date']} • ${b['items'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
          ]),
        ),
        const SizedBox(width: 8),
        if (back > 0) ...[StatusBadge(all ? 'Returned' : 'Part returned', color: Z.o2), const SizedBox(width: 8)],
        Text(rs(b['total']), style: TextStyle(fontWeight: FontWeight.w800, color: Z.accent(context))),
      ]),
    );
  }

  // ---- Step 2: what came back ----

  /// The bill's units for a line: its own unit first (bag), then smaller ones.
  List<DbRow> _units(AppState app, DbRow l) =>
      app.core.products.pickUnits(l['product_id'] as String, keep: l['unit_id'] as String).where((u) => (u['factor'] as int) <= (l['base_qty'] as int)).toList();

  int _factor(AppState app, DbRow l) =>
      _units(app, l).where((u) => u['id'] == (unit[l['id']] ?? l['unit_id'])).firstOrNull?['factor'] as int? ?? (unit[l['id']] == null ? l['factor'] as int : 1);

  int _base(AppState app, DbRow l) => (int.tryParse(qty[l['id']]?.text.trim() ?? '') ?? 0) * _factor(app, l);

  List<Widget> _billView(AppState app, DbRow bill) {
    final lines = app.db.query(
        'SELECT l.*, p.name product FROM invoice_lines l JOIN products p ON p.id = l.product_id WHERE l.invoice_id = ? ORDER BY l.rowid', [invoiceId]);
    final bal = customerBalance(app, bill['customer_id'] as String);
    final amount = lines.fold<int>(0, (a, l) => a + Money.mulDiv(l['line_total'] as int, _base(app, l), l['base_qty'] as int));
    Widget row(String k, String v, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
            Text(v, style: TextStyle(fontWeight: FontWeight.w800, fontSize: bold ? 17 : 14, color: color)),
          ]),
        );
    return [
      ZCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${bill['customer']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text('${bill['invoice_no']} • ${bill['date']} • ${rs(bill['total'])}', style: TextStyle(color: Z.sub(context))),
            ]),
          ),
          if (widget.invoiceId == null)
            OutlinedButton(key: const Key('return_change_bill'), onPressed: () => _pickBill(null), child: const Text('Other bill')),
        ]),
      ),
      SectionTitle('Goods coming back', action: 'Return all', onAction: () => setState(() {
        for (final l in lines) {
          final left = (l['base_qty'] as int) - (l['returned_base_qty'] as int);
          final us = _units(app, l);
          // The biggest unit that fits exactly (5 Bag, or 7 Piece).
          final own = us.where((u) => u['id'] == l['unit_id'] && left % (u['factor'] as int) == 0).firstOrNull;
          final u = own ?? us.where((u) => u['factor'] == 1).firstOrNull;
          if (u != null) unit[l['id'] as String] = u['id'] as String;
          qty.putIfAbsent(l['id'] as String, TextEditingController.new).text = left == 0 ? '' : '${left ~/ (u?['factor'] as int? ?? 1)}';
        }
      })),
      for (final l in lines) _lineCard(app, l),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 8, children: [
        ZPill('Credit to khata', selected: settlement == 'credit_note', onTap: () => setState(() => settlement = 'credit_note')),
        if (app.can(Perm.refunds))
          ZPill('Refund money', selected: settlement == 'cash_refund', onTap: () => setState(() => settlement = 'cash_refund')),
        ZPill('Replace goods', selected: settlement == 'replacement', onTap: () => setState(() => settlement = 'replacement')),
      ]),
      if (settlement == 'cash_refund') ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: refundMethod,
          decoration: const InputDecoration(labelText: 'Refund from'),
          items: [for (final m in Ledger.methods) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
          onChanged: (v) => setState(() => refundMethod = v!),
        ),
      ],
      const SizedBox(height: 10),
      TextField(key: const Key('return_reason'), controller: reason, decoration: InputDecoration(labelText: context.tr('reason'))),
      const SizedBox(height: 10),
      ZCard(
        child: Column(children: [
          row('Return amount', rs(settlement == 'replacement' ? 0 : amount)),
          if (app.seesBalance) row('${context.tr('balance')} now', rs(bal)),
          if (app.seesBalance) row('${context.tr('balance')} after return', rs(settlement == 'credit_note' ? bal - amount : bal), bold: true, color: Z.accent(context)),
        ]),
      ),
      const SizedBox(height: 12),
      GradientButton(
        key: const Key('save_return'),
        label: 'Save return',
        icon: Icons.assignment_return_rounded,
        onPressed: () => _save(app, bill, lines),
      ),
      const SizedBox(height: 20),
    ];
  }

  Widget _lineCard(AppState app, DbRow l) {
    final id = l['id'] as String, pid = l['product_id'] as String;
    final back = l['returned_base_qty'] as int, left = (l['base_qty'] as int) - back;
    final units = _units(app, l);
    final base = _base(app, l);
    String d(int n) => app.core.products.describeQty(pid, n);
    return ZCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      borderColor: base > left ? Z.red : base > 0 ? Z.g1 : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l['product'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        Text('Sold ${l['qty']} ${l['unit_name']}${back > 0 ? ' • already returned ${d(back)}' : ''}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
        if (left == 0)
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('All returned', style: TextStyle(fontWeight: FontWeight.w700)))
        else ...[
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 100,
              child: IntField(key: Key('return_qty_$id'), controller: qty.putIfAbsent(id, TextEditingController.new),
                  label: context.tr('qty'), onChanged: (_) => setState(() {})),
            ),
            if (units.length < 2)
              Text('${l['unit_name']}', style: const TextStyle(fontWeight: FontWeight.w700))
            else
              DropdownButton<String>(
                key: Key('return_unit_$id'),
                value: units.any((u) => u['id'] == (unit[id] ?? l['unit_id'])) ? unit[id] ?? l['unit_id'] as String : null,
                items: [for (final u in units) DropdownMenuItem(value: u['id'] as String, child: Text('${u['name']}'))],
                onChanged: (v) => setState(() => unit[id] = v!),
              ),
            DropdownButton<String>(
              value: condition[id] ?? 'good',
              items: const [
                DropdownMenuItem(value: 'good', child: Text('Good')),
                DropdownMenuItem(value: 'damaged', child: Text('Damaged')),
                DropdownMenuItem(value: 'expired', child: Text('Expired')),
              ],
              onChanged: (v) => setState(() => condition[id] = v!),
            ),
            if (base > 0 && base <= left)
              Text(rs(Money.mulDiv(l['line_total'] as int, base, l['base_qty'] as int)), style: TextStyle(fontWeight: FontWeight.w800, color: Z.accent(context))),
          ]),
          if (base > left)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Only ${d(left)} can come back.', style: const TextStyle(color: Z.red, fontWeight: FontWeight.w600))),
        ],
      ]),
    );
  }

  Future<void> _save(AppState app, DbRow bill, List<DbRow> lines) async {
    final picked = [
      for (final l in lines)
        if (_base(app, l) > 0) (invoiceLineId: l['id'] as String, baseQty: _base(app, l), condition: condition[l['id']] ?? 'good'),
    ];
    if (picked.isEmpty) {
      toast(context, 'Enter the quantity coming back', error: true);
      return;
    }
    Actor? approver;
    if (!app.can(Perm.returnAuthorize)) {
      approver = await askApproval(context, perm: Perm.returnAuthorize, what: 'Return on bill ${bill['invoice_no']}');
      if (approver == null || !mounted) return;
    }
    final cust = bill['customer_id'] as String;
    final r = guarded(context, () => app.core.sales.salesReturn(app.actor!, invoiceId: bill['id'] as String, lines: picked,
        reason: reason.text, settlement: settlement, refundMethod: refundMethod, authorizer: approver));
    if (r == null || !mounted) return;
    final amount = app.db.one('SELECT total FROM sales_returns WHERE id = ?', [r])!['total'];
    final print = await showDialog<bool>(
      context: context,
      builder: (c) => ZDialog(
        title: const Text('Return saved'),
        content: Text('${bill['customer']} • ${bill['invoice_no']}\nReturn amount: ${rs(amount)}${app.seesBalance ? '\n${context.tr('balance')}: ${rs(customerBalance(app, cust))}' : ''}'),
        actions: [
          OutlinedButton.icon(key: const Key('return_print'), icon: const Icon(Icons.print), onPressed: () => Navigator.pop(c, true), label: const Text('Print bill')),
          FilledButton(key: const Key('return_done'), onPressed: () => Navigator.pop(c, false), child: Text(context.tr('done'))),
        ],
      ),
    );
    if (print == true && mounted) {
      await showDocument(context, (l) => app.core.printing.invoice(app.actor!, bill['id'] as String, lang: l), fileName: '${bill['invoice_no']}');
    }
    if (!mounted) return;
    if (widget.customerId != null || widget.invoiceId != null) {
      Navigator.of(context).maybePop();
    } else {
      // Ready for the next return.
      search.clear();
      customerId = null;
      reason.text = 'Goods returned';
      settlement = 'credit_note';
      _pickBill(null);
    }
  }
}
