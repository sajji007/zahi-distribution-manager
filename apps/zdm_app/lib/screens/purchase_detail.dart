import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'money.dart' show supplierOldBalanceDialog;
import 'purchases.dart';

/// Asks for a reason (3+ letters). Null when cancelled.
Future<String?> askReason(BuildContext context, String title, {String? note, String action = 'OK'}) {
  final t = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (note != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(note)),
          TextField(key: const Key('ask_reason'), controller: t, autofocus: true, decoration: InputDecoration(labelText: context.tr('reason'))),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(
          key: const Key('ask_reason_ok'),
          onPressed: () => t.text.trim().length < 3 ? toast(c, 'Write a reason (3+ letters)', error: true) : Navigator.pop(c, t.text.trim()),
          child: Text(action),
        ),
      ],
    ),
  );
}

void _open(BuildContext context, Widget page, VoidCallback after) async {
  final app = AppScope.read(context);
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: page)));
  after();
}

/// One purchase bill: its items, with edit, delete and return to supplier.
class PurchaseDetail extends StatefulWidget {
  final String purchaseId;
  const PurchaseDetail({super.key, required this.purchaseId});
  @override
  State<PurchaseDetail> createState() => _PurchaseDetailState();
}

class _PurchaseDetailState extends State<PurchaseDetail> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final p = core.purchases.purchase(widget.purchaseId);
    final lines = core.purchases.lines(widget.purchaseId);
    final active = p['status'] == 'posted';
    final owner = app.can(Perm.setup) && app.can(Perm.accountingReverse);
    void refresh() {
      if (mounted) setState(() {});
    }

    return PageFrame(
      title: '${p['purchase_no']}',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        ZCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p['supplier']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 4),
            Text(['${p['date']}', 'Bill ${p['supplier_invoice_no']}', if (p['warehouse'] != null) '${p['warehouse']}', if (p['by_name'] != null) 'by ${p['by_name']}'].join(' • ')),
            const SizedBox(height: 6),
            Text('${context.tr('total')} ${rs(p['total'])} • ${context.tr('paid')} ${rs(p['paid'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            if (!active) const Text('Cancelled', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
          ]),
        ),
        if (active)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (app.can(Perm.purchasesManage))
                OutlinedButton.icon(
                  key: const Key('purchase_return'),
                  icon: const Icon(Icons.assignment_return),
                  label: const Text('Return to supplier'),
                  onPressed: () => _open(context, PurchaseReturnScreen(purchaseId: widget.purchaseId), refresh),
                ),
              if (owner) ...[
                OutlinedButton.icon(
                  key: const Key('purchase_edit'),
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit'),
                  onPressed: () async {
                    final newId = await Navigator.of(context).push(MaterialPageRoute<String>(
                        builder: (_) => AppScope(state: app, child: PurchaseForm(editId: widget.purchaseId))));
                    // The corrected bill has replaced this one.
                    if (newId != null && context.mounted) Navigator.of(context).pop();
                  },
                ),
                OutlinedButton.icon(
                  key: const Key('purchase_delete'),
                  icon: const Icon(Icons.delete_outline),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  label: const Text('Delete'),
                  onPressed: () async {
                    final why = await askReason(context, 'Delete ${p['purchase_no']}?', action: 'Delete',
                        note: "Stock, the supplier's khata and money paid with this bill go back.");
                    if (why == null || !context.mounted) return;
                    final ok = guarded(context, () {
                      core.purchases.cancelPurchase(app.actor!, widget.purchaseId, why);
                      return true;
                    }, success: 'Deleted.');
                    if (ok == true && context.mounted) Navigator.of(context).pop();
                  },
                ),
              ],
            ]),
          ),
        RowsTable(
          rows: [
            for (final l in lines)
              {...l, 'q': '${l['qty']} ${l['unit']}', 'amount': (l['qty'] as int) * (l['price'] as int),
                'returned': (l['returned_base_qty'] as int) == 0 ? '' : core.products.describeQty(l['product_id'] as String, l['returned_base_qty'] as int)},
          ],
          columns: ['product', 'q', 'price', 'amount', if (lines.any((l) => (l['returned_base_qty'] as int) > 0)) 'returned'],
          headers: const {'product': 'Product', 'q': 'Qty', 'price': 'Rate', 'amount': 'Amount', 'returned': 'Returned'},
          money: const {'price', 'amount'},
        ),
      ]),
    );
  }
}

/// Goods going back to the supplier against one purchase bill. The amount
/// comes off the supplier's khata, or the supplier pays it back.
class PurchaseReturnScreen extends StatefulWidget {
  final String purchaseId;
  const PurchaseReturnScreen({super.key, required this.purchaseId});
  @override
  State<PurchaseReturnScreen> createState() => _PurchaseReturnScreenState();
}

class _PurchaseReturnScreenState extends State<PurchaseReturnScreen> {
  final qty = <String, TextEditingController>{};
  final amount = <String, TextEditingController>{};
  final reason = TextEditingController();
  String settlement = 'credit_note';
  String method = 'cash';

  int _left(DbRow l) => (l['base_qty'] as int) + (l['free_base_qty'] as int) - (l['returned_base_qty'] as int);
  int _q(DbRow l) => int.tryParse(qty[l['id']]?.text.trim() ?? '') ?? 0;

  /// What these pieces cost on the bill (after discount).
  int _worth(DbRow l, int n) =>
      Money.mulDiv((l['qty'] as int) * (l['price'] as int) - (l['discount'] as int), n, (l['base_qty'] as int) + (l['free_base_qty'] as int));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.core.purchases.purchase(widget.purchaseId);
    final lines = app.core.purchases.lines(widget.purchaseId).where((l) => _left(l) > 0).toList();
    final total = lines.fold<int>(0, (a, l) => a + (_q(l) > 0 ? paisa(amount[l['id']]!) : 0));
    return PageFrame(
      title: 'Return to ${p['supplier']}',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (lines.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Everything on this bill is already returned.')),
        for (final l in lines)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(
                    width: 220,
                    child: Text('${l['product']}\nCan return ${app.core.products.describeQty(l['product_id'] as String, _left(l))}')),
                SizedBox(
                  width: 110,
                  child: IntField(
                    key: Key('preturn_qty_${l['id']}'),
                    controller: qty.putIfAbsent(l['id'] as String, TextEditingController.new),
                    label: '${context.tr('qty')} (${app.core.products.baseUnit(l['product_id'] as String)['name']})',
                    onChanged: (_) => setState(() => amount[l['id']]!.text = Money.format(_worth(l, _q(l)), symbol: false)),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: MoneyField(
                      controller: amount.putIfAbsent(l['id'] as String, TextEditingController.new), label: context.tr('amount'),
                      onChanged: (_) => setState(() {})),
                ),
              ]),
            ),
          ),
        TextField(key: const Key('preturn_reason'), controller: reason, decoration: InputDecoration(labelText: context.tr('reason'))),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'credit_note', label: Text('Take off khata')),
            ButtonSegment(value: 'cash', label: Text('Supplier paid back')),
          ],
          selected: {settlement},
          onSelectionChanged: (s) => setState(() => settlement = s.first),
        ),
        if (settlement == 'cash')
          DropdownButtonFormField<String>(
            initialValue: method,
            decoration: InputDecoration(labelText: context.tr('method')),
            items: [for (final m in Ledger.methods) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
            onChanged: (v) => setState(() => method = v!),
          ),
        const SizedBox(height: 12),
        Text('${context.tr('total')} ${rs(total)}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('save_preturn'),
          icon: const Icon(Icons.assignment_return),
          label: Text(context.tr('save')),
          onPressed: () {
            final picked = lines.where((l) => _q(l) > 0).toList();
            if (picked.isEmpty) return toast(context, 'Enter the quantity going back', error: true);
            final r = guarded(context, () => app.core.purchases.returnToSupplier(app.actor!,
                supplierId: p['supplier_id'] as String, locationId: p['warehouse_id'] as String, purchaseId: widget.purchaseId,
                reason: reason.text.trim(), settlement: settlement, refundMethod: method,
                lines: [
                  for (final l in picked)
                    (productId: l['product_id'] as String, baseQty: _q(l), amount: paisa(amount[l['id']]!), purchaseLineId: l['id'] as String,
                      batchId: (l['batch_id'] as String).isEmpty ? null : l['batch_id'] as String),
                ]), success: 'Return saved');
            if (r != null) Navigator.of(context).maybePop();
          },
        ),
      ]),
    );
  }
}

/// A supplier's khata: every bill, payment and return with the running
/// balance (what we owe). Tap a bill to open it, a payment to change it.
class SupplierKhataScreen extends StatefulWidget {
  final String supplierId;
  const SupplierKhataScreen({super.key, required this.supplierId});
  @override
  State<SupplierKhataScreen> createState() => _SupplierKhataScreenState();
}

class _SupplierKhataScreenState extends State<SupplierKhataScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final s = core.suppliers.get(widget.supplierId);
    final rows = core.suppliers.statement(widget.supplierId).reversed.toList();
    final bal = core.suppliers.balance(widget.supplierId);
    final oldBalance = app.featureOn('supplier_old_balance') && !app.viewOnly && app.can(Perm.setup) && app.can(Perm.suppliersManage);
    void refresh() {
      if (mounted) setState(() {});
    }

    return PageFrame(
      title: 'Supplier ${context.tr('khata')}',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        HeroBanner(
          label: '${s['name']} • ${bal < 0 ? 'our advance' : context.tr('payables')}',
          value: rs(bal.abs()),
          minis: [if (s['phone'] != null) (context.tr('phone'), '${s['phone']}')],
        ),
        if (app.can(Perm.supplierPay))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: OutlinedButton.icon(
                key: const Key('khata_pay'),
                icon: const Icon(Icons.payments),
                label: Text('Pay ${s['name']}'),
                onPressed: () async {
                  if (await paySupplier(context, s)) refresh();
                },
              ),
            ),
          ),
        if (oldBalance)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OutlinedButton.icon(
                key: const Key('supplier_old_balance'),
                icon: const Icon(Icons.history_rounded),
                label: const Text('Old balance'),
                onPressed: () async {
                  if (await supplierOldBalanceDialog(context, widget.supplierId)) refresh();
                },
              ),
            ),
          ),
        const Padding(padding: EdgeInsets.all(4), child: Text('Tap a bill to open it, or a payment to change it.')),
        RowsTable(
          rows: rows.take(500).toList(),
          columns: const ['date', 'memo', 'credit', 'debit', 'balance'],
          headers: const {'date': 'Date', 'memo': 'Details', 'credit': 'Bill', 'debit': 'Paid / returned', 'balance': 'Balance'},
          money: const {'credit', 'debit', 'balance'},
          onTap: (r) async {
            if (r['source_type'] == 'purchase') {
              _open(context, PurchaseDetail(purchaseId: r['source_id'] as String), refresh);
            } else if (r['source_type'] == 'supplier_payment' && app.can(Perm.setup)) {
              final p = core.suppliers.payments(supplierId: widget.supplierId, limit: 100000).where((p) => p['id'] == r['source_id']).firstOrNull;
              if (p != null && await editSupplierPayment(context, p)) refresh();
            } else if (r['source_type'] == 'opening_supplier' && oldBalance) {
              if (await supplierOldBalanceDialog(context, widget.supplierId)) refresh();
            }
          },
        ),
      ]),
    );
  }
}
