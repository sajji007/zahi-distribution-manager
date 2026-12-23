import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/proof.dart';
import '../ui/product_photo.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'customers.dart' show customerBalance;
import 'returns.dart';

class _Line {
  final DbRow product;
  DbRow unit;
  int _qty;
  int? price; // null = price list
  final qtyText = TextEditingController();
  _Line(this.product, this.unit, this._qty) {
    qtyText.text = '$_qty';
  }
  int get qty => _qty;
  set qty(int v) {
    _qty = v;
    if (qtyText.text != '$v') qtyText.text = '$v';
  }
  SaleLineInput get input => SaleLineInput(productId: product['id'] as String, unitId: unit['id'] as String, qty: qty, price: price);
}

/// Sale (van, counter) or order booking. On a paired phone every save goes
/// into the sync outbox and is posted by the office at the next sync.
class SaleScreen extends StatefulWidget {
  final String? customerId;
  final bool orderMode;
  /// Cart to start with, for example the shop's last order (repeat order).
  final List<({String productId, String unitId, int qty})> initialLines;
  const SaleScreen({super.key, this.customerId, this.orderMode = false, this.initialLines = const []});
  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  @override
  void dispose() {
    proof.dispose();
    _prodFocus.dispose();
    super.dispose();
  }

  DbRow? customer;
  final lines = <_Line>[];
  String source = 'counter'; // counter = warehouse, van = vehicle
  String? warehouseId;
  String? vehicleId;
  final cash = TextEditingController();
  final digital = TextEditingController();
  final discount = TextEditingController();
  String digitalMethod = 'jazzcash';
  final empties = <String, TextEditingController>{};
  final notes = TextEditingController();
  final proof = Proof();
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    if (widget.customerId != null) customer = app.core.customers.get(widget.customerId!);
    for (final l in widget.initialLines) {
      final p = app.db.one('SELECT * FROM products WHERE id = ?', [l.productId]);
      final u = app.core.products.units(l.productId).where((u) => u['id'] == l.unitId).firstOrNull;
      if (p != null && u != null && (p['active'] as int? ?? 1) == 1 && l.qty > 0) lines.add(_Line(p, u, l.qty));
    }
    if (!app.isFieldDevice) {
      final w = app.core.stock.warehouses();
      warehouseId = w.isEmpty ? null : w.first['id'] as String;
      final v = app.core.vehicles.all();
      vehicleId = v.isEmpty ? null : v.first['id'] as String;
    }
  }

  String get locationId {
    final app = AppScope.read(context);
    return source == 'van' && vehicleId != null ? app.core.vehicles.locationOf(vehicleId!) : warehouseId!;
  }

  int availableBase(AppState app, String productId) {
    if (app.isFieldDevice) return app.device.available(productId);
    if (source == 'van' && vehicleId == null) return 0;
    if (source == 'counter' && warehouseId == null) return 0;
    return app.core.stock.onHand(productId, locationId);
  }

  InvoiceDraft? draft(AppState app) {
    if (customer == null || lines.isEmpty) return null;
    try {
      return app.core.sales.price(app.actor!, customerId: customer!['id'] as String, lines: [for (final l in lines) l.input],
          invoiceDiscount: widget.orderMode ? 0 : paisa(discount));
    } catch (_) {
      return null;
    }
  }

  Future<void> pickCustomer() async {
    final app = AppScope.read(context);
    final r = await pickRow(context, context.tr('customer'), app.core.customers.listFor(app.actor!), (r) => r['name'] as String,
        subtitle: (r) => [r['code'], r['shop_name'], r['mobile']].where((e) => e != null && '$e'.isNotEmpty).join(' • '));
    if (r != null) setState(() => customer = r);
  }

  Future<void> addLine() async {
    final app = AppScope.read(context);
    final p = await pickRow(context, context.tr('product'), app.core.products.all(activeOnly: true),
        (r) => app.lang == 'ur' && (r['name_ur'] as String? ?? '').isNotEmpty ? r['name_ur'] as String : r['name'] as String,
        subtitle: (r) => '${r['sku']} • ${context.tr('stock')}: ${app.core.products.describeQty(r['id'] as String, availableBase(app, r['id'] as String))}',
        scan: productScan(app.core));
    if (p == null) return;
    _addProduct(app, p);
  }

  /// Adds one of [p] to the cart, or one more if it is already there.
  void _addProduct(AppState app, DbRow p, {int qty = 1}) {
    final units = app.core.products.units(p['id'] as String);
    // A scanned barcode picks its own unit; otherwise default to the largest
    // unit (e.g. carton) since distributors sell by carton.
    final unit = units.where((u) => u['id'] == p['scan_unit_id']).firstOrNull ??
        units.reduce((a, b) => (b['factor'] as int) > (a['factor'] as int) ? b : a);
    final same = lines.where((l) => l.product['id'] == p['id'] && l.unit['id'] == unit['id']).firstOrNull;
    setState(() => same == null ? lines.add(_Line(p, unit, qty)) : same.qty += qty);
  }

  // Keyboard flow on the PC: customer, Enter, product, Enter, quantity, Enter.
  final _prodFocus = FocusNode();

  /// Asks the quantity for [p] (Enter adds it), then goes back to the product box.
  Future<void> _askQty(AppState app, DbRow p) async {
    final ctl = TextEditingController(text: '1');
    ctl.selection = TextSelection(baseOffset: 0, extentOffset: 1);
    final units = app.core.products.units(p['id'] as String);
    final unit = units.where((u) => u['id'] == p['scan_unit_id']).firstOrNull ??
        units.reduce((a, b) => (b['factor'] as int) > (a['factor'] as int) ? b : a);
    final q = await showDialog<int>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(p['name'] as String),
        content: SizedBox(
          width: 320,
          child: TextField(
            key: const Key('sale_qty'),
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            decoration: InputDecoration(labelText: 'Quantity (${unit['name']})', helperText: 'Enter to add'),
            onSubmitted: (v) => Navigator.pop(c, int.tryParse(v.trim()) ?? 0),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, int.tryParse(ctl.text.trim()) ?? 0), child: const Text('Add')),
        ],
      ),
    );
    if (q != null && q > 0) _addProduct(app, p, qty: q);
    _prodFocus.requestFocus();
  }

  Future<void> save() async {
    final app = AppScope.read(context);
    final c = customer;
    if (c == null || lines.isEmpty) {
      toast(context, 'Choose a customer and add at least one product', error: true);
      return;
    }
    final cid = c['id'] as String;
    final ls = [for (final l in lines) l.input];
    // Cash beyond the bill and the old balance is change handed back, not a payment.
    final dr = _lastDraft;
    final cashTaken = dr == null ? paisa(cash) : _cashTaken(dr);
    final payments = [
      if (cashTaken > 0) PaymentInput('cash', cashTaken),
      if (paisa(digital) > 0) PaymentInput(digitalMethod, paisa(digital)),
    ];
    final emp = {for (final e in empties.entries) if (intOf(e.value) > 0) e.key: intOf(e.value)};
    setState(() => saving = true);
    try {
      if (widget.orderMode) {
        final r = await withApproval(context, (ap) => app.isFieldDevice
            ? app.device.bookOrder(app.actor!, customerId: cid, lines: ls, notes: notes.text.trim().isEmpty ? null : notes.text.trim())
            : app.core.orders.create(app.actor!, customerId: cid, lines: ls, notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
                creditApprover: ap));
        if (r != null && mounted) {
          toast(context, app.isFieldDevice ? 'Order booked. It goes to the office at the next sync.' : 'Order saved');
          _reset();
          // Opened from a shop visit: go back to the route list.
          if (widget.customerId != null && Navigator.of(context).canPop()) Navigator.of(context).pop(true);
        }
        return;
      }
      if (app.isFieldDevice) {
        final r = guarded(context, () => app.device.sell(app.actor!, customerId: cid, lines: ls, payments: payments, empties: emp,
            notes: notes.text.trim().isEmpty ? null : notes.text.trim(), attachments: proof.attachments, lat: proof.lat, lng: proof.lng));
        if (r == null) return;
        await _afterSale(c, invoiceNo: r.invoiceNo, total: r.total, paid: payments.fold(0, (a, p) => a + p.amount));
      } else {
        if (warehouseId == null && source == 'counter') {
          toast(context, 'Add a warehouse first (Settings)', error: true);
          return;
        }
        final id = await withApproval(context, (ap) => app.core.sales.createInvoice(app.actor!,
            customerId: cid, kind: source, locationId: locationId, vehicleId: source == 'van' ? vehicleId : null,
            lines: ls, invoiceDiscount: paisa(discount), payments: payments, emptiesCollected: emp,
            notes: notes.text.trim().isEmpty ? null : notes.text.trim(), creditApprover: ap));
        if (id == null || !mounted) return;
        if (!proof.isEmpty) guarded(context, () => proof.saveTo(app.core, app.actor!, 'invoice', id));
        final inv = app.db.one('SELECT invoice_no, total FROM invoices WHERE id = ?', [id])!;
        await _afterSale(c, invoiceId: id, invoiceNo: inv['invoice_no'] as String, total: inv['total'] as int,
            paid: payments.fold(0, (a, p) => a + p.amount));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _reset() {
    setState(() {
      lines.clear();
      cash.clear();
      digital.clear();
      discount.clear();
      notes.clear();
      proof.clear();
      for (final e in empties.values) {
        e.clear();
      }
      if (widget.customerId == null) customer = null;
    });
  }

  Future<void> _afterSale(DbRow c, {String? invoiceId, required String invoiceNo, required int total, required int paid}) async {
    final app = AppScope.read(context);
    final balance = customerBalance(app, c['id'] as String);
    final snapshot = [for (final l in lines) l];
    _reset();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (s) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.check_circle, color: Colors.green),
            title: Text('${context.tr('sale_saved')}: $invoiceNo'),
            subtitle: Text('${context.tr('total')} ${rs(total)} • ${context.tr('paid')} ${rs(paid)} • ${context.tr('balance')} ${rs(balance)}'),
          ),
          ListTile(
            leading: const Icon(Icons.print),
            title: Text(context.tr('print')),
            onTap: () {
              Navigator.pop(s);
              if (invoiceId != null) {
                showDocument(context, (l) => app.core.printing.invoice(app.actor!, invoiceId, lang: l), fileName: invoiceNo);
              } else {
                showDocument(context, (l) => _phoneInvoice(app, l, c, invoiceNo, snapshot, total, paid, balance), fileName: invoiceNo);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.chat),
            title: Text(context.tr('whatsapp')),
            onTap: () {
              Navigator.pop(s);
              sendDocOnWhatsApp(context,
                  phone: c['whatsapp'] as String? ?? c['mobile'] as String?,
                  build: (l) => invoiceId != null
                      ? app.core.printing.invoice(app.actor!, invoiceId, lang: l)
                      : _phoneInvoice(app, l, c, invoiceNo, snapshot, total, paid, balance),
                  fileName: invoiceNo,
                  caption: '${app.db.setting('business_name') ?? ''} bill $invoiceNo\n'
                      'Previous balance: ${rs(balance - total + paid)}\nThis bill: ${rs(total)}\n'
                      'Total due: ${rs(balance + paid)}\nPaid (cash): ${rs(paid)}\nBalance: ${rs(balance)}');
            },
          ),
        ]),
      ),
    );
  }

  /// A phone has no posted invoice yet (the office posts it at sync), so its
  /// receipt is built from what was just sold. It says it is provisional.
  PrintDoc _phoneInvoice(AppState app, String lang, DbRow c, String no, List<_Line> ls, int total, int paid, int balance) {
    String t(String k) => PrintLabels.of(k, lang);
    final company = app.core.setup.company();
    return PrintDoc(
      lang: lang,
      businessName: company['business_name'] ?? 'Zahi Distribution Manager',
      businessLines: [for (final k in ['address', 'phone']) if ((company[k] ?? '').isNotEmpty) company[k]!],
      title: t('invoice'),
      meta: [
        PrintKV(t('no'), no),
        PrintKV(t('date'), app.core.ctx.today()),
        PrintKV(t('customer'), c['name'] as String),
      ],
      columns: [t('item'), t('qty'), t('rate'), t('amount')],
      lines: [
        for (final pl in app.core.sales.price(app.actor!, customerId: c['id'] as String, lines: [for (final l in ls) l.input]).lines)
          PrintLine(pl.product['name'] as String, '${pl.input.qty} ${pl.unit['name']}', Money.format(pl.price), Money.format(pl.net)),
      ],
      totals: [
        PrintKV(t('total'), Money.format(total), strong: true),
        PrintKV(t('previous'), Money.format(balance - total + paid)),
        PrintKV(t('total_due'), Money.format(balance + paid), strong: true),
        PrintKV(t('paid'), Money.format(paid)),
        PrintKV(t('balance'), Money.format(balance), strong: true),
      ],
      footer: [
        'Provisional: the office posts this invoice at the next sync.',
        if ((company['invoice_footer'] ?? '').isNotEmpty) company['invoice_footer']!,
        PrintLabels.of('software', lang),
      ],
    );
  }

  String _q = '';
  String? _cat;
  ProductPhotos? _photos;
  final _search = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = draft(app);
    final containerTypes = !widget.orderMode && app.moduleOn('containers') ? app.core.containers.types() : const <DbRow>[];
    for (final t in containerTypes) {
      empties.putIfAbsent(t['id'] as String, TextEditingController.new);
    }
    final bal = customer == null ? 0 : customerBalance(app, customer!['id'] as String);
    _bal = bal;
    final title = widget.orderMode ? context.tr('book_order') : context.tr('new_sale');
    final width = MediaQuery.sizeOf(context).width;
    // Windows: products on the left like a shop, the cart on the right.
    final split = width >= 900 && !app.isFieldDevice;

    final cart = <Widget>[
      _customerCard(app, bal),
      if (!app.isFieldDevice && !widget.orderMode) ...[const SizedBox(height: 12), _sourcePicker(app)],
      const SizedBox(height: 6),
      SectionTitle('${context.tr('cart')} (${lines.length})'),
      for (var i = 0; i < lines.length; i++) _lineTile(app, i, d),
      _AddButton(key: const Key('add_line'), label: context.tr('add_line'), onTap: addLine),
      if (!widget.orderMode) ...[
        SectionTitle(context.tr('paid')),
        _payment(app, d),
        for (final t in containerTypes) ...[
          const SizedBox(height: 12),
          IntField(controller: empties[t['id']]!, label: '${context.tr('empties_back')}: ${t['name']}'),
        ],
      ],
      const SizedBox(height: 12),
      TextField(controller: notes, decoration: InputDecoration(labelText: context.tr('notes'), prefixIcon: const Icon(Icons.sticky_note_2_outlined))),
      if (!widget.orderMode) ...[
        const SizedBox(height: 10),
        ProofSection(proof: proof),
      ],
      const SizedBox(height: 14),
      if (d != null) _totals(context, d, bal),
      const SizedBox(height: 16),
    ];
    final saveBar = _SaveBar(
      total: d?.total ?? 0,
      count: lines.length,
      label: widget.orderMode ? context.tr('book_order') : context.tr('save_sale'),
      hint: split ? 'F10' : null,
      onSave: saving ? null : save,
    );

    final Widget body;
    if (split) {
      // PC, top to bottom: customer, product box, cart; payment and totals on the right.
      final right = <Widget>[
        if (!widget.orderMode) ...[_sourcePicker(app), const SizedBox(height: 6)],
        if (!widget.orderMode) ...[
          SectionTitle(context.tr('paid')),
          _payment(app, d),
          for (final t in containerTypes) ...[
            const SizedBox(height: 12),
            IntField(controller: empties[t['id']]!, label: '${context.tr('empties_back')}: ${t['name']}'),
          ],
        ],
        const SizedBox(height: 12),
        TextField(controller: notes, decoration: InputDecoration(labelText: context.tr('notes'), prefixIcon: const Icon(Icons.sticky_note_2_outlined))),
        if (!widget.orderMode) ...[const SizedBox(height: 10), ProofSection(proof: proof)],
        const SizedBox(height: 14),
        if (d != null) _totals(context, d, bal),
      ];
      body = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _customerCard(app, bal),
              const SizedBox(height: 10),
              _productSearch(app),
              const SizedBox(height: 10),
              // 1.4.12 (his ask): with product boxes on, an empty cart stays small
              // so the boxes get the screen; it grows once items are added.
              _cartBox(
                tiles: app.db.setting('sale_tiles') == '1',
                empty: lines.isEmpty,
                child: ZCard(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Text('${context.tr('cart')} (${lines.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      const Spacer(),
                      TextButton.icon(key: const Key('add_line'), onPressed: addLine, icon: const Icon(Icons.list_alt_rounded, size: 18),
                          label: const Text('All products')),
                    ]),
                    if (lines.isEmpty && app.db.setting('sale_tiles') == '1')
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('Tap a product below, or type its name or item code above and press Enter', style: TextStyle(color: Z.sub(context))),
                      )
                    else
                      Expanded(
                        child: lines.isEmpty
                            ? Center(child: Text('Type a product name or item code above and press Enter', style: TextStyle(color: Z.sub(context))))
                            : ListView(children: [for (var i = 0; i < lines.length; i++) _lineTile(app, i, d)]),
                      ),
                  ]),
                ),
              ),
              // Small product picture boxes, only when switched on in Settings.
              if (app.db.setting('sale_tiles') == '1') ...[const SizedBox(height: 10), Expanded(flex: 3, child: _catalog(app, withSearch: false))],
            ]),
          ),
        ),
        Container(
          width: 420,
          margin: const EdgeInsets.fromLTRB(0, 0, 16, 16),
          decoration: BoxDecoration(color: Z.card(context), borderRadius: BorderRadius.circular(18), boxShadow: Z.shadow(context)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right),
              ),
            ),
            Padding(padding: const EdgeInsets.all(14), child: saveBar),
          ]),
        ),
      ]);
    } else {
      body = Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cart),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: Z.card(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            boxShadow: Z.shadow(context, strength: 1.2),
          ),
          child: saveBar,
        ),
      ]);
    }
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.f10): () => saving ? null : save()},
      child: PageFrame(
        title: title,
        actions: [
          if (!widget.orderMode && !app.isFieldDevice && app.can(Perm.salesReturn))
            TextButton.icon(
              key: const Key('sale_return'),
              icon: const Icon(Icons.assignment_return_rounded, size: 19),
              label: Text(context.tr('return_sale')),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const SalesReturnScreen())));
                if (mounted) setState(() {});
              },
            ),
          if (lines.isNotEmpty)
            IconButton(tooltip: 'Clear', icon: const Icon(Icons.remove_shopping_cart_outlined), onPressed: () => setState(lines.clear)),
        ],
        body: body,
      ),
    );
  }

  Widget _customerCard(AppState app, int bal) {
    final c = customer;
    if (c == null) {
      // Type a name, shop, code or mobile number; matches show right below.
      final all = app.core.customers.listFor(app.actor!);
      return ZCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Autocomplete<DbRow>(
              displayStringForOption: (r) => r['name'] as String,
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                if (q.isEmpty) return const Iterable<DbRow>.empty();
                final digits = q.replaceAll(RegExp(r'[^0-9]'), '');
                return all.where((r) {
                  final text = '${r['name']} ${r['shop_name'] ?? ''} ${r['code']}'.toLowerCase();
                  final phone = '${r['mobile'] ?? ''}${r['whatsapp'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), '');
                  return text.contains(q) || digits.length >= 3 && phone.contains(digits);
                }).take(8);
              },
              onSelected: (r) {
                setState(() => customer = r);
                // Then straight to the product box.
                WidgetsBinding.instance.addPostFrameCallback((_) => _prodFocus.requestFocus());
              },
              fieldViewBuilder: (context, ctl, focus, onDone) => TextField(
                key: const Key('sale_customer_search'),
                controller: ctl,
                focusNode: focus,
                autofocus: MediaQuery.sizeOf(context).width >= 900 && !app.isFieldDevice,
                onSubmitted: (_) => onDone(),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.person_search_rounded),
                  hintText: 'Customer name or mobile',
                  border: InputBorder.none,
                ),
              ),
              optionsViewBuilder: (context, onSelect, options) => Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320, maxWidth: 460),
                    child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                      for (final r in options)
                        ListTile(
                          dense: true,
                          leading: LetterAvatar(r['name'] as String, size: 34),
                          title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([r['mobile'], r['shop_name'], r['code']].where((e) => e != null && '$e'.isNotEmpty).join(' • ')),
                          trailing: Text(rs(app.core.ledger.customerBalance(r['id'] as String))),
                          onTap: () => onSelect(r),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          IconButton(key: const Key('sale_customer'), tooltip: 'All customers', icon: const Icon(Icons.list_alt_rounded), onPressed: pickCustomer),
        ]),
      );
    }
    final limit = c['credit_limit'] as int? ?? 0;
    final route = c['route_id'] == null ? null : app.core.routes.routes().where((r) => r['id'] == c['route_id']).firstOrNull?['name'];
    return ZCard(
      key: const Key('sale_customer'),
      padding: const EdgeInsets.all(12),
      onTap: pickCustomer,
      child: Row(children: [
        LetterAvatar(c['name'] as String, size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
            Text.rich(TextSpan(children: [
              TextSpan(text: '${context.tr('balance')}: ', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              TextSpan(text: rs(bal), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: bal > 0 ? Z.o2 : Z.accent(context))),
              if (limit > 0) TextSpan(text: '  •  Limit ${rs(limit)}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              if (route != null) TextSpan(text: '  •  $route${(c['visit_seq'] as int? ?? 0) > 0 ? ' #${c['visit_seq']}' : ''}',
                  style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              if ((c['mobile'] as String? ?? '').isNotEmpty) TextSpan(text: '  •  ${c['mobile']}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
            ])),
          ]),
        ),
        IconButton(
          key: const Key('sale_customer_clear'),
          tooltip: 'Change customer',
          icon: Icon(Icons.close_rounded, color: Z.sub(context)),
          onPressed: widget.customerId != null ? null : () => setState(() => customer = null),
        ),
      ]),
    );
  }


  Widget _sourcePicker(AppState app) {
    return Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'counter', label: Text(context.tr('warehouse')), icon: const Icon(Icons.store_rounded)),
          ButtonSegment(value: 'van', label: Text(context.tr('vehicle')), icon: const Icon(Icons.local_shipping_rounded)),
        ],
        selected: {source},
        onSelectionChanged: (s) => setState(() => source = s.first),
      ),
      if (source == 'counter')
        _drop(warehouseId, context.tr('warehouse'),
            [for (final w in app.core.stock.warehouses()) DropdownMenuItem(value: w['id'] as String, child: Text(w['name'] as String))],
            (v) => setState(() => warehouseId = v)),
      if (source == 'van')
        _drop(vehicleId, context.tr('vehicle'),
            [for (final v in app.core.vehicles.all()) DropdownMenuItem(value: v['id'] as String, child: Text(v['number'] as String))],
            (v) => setState(() => vehicleId = v)),
    ]);
  }

  Widget _drop(String? value, String hint, List<DropdownMenuItem<String>> items, ValueChanged<String?> on) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Z.card(context), borderRadius: BorderRadius.circular(14), border: Border.all(color: Z.lineOf(context), width: 1.5)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(value: value, hint: Text(hint), items: items, onChanged: on, borderRadius: BorderRadius.circular(14)),
        ),
      );

  InvoiceDraft? _lastDraft;
  int _bal = 0;

  /// What the customer owes now: this bill plus the old balance.
  int _owed(InvoiceDraft d) => d.total + _bal;

  int _cashTaken(InvoiceDraft d) {
    final maxCash = _owed(d) - paisa(digital);
    final c = paisa(cash);
    return maxCash <= 0 ? (c < d.total - paisa(digital) ? c : 0) : (c > maxCash ? maxCash : c);
  }

  Widget _payment(AppState app, InvoiceDraft? d) {
    _lastDraft = d;
    return ZCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Cash box gets the full width; quick-fill buttons sit under it.
        MoneyField(key: const Key('sale_cash'), controller: cash, label: context.tr('cash'), onChanged: (_) => setState(() {})),
        if (d != null) const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (d != null) ...[
            ZPill('Full cash',
                leading: Icon(Icons.bolt_rounded, size: 16, color: Z.o2),
                onTap: () => setState(() {
                      cash.text = Money.format(d.total - paisa(digital)).replaceAll('Rs ', '');
                    })),
            if (_bal > 0 && !widget.orderMode) ...[
              ZPill('Bill + old balance',
                  key: const Key('full_payment'),
                  leading: Icon(Icons.done_all_rounded, size: 16, color: Z.g2),
                  onTap: () => setState(() {
                        cash.text = Money.format(_owed(d) - paisa(digital)).replaceAll('Rs ', '');
                      })),
            ],
          ],
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in ['jazzcash', 'easypaisa', 'bank', 'cheque'])
            ZPill(PrintLabels.of(m, app.lang), selected: digitalMethod == m, onTap: () => setState(() => digitalMethod = m)),
        ]),
        const SizedBox(height: 12),
        MoneyField(controller: digital, label: PrintLabels.of(digitalMethod, app.lang), onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        MoneyField(controller: discount, label: 'Discount', onChanged: (_) => setState(() {})),
      ]),
    );
  }


  /// Product box: type a name or item code, pick from the list (Enter takes
  /// the first), then the quantity box opens.
  Widget _productSearch(AppState app) => ZCard(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: RawAutocomplete<DbRow>(
          textEditingController: _search,
          focusNode: _prodFocus,
          displayStringForOption: (r) => '',
          optionsBuilder: (v) {
            final q = v.text.trim();
            if (q.isEmpty) return const Iterable<DbRow>.empty();
            return app.core.products.search(q, limit: 10);
          },
          onSelected: (p) {
            setState(() => _q = _search.text = '');
            _askQty(app, p);
          },
          fieldViewBuilder: (context, ctl, focus, onDone) => TextField(
            key: const Key('sale_search'),
            controller: ctl,
            focusNode: focus,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Product name, item code or barcode, then Enter',
              border: InputBorder.none,
            ),
            onChanged: (v) => setState(() => _q = v),
            onSubmitted: (v) {
              final code = v.trim();
              if (code.isEmpty) return;
              final hit = productScan(app.core)(code) ??
                  app.core.products.search(code, limit: 50).where((p) => '${p['sku']}'.toLowerCase() == code.toLowerCase()).firstOrNull;
              if (hit != null) {
                setState(() => _q = _search.text = '');
                _askQty(app, hit);
              } else {
                onDone();
              }
            },
          ),
          optionsViewBuilder: (context, onSelect, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340, maxWidth: 560),
                child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                  for (final p in options)
                    ListTile(
                      dense: true,
                      title: Text(p['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${p['sku']} • ${context.tr('stock')}: ${app.core.products.describeQty(p['id'] as String, availableBase(app, p['id'] as String))}'),
                      trailing: Text(rs(p['retail_price']), style: const TextStyle(fontWeight: FontWeight.w800)),
                      onTap: () => onSelect(p),
                    ),
                ]),
              ),
            ),
          ),
        ),
      );

  /// Cart area on the PC: small when empty and product boxes are on.
  Widget _cartBox({required bool tiles, required bool empty, required Widget child}) =>
      tiles && empty ? child : Expanded(flex: tiles ? 2 : 3, child: child);

  Widget _catalog(AppState app, {bool withSearch = true}) {
    _photos ??= ProductPhotos(app.core);
    final all = _q.isEmpty ? app.core.products.all(activeOnly: true) : app.core.products.search(_q, limit: 300);
    final cats = {for (final p in app.core.products.all(activeOnly: true)) if ((p['category'] as String? ?? '').isNotEmpty) p['category'] as String}.toList()..sort();
    final rows = _cat == null ? all : all.where((p) => p['category'] == _cat).toList();
    return Column(children: [
      if (withSearch) Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 16, 8),
        child: TextField(
          key: const Key('sale_search'),
          controller: _search,
          focusNode: _prodFocus,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: 'Product name, item code or barcode'),
          onChanged: (v) => setState(() => _q = v),
          onSubmitted: (v) {
            final code = v.trim();
            final hit = code.isEmpty ? null : productScan(app.core)(code);
            // Exact item code first, then the first match.
            final exact = rows.where((p) => '${p['sku']}'.toLowerCase() == code.toLowerCase()).firstOrNull;
            final pick = hit ?? exact ?? (code.isNotEmpty && rows.isNotEmpty ? rows.first : null);
            if (pick != null) {
              setState(() => _q = _search.text = '');
              _askQty(app, pick);
            } else {
              _prodFocus.requestFocus();
            }
          },
        ),
      ),
      if (cats.isNotEmpty)
        SizedBox(
          height: 50,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 4, 16, 8), children: [
            ZPill(context.tr('all'), selected: _cat == null, onTap: () => setState(() => _cat = null)),
            for (final c in cats) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: ZPill(c, selected: _cat == c, onTap: () => setState(() => _cat = c))),
          ]),
        ),
      Expanded(
        child: rows.isEmpty
            ? EmptyState(context.tr('no_data'))
            : LayoutBuilder(builder: (context, c) {
                final cols = (c.maxWidth / 150).floor().clamp(2, 10);
                // A picture box only for products that have a photo; otherwise
                // smaller boxes with the name on top (1.4.12).
                final anyPhoto = rows.any((p) => _photos!.of(p['id'] as String) != null);
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 6, 16, 20),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: anyPhoto ? 150 : 106),
                  itemCount: rows.length,
                  itemBuilder: (c, i) {
                    final p = rows[i];
                    final id = p['id'] as String;
                    final avail = availableBase(app, id);
                    final inCart = lines.where((l) => l.product['id'] == id).fold<int>(0, (a, l) => a + l.qty);
                    return ZCard(
                      key: Key('cat_${p['sku']}'),
                      padding: const EdgeInsets.all(7),
                      borderColor: inCart > 0 ? Z.g1 : null,
                      onTap: () => _addProduct(app, p),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (_photos!.of(id) != null) ...[
                          Stack(children: [
                            ProductThumb(name: p['name'] as String, category: p['category'] as String?, photo: _photos!.of(id), size: double.infinity, height: 48),
                            if (inCart > 0) PositionedDirectional(top: 6, end: 6, child: StatusBadge('× $inCart', color: Z.o2, solid: true)),
                          ]),
                          const SizedBox(height: 4),
                        ],
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            child: Text(app.lang == 'ur' && (p['name_ur'] as String? ?? '').isNotEmpty ? p['name_ur'] as String : p['name'] as String,
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.15)),
                          ),
                          if (inCart > 0 && _photos!.of(id) == null) StatusBadge('× $inCart', color: Z.o2, solid: true),
                        ]),
                        const Spacer(),
                        Text(app.core.products.describeQty(id, avail),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: avail > 0 ? Z.sub(context) : Z.red, fontSize: 11.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Row(children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(rs(p['retail_price']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Z.accent(context))),
                            ),
                          ),
                          const Chip3D(icon: Icons.add_rounded, size: 24, radius: 8, iconSize: 16),
                        ]),
                      ]),
                    );
                  },
                );
              }),
      ),
    ]);
  }

  Widget _totals(BuildContext context, InvoiceDraft d, int bal) {
    final taken = _cashTaken(d);
    final change = paisa(cash) - taken;
    final paid = taken + paisa(digital);
    Widget row(String k, int v, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(color: bold ? null : Z.sub(context), fontWeight: bold ? FontWeight.w700 : FontWeight.w500))),
            Text(rs(v), style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: bold ? 17 : 14, color: color)),
          ]),
        );
    final after = bal + d.total - paid;
    return ZCard(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        row('Subtotal', d.subtotal),
        if (d.discount > 0) row('Discount', -d.discount, color: Z.red),
        if (d.taxExclusive > 0) row('Tax', d.taxExclusive),
        const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider()),
        row(context.tr('total'), d.total, bold: true, color: Z.accent(context)),
        if (!widget.orderMode) ...[
          if (bal != 0) row('Previous balance', bal),
          if (bal != 0) row('Total due', bal + d.total, bold: true),
          row(context.tr('paid'), paid),
          if (change > 0) row('Change to give back', change, bold: true, color: Z.red),
          row('${context.tr('balance')} (after)', after, bold: true, color: after > 0 ? Z.o2 : null),
        ],
      ]),
    );
  }

  Widget _lineTile(AppState app, int i, InvoiceDraft? d) {
    final l = lines[i];
    final pid = l.product['id'] as String;
    final units = app.core.products.units(pid);
    final priced = d != null && i < d.lines.length ? d.lines[i] : null;
    final avail = availableBase(app, pid);
    final need = l.qty * (l.unit['factor'] as int);
    _photos ??= ProductPhotos(app.core);
    return ZCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ProductThumb(name: l.product['name'] as String, category: l.product['category'] as String?, photo: _photos!.of(pid), size: 58, radius: 16),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.product['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
              const SizedBox(height: 2),
              Text(
                [
                  if (priced != null) '${rs(priced.price)} / ${l.unit['name']}',
                  if (priced != null && priced.freeBaseQty > 0) 'Free: ${app.core.products.describeQty(pid, priced.freeBaseQty)}',
                ].join(' • '),
                style: TextStyle(color: Z.sub(context), fontSize: 12.5),
              ),
              Text('${context.tr('stock')}: ${app.core.products.describeQty(pid, avail)}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
            ]),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => lines.removeAt(i)),
            child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 20, color: Z.sub(context))),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          QtyStepper(
            qty: l.qty,
            onMinus: l.qty > 1 ? () => setState(() => l.qty--) : null,
            onPlus: () => setState(() => l.qty++),
            middle: SizedBox(
              width: 46,
              child: TextFormField(
                key: Key('qty_$i'),
                controller: l.qtyText,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontWeight: FontWeight.w800),
                decoration: const InputDecoration(
                    isDense: true, filled: false, contentPadding: EdgeInsets.symmetric(vertical: 6), border: InputBorder.none,
                    enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
                onChanged: (v) => setState(() => l.qty = int.tryParse(v) ?? l.qty),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: units.length < 2
                ? Text('${l.unit['name']}', style: TextStyle(color: Z.sub(context), fontWeight: FontWeight.w600))
                : DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isDense: true,
                      isExpanded: true,
                      value: l.unit['id'] as String,
                      borderRadius: BorderRadius.circular(14),
                      items: [for (final u in units) DropdownMenuItem(value: u['id'] as String, child: Text('${u['name']} (${u['factor']})', overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => setState(() => l.unit = units.firstWhere((u) => u['id'] == v)),
                    ),
                  ),
          ),
          const SizedBox(width: 6),
          if (priced != null) Text(rs(priced.net), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Z.accent(context))),
        ]),
        if (app.can(Perm.priceOverride))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              width: 160,
              child: TextFormField(
                decoration: InputDecoration(labelText: context.tr('rate'), prefixText: 'Rs ', isDense: true),
                initialValue: l.price == null ? '' : Money.format(l.price!).replaceAll('Rs ', ''),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) => setState(() => l.price = v.trim().isEmpty ? null : Money.parse(v)),
              ),
            ),
          ),
        if (!widget.orderMode && need > avail)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Not enough stock here (${app.core.products.describeQty(pid, avail)})',
                style: const TextStyle(color: Z.red, fontWeight: FontWeight.w600, fontSize: 12.5)),
          ),
      ]),
    );
  }
}

class _AddButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _AddButton({super.key, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: Z.softOf(context).withValues(alpha: .6),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Z.g1.withValues(alpha: .7), width: 1.5),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add_circle_rounded, color: Z.accent(context)),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: Z.accent(context), fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _SaveBar extends StatelessWidget {
  final int total;
  final int count;
  final String label;
  final String? hint;
  final VoidCallback? onSave;
  const _SaveBar({required this.total, required this.count, required this.label, this.hint, this.onSave});
  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Row(children: [
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${context.tr('total')} • $count ${context.tr('items')}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
            Text(rs(total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
          ]),
          const SizedBox(width: 14),
          Expanded(
            child: GradientButton(
              key: const Key('save_sale'),
              label: label,
              icon: Icons.check_circle_rounded,
              colors: Z.orange,
              onPressed: onSave,
              trailing: hint == null ? null : KeyHint(hint!, color: Colors.white),
            ),
          ),
        ]),
      );
}
