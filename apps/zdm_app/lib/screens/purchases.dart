import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/lines.dart';
import '../ui/widgets.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});
  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    return DefaultTabController(
      length: 2,
      child: PageFrame(
        title: context.tr('purchases'),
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
          TabBar(tabs: [Tab(text: context.tr('purchases')), Tab(text: context.tr('suppliers'))]),
          Expanded(
            child: TabBarView(children: [
              ListView(children: [
                RowsTable(
                  rows: core.purchases.purchases(),
                  columns: const ['date', 'purchase_no', 'supplier', 'supplier_invoice_no', 'total', 'paid'],
                  money: const {'total', 'paid'},
                ),
              ]),
              ListView(children: [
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
                    trailing: Text('${context.tr('payables')}: ${rs(core.suppliers.balance(s['id'] as String))}'),
                    onTap: app.can(Perm.supplierPay) ? () async {
                      if (await _pay(context, s)) setState(() {});
                    } : null,
                  ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<bool> _pay(BuildContext context, DbRow s) async {
    final app = AppScope.read(context);
    final amount = TextEditingController();
    final ref = TextEditingController();
    var method = 'cash';
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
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
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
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
}

Future<String?> addSupplier(BuildContext context) async {
  final app = AppScope.read(context);
  final name = TextEditingController();
  final phone = TextEditingController();
  final address = TextEditingController();
  final opening = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('${context.tr('add')} supplier'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
          TextField(controller: phone, decoration: InputDecoration(labelText: context.tr('phone')), keyboardType: TextInputType.phone),
          TextField(controller: address, decoration: InputDecoration(labelText: context.tr('address'))),
          MoneyField(controller: opening, label: '${context.tr('opening_balance')} (we owe)'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(
          onPressed: () {
            final id = guarded(c, () => app.core.suppliers.create(app.actor!, name: name.text.trim(),
                phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                address: address.text.trim().isEmpty ? null : address.text.trim(), openingBalance: paisa(opening)));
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
  const PurchaseForm({super.key});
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

  @override
  void initState() {
    super.initState();
    warehouseId = AppScope.read(context).core.stock.warehouses().firstOrNull?['id'] as String?;
  }

  int get goods => lines.fold(0, (a, l) => a + l.price * l.qty);
  int get total => goods - paisa(discount) + paisa(transport) + paisa(other);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('${context.tr('add')} ${context.tr('purchases')}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.factory),
            title: Text(supplier?['name'] as String? ?? 'Supplier'),
            subtitle: const Text('Tap to choose'),
            onTap: () async {
              final list = app.core.suppliers.all();
              final r = await pickRow(context, 'Supplier', list, (r) => r['name'] as String);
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
        TextField(controller: invoiceNo, decoration: InputDecoration(labelText: context.tr('supplier_invoice'))),
        LocationPicker(value: warehouseId, onChanged: (v) => setState(() => warehouseId = v)),
        const SizedBox(height: 12),
        LinesEditor(lines: lines, withPrice: true, withBatch: true, onChanged: () => setState(() {})),
        const Divider(),
        Wrap(spacing: 12, runSpacing: 8, children: [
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
        Text('Goods ${rs(goods)} • ${context.tr('total')} ${rs(total)} • Unpaid ${rs(total - paisa(paid))}',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () {
            if (supplier == null || warehouseId == null) {
              toast(context, 'Choose the supplier and warehouse', error: true);
              return;
            }
            final id = guarded(context, () => app.core.purchases.post(app.actor!,
                supplierId: supplier!['id'] as String, supplierInvoiceNo: invoiceNo.text.trim(), warehouseId: warehouseId!,
                lines: [
                  for (final l in lines)
                    PurchaseLineInput(productId: l.productId, unitId: l.unitId, qty: l.qty, price: l.price, batchNo: l.batchNo, expiryDate: l.expiry),
                ],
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
