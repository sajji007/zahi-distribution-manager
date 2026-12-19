import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/product_photo.dart';
import '../ui/send_list.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});
  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  String q = '';
  String? cat;
  final search = TextEditingController();
  ProductPhotos? photos;

  Future<void> _edit(DbRow? p) async {
    if (await showProductForm(context, existing: p)) {
      photos?.reload();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    photos ??= ProductPhotos(core);
    final all = q.isEmpty ? core.products.all() : core.products.search(q, activeOnly: false, limit: 500);
    final cats = {for (final p in core.products.all()) if ((p['category'] as String? ?? '').isNotEmpty) p['category'] as String}.toList()..sort();
    final rows = cat == null ? all : all.where((p) => p['category'] == cat).toList();
    final canEdit = app.can(Perm.productsManage);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return PageFrame(
      title: context.tr('products'),
      actions: [
        if (app.featureOn('rate_list_whatsapp'))
        IconButton(
          key: const Key('rate_list_whatsapp'),
          tooltip: 'Send rate list on WhatsApp',
          icon: const Icon(Icons.campaign_rounded),
          onPressed: () => sendToShops(context, title: 'Rate list on WhatsApp', text: (_) => rateListText(app)),
        ),
        if (canEdit && wide)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: GradientButton(
              key: const Key('add_product'),
              label: '${context.tr('add')} ${context.tr('product')}',
              icon: Icons.add_rounded,
              expand: false,
              height: 44,
              onPressed: () => _edit(null),
            ),
          ),
      ],
      fab: canEdit && !wide
          ? FloatingActionButton.extended(
              key: const Key('add_product'),
              onPressed: () => _edit(null),
              icon: const Icon(Icons.add_rounded),
              label: Text(context.tr('add')))
          : null,
      body: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 4, wide ? 20 : 16, 8),
          child: TextField(
            controller: search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: context.tr('search'),
              suffixIcon: Platform.isAndroid
                  ? IconButton(
                      tooltip: context.tr('barcode'),
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      onPressed: () async {
                        final code = await scanBarcode(context);
                        if (code != null) setState(() => q = search.text = code);
                      })
                  : null,
            ),
            onChanged: (v) => setState(() => q = v),
          ),
        ),
        if (cats.isNotEmpty)
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 4, 16, 8),
              children: [
                ZPill(context.tr('all'), selected: cat == null, onTap: () => setState(() => cat = null)),
                for (final c in cats) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: ZPill(c, selected: cat == c, onTap: () => setState(() => cat = c))),
              ],
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? EmptyState(context.tr('no_data'),
                  icon: Icons.inventory_2_outlined,
                  action: canEdit ? GradientButton(label: context.tr('add'), icon: Icons.add_rounded, expand: false, onPressed: () => _edit(null)) : null)
              : LayoutBuilder(builder: (context, c) {
                  final cols = (c.maxWidth / (wide ? 230 : 180)).floor().clamp(2, 8);
                  return GridView.builder(
                    padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 6, wide ? 20 : 16, 90),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      mainAxisExtent: wide ? 268 : 250,
                    ),
                    itemCount: rows.length,
                    itemBuilder: (c, i) => _ProductCard(
                      p: rows[i],
                      photo: photos!.of(rows[i]['id'] as String),
                      onTap: canEdit ? () => _edit(rows[i]) : null,
                    ),
                  );
                }),
        ),
      ]),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final DbRow p;
  final Uint8List? photo;
  final VoidCallback? onTap;
  const _ProductCard({required this.p, this.photo, this.onTap});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final id = p['id'] as String;
    final total = core.stock.totalOnHand(id);
    final min = (p['min_stock'] as int?) ?? 0;
    final active = p['active'] == 1;
    final name = app.rtl && (p['name_ur'] as String? ?? '').isNotEmpty ? p['name_ur'] as String : p['name'] as String;
    final (label, color) = !active
        ? ('Inactive', Z.muted)
        : total <= 0
            ? (context.tr('out_of_stock'), Z.red)
            : total <= min
                ? (context.tr('low_stock'), Z.o2)
                : (context.tr('in_stock'), Z.g2);
    return Opacity(
      opacity: active ? 1 : .6,
      child: ZCard(
        key: Key('product_${p['sku']}'),
        padding: const EdgeInsets.all(10),
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            ProductThumb(name: p['name'] as String, category: p['category'] as String?, photo: photo, size: double.infinity, height: 120, radius: 16),
            PositionedDirectional(top: 8, start: 8, child: StatusBadge(label, color: color, solid: true)),
          ]),
          const SizedBox(height: 10),
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, height: 1.25)),
          const SizedBox(height: 2),
          Text('${p['sku']} • ${p['base_unit']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 12)),
          const Spacer(),
          Row(children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(rs(p['retail_price']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Z.accent(context))),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(core.products.describeQty(id, total),
                  maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end,
                  style: TextStyle(color: Z.sub(context), fontSize: 11.5, fontWeight: FontWeight.w600)),
            ),
          ]),
        ]),
      ),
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
  final minPrice = TextEditingController(text: existing == null || ((existing['min_price'] as int?) ?? 0) == 0 ? '' : m('min_price'));
  final carton = TextEditingController();
  final opening = TextEditingController();
  var active = existing == null || existing['active'] == 1;
  // Picture: null = unchanged, (mime, bytes) = new picture, ('', empty) = remove.
  (String, Uint8List)? newPhoto;
  final oldPhoto = existing == null ? null : core.attachments.productPhoto(existing['id'] as String);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text(existing == null ? '${context.tr('add')} ${context.tr('product')}' : context.tr('edit')),
        content: SizedBox(
          width: 520,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(children: [
                ProductPhotoPicker(
                  thumb: ProductThumb(
                    name: name.text.isEmpty ? '?' : name.text,
                    category: category.text,
                    photo: newPhoto == null ? oldPhoto : (newPhoto!.$2.isEmpty ? null : newPhoto!.$2),
                    size: 84,
                    radius: 22,
                  ),
                  hasPhoto: newPhoto == null ? oldPhoto != null : newPhoto!.$2.isNotEmpty,
                  onPick: () async {
                    final p = await pickProductPhoto(c);
                    if (p != null) set(() => newPhoto = p);
                  },
                  onRemove: () => set(() => newPhoto = ('', Uint8List(0))),
                ),
                const SizedBox(height: 14),
                TextFormField(key: const Key('p_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name')),
                    onChanged: (_) => set(() {}),
                    validator: (v) => (v ?? '').trim().isEmpty ? context.tr('name') : null),
                const SizedBox(height: 12),
                TextFormField(controller: nameUr, decoration: InputDecoration(labelText: context.tr('name_ur')), textDirection: TextDirection.rtl),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextFormField(key: const Key('p_sku'), controller: sku, decoration: InputDecoration(labelText: context.tr('sku')),
                      validator: (v) => (v ?? '').trim().isEmpty ? context.tr('sku') : null)),
                  const SizedBox(width: 10),
                  Expanded(child: TextFormField(controller: barcode, decoration: InputDecoration(labelText: context.tr('barcode')))),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextFormField(key: const Key('p_unit'), controller: unit, decoration: InputDecoration(labelText: context.tr('base_unit')),
                      validator: (v) => (v ?? '').trim().isEmpty ? context.tr('base_unit') : null)),
                  const SizedBox(width: 10),
                  Expanded(child: TextFormField(controller: category, decoration: InputDecoration(labelText: context.tr('category')))),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: MoneyField(key: const Key('p_cost'), controller: cost, label: context.tr('purchase_price'))),
                  const SizedBox(width: 10),
                  Expanded(child: MoneyField(key: const Key('p_retail'), controller: retail, label: context.tr('retail_price'), required: true)),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: MoneyField(controller: wholesale, label: context.tr('wholesale_price'))),
                  const SizedBox(width: 10),
                  Expanded(child: IntField(controller: minStock, label: context.tr('low_stock'))),
                ]),
                const SizedBox(height: 12),
                MoneyField(key: const Key('p_min_price'), controller: minPrice,
                    label: 'Lowest sale rate per ${unit.text} (0 = no lock; only admin can sell lower)'),
                if (existing == null) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: IntField(controller: carton, label: context.tr('carton_size'))),
                    const SizedBox(width: 10),
                    Expanded(child: IntField(key: const Key('p_opening'), controller: opening, label: '${context.tr('opening_stock')} (${unit.text})')),
                  ]),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SwitchListTile(value: active, onChanged: (v) => set(() => active = v), title: const Text('Active')),
                  ),
              ]),
            ),
          ),
        ),
        actions: [
          if (existing != null && app.can(Perm.setup))
            TextButton(
              key: const Key('p_delete'),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () async {
                if (!await confirm(c, 'Delete ${existing['name']}? A product with stock or sales is made inactive instead.') || !c.mounted) return;
                final del = guarded(c, () => core.products.delete(app.actor!, existing['id'] as String));
                if (del == null || !c.mounted) return;
                toast(c, del ? 'Deleted.' : 'Made inactive: it has stock or sales history.');
                Navigator.pop(c, true);
              },
              child: const Text('Delete'),
            ),
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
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
                minPrice: paisa(minPrice),
                active: active,
                units: [if (intOf(carton) > 1) UnitDef('Carton', intOf(carton))],
              );
              final done = guarded(c, () => core.db.tx(() {
                    final String id;
                    if (existing == null) {
                      id = core.products.create(app.actor!, input);
                      final wh = core.stock.warehouses();
                      if (intOf(opening) > 0 && wh.isNotEmpty) {
                        core.stock.openingStock(app.actor!, productId: id, locationId: wh.first['id'] as String,
                            baseQty: intOf(opening), unitCost: paisa(cost));
                      }
                    } else {
                      id = existing['id'] as String;
                      core.products.update(app.actor!, id, input);
                    }
                    final ph = newPhoto;
                    if (ph != null) {
                      ph.$2.isEmpty
                          ? core.attachments.removeProductPhoto(app.actor!, id)
                          : core.attachments.setProductPhoto(app.actor!, id, ph.$1, ph.$2);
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
