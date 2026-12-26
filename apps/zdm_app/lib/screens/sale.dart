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
  final rateText = TextEditingController();
  final rateFocus = FocusNode();
  _Line(this.product, this.unit, this._qty) {
    qtyText.text = '$_qty';
  }
  int get qty => _qty;
  /// While typing: an empty or wrong number leaves the old quantity.
  void typeQty(String v) => _qty = (int.tryParse(v.trim()) ?? 0) > 0 ? int.parse(v.trim()) : _qty;
  set qty(int v) {
    _qty = v;
    if (qtyText.text != '$v') qtyText.text = '$v';
  }
  void dispose() {
    qtyText.dispose();
    rateText.dispose();
    rateFocus.dispose();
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
    for (final l in lines) {
      l.dispose();
    }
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
      if (p == null || u == null || (p['active'] as int? ?? 1) != 1 || l.qty <= 0) continue;
      // A carton whose count was changed since comes back as pieces.
      final now = app.core.products.pickUnits(l.productId);
      now.any((x) => x['id'] == u['id'])
          ? lines.add(_Line(p, u, l.qty))
          : lines.add(_Line(p, now.first, l.qty * (u['factor'] as int)));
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
    final units = app.core.products.pickUnits(p['id'] as String);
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
    final units = app.core.products.pickUnits(p['id'] as String);
    var unit = units.where((u) => u['id'] == p['scan_unit_id']).firstOrNull ??
        units.reduce((a, b) => (b['factor'] as int) > (a['factor'] as int) ? b : a);
    final q = await showDialog<int>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) => ZDialog(
        title: Text(p['name'] as String),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (units.length > 1) ...[
            _unitButtons(units, unit, (u) => set(() => unit = u), 'ask_unit'),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const Key('sale_qty'),
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            decoration: InputDecoration(labelText: 'Quantity (${unit['name']})', helperText: 'Enter to add'),
            onSubmitted: (v) => Navigator.pop(c, int.tryParse(v.trim()) ?? 0),
          ),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, int.tryParse(ctl.text.trim()) ?? 0), child: const Text('Add')),
        ],
      )),
    );
    if (q != null && q > 0) _addProduct(app, {...p, 'scan_unit_id': unit['id']}, qty: q);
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
            invoiceDiscount: paisa(discount), notes: notes.text.trim().isEmpty ? null : notes.text.trim(), attachments: proof.attachments, lat: proof.lat, lng: proof.lng));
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
      _paying = false;
    });
  }

  Future<void> _afterSale(DbRow c, {String? invoiceId, required String invoiceNo, required int total, required int paid}) async {
    final app = AppScope.read(context);
    final balance = app.seesBalance ? customerBalance(app, c['id'] as String) : null;
    final snapshot = [for (final l in lines) _Line(l.product, l.unit, l.qty)..price = l.price];
    _reset();
    if (!mounted) return;
    final text = '${app.businessName} bill $invoiceNo\n'
        '${balance == null ? 'This bill: ${rs(total)}\nPaid (cash): ${rs(paid)}' : 'Previous balance: ${rs(balance - total + paid)}\nThis bill: ${rs(total)}\n'
            'Total due: ${rs(balance + paid)}\nPaid (cash): ${rs(paid)}\nBalance: ${rs(balance)}'}';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (s) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.check_circle, color: Colors.green),
            title: Text('${context.tr('sale_saved')}: $invoiceNo'),
            subtitle: Text('${context.tr('total')} ${rs(total)} • ${context.tr('paid')} ${rs(paid)}${balance == null ? '' : ' • ${context.tr('balance')} ${rs(balance)}'}'),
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
            key: const Key('wa_receipt'),
            leading: const Icon(Icons.receipt_long),
            title: Text(context.tr('wa_receipt')),
            onTap: () {
              Navigator.pop(s);
              sendDocOnWhatsApp(context,
                  phone: c['whatsapp'] as String? ?? c['mobile'] as String?,
                  build: (l) => invoiceId != null
                      ? app.core.printing.invoice(app.actor!, invoiceId, lang: l)
                      : _phoneInvoice(app, l, c, invoiceNo, snapshot, total, paid, balance),
                  fileName: invoiceNo);
            },
          ),
          ListTile(
            key: const Key('wa_text'),
            leading: const Icon(Icons.chat_outlined),
            title: Text(context.tr('wa_text')),
            onTap: () {
              Navigator.pop(s);
              openWhatsApp(context, c['whatsapp'] as String? ?? c['mobile'] as String?,
                  text);
            },
          ),
          ListTile(
            key: const Key('sms_text'),
            leading: const Icon(Icons.sms_outlined),
            title: Text(context.tr('sms_text')),
            onTap: () {
              Navigator.pop(s);
              sendSms(context, c['mobile'] as String? ?? c['whatsapp'] as String?, text);
            },
          ),
        ]),
      ),
    );
  }

  /// A phone has no posted invoice yet (the office posts it at sync), so its
  /// bill is built from what was just sold.
  PrintDoc _phoneInvoice(AppState app, String lang, DbRow c, String no, List<_Line> ls, int total, int paid, int? balance) {
    final lines = app.core.sales.price(app.actor!, customerId: c['id'] as String, lines: [for (final l in ls) l.input]).lines;
    final subtotal = lines.fold<int>(0, (a, pl) => a + pl.net);
    return app.core.printing.phoneInvoice(
      no: no, customer: c['name'] as String, lang: lang,
      lines: [
        for (final pl in lines)
          PrintLine(pl.product['name'] as String, '${pl.input.qty} ${pl.unit['name']}', Money.format(pl.price, symbol: false), Money.format(pl.net, symbol: false)),
      ],
      subtotal: subtotal, discount: subtotal - total, total: total, paid: paid, balance: balance,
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
    _lastDraft = d;
    _containerTypes = !widget.orderMode && app.moduleOn('containers') ? app.core.containers.types() : const <DbRow>[];
    for (final t in _containerTypes) {
      empties.putIfAbsent(t['id'] as String, TextEditingController.new);
    }
    _sees = app.seesBalance;
    _packs = app.core.products.cartonProducts();
    _last = {
      if (customer != null)
        for (final r in app.isFieldDevice
            ? app.device.lastRates(customer!['id'] as String)
            : app.core.sales.lastRates([customer!['id'] as String]))
          r['product_id'] as String: r,
    };
    _bal = customer == null || !_sees ? 0 : customerBalance(app, customer!['id'] as String);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncRates());
    // One screen, nothing to scroll for (his ask, 1.4.18). PC: products left,
    // cart and payment right. Phone: products first, then the payment page.
    final pc = MediaQuery.sizeOf(context).width >= 900 && !app.isFieldDevice;
    final paying = !pc && _paying;
    final title = widget.orderMode ? context.tr('book_order') : context.tr(paying ? 'payment_page' : 'new_sale');
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.f10): () => saving ? null : save()},
      child: PopScope(
        canPop: !paying,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _paying = false);
        },
        child: PageFrame(
          title: title,
          onBack: paying ? () => setState(() => _paying = false) : null,
          actions: [
            if (!widget.orderMode && !app.isFieldDevice && !paying && app.can(Perm.salesReturn))
              TextButton.icon(
                key: const Key('sale_return'),
                icon: const Icon(Icons.assignment_return_rounded, size: 19),
                label: Text(context.tr('return_sale')),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const SalesReturnScreen())));
                  if (mounted) setState(() {});
                },
              ),
            if (lines.isNotEmpty && !paying)
              IconButton(tooltip: 'Clear', icon: const Icon(Icons.remove_shopping_cart_outlined), onPressed: () => setState(lines.clear)),
          ],
          body: pc ? _pcBody(app, d) : (paying ? _phonePay(app, d) : _phoneProducts(app, d)),
        ),
      ),
    );
  }

  bool _paying = false;
  List<DbRow> _containerTypes = const [];

  /// Shows the price-list rate in each rate box until another one is typed.
  void _syncRates() {
    final d = _lastDraft;
    if (!mounted || d == null) return;
    for (var i = 0; i < lines.length && i < d.lines.length; i++) {
      final l = lines[i];
      if (l.price != null || l.rateFocus.hasFocus) continue;
      final t = Money.format(d.lines[i].price, symbol: false);
      if (l.rateText.text != t) l.rateText.text = t;
    }
  }

  /// A height that grows with the text size chosen in Settings.
  double _big(double h) => h * MediaQuery.textScalerOf(context).scale(10) / 10;

  // ---------- PC ----------
  Widget _pcBody(AppState app, InvoiceDraft? d) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: _big(66), child: _customerCard(app, _bal)),
              const SizedBox(height: 10),
              Expanded(
                child: ZCard(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Text(context.tr('products'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(width: 10),
                      Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: _sourcePicker(app))),
                      IconButton(key: const Key('add_line'), tooltip: 'All products', onPressed: addLine, icon: const Icon(Icons.list_alt_rounded, size: 20)),
                    ]),
                    Expanded(child: _catalog(app)),
                  ]),
                ),
              ),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: _big(66), child: _productSearch(app)),
              const SizedBox(height: 10),
              Expanded(
                child: ZCard(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: LayoutBuilder(
                    builder: (context, c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${context.tr('cart')} (${lines.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Expanded(
                        child: lines.isEmpty
                            ? Center(
                                child: Text('Tap a product, or type its name or item code above and press Enter',
                                    textAlign: TextAlign.center, style: TextStyle(color: Z.sub(context))))
                            : ListView(children: [for (var i = 0; i < lines.length; i++) _cartRow(app, i, d)]),
                      ),
                      const Divider(height: 14),
                      // On a very low window the payment part scrolls by itself.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: (c.maxHeight - 160).clamp(90, 600)),
                        child: SingleChildScrollView(child: _pcPay(app, d)),
                      ),
                      const SizedBox(height: 10),
                      _saveButton(d, amount: true, hint: 'F10'),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      );

  Widget _pcPay(AppState app, InvoiceDraft? d) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!widget.orderMode) ...[
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _cashField()),
            const SizedBox(width: 8),
            Expanded(child: _digitalField(app)),
            if (app.can(Perm.salesDiscount)) ...[const SizedBox(width: 8), Expanded(child: _discountField(app))],
          ]),
          if (_containerTypes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (final t in _containerTypes)
                Expanded(child: Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: _emptiesField(t))),
            ]),
          ],
        ],
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ..._cashPills(d),
          ZPill(widget.orderMode ? context.tr('notes') : 'Notes / Photo', key: const Key('sale_more'), selected: _hasMore, onTap: _more),
        ]),
        if (d != null) ...[const SizedBox(height: 8), _totalStrip(d)],
      ]);

  /// Total, previous balance, paid and balance after, side by side.
  Widget _totalStrip(InvoiceDraft d) {
    final cells = _figures(d);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Z.bgOf(context), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        for (final f in cells)
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(rs(f.$2), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: f.$3)),
              ),
            ]),
          ),
      ]),
    );
  }

  /// One cart line on one row: name, quantity, rate, amount.
  Widget _cartRow(AppState app, int i, InvoiceDraft? d) {
    final l = lines[i];
    final pid = l.product['id'] as String;
    final units = app.core.products.pickUnits(pid, keep: l.unit['id'] as String);
    final priced = d != null && i < d.lines.length ? d.lines[i] : null;
    final short = _shortText(app, l);
    final name = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(_name(app, l.product), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.15)),
      if (units.length > 1)
        Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: _unitButtons(units, l.unit, (u) => setState(() => _setUnit(l, u)), 'unit_$i'))
      else
        Text('${l.unit['name']}', style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
      ?_lastRate(pid),
      if (priced != null && priced.freeBaseQty > 0)
        Text('Free: ${app.core.products.describeQty(pid, priced.freeBaseQty)}', style: TextStyle(color: Z.accent(context), fontSize: 11.5, fontWeight: FontWeight.w600)),
      if (short != null) Text(short, style: const TextStyle(color: Z.red, fontWeight: FontWeight.w600, fontSize: 11.5)),
    ]);
    final tools = <Widget>[
      _stepper(i, removeAtOne: false),
      const SizedBox(width: 6),
      SizedBox(
        width: 74,
        child: app.can(Perm.priceOverride)
            ? TextField(
                key: Key('rate_$i'),
                controller: l.rateText,
                focusNode: l.rateFocus,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 9)),
                onTap: () => l.rateText.selection = TextSelection(baseOffset: 0, extentOffset: l.rateText.text.length),
                onChanged: (v) => setState(() => l.price = v.trim().isEmpty ? null : Money.parse(v)),
              )
            : Text(priced == null ? '' : Money.format(priced.price, symbol: false), textAlign: TextAlign.center),
      ),
      SizedBox(
        width: 78,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: Text(priced == null ? '' : Money.format(priced.net, symbol: false),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Z.accent(context))),
        ),
      ),
      IconButton(
        key: Key('del_$i'),
        tooltip: 'Remove',
        visualDensity: VisualDensity.compact,
        icon: Icon(Icons.close_rounded, size: 18, color: Z.sub(context)),
        onPressed: () => setState(() => lines.removeAt(i)),
      ),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Z.lineOf(context)))),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 440
            ? Row(children: [Expanded(child: name), ...tools])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                name,
                const SizedBox(height: 4),
                SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: Row(children: tools)),
              ]),
      ),
    );
  }

  // ---------- phone ----------
  Widget _phoneProducts(AppState app, InvoiceDraft? d) {
    _photos ??= ProductPhotos(app.core);
    final rows = _q.trim().isEmpty ? app.core.products.all(activeOnly: true) : app.core.products.search(_q.trim(), limit: 300);
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 0), child: _customerCard(app, _bal)),
      if (!app.isFieldDevice) Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 0), child: _sourcePicker(app)),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: TextField(
          key: const Key('sale_search'),
          controller: _search,
          focusNode: _prodFocus,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Product name or code',
            suffixIcon: _q.isEmpty
                ? IconButton(
                    key: const Key('add_line'), tooltip: 'Scan or pick', icon: const Icon(Icons.qr_code_scanner_rounded, size: 20), onPressed: addLine)
                : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => setState(() => _q = _search.text = '')),
          ),
          onChanged: (v) => setState(() => _q = v),
          onSubmitted: (v) {
            final hit = _exact(app, v.trim());
            if (hit == null) return;
            setState(() => _q = _search.text = '');
            _askQty(app, hit);
          },
        ),
      ),
      Expanded(
        child: rows.isEmpty
            ? EmptyState(context.tr('no_data'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: rows.length,
                itemBuilder: (context, n) => _phoneRow(app, rows[n], d),
              ),
      ),
      _bar(Row(children: [
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${lines.length} ${context.tr('items')}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(rs(d?.total ?? 0), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
          ]),
        ),
        const SizedBox(width: 12),
        FilledButton.icon(
          key: const Key('sale_next'),
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13)),
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_forward_rounded, size: 19),
          label: Text(context.tr(widget.orderMode ? 'next' : 'payment_page')),
          onPressed: () {
            if (customer == null || lines.isEmpty) {
              toast(context, 'Choose a customer and add at least one product', error: true);
              return;
            }
            FocusScope.of(context).unfocus();
            setState(() => _paying = true);
          },
        ),
      ])),
    ]);
  }

  Widget _phoneRow(AppState app, DbRow p, InvoiceDraft? d) {
    final id = p['id'] as String;
    final at = lines.lastIndexWhere((l) => l.product['id'] == id);
    final priced = d != null && at >= 0 && at < d.lines.length ? d.lines[at] : null;
    final avail = availableBase(app, id);
    final short = at < 0 ? null : _shortText(app, lines[at]);
    final photo = _photos!.of(id);
    final packs = _packs.contains(id) ? app.core.products.pickUnits(id).reversed.toList() : const <DbRow>[];
    return ZCard(
      key: Key('cat_${p['sku']}'),
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      borderColor: at >= 0 ? Z.g1 : null,
      onTap: () => at >= 0 ? _editLine(app, lines[at]) : _askQty(app, p),
      child: Column(children: [
      Row(children: [
        if (photo != null) ...[ProductThumb(name: p['name'] as String, photo: photo, size: 40, radius: 8), const SizedBox(width: 8)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_name(app, p), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, height: 1.15)),
            const SizedBox(height: 2),
            Text(
                packs.isNotEmpty
                    ? '${context.tr('stock')}: ${app.core.products.describeQty(id, avail)}'
                    : priced == null
                    ? '${rs(p['retail_price'])} • ${app.core.products.describeQty(id, avail)}'
                    : '${rs(priced.price)} / ${priced.unit['name']} • ${app.core.products.describeQty(id, avail)}',
                style: TextStyle(color: avail > 0 ? Z.sub(context) : Z.red, fontSize: 12)),
            ?_lastRate(id),
            if (short != null) Text(short, style: const TextStyle(color: Z.red, fontWeight: FontWeight.w600, fontSize: 12)),
          ]),
        ),
        const SizedBox(width: 8),
        if (packs.isEmpty) at >= 0 ? _stepper(at, removeAtOne: true) : _addButton('add_${p['sku']}', () => _addProduct(app, p)),
      ]),
      for (final u in packs) _packRow(app, p, u, d),
      ]),
    );
  }

  Widget _addButton(String key, VoidCallback onTap) => InkWell(
        key: Key(key),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(color: Z.softOf(context), borderRadius: BorderRadius.circular(10)),
          child: Text('+ Add', style: TextStyle(color: Z.accent(context), fontWeight: FontWeight.w700)),
        ),
      );

  /// Carton and Piece each on their own row, so both can go in one bill.
  Widget _packRow(AppState app, DbRow p, DbRow u, InvoiceDraft? d) {
    final id = p['id'] as String;
    final at = lines.lastIndexWhere((l) => l.product['id'] == id && l.unit['id'] == u['id']);
    final price = d != null && at >= 0 && at < d.lines.length
        ? d.lines[at].price
        : app.core.products.priceFor(id, u['id'] as String, customerId: customer?['id'] as String?);
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Row(children: [
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: _unitText(u), style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: '  ${rs(price)}', style: TextStyle(color: Z.sub(context))),
          ]), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
        ),
        at >= 0
            ? _stepper(at, removeAtOne: true)
            : _addButton('add_${p['sku']}_${u['name']}', () => _addProduct(app, {...p, 'scan_unit_id': u['id']})),
      ]),
    );
  }

  Set<String> _packs = const {};

  static String _unitText(DbRow u) => '${u['name']}${u['factor'] == 1 ? '' : ' (${u['factor']})'}';

  /// Another unit has its own rate, so a typed one is dropped.
  void _setUnit(_Line l, DbRow u) {
    if (u['id'] == l.unit['id']) return;
    l.unit = u;
    l.price = null;
  }

  /// Carton / Piece buttons.
  Widget _unitButtons(List<DbRow> units, DbRow now, ValueChanged<DbRow> onPick, String key) => Wrap(spacing: 5, runSpacing: 4, children: [
        for (final u in units.reversed)
          InkWell(
            key: Key('${key}_${u['name']}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => onPick(u),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: u['id'] == now['id'] ? Z.g1 : null,
                border: Border.all(color: u['id'] == now['id'] ? Z.g1 : Z.lineOf(context)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(_unitText(u),
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: u['id'] == now['id'] ? Colors.white : Z.sub(context))),
            ),
          ),
      ]);

  Widget _phonePay(AppState app, InvoiceDraft? d) => Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ZCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(children: [
                  for (var i = 0; i < lines.length; i++) _payRow(app, i, d),
                ]),
              ),
              if (!widget.orderMode) ...[
                const SizedBox(height: 10),
                _cashField(),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: _cashPills(d)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _digitalField(app)),
                  if (app.can(Perm.salesDiscount)) ...[const SizedBox(width: 8), Expanded(child: _discountField(app))],
                ]),
                for (final t in _containerTypes) ...[const SizedBox(height: 8), _emptiesField(t)],
              ],
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ZPill(widget.orderMode ? context.tr('notes') : 'Notes / Signature / Photo',
                    key: const Key('sale_more'), selected: _hasMore, onTap: _more),
              ),
              const SizedBox(height: 10),
              if (d != null)
                ZCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Column(children: [
                    for (final f in _figures(d))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Expanded(child: Text(f.$1, style: TextStyle(fontWeight: FontWeight.w700, color: f.$3))),
                          Text(rs(f.$2), style: TextStyle(fontWeight: FontWeight.w800, color: f.$3)),
                        ]),
                      ),
                  ]),
                ),
            ]),
          ),
        ),
        _bar(_saveButton(d)),
      ]);

  /// Item on the payment page; a tap changes quantity, unit or rate.
  Widget _payRow(AppState app, int i, InvoiceDraft? d) {
    final l = lines[i];
    final priced = d != null && i < d.lines.length ? d.lines[i] : null;
    return InkWell(
      key: Key('pay_line_$i'),
      onTap: () => _editLine(app, l),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(border: i == lines.length - 1 ? null : Border(bottom: BorderSide(color: Z.lineOf(context)))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name(app, l.product), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              Text([
                '${l.unit['name']}',
                if (priced != null && priced.freeBaseQty > 0) 'Free: ${app.core.products.describeQty(l.product['id'] as String, priced.freeBaseQty)}',
              ].join(' • '), style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
              ?_lastRate(l.product['id'] as String),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(border: Border.all(color: Z.lineOf(context)), borderRadius: BorderRadius.circular(8)),
            child: Text('${l.qty} × ${priced == null ? '-' : Money.format(priced.price, symbol: false)}'),
          ),
          const SizedBox(width: 10),
          Text(priced == null ? '' : Money.format(priced.net, symbol: false), style: TextStyle(fontWeight: FontWeight.w800, color: Z.accent(context))),
        ]),
      ),
    );
  }

  /// White bar that stays at the bottom of the phone page.
  Widget _bar(Widget child) => Container(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        decoration: BoxDecoration(color: Z.card(context), border: Border(top: BorderSide(color: Z.lineOf(context)))),
        child: SafeArea(top: false, child: child),
      );

  /// Quantity, unit and rate of one item, or take it out.
  Future<void> _editLine(AppState app, _Line l) async {
    final units = app.core.products.pickUnits(l.product['id'] as String, keep: l.unit['id'] as String);
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void change(VoidCallback f) {
          setState(f);
          set(() {});
        }

        return ZDialog(
          title: Text(_name(app, l.product)),
          content: SizedBox(
            width: 320,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                key: const Key('line_qty'),
                controller: l.qtyText,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Quantity (${l.unit['name']})'),
                onChanged: (v) => change(() => l.typeQty(v)),
              ),
              if (units.length > 1) ...[
                const SizedBox(height: 10),
                _unitButtons(units, l.unit, (u) => change(() => _setUnit(l, u)), 'line_unit'),
              ],
              if (_lastRate(l.product['id'] as String) case final last?) ...[const SizedBox(height: 10), last],
              if (app.can(Perm.priceOverride)) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('line_rate'),
                  controller: l.rateText,
                  focusNode: l.rateFocus,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: context.tr('rate'), prefixText: 'Rs '),
                  onChanged: (v) => change(() => l.price = v.trim().isEmpty ? null : Money.parse(v)),
                ),
              ],
            ]),
          ),
          actions: [
            TextButton(
              key: const Key('line_remove'),
              onPressed: () {
                Navigator.pop(c);
                setState(() => lines.remove(l));
              },
              child: const Text('Remove', style: TextStyle(color: Z.red)),
            ),
            FilledButton(key: const Key('line_done'), onPressed: () => Navigator.pop(c), child: const Text('Done')),
          ],
        );
      }),
    );
    if (mounted && lines.isEmpty) setState(() => _paying = false);
  }

  // ---------- shared parts ----------
  String _name(AppState app, DbRow p) => app.lang == 'ur' && (p['name_ur'] as String? ?? '').isNotEmpty ? p['name_ur'] as String : p['name'] as String;

  String? _shortText(AppState app, _Line l) {
    if (widget.orderMode) return null;
    final pid = l.product['id'] as String;
    final avail = availableBase(app, pid);
    // Cartons and loose pieces of the same product come out of one stock.
    final want = lines.where((x) => x.product['id'] == pid).fold<int>(0, (a, x) => a + x.qty * (x.unit['factor'] as int));
    if (want <= avail) return null;
    final loose = (l.unit['factor'] as int) > 1 ? app.core.products.noFullCarton(pid, avail) : null;
    return loose ?? 'Not enough stock here (${app.core.products.describeQty(pid, avail)})';
  }

  Widget _stepper(int i, {required bool removeAtOne}) {
    final l = lines[i];
    return QtyStepper(
      qty: l.qty,
      onMinus: l.qty > 1 ? () => setState(() => l.qty--) : (removeAtOne ? () => setState(() => lines.removeAt(i)) : null),
      onPlus: () => setState(() => l.qty++),
      middle: SizedBox(
        width: 40,
        child: TextField(
          key: Key('qty_$i'),
          controller: l.qtyText,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
          decoration: const InputDecoration(
              isDense: true, filled: false, contentPadding: EdgeInsets.symmetric(vertical: 6), border: InputBorder.none,
              enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
          onTap: () => l.qtyText.selection = TextSelection(baseOffset: 0, extentOffset: l.qtyText.text.length),
          onChanged: (v) => setState(() => l.typeQty(v)),
        ),
      ),
    );
  }

  Widget _saveButton(InvoiceDraft? d, {bool amount = false, String? hint}) => GradientButton(
        key: const Key('save_sale'),
        label: '${widget.orderMode ? context.tr('book_order') : context.tr('save_sale')}${amount && d != null ? '   ${rs(d.total)}' : ''}',
        icon: Icons.check_circle_rounded,
        colors: Z.orange,
        height: 48,
        onPressed: saving ? null : save,
        trailing: hint == null ? null : KeyHint(hint, color: Colors.white),
      );

  Widget _cashField() => MoneyField(key: const Key('sale_cash'), controller: cash, label: context.tr('cash'), onChanged: (_) => setState(() {}));

  /// JazzCash, EasyPaisa, bank or cheque: the arrow in the box changes it.
  Widget _digitalField(AppState app) => TextFormField(
        key: const Key('sale_digital'),
        controller: digital,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: PrintLabels.of(digitalMethod, app.lang),
          prefixText: 'Rs ',
          suffixIcon: PopupMenuButton<String>(
            key: const Key('sale_method'),
            tooltip: 'JazzCash, EasyPaisa, bank, cheque',
            icon: const Icon(Icons.arrow_drop_down_rounded),
            onSelected: (m) => setState(() => digitalMethod = m),
            itemBuilder: (_) => [
              for (final m in ['jazzcash', 'easypaisa', 'bank', 'cheque']) PopupMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang))),
            ],
          ),
        ),
        onChanged: (_) => setState(() {}),
      );

  Widget _discountField(AppState app) =>
      MoneyField(key: const Key('sale_discount'), controller: discount, label: 'Discount', onChanged: (_) => setState(() {}));

  Widget _emptiesField(DbRow t) => IntField(controller: empties[t['id']]!, label: '${context.tr('empties_back')}: ${t['name']}');

  List<Widget> _cashPills(InvoiceDraft? d) => [
        if (d != null && !widget.orderMode) ...[
          ZPill('Full cash', onTap: () => setState(() => cash.text = Money.format(d.total - paisa(digital), symbol: false))),
          if (_bal > 0)
            ZPill('Bill + old balance',
                key: const Key('full_payment'), onTap: () => setState(() => cash.text = Money.format(_owed(d) - paisa(digital), symbol: false))),
        ],
      ];

  bool get _hasMore => notes.text.trim().isNotEmpty || !proof.isEmpty;

  /// Notes, and for a sale the signature, photo and location.
  Future<void> _more() async {
    await showDialog<void>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(context.tr('notes')),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              key: const Key('sale_notes'),
              controller: notes,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(labelText: context.tr('notes'), prefixIcon: const Icon(Icons.sticky_note_2_outlined)),
            ),
            if (!widget.orderMode) ...[const SizedBox(height: 12), ProofSection(proof: proof)],
          ]),
        ),
        actions: [FilledButton(key: const Key('sale_more_done'), onPressed: () => Navigator.pop(c), child: const Text('Done'))],
      ),
    );
    if (mounted) setState(() {});
  }

  /// What the bill comes to: label, amount, colour.
  List<(String, int, Color?)> _figures(InvoiceDraft d) {
    final taken = _cashTaken(d);
    final change = paisa(cash) - taken;
    final paid = taken + paisa(digital);
    final after = _bal + d.total - paid;
    return [
      if (d.discount > 0) ('Discount', -d.discount, Z.red),
      if (d.taxExclusive > 0) ('Tax', d.taxExclusive, null),
      (context.tr('total'), d.total, null),
      if (!widget.orderMode) ...[
        if (_bal != 0) ('Previous balance', _bal, null),
        (context.tr('paid'), paid, null),
        if (change > 0) ('Change to give back', change, Z.red),
        if (_sees) ('${context.tr('balance')} (after)', after, after > 0 ? Z.o2 : null),
        // The old balance is not shown to this user, so nothing is cut off here.
        if (!_sees && paid > d.total) ('Extra, goes to khata', paid - d.total, null),
      ],
    ];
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
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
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
                          trailing: app.seesBalance ? Text(rs(app.core.ledger.customerBalance(r['id'] as String))) : null,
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
              if (_sees) TextSpan(text: '${context.tr('balance')}: ', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              if (_sees) TextSpan(text: rs(bal), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: bal > 0 ? Z.o2 : Z.accent(context))),
              if (!_sees) TextSpan(text: '${c['code']}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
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


  /// Which warehouse or vehicle the goods leave; hidden when there is only one.
  Widget _sourcePicker(AppState app) {
    final ws = app.core.stock.warehouses(), vs = app.moduleOn('vehicles') ? app.core.vehicles.all() : const <DbRow>[];
    if (widget.orderMode || ws.length + vs.length < 2) return const SizedBox.shrink();
    final value = source == 'van' && vehicleId != null ? 'v:$vehicleId' : (warehouseId == null ? null : 'w:$warehouseId');
    return _drop(value, context.tr('warehouse'), [
      for (final w in ws) DropdownMenuItem(value: 'w:${w['id']}', child: Text(w['name'] as String, overflow: TextOverflow.ellipsis)),
      for (final v in vs) DropdownMenuItem(value: 'v:${v['id']}', child: Text('${context.tr('vehicle')} ${v['number']}', overflow: TextOverflow.ellipsis)),
    ], (v) => setState(() {
          source = v!.startsWith('v:') ? 'van' : 'counter';
          if (source == 'van') {
            vehicleId = v.substring(2);
          } else {
            warehouseId = v.substring(2);
          }
        }));
  }

  Widget _drop(String? value, String hint, List<DropdownMenuItem<String>> items, ValueChanged<String?> on) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: Z.card(context), borderRadius: BorderRadius.circular(10), border: Border.all(color: Z.lineOf(context), width: 1.5)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(key: const Key('sale_source'), isDense: true, value: value, hint: Text(hint), items: items, onChanged: on, borderRadius: BorderRadius.circular(14)),
        ),
      );

  InvoiceDraft? _lastDraft;
  int _bal = 0;
  bool _sees = true;
  Map<String, DbRow> _last = const {};

  /// The rate this customer last got for an item (his ask, 1.4.19).
  Widget? _lastRate(String productId) {
    final r = _last[productId];
    if (r == null) return null;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final d = DateTime.parse(r['date'] as String);
    return Text('Last rate: ${Money.format(r['price'] as int, symbol: false)} / ${r['unit_name']} (${d.day} ${months[d.month - 1]})',
        key: Key('last_rate_$productId'), style: TextStyle(color: Z.accent(context), fontSize: 11.5, fontWeight: FontWeight.w600));
  }

  /// What the customer owes now: this bill plus the old balance.
  int _owed(InvoiceDraft d) => d.total + _bal;

  int _cashTaken(InvoiceDraft d) {
    if (!_sees) return paisa(cash);
    final maxCash = _owed(d) - paisa(digital);
    final c = paisa(cash);
    return maxCash <= 0 ? (c < d.total - paisa(digital) ? c : 0) : (c > maxCash ? maxCash : c);
  }

  /// The product of a scanned barcode or an exact item code.
  DbRow? _exact(AppState app, String code) => code.isEmpty
      ? null
      : productScan(app.core)(code) ??
          app.core.products.search(code, limit: 50).where((p) => '${p['sku']}'.toLowerCase() == code.toLowerCase()).firstOrNull;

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
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
            onSubmitted: (v) {
              final code = v.trim();
              if (code.isEmpty) return;
              final hit = _exact(app, code);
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

  /// Product boxes on the PC; pictures only when switched on in Settings.
  Widget _catalog(AppState app) {
    _photos ??= ProductPhotos(app.core);
    final photos = app.db.setting('sale_tiles') == '1';
    final all = app.core.products.all(activeOnly: true);
    final cats = {for (final p in all) if ((p['category'] as String? ?? '').isNotEmpty) p['category'] as String}.toList()..sort();
    final rows = _cat == null ? all : all.where((p) => p['category'] == _cat).toList();
    return Column(children: [
      if (cats.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: FitPills(rows: MediaQuery.sizeOf(context).height < 660 ? 1 : 2, [
            PillItem(context.tr('all'), pinned: true, selected: _cat == null, onTap: () => setState(() => _cat = null)),
            for (final c in cats) PillItem(c, selected: _cat == c, onTap: () => setState(() => _cat = c)),
          ]),
        ),
      Expanded(
        child: rows.isEmpty
            ? EmptyState(context.tr('no_data'))
            : LayoutBuilder(builder: (context, c) {
                final cols = (c.maxWidth / 145).floor().clamp(2, 8);
                final anyPack = rows.any((p) => _packs.contains(p['id']));
                final anyPhoto = photos && rows.any((p) => _photos!.of(p['id'] as String) != null);
                return GridView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: _big((anyPhoto ? 166 : 116) + (anyPack ? 30 : 0))),
                  itemCount: rows.length,
                  itemBuilder: (c, i) {
                    final p = rows[i];
                    final id = p['id'] as String;
                    final avail = availableBase(app, id);
                    final inCart = lines.where((l) => l.product['id'] == id)
                        .fold<int>(0, (a, l) => a + l.qty * (_packs.contains(id) ? l.unit['factor'] as int : 1));
                    final photo = anyPhoto ? _photos!.of(id) : null;
                    return ZCard(
                      key: Key('cat_${p['sku']}'),
                      padding: const EdgeInsets.all(9),
                      borderColor: inCart > 0 ? Z.g1 : null,
                      onTap: () => _addProduct(app, p),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (photo != null) ...[
                          ProductThumb(name: p['name'] as String, category: p['category'] as String?, photo: photo, size: double.infinity, height: 46),
                          const SizedBox(height: 4),
                        ],
                        Text(_name(app, p),
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.15)),
                        const SizedBox(height: 2),
                        Row(children: [
                          Expanded(
                            child: Text(app.core.products.describeQty(id, avail),
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: avail > 0 ? Z.sub(context) : Z.red, fontSize: 11.5, fontWeight: FontWeight.w600)),
                          ),
                          if (inCart > 0 && !_packs.contains(id)) StatusBadge('× $inCart', color: Z.o2, solid: true),
                        ]),
                        const Spacer(),
                        Row(children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(rs(p['retail_price']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: Z.accent(context))),
                            ),
                          ),
                          // Cartons and pieces have their own + buttons below.
                          if (_packs.contains(id))
                            inCart > 0 ? StatusBadge(app.core.products.describeQty(id, inCart), color: Z.o2, solid: true) : const SizedBox()
                          else Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(color: Z.softOf(context), borderRadius: BorderRadius.circular(8)),
                            child: Icon(Icons.add_rounded, size: 17, color: Z.accent(context)),
                          ),
                        ]),
                        if (_packs.contains(id)) ...[
                          const SizedBox(height: 5),
                          Row(children: [
                            for (final u in app.core.products.pickUnits(id).reversed)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 2),
                                  child: InkWell(
                                    key: Key('cat_${p['sku']}_${u['name']}'),
                                    borderRadius: BorderRadius.circular(7),
                                    onTap: () => _addProduct(app, {...p, 'scan_unit_id': u['id']}),
                                    child: Container(
                                      height: 25,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(horizontal: 3),
                                      decoration: BoxDecoration(color: Z.softOf(context), borderRadius: BorderRadius.circular(7)),
                                      child: FittedBox(fit: BoxFit.scaleDown,
                                          child: Text('+ ${u['name']}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Z.accent(context)))),
                                    ),
                                  ),
                                ),
                              ),
                          ]),
                        ],
                      ]),
                    );
                  },
                );
              }),
      ),
    ]);
  }
}
