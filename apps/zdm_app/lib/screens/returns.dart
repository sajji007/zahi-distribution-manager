import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';

/// Goods coming back from a customer against one of their invoices.
/// Good stock goes back to the location it was sold from; damaged or
/// expired stock goes to its own place. The customer's khata is credited,
/// or cash is refunded, or the goods are replaced.
class SalesReturnScreen extends StatefulWidget {
  final String customerId;
  const SalesReturnScreen({super.key, required this.customerId});
  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  String? invoiceId;
  final qty = <String, TextEditingController>{};
  final condition = <String, String>{};
  final reason = TextEditingController();
  String settlement = 'credit_note';
  String refundMethod = 'cash';

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final invoices = app.db.query(
        "SELECT id, invoice_no, date, total FROM invoices WHERE customer_id = ? AND status = 'posted' ORDER BY date DESC, invoice_no DESC LIMIT 100",
        [widget.customerId]);
    final lines = invoiceId == null
        ? <DbRow>[]
        : app.db.query(
            'SELECT l.id, p.name product, l.base_qty, l.returned_base_qty, l.line_total FROM invoice_lines l '
            'JOIN products p ON p.id = l.product_id WHERE l.invoice_id = ? AND l.base_qty > l.returned_base_qty',
            [invoiceId]);
    return PageFrame(
      title: context.tr('returns'),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        DropdownButtonFormField<String>(
          key: const Key('return_invoice'),
          initialValue: invoiceId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Invoice'),
          items: [
            for (final i in invoices)
              DropdownMenuItem(value: i['id'] as String, child: Text('${i['invoice_no']} • ${i['date']} • ${rs(i['total'])}')),
          ],
          onChanged: (v) => setState(() {
            invoiceId = v;
            qty.clear();
            condition.clear();
          }),
        ),
        if (invoices.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('This customer has no invoices to return against.')),
        const SizedBox(height: 8),
        for (final l in lines)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Expanded(
                    child: Text('${l['product']}\nSold ${l['base_qty']}, already returned ${l['returned_base_qty']}')),
                SizedBox(
                    width: 90,
                    child: IntField(
                        key: Key('return_qty_${l['id']}'),
                        controller: qty.putIfAbsent(l['id'] as String, TextEditingController.new),
                        label: context.tr('qty'))),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: condition[l['id']] ?? 'good',
                  items: const [
                    DropdownMenuItem(value: 'good', child: Text('Good')),
                    DropdownMenuItem(value: 'damaged', child: Text('Damaged')),
                    DropdownMenuItem(value: 'expired', child: Text('Expired')),
                  ],
                  onChanged: (v) => setState(() => condition[l['id'] as String] = v!),
                ),
              ]),
            ),
          ),
        if (invoiceId != null) ...[
          TextField(key: const Key('return_reason'), controller: reason, decoration: const InputDecoration(labelText: 'Reason')),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'credit_note', label: Text('Credit to khata')),
              ButtonSegment(value: 'cash_refund', label: Text('Refund money')),
              ButtonSegment(value: 'replacement', label: Text('Replace goods')),
            ],
            selected: {settlement},
            onSelectionChanged: (s) => setState(() => settlement = s.first),
          ),
          if (settlement == 'cash_refund')
            DropdownButtonFormField<String>(
              initialValue: refundMethod,
              decoration: const InputDecoration(labelText: 'Refund from'),
              items: [for (final m in Ledger.methods) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (v) => setState(() => refundMethod = v!),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('save_return'),
            onPressed: () => _save(context, lines),
            icon: const Icon(Icons.assignment_return),
            label: Text(context.tr('save')),
          ),
        ],
      ]),
    );
  }

  void _save(BuildContext context, List<DbRow> lines) {
    final app = AppScope.read(context);
    final picked = [
      for (final l in lines)
        if ((int.tryParse(qty[l['id']]?.text.trim() ?? '') ?? 0) > 0)
          (invoiceLineId: l['id'] as String, baseQty: int.parse(qty[l['id']]!.text.trim()), condition: condition[l['id']] ?? 'good'),
    ];
    if (picked.isEmpty) {
      toast(context, 'Enter the quantity coming back', error: true);
      return;
    }
    final r = guarded(context, () => app.core.sales.salesReturn(app.actor!, invoiceId: invoiceId!, lines: picked, reason: reason.text,
        settlement: settlement, refundMethod: refundMethod), success: 'Return saved');
    if (r != null) Navigator.of(context).maybePop();
  }
}
