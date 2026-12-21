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
  String level = 'all'; // all | low | out (1.4.11)
  final search = TextEditingController();
  ProductPhotos? photos;

  Future<void> _edit(DbRow? p) async {
    if (await showProductForm(context, existing: p)) {
      photos?.reload();
      setState(() {});
    }
  }

  /// Stock and old sales that had no purchase rate get today's purchase
  /// rate as their cost, after the owner sees what changes. Backup first.
  Future<void> _fixCost(BuildContext context) async {
    final app = AppScope.read(context);
    final chk = app.core.stock.zeroCostCheck();
    if (chk['products'] == 0) {
      toast(context, 'Nothing to fix: no stock or sale is missing its cost (or no purchase rates entered yet).');
      return;
    }
    final ok = await confirm(
        context,
        'Purchase rates now on file will be used for:\n'
        '- ${chk['lines']} old sale line(s): cost ${rs(chk['sales_cost'])} added, so old profit becomes correct\n'
        '- stock with no cost: value ${rs(chk['stock_value'])} added\n'
        'Products: ${chk['products']}. A backup is saved first. Go ahead?');
    if (!ok || !context.mounted) return;
    final done = await guardedAsync(context, () async {
      await app.core.backups.create(Actor.system(), await app.backupDir(), kind: 'auto');
      return app.core.stock.fixZeroCost(app.actor!);
    });
    if (done != null && context.mounted) {
      toast(context, 'Done. Old profit and stock value now use the purchase rates.');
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
    // Stock level of each product, for the Low / Out filters and the tiles.
    final onHand = {for (final p in all) p['id'] as String: core.stock.totalOnHand(p['id'] as String)};
    String lvl(DbRow p) {
      final t = onHand[p['id']]!;
      return t <= 0 ? 'out' : t <= ((p['min_stock'] as int?) ?? 0) ? 'low' : 'ok';
    }
    final inCat = cat == null ? all : all.where((p) => p['category'] == cat).toList();
    final lowN = inCat.where((p) => lvl(p) == 'low').length, outN = inCat.where((p) => lvl(p) == 'out').length;
    final rows = level == 'all' ? inCat : inCat.where((p) => lvl(p) == level).toList();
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
        // 1.4.11: purchase rates entered later -> fix old stock value and old profit.
        if (app.can(Perm.setup) && !app.isFieldDevice)
          IconButton(
            key: const Key('fix_zero_cost'),
            tooltip: 'Fix cost of old stock and sales',
            icon: const Icon(Icons.price_check_rounded),
            onPressed: () => _fixCost(context),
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
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 4, 16, 8),
            children: [
              ZPill('${context.tr('all')} ${inCat.length}', selected: cat == null && level == 'all', onTap: () => setState(() {
                    cat = null;
                    level = 'all';
                  })),
              for (final c in cats)
                Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: ZPill(c, selected: cat == c, onTap: () => setState(() => cat = cat == c ? null : c))),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: ZPill(key: const Key('filter_low'), '${context.tr('low_stock')} $lowN', selected: level == 'low', onTap: () => setState(() => level = level == 'low' ? 'all' : 'low')),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: ZPill(key: const Key('filter_out'), '${context.tr('out_of_stock')} $outN', selected: level == 'out', onTap: () => setState(() => level = level == 'out' ? 'all' : 'out')),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? EmptyState(context.tr('no_data'),
                  icon: Icons.inventory_2_outlined,
                  action: canEdit ? GradientButton(label: context.tr('add'), icon: Icons.add_rounded, expand: false, onPressed: () => _edit(null)) : null)
              : LayoutBuilder(builder: (context, c) {
                  // 1.4.11 small tiles (his pick "B"): about 6 a row on a PC.
                  final cols = (c.maxWidth / (wide ? 190 : 170)).floor().clamp(2, 10);
                  return GridView.builder(
                    padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 6, wide ? 20 : 16, 90),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      mainAxisExtent: 132,
                    ),
                    itemCount: rows.length,
                    itemBuilder: (c, i) => _ProductCard(
                      p: rows[i],
                      total: onHand[rows[i]['id']]!,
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
  final int total;
  final Uint8List? photo;
  final VoidCallback? onTap;
  const _ProductCard({required this.p, required this.total, this.photo, this.onTap});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final id = p['id'] as String;
    final min = (p['min_stock'] as int?) ?? 0;
    final active = p['active'] == 1;
    final name = app.rtl && (p['name_ur'] as String? ?? '').isNotEmpty ? p['name_ur'] as String : p['name'] as String;
    final color = !active ? Z.muted : total <= 0 ? Z.red : total <= min ? Z.o2 : Z.g2;
    final stockText = !active ? 'Inactive' : total <= 0 ? 'Out' : core.products.describeQty(id, total);
    return Opacity(
      opacity: active ? 1 : .6,
      child: ZCard(
        key: Key('product_${p['sku']}'),
        padding: const EdgeInsets.all(10),
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            photo != null
                ? ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(photo!, width: 34, height: 34, fit: BoxFit.cover))
                : LetterAvatar(p['name'] as String, size: 34),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                child: Text(stockText, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          Text('${p['sku']} • ${p['base_unit']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(rs(p['retail_price']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Z.accent(context))),
          ),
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
