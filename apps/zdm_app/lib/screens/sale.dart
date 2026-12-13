import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/proof.dart';
import '../ui/widgets.dart';
import 'customers.dart' show customerBalance;

class _Line {
  final DbRow product;
  DbRow unit;
  int qty;
  int? price; // null = price list
  _Line(this.product, this.unit, this.qty);
  SaleLineInput get input => SaleLineInput(productId: product['id'] as String, unitId: unit['id'] as String, qty: qty, price: price);
}

/// Sale (van, counter) or order booking. On a paired phone every save goes
/// into the sync outbox and is posted by the office at the next sync.
class SaleScreen extends StatefulWidget {
  final String? customerId;
  final bool orderMode;
  const SaleScreen({super.key, this.customerId, this.orderMode = false});
  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  @override
  void dispose() {
    proof.dispose();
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
    final units = app.core.products.units(p['id'] as String);
    // A scanned barcode picks its own unit; otherwise default to the largest
    // unit (e.g. carton) since distributors sell by carton.
    final unit = units.where((u) => u['id'] == p['scan_unit_id']).firstOrNull ??
        units.reduce((a, b) => (b['factor'] as int) > (a['factor'] as int) ? b : a);
    setState(() => lines.add(_Line(p, unit, 1)));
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
    final payments = [
      if (paisa(cash) > 0) PaymentInput('cash', paisa(cash)),
      if (paisa(digital) > 0) PaymentInput(digitalMethod, paisa(digital)),
    ];
    final emp = {for (final e in empties.entries) if (intOf(e.value) > 0) e.key: intOf(e.value)};
    setState(() => saving = true);
    try {
      if (widget.orderMode) {
        final r = guarded(context, () => app.isFieldDevice
            ? app.device.bookOrder(app.actor!, customerId: cid, lines: ls, notes: notes.text.trim().isEmpty ? null : notes.text.trim())
            : app.core.orders.create(app.actor!, customerId: cid, lines: ls, notes: notes.text.trim().isEmpty ? null : notes.text.trim()));
        if (r != null && mounted) {
          toast(context, app.isFieldDevice ? 'Order booked. It goes to the office at the next sync.' : 'Order saved');
          _reset();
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
        final id = guarded(context, () => app.core.sales.createInvoice(app.actor!,
            customerId: cid, kind: source, locationId: locationId, vehicleId: source == 'van' ? vehicleId : null,
            lines: ls, invoiceDiscount: paisa(discount), payments: payments, emptiesCollected: emp,
            notes: notes.text.trim().isEmpty ? null : notes.text.trim()));
        if (id == null) return;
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
              openWhatsApp(context, c['whatsapp'] as String? ?? c['mobile'] as String?,
                  WhatsApp.render('invoice', app.lang, {
                    'customer': c['name'], 'invoice_no': invoiceNo, 'date': app.core.ctx.today(), 'amount': total,
                    'paid': paid, 'balance': balance, 'business': app.db.setting('business_name') ?? '',
                  }));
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
        PrintKV(t('paid'), Money.format(paid)),
        PrintKV(t('balance'), Money.format(balance), strong: true),
      ],
      footer: [
        'Provisional: the office posts this invoice at the next sync.',
        if ((company['invoice_footer'] ?? '').isNotEmpty) company['invoice_footer']!,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final d = draft(app);
    final containerTypes = !widget.orderMode && app.moduleOn('containers') ? app.core.containers.types() : const <DbRow>[];
    for (final t in containerTypes) {
      empties.putIfAbsent(t['id'] as String, TextEditingController.new);
    }
    final bal = customer == null ? 0 : customerBalance(app, customer!['id'] as String);
    final title = widget.orderMode ? context.tr('book_order') : context.tr('new_sale');
    return PageFrame(
      title: title,
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            key: const Key('sale_customer'),
            leading: const Icon(Icons.person),
            title: Text(customer?['name'] as String? ?? context.tr('customer')),
            subtitle: customer == null ? const Text('Tap to choose') : Text('${context.tr('balance')}: ${rs(bal)}'),
            trailing: const Icon(Icons.arrow_drop_down),
            onTap: pickCustomer,
          ),
        ),
        if (!app.isFieldDevice && !widget.orderMode)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'counter', label: Text(context.tr('warehouse')), icon: const Icon(Icons.store)),
                  ButtonSegment(value: 'van', label: Text(context.tr('vehicle')), icon: const Icon(Icons.local_shipping)),
                ],
                selected: {source},
                onSelectionChanged: (s) => setState(() => source = s.first),
              ),
              if (source == 'counter')
                DropdownButton<String>(
                  value: warehouseId,
                  hint: Text(context.tr('warehouse')),
                  items: [for (final w in app.core.stock.warehouses()) DropdownMenuItem(value: w['id'] as String, child: Text(w['name'] as String))],
                  onChanged: (v) => setState(() => warehouseId = v),
                ),
              if (source == 'van')
                DropdownButton<String>(
                  value: vehicleId,
                  hint: Text(context.tr('vehicle')),
                  items: [for (final v in app.core.vehicles.all()) DropdownMenuItem(value: v['id'] as String, child: Text(v['number'] as String))],
                  onChanged: (v) => setState(() => vehicleId = v),
                ),
            ]),
          ),
        const SizedBox(height: 8),
        for (var i = 0; i < lines.length; i++) _lineTile(app, i, d),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(key: const Key('add_line'), onPressed: addLine, icon: const Icon(Icons.add), label: Text(context.tr('add_line'))),
        ),
        if (!widget.orderMode) ...[
          const Divider(),
          MoneyField(controller: discount, label: 'Discount', onChanged: (_) => setState(() {})),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: MoneyField(key: const Key('sale_cash'), controller: cash, label: context.tr('cash'), onChanged: (_) => setState(() {}))),
            const SizedBox(width: 8),
            Expanded(child: MoneyField(controller: digital, label: PrintLabels.of(digitalMethod, app.lang), onChanged: (_) => setState(() {}))),
            DropdownButton<String>(
              value: digitalMethod,
              items: [for (final m in ['jazzcash', 'easypaisa', 'bank', 'cheque']) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
              onChanged: (v) => setState(() => digitalMethod = v!),
            ),
          ]),
          if (d != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => setState(() {
                  cash.text = Money.format(d.total - paisa(digital)).replaceAll('Rs ', '');
                }),
                child: const Text('Paid in full (cash)'),
              ),
            ),
          for (final t in containerTypes) ...[
            const SizedBox(height: 8),
            IntField(controller: empties[t['id']]!, label: '${context.tr('empties_back')}: ${t['name']}'),
          ],
        ],
        const SizedBox(height: 8),
        TextField(controller: notes, decoration: InputDecoration(labelText: context.tr('notes'))),
        if (!widget.orderMode) ...[
          const SizedBox(height: 8),
          ProofSection(proof: proof),
        ],
        const SizedBox(height: 16),
        if (d != null) _totals(context, d, bal),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('save_sale'),
          onPressed: saving ? null : save,
          icon: const Icon(Icons.save),
          label: Text(widget.orderMode ? context.tr('book_order') : context.tr('save_sale')),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
      ]),
    );
  }

  Widget _totals(BuildContext context, InvoiceDraft d, int bal) {
    final paid = paisa(cash) + paisa(digital);
    Widget row(String k, int v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(k)),
            Text(rs(v), style: bold ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 18) : null),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          row('Subtotal', d.subtotal),
          if (d.discount > 0) row('Discount', -d.discount),
          if (d.taxExclusive > 0) row('Tax', d.taxExclusive),
          row(context.tr('total'), d.total, bold: true),
          if (!widget.orderMode) ...[
            row(context.tr('paid'), paid),
            row('${context.tr('balance')} (after)', bal + d.total - paid, bold: true),
          ],
        ]),
      ),
    );
  }

  Widget _lineTile(AppState app, int i, InvoiceDraft? d) {
    final l = lines[i];
    final pid = l.product['id'] as String;
    final units = app.core.products.units(pid);
    final priced = d != null && i < d.lines.length ? d.lines[i] : null;
    final avail = availableBase(app, pid);
    final need = l.qty * (l.unit['factor'] as int);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(l.product['name'] as String, style: const TextStyle(fontWeight: FontWeight.bold))),
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => lines.removeAt(i))),
          ]),
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            IconButton.outlined(icon: const Icon(Icons.remove), onPressed: l.qty > 1 ? () => setState(() => l.qty--) : null),
            SizedBox(
              width: 70,
              child: TextFormField(
                key: Key('qty_$i'),
                initialValue: '${l.qty}',
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                onChanged: (v) => setState(() => l.qty = int.tryParse(v) ?? l.qty),
              ),
            ),
            IconButton.outlined(icon: const Icon(Icons.add), onPressed: () => setState(() => l.qty++)),
            DropdownButton<String>(
              value: l.unit['id'] as String,
              items: [for (final u in units) DropdownMenuItem(value: u['id'] as String, child: Text('${u['name']} (${u['factor']})'))],
              onChanged: (v) => setState(() => l.unit = units.firstWhere((u) => u['id'] == v)),
            ),
            if (app.can(Perm.priceOverride))
              SizedBox(
                width: 120,
                child: TextFormField(
                  decoration: InputDecoration(labelText: context.tr('rate'), prefixText: 'Rs '),
                  initialValue: l.price == null ? '' : Money.format(l.price!).replaceAll('Rs ', ''),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (v) => setState(() => l.price = v.trim().isEmpty ? null : Money.parse(v)),
                ),
              ),
          ]),
          const SizedBox(height: 4),
          Text([
            if (priced != null) '${context.tr('rate')} ${rs(priced.price)} • ${rs(priced.net)}',
            if (priced != null && priced.freeBaseQty > 0) 'Free: ${app.core.products.describeQty(pid, priced.freeBaseQty)}',
            '${context.tr('stock')}: ${app.core.products.describeQty(pid, avail)}',
          ].join('   ')),
          if (!widget.orderMode && need > avail)
            Text('Not enough stock here (${app.core.products.describeQty(pid, avail)})', style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
      ),
    );
  }
}
