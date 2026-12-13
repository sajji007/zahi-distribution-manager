import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});
  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  String q = '';
  final search = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final rows = q.isEmpty ? core.products.all() : core.products.search(q, activeOnly: false, limit: 500);
    final canEdit = app.can(Perm.productsManage);
    final showCost = app.can(Perm.pricesView);
    return PageFrame(
      title: context.tr('products'),
      fab: canEdit
          ? FloatingActionButton.extended(
              key: const Key('add_product'),
              onPressed: () async {
                if (await showProductForm(context)) setState(() {});
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('add')))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: context.tr('search'),
              suffixIcon: Platform.isAndroid
                  ? IconButton(
                      tooltip: context.tr('barcode'),
                      icon: const Icon(Icons.qr_code_scanner),
                      onPressed: () async {
                        final code = await scanBarcode(context);
                        if (code != null) setState(() => q = search.text = code);
                      })
                  : null,
            ),
            onChanged: (v) => setState(() => q = v),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(context.tr('no_data')))
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (c, i) {
                    final p = rows[i];
                    final id = p['id'] as String;
                    final total = core.stock.totalOnHand(id);
                    return ListTile(
                      title: Text(app.rtl && (p['name_ur'] as String? ?? '').isNotEmpty ? p['name_ur'] as String : p['name'] as String),
                      subtitle: Text('${p['sku']} • ${context.tr('retail_price')} ${rs(p['retail_price'])}'
                          '${showCost ? ' • ${context.tr('purchase_price')} ${rs(p['purchase_price'])}' : ''}'),
                      trailing: Text(core.products.describeQty(id, total), style: TextStyle(color: p['active'] == 1 ? null : Colors.grey)),
                      onTap: canEdit
                          ? () async {
                              if (await showProductForm(context, existing: p)) setState(() {});
                            }
                          : null,
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// Add or edit a product. A new product can get a carton unit and opening
/// stock in the same step.
Future<bool> showProductForm(BuildContext context, {DbRow? existing}) async {
  final app = AppScope.read(context);
  final core = app.core;
  final form = GlobalKey<FormState>();
  String s(String k) => '${existing?[k] ?? ''}';
  String m(String k) => existing == null ? '' : Money.format(existing[k] as int, symbol: false).replaceAll(',', '');
  final name = TextEditingController(text: s('name'));
  final nameUr = TextEditingController(text: s('name_ur'));
  final sku = TextEditingController(text: s('sku'));
  final barcode = TextEditingController(text: s('barcode'));
  final unit = TextEditingController(text: existing == null ? 'Piece' : s('base_unit'));
  final category = TextEditingController(text: s('category'));
  final cost = TextEditingController(text: m('purchase_price'));
  final retail = TextEditingController(text: m('retail_price'));
  final wholesale = TextEditingController(text: m('wholesale_price'));
  final minStock = TextEditingController(text: existing == null ? '' : s('min_stock'));
  final carton = TextEditingController();
  final opening = TextEditingController();
  var active = existing == null || existing['active'] == 1;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(existing == null ? '${context.tr('add')} ${context.tr('product')}' : context.tr('edit')),
        content: SizedBox(
          width: 520,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(children: [
                TextFormField(key: const Key('p_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name')),
                    validator: (v) => (v ?? '').trim().isEmpty ? context.tr('name') : null),
                const SizedBox(height: 8),
                TextFormField(controller: nameUr, decoration: InputDecoration(labelText: context.tr('name_ur')), textDirection: TextDirection.rtl),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextFormField(key: const Key('p_sku'), controller: sku, decoration: InputDecoration(labelText: context.tr('sku')),
                      validator: (v) => (v ?? '').trim().isEmpty ? context.tr('sku') : null)),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: barcode, decoration: InputDecoration(labelText: context.tr('barcode')))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextFormField(key: const Key('p_unit'), controller: unit, decoration: InputDecoration(labelText: context.tr('base_unit')),
                      validator: (v) => (v ?? '').trim().isEmpty ? context.tr('base_unit') : null)),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: category, decoration: InputDecoration(labelText: context.tr('category')))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: MoneyField(key: const Key('p_cost'), controller: cost, label: context.tr('purchase_price'))),
                  const SizedBox(width: 8),
                  Expanded(child: MoneyField(key: const Key('p_retail'), controller: retail, label: context.tr('retail_price'), required: true)),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: MoneyField(controller: wholesale, label: context.tr('wholesale_price'))),
                  const SizedBox(width: 8),
                  Expanded(child: IntField(controller: minStock, label: context.tr('low_stock'))),
                ]),
                if (existing == null) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: IntField(controller: carton, label: context.tr('carton_size'))),
                    const SizedBox(width: 8),
                    Expanded(child: IntField(key: const Key('p_opening'), controller: opening, label: '${context.tr('opening_stock')} (${unit.text})')),
                  ]),
                ] else
                  SwitchListTile(value: active, onChanged: (v) => set(() => active = v), title: const Text('Active')),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('p_save'),
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final retailP = paisa(retail);
              final wholesaleP = wholesale.text.trim().isEmpty ? retailP : paisa(wholesale);
              final input = ProductInput(
                name: name.text.trim(),
                nameUr: nameUr.text.trim().isEmpty ? null : nameUr.text.trim(),
                sku: sku.text.trim(),
                barcode: barcode.text.trim().isEmpty ? null : barcode.text.trim(),
                baseUnit: unit.text.trim(),
                category: category.text.trim().isEmpty ? null : category.text.trim(),
                purchasePrice: paisa(cost),
                retailPrice: retailP,
                wholesalePrice: wholesaleP,
                distributorPrice: wholesaleP,
                minStock: intOf(minStock),
                active: active,
                units: [if (intOf(carton) > 1) UnitDef('Carton', intOf(carton))],
              );
              final done = guarded(c, () => core.db.tx(() {
                    if (existing == null) {
                      final id = core.products.create(app.actor!, input);
                      final wh = core.stock.warehouses();
                      if (intOf(opening) > 0 && wh.isNotEmpty) {
                        core.stock.openingStock(app.actor!, productId: id, locationId: wh.first['id'] as String,
                            baseQty: intOf(opening), unitCost: paisa(cost));
                      }
                    } else {
                      core.products.update(app.actor!, existing['id'] as String, input);
                    }
                    return true;
                  }));
              if (done == true) Navigator.pop(c, true);
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}
