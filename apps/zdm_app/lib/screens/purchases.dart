import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';
import 'activity.dart';
import 'purchase_detail.dart';

class PurchasesScreen extends StatefulWidget {
  /// 'suppliers' or 'payments' shows only that list; null shows every tab.
  final String? show;
  const PurchasesScreen({super.key, this.show});
  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    if (widget.show == 'suppliers') return PageFrame(title: context.tr('suppliers'), body: _suppliers());
    if (widget.show == 'payments') {
      return PageFrame(
        title: context.tr('supplier_pays'),
        fab: app.can(Perm.supplierPay)
            ? FloatingActionButton.extended(
                key: const Key('pay_supplier'),
                onPressed: () async {
                  if (await pickAndPaySupplier(context) && mounted) setState(() {});
                },
                icon: const Icon(Icons.payments),
                label: Text(context.tr('pay_supplier')))
            : null,
        body: _payments(),
      );
    }
    final orders = app.featureOn('reorder_low_stock'); // Settings > Features
    return DefaultTabController(
      key: ValueKey(orders),
      length: orders ? 4 : 3,
      child: PageFrame(
        title: context.tr('purchases'),
        actions: [
        ],
        fab: app.can(Perm.purchasesManage)
            ? FloatingActionButton.extended(
                key: const Key('new_purchase'),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PurchaseForm()));
                  setState(() {});
                },
                icon: const Icon(Icons.add_shopping_cart),
                label: Text(context.tr('add')))
            : null,
        body: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: context.tr('purchases')), if (orders) const Tab(text: 'Purchase orders'), Tab(text: context.tr('suppliers')), const Tab(text: 'Supplier payments')])),
          Expanded(
            child: TabBarView(children: [
              ListView(children: [
                const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 4), child: Text('Tap a bill to see, edit, delete or return its goods.')),
                RowsTable(
                  rows: [
                    for (final p in core.purchases.purchases(withCancelled: true)) {...p, 'status': p['status'] == 'posted' ? '' : p['status']},
                  ],
                  columns: const ['date', 'purchase_no', 'supplier', 'supplier_invoice_no', 'total', 'paid', 'status'],
                  headers: const {'status': 'Status'},
                  money: const {'total', 'paid'},
                  onTap: (p) async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => AppScope(state: app, child: PurchaseDetail(purchaseId: p['id'] as String))));
                    if (mounted) setState(() {});
                  },
                ),
              ]),
              if (orders) _PurchaseOrders(onChanged: () => setState(() {})),
              _suppliers(),
              _payments(),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _suppliers() {
    final app = AppScope.of(context);
    final core = app.core;
    return ListView(children: [
      if (app.can(Perm.suppliersManage))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton.icon(
              onPressed: () async {
                if (await addSupplier(context) != null) setState(() {});
              },
              icon: const Icon(Icons.add),
              label: Text('${context.tr('add')} supplier'),
            ),
          ),
        ),
      for (final s in core.suppliers.all())
        ListTile(
          leading: const Icon(Icons.factory),
          title: Text(s['name'] as String),
          subtitle: Text([s['code'], s['phone']].where((e) => e != null).join(' • ')),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${context.tr('payables')}: ${rs(core.suppliers.balance(s['id'] as String))}'),
            IconButton(
              key: Key('khata_supplier_${s['code']}'),
              tooltip: context.tr('khata'),
              icon: const Icon(Icons.menu_book),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => AppScope(state: app, child: SupplierKhataScreen(supplierId: s['id'] as String))));
                if (mounted) setState(() {});
              },
            ),
            if (app.can(Perm.suppliersManage)) ...[
              IconButton(
                key: Key('edit_supplier_${s['code']}'),
                tooltip: 'Edit',
                icon: const Icon(Icons.edit),
                onPressed: () async {
                  if (await addSupplier(context, existing: s) != null) setState(() {});
                },
              ),
              IconButton(
                key: Key('delete_supplier_${s['code']}'),
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () async {
                  if (!await confirm(context, 'Delete ${s['name']}? A supplier with purchases or payments is only hidden, so its record stays.') ||
                      !context.mounted) return;
                  final r = guarded(context, () => core.suppliers.delete(app.actor!, s['id'] as String));
                  if (r == null || !context.mounted) return;
                  toast(context, r ? 'Deleted.' : 'Hidden: this supplier has purchases or payments on record.');
                  setState(() {});
                },
              ),
            ],
          ]),
          onTap: app.can(Perm.supplierPay) ? () async {
            if (await paySupplier(context, s)) setState(() {});
          } : null,
        ),
    ]);
  }

  Widget _payments() {
    final app = AppScope.of(context);
    final core = app.core;
    return ListView(children: [
      if (app.can(Perm.setup))
        const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 4), child: Text('Tap a payment to edit or delete it.')),
      RowsTable(
        rows: [for (final p in core.suppliers.payments()) if (p['status'] == '') {...p, 'method': PrintLabels.of(p['method'] as String, app.lang)}],
        columns: const ['date', 'payment_no', 'supplier', 'amount', 'method', 'ref', 'status'],
        headers: const {'date': 'Date', 'payment_no': 'No', 'supplier': 'Supplier', 'amount': 'Amount', 'method': 'Method',
          'ref': 'Reference', 'status': 'Status'},
        money: const {'amount'},
        onTap: app.can(Perm.setup)
            ? (p) async {
                if (await editSupplierPayment(context, p)) setState(() {});
              }
            : null,
      ),
    ]);
  }
}

/// Edit or delete a supplier payment ([p] from SupplierService.payments).
Future<bool> editSupplierPayment(BuildContext context, DbRow p) => editEntry(context, {
      'type': 'supplier_payment', 'id': p['id'], 'status': p['status'], 'amount': p['amount'], 'no': p['payment_no'],
      'party': p['supplier'], 'date': p['date'], 'by_name': p['by_name'],
    });

/// Choose a supplier, then pay. True when saved.
Future<bool> pickAndPaySupplier(BuildContext context) async {
  final core = AppScope.read(context).core;
  final s = await pickRow(context, context.tr('pay_supplier'), core.suppliers.all(), (r) => r['name'] as String,
      subtitle: (r) => rs(core.suppliers.balance(r['id'] as String)));
  return s != null && context.mounted && await paySupplier(context, s);
}

/// Pays a supplier (from the list or the khata). True when saved.
Future<bool> paySupplier(BuildContext context, DbRow s) async {
  final app = AppScope.read(context);
  final amount = TextEditingController();
  final ref = TextEditingController();
  var method = 'cash';
  final form = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text('Pay ${s['name']}'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${context.tr('payables')}: ${rs(app.core.suppliers.balance(s['id'] as String))}'),
            MoneyField(controller: amount, label: context.tr('amount'), required: true),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: InputDecoration(labelText: context.tr('method')),
              items: [for (final m in ['cash', 'bank', 'cheque', 'jazzcash', 'easypaisa']) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
              onChanged: (v) => set(() => method = v!),
            ),
            TextField(controller: ref, decoration: const InputDecoration(labelText: 'Reference')),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(c, guarded(c, () => app.core.suppliers.pay(app.actor!, supplierId: s['id'] as String, amount: paisa(amount),
                  method: method, ref: ref.text.trim().isEmpty ? null : ref.text.trim())) != null);
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// Add a supplier, or edit one ([existing]); returns its id.
Future<String?> addSupplier(BuildContext context, {DbRow? existing}) async {
  final app = AppScope.read(context);
  final e = existing;
  final name = TextEditingController(text: e?['name'] as String? ?? '');
  final phone = TextEditingController(text: e?['phone'] as String? ?? '');
  final address = TextEditingController(text: e?['address'] as String? ?? '');
  final terms = TextEditingController(text: '${e?['payment_terms_days'] ?? ''}');
  final opening = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: Text(e == null ? '${context.tr('add')} supplier' : 'Edit supplier'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: const Key('supplier_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
          TextField(controller: phone, decoration: InputDecoration(labelText: context.tr('phone')), keyboardType: TextInputType.phone),
          TextField(controller: address, decoration: InputDecoration(labelText: context.tr('address'))),
          if (e != null)
            TextField(controller: terms, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Payment due after (days)')),
          if (e == null) MoneyField(controller: opening, label: '${context.tr('opening_balance')} (we owe)'),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(
          key: const Key('supplier_save'),
          onPressed: () {
            String? opt(TextEditingController t) => t.text.trim().isEmpty ? null : t.text.trim();
            final id = e != null
                ? guarded(c, () {
                    if (name.text.trim().isEmpty) throw ValidationError('name_required', 'Supplier name required');
                    app.core.suppliers.update(app.actor!, e['id'] as String, {
                      'name': name.text.trim(), 'phone': opt(phone), 'address': opt(address),
                      'payment_terms_days': int.tryParse(terms.text.trim()) ?? 0,
                    });
                    return e['id'] as String;
                  })
                : guarded(c, () => app.core.suppliers.create(app.actor!, name: name.text.trim(),
                    phone: opt(phone), address: opt(address), openingBalance: paisa(opening)));
            if (id != null) Navigator.pop(c, id);
          },
          child: Text(context.tr('save')),
        ),
      ],
    ),
  );
}

/// Goods received from a supplier. Transport and other costs are added to
/// the stock cost (landed cost). The same supplier invoice number cannot be
/// entered twice.
class PurchaseForm extends StatefulWidget {
  /// true: make a purchase order (nothing received, nothing owed yet).
  final bool orderMode;
  /// Receive goods against this purchase order.
  final String? poId;
  /// Correct this purchase bill; pops with the new bill's id.
  final String? editId;
  const PurchaseForm({super.key, this.orderMode = false, this.poId, this.editId});
  @override
  State<PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends State<PurchaseForm> {
  DbRow? supplier;
  String? warehouseId;
  final invoiceNo = TextEditingController();
  final transport = TextEditingController();
  final other = TextEditingController();
  final discount = TextEditingController();
  final paid = TextEditingController();
  var method = 'cash';
  final lines = <QtyLine>[];

  final expected = TextEditingController();

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    warehouseId = app.core.stock.warehouses().firstOrNull?['id'] as String?;
    if (widget.editId != null) {
      final p = app.core.purchases.purchase(widget.editId!);
      String m(Object? v) => v == 0 ? '' : Money.format(v as int, symbol: false);
      supplier = app.core.suppliers.get(p['supplier_id'] as String);
      warehouseId = p['warehouse_id'] as String;
      invoiceNo.text = '${p['supplier_invoice_no']}';
      discount.text = m(p['discount']);
      transport.text = m(p['transport']);
      other.text = m(p['other_costs']);
      final pays = app.core.purchases.billPayments(widget.editId!);
      paid.text = m(pays.fold<int>(0, (a, r) => a + (r['amount'] as int)));
      if (pays.isNotEmpty) method = pays.first['method'] as String;
      for (final l in app.core.purchases.lines(widget.editId!)) {
        lines.add(QtyLine(app.db.one('SELECT * FROM products WHERE id = ?', [l['product_id']])!,
            app.db.one('SELECT * FROM product_units WHERE id = ?', [l['unit_id']])!, qty: l['qty'] as int, price: l['price'] as int)
          ..batchNo = l['batch_no'] as String?
          ..expiry = l['expiry_date'] as String?);
      }
    }
    if (widget.poId != null) {
      final po = app.db.one('SELECT * FROM purchase_orders WHERE id = ?', [widget.poId])!;
      supplier = app.core.suppliers.get(po['supplier_id'] as String);
      for (final l in app.db.query('SELECT * FROM purchase_order_lines WHERE po_id = ?', [widget.poId])) {
        final leftBase = (l['base_qty'] as int) - (l['received_base_qty'] as int);
        if (leftBase <= 0) continue;
        final product = app.db.one('SELECT * FROM products WHERE id = ?', [l['product_id']])!;
        var unit = app.db.one('SELECT * FROM product_units WHERE id = ?', [l['unit_id']])!;
        var qty = leftBase ~/ (unit['factor'] as int);
        var price = l['price'] as int;
        if (leftBase % (unit['factor'] as int) != 0) {
          price = price ~/ (unit['factor'] as int);
          unit = app.db.one('SELECT * FROM product_units WHERE product_id = ? AND is_base = 1', [l['product_id']])!;
          qty = leftBase;
        }
        lines.add(QtyLine(product, unit, qty: qty, price: price, poLineId: l['id'] as String));
      }
    }
  }

  int get goods => lines.fold(0, (a, l) => a + l.price * l.qty);
  int get total => goods - paisa(discount) + paisa(transport) + paisa(other);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.orderMode
          ? 'New purchase order'
          : widget.editId != null
              ? 'Edit purchase bill'
          : widget.poId != null
              ? 'Receive goods against order'
              : '${context.tr('add')} ${context.tr('purchases')}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.factory),
            title: Text(supplier?['name'] as String? ?? 'Supplier'),
            subtitle: const Text('Tap to choose'),
            onTap: () async {
              final list = app.core.suppliers.all();
              final r = await pickRow(context, 'Supplier', list, (r) => r['name'] as String,
                  addLabel: 'New supplier',
                  onAdd: app.can(Perm.suppliersManage)
                      ? () async {
                          final id = await addSupplier(context);
                          return id == null ? null : app.core.suppliers.get(id);
                        }
                      : null);
              if (r != null) setState(() => supplier = r);
            },
            trailing: IconButton(
              tooltip: '${context.tr('add')} supplier',
              icon: const Icon(Icons.add),
              onPressed: () async {
                final id = await addSupplier(context);
                if (id != null) setState(() => supplier = app.core.suppliers.get(id));
              },
            ),
          ),
        ),
        if (widget.orderMode)
          TextField(controller: expected, decoration: const InputDecoration(labelText: 'Expected date (YYYY-MM-DD, optional)'))
        else ...[
          TextField(key: const Key('supplier_invoice'), controller: invoiceNo, decoration: InputDecoration(labelText: context.tr('supplier_invoice'))),
          LocationPicker(value: warehouseId, onChanged: (v) => setState(() => warehouseId = v)),
        ],
        const SizedBox(height: 12),
        LinesEditor(lines: lines, withPrice: true, withBatch: !widget.orderMode, onChanged: () => setState(() {})),
        const Divider(),
        if (!widget.orderMode) Wrap(spacing: 12, runSpacing: 8, children: [
          SizedBox(width: 180, child: MoneyField(controller: discount, label: 'Discount', onChanged: (_) => setState(() {}))),
          SizedBox(width: 180, child: MoneyField(controller: transport, label: 'Transport', onChanged: (_) => setState(() {}))),
          SizedBox(width: 180, child: MoneyField(controller: other, label: 'Other costs', onChanged: (_) => setState(() {}))),
          SizedBox(width: 180, child: MoneyField(controller: paid, label: context.tr('paid'), onChanged: (_) => setState(() {}))),
          DropdownButton<String>(
            value: method,
            items: [for (final m in ['cash', 'bank', 'cheque', 'jazzcash', 'easypaisa']) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
            onChanged: (v) => setState(() => method = v!),
          ),
        ]),
        const SizedBox(height: 12),
        Text(widget.orderMode ? 'Order value ${rs(goods)}' : 'Goods ${rs(goods)} • ${context.tr('total')} ${rs(total)} • Unpaid ${rs(total - paisa(paid))}',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('save_purchase'),
          onPressed: () async {
            if (widget.orderMode) {
              if (supplier == null) return toast(context, 'Choose the supplier', error: true);
              final id = guarded(context, () => app.core.purchases.createPO(app.actor!, supplierId: supplier!['id'] as String,
                  expectedDate: expected.text.trim().isEmpty ? null : expected.text.trim(),
                  lines: [for (final l in lines) PurchaseLineInput(productId: l.productId, unitId: l.unitId, qty: l.qty, price: l.price)]));
              if (id != null) {
                toast(context, context.tr('saved'));
                Navigator.pop(context);
              }
              return;
            }
            if (supplier == null || warehouseId == null) {
              toast(context, 'Choose the supplier and warehouse', error: true);
              return;
            }
            if (widget.editId != null) {
              final why = await askReason(context, 'Save the corrected bill?', action: context.tr('save'),
                  note: "Stock, the supplier's khata and cash are corrected. The old bill stays on record as cancelled.");
              if (why == null || !context.mounted) return;
              final id = guarded(context, () => app.core.purchases.editPurchase(app.actor!, widget.editId!, reason: why,
                  supplierId: supplier!['id'] as String, supplierInvoiceNo: invoiceNo.text.trim(), warehouseId: warehouseId!,
                  lines: [
                    for (final l in lines)
                      PurchaseLineInput(productId: l.productId, unitId: l.unitId, qty: l.qty, price: l.price, batchNo: l.batchNo, expiryDate: l.expiry),
                  ],
                  invoiceDiscount: paisa(discount), transport: paisa(transport), otherCosts: paisa(other), paid: paisa(paid), paidMethod: method));
              if (id != null) {
                toast(context, context.tr('saved'));
                Navigator.pop(context, id);
              }
              return;
            }
            final id = guarded(context, () => app.core.purchases.post(app.actor!,
                supplierId: supplier!['id'] as String, supplierInvoiceNo: invoiceNo.text.trim(), warehouseId: warehouseId!,
                lines: [
                  for (final l in lines)
                    PurchaseLineInput(productId: l.productId, unitId: l.unitId, qty: l.qty, price: l.price, batchNo: l.batchNo,
                        expiryDate: l.expiry, poLineId: l.poLineId),
                ],
                poId: widget.poId,
                invoiceDiscount: paisa(discount), transport: paisa(transport), otherCosts: paisa(other), paid: paisa(paid), paidMethod: method));
            if (id != null) {
              toast(context, context.tr('saved'));
              Navigator.pop(context);
            }
          },
          icon: const Icon(Icons.save),
          label: Text(context.tr('save')),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
      ]),
    );
  }
}


class _PurchaseOrders extends StatelessWidget {
  final VoidCallback onChanged;
  const _PurchaseOrders({required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final pos = app.db.query('SELECT o.*, s.name supplier FROM purchase_orders o JOIN suppliers s ON s.id = o.supplier_id '
        'ORDER BY o.date DESC, o.po_no DESC LIMIT 200');
    return ListView(children: [
      if (app.can(Perm.purchasesManage))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton.icon(
              key: const Key('new_po'),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PurchaseForm(orderMode: true)));
                onChanged();
              },
              icon: const Icon(Icons.post_add),
              label: const Text('New purchase order'),
            ),
          ),
        ),
      if (pos.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No purchase orders yet.')),
      for (final o in pos)
        ListTile(
          title: Text('${o['po_no']} • ${o['supplier']}'),
          subtitle: Text('${o['date']}${o['expected_date'] != null ? ' • expected ${o['expected_date']}' : ''} • ${o['status']}'),
          trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
            Text(rs(o['total'])),
            if (['open', 'partial'].contains(o['status']) && app.can(Perm.purchasesManage)) ...[
              TextButton(
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PurchaseForm(poId: o['id'] as String)));
                  onChanged();
                },
                child: const Text('Receive'),
              ),
              IconButton(
                tooltip: context.tr('cancel'),
                icon: const Icon(Icons.cancel_outlined),
                onPressed: () async {
                  if (await confirm(context, 'Cancel ${o['po_no']}?')) {
                    if (context.mounted) {
                      guarded(context, () {
                        app.core.purchases.cancelPO(app.actor!, o['id'] as String);
                        return true;
                      });
                    }
                    onChanged();
                  }
                },
              ),
            ],
          ]),
        ),
    ]);
  }
}
