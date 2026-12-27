import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';
import 'money.dart' show canSettle, settleDialog;
import 'activity.dart';
import '../ui/proof.dart';
import 'customer_prices.dart';
import 'returns.dart';
import 'sale.dart';
import 'import_list.dart';

int customerBalance(AppState app, String id) => app.isFieldDevice ? app.device.customerBalance(id) : app.core.customers.balance(id);

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String q = '';
  String filter = 'all'; // all | due | over | clear
  int? biz; // null = both businesses
  String? route; // null = all routes, '' = General (no route), else route id

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // Customers deleted earlier: their khata can still be opened (Owner/Admin, PC).
    final deleted = !app.isFieldDevice && app.can(Perm.setup)
        ? [for (final r in app.core.customers.listFor(app.actor!, q: q, includeArchived: true)) if (r['archived'] == 1) r]
        : const <DbRow>[];
    if (filter == 'deleted' && deleted.isEmpty && q.isEmpty) filter = 'all';
    final all = filter == 'deleted' ? deleted : app.core.customers.listFor(app.actor!, q: q);
    final bals = {for (final r in all) r['id'] as String: customerBalance(app, r['id'] as String)};
    final sees = app.seesBalance;
    if (!sees) filter = 'all';
    final rows = all.where((r) {
      final b = bals[r['id']]!;
      if (biz != null && ((r['business'] as int?) ?? 1) != biz) return false;
      final limit = (r['credit_limit'] as int?) ?? 0;
      return switch (filter) {
        'due' => b > 0,
        'over' => limit > 0 && b > limit,
        'clear' => b <= 0,
        _ => true,
      };
    }).toList();
    // Routes these shops are on (route 1, 2, 3 ...), for the route filter.
    final routeIds = {for (final r in all) r['route_id']};
    final routeNames = {
      for (final r in app.db.query('SELECT id, name FROM routes ORDER BY name'))
        if (routeIds.contains(r['id'])) r['id'] as String: '${r['name']}',
    };
    if (route != null) {
      rows.removeWhere((r) => route!.isEmpty ? r['route_id'] != null : r['route_id'] != route);
      rows.sort((a, b) => ((a['visit_seq'] as int?) ?? 0).compareTo((b['visit_seq'] as int?) ?? 0));
    }
    final routeName = route == null ? null : route!.isEmpty ? 'General (no route)' : 'Route ${routeNames[route] ?? ''}';
    // Recovery first: the biggest udhaar on top.
    if (filter == 'due' || filter == 'over') rows.sort((a, b) => bals[b['id']]!.compareTo(bals[a['id']]!));
    final b2 = app.db.setting('business2_name') ?? '';
    final due = bals.values.where((b) => b > 0);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    Future<void> add() async {
      if (await showCustomerForm(context)) setState(() {});
    }

    final canAdd = app.can(Perm.customersManage);
    return PageFrame(
      title: context.tr('customers'),
      actions: [
        // One route picked: print that route's whole customer list.
        if (routeName != null && rows.isNotEmpty)
          IconButton(
            key: const Key('print_route_list'),
            tooltip: 'Print $routeName list',
            icon: const Icon(Icons.print_rounded),
            onPressed: () => printRouteList(context, routeName, [for (final r in rows) {...r, 'balance': bals[r['id']]}]),
          ),
        if (canAdd && !app.isFieldDevice && app.can(Perm.routesManage))
          IconButton(
            key: const Key('import_customers'),
            tooltip: 'Add from Excel',
            icon: const Icon(Icons.upload_file_rounded),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => AppScope(state: app, child: const ImportListScreen(customers: true))));
              if (mounted) setState(() {});
            },
          ),
        if (canAdd && wide)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: GradientButton(
                key: const Key('add_customer'), label: '${context.tr('add')} ${context.tr('customer')}', icon: Icons.person_add_alt_1_rounded,
                expand: false, height: 44, onPressed: add),
          ),
      ],
      fab: canAdd && !wide
          ? FloatingActionButton.extended(
              key: const Key('add_customer'), onPressed: add, icon: const Icon(Icons.person_add_alt_1_rounded), label: Text(context.tr('add')))
          : null,
      body: ListView(padding: EdgeInsets.fromLTRB(wide ? 20 : Z.compact ? 10 : 16, 4, wide ? 20 : Z.compact ? 10 : 16, 90), children: [
        // Company totals only for owner, admin, manager and accountant.
        if (sees && app.can(Perm.totalsView)) HeroBanner(
          label: '${context.tr('receivables')} • ${context.tr('udhaar')}',
          value: rs(due.fold<int>(0, (a, b) => a + b)),
          minis: [
            (context.tr('customers'), '${all.length}'),
            (context.tr('udhaar'), '${due.length}'),
          ],
        ),
        SizedBox(height: Z.compact ? 8 : 14),
        TextField(
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.tr('search')),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          if (sees) ...[
          ZPill(context.tr('all'), selected: filter == 'all', onTap: () => setState(() => filter = 'all')),
          ZPill(context.tr('udhaar'), selected: filter == 'due', onTap: () => setState(() => filter = 'due')),
          ZPill(key: const Key('cust_over_limit'), 'Over limit', selected: filter == 'over', onTap: () => setState(() => filter = 'over')),
          ZPill('Clear', selected: filter == 'clear', onTap: () => setState(() => filter = 'clear')),
          if (deleted.isNotEmpty || filter == 'deleted')
            ZPill(key: const Key('cust_deleted'), 'Deleted (${deleted.length})', selected: filter == 'deleted', onTap: () => setState(() {
                  route = null; // its routes may not be in this list
                  filter = 'deleted';
                })),
          ],
          if (b2.isNotEmpty) ...[
            ZPill(app.db.setting('business_name') ?? 'Business 1', selected: biz == 1, onTap: () => setState(() => biz = biz == 1 ? null : 1)),
            ZPill(b2, selected: biz == 2, onTap: () => setState(() => biz = biz == 2 ? null : 2)),
          ],
        ]),
        if (routeNames.isNotEmpty || routeIds.contains(null)) ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            key: ValueKey('cust_route_$route'),
            initialValue: route,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Route', prefixIcon: Icon(Icons.alt_route), isDense: true),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('All routes')),
              for (final e in routeNames.entries) DropdownMenuItem<String?>(value: e.key, child: Text('Route ${e.value}')),
              if (routeIds.contains(null)) const DropdownMenuItem<String?>(value: '', child: Text('General (no route)')),
            ],
            onChanged: (v) => setState(() => route = v),
          ),
          if (routeName != null && rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  key: const Key('print_route_list_btn'),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: Text('Print ${rows.length} shops of $routeName'),
                  onPressed: () => printRouteList(context, routeName, [for (final r in rows) {...r, 'balance': bals[r['id']]}]),
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        if (rows.isEmpty) EmptyState(context.tr('no_data'), icon: Icons.people_outline_rounded),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1100 ? 3 : c.maxWidth >= 700 ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 12) / cols;
          return Wrap(spacing: 12, runSpacing: Z.compact ? 0 : 10, children: [
            for (final r in rows)
              SizedBox(
                width: w,
                child: _CustomerCard(
                  r: r,
                  balance: sees ? bals[r['id']]! : null,
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetail(customerId: r['id'] as String)));
                    setState(() {});
                  },
                ),
              ),
          ]);
        }),
      ]),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  final DbRow r;
  final int? balance; // null: not shown to this user
  final VoidCallback onTap;
  const _CustomerCard({required this.r, required this.balance, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final balance = this.balance;
    final sub = [r['code'], routeLabel(AppScope.read(context), r), r['shop_name'], r['mobile']].where((e) => e != null && '$e'.isNotEmpty).join(' • ');
    if (Z.compact) {
      // Phone: one slim row per shop, like a contacts list.
      return Material(
        color: Z.card(context),
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Z.lineOf(context)))),
            child: Row(children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: Z.softOf(context),
                child: Text(Z.initials(r['name'] as String), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Z.accent(context))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
                ]),
              ),
              const SizedBox(width: 8),
              if (balance != null) Text(rs(balance), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: balance > 0 ? Z.o2 : Colors.green.shade700)),
            ]),
          ),
        ),
      );
    }
    return ZCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(children: [
        LetterAvatar(r['name'] as String, size: 48),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
          ]),
        ),
        const SizedBox(width: 8),
        if (balance != null) Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(rs(balance), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: balance > 0 ? Z.o2 : Z.accent(context))),
          const SizedBox(height: 3),
          StatusBadge(balance > 0 ? context.tr('udhaar') : balance < 0 ? 'Advance' : 'Clear', color: balance > 0 ? Z.o2 : Z.g2),
        ]),
      ]),
    );
  }
}

/// Adds a customer, or edits [existing] (admin).
Future<bool> showCustomerForm(BuildContext context, {DbRow? existing}) async {
  final app = AppScope.read(context);
  final form = GlobalKey<FormState>();
  final e = existing;
  String? t(String k) => e?[k] as String?;
  final name = TextEditingController(text: t('name'));
  final shop = TextEditingController(text: t('shop_name'));
  final mobile = TextEditingController(text: t('mobile'));
  final address = TextEditingController(text: t('address'));
  final limit = TextEditingController(text: e == null || (e['credit_limit'] as int) == 0 ? '' : Money.format(e['credit_limit'] as int, symbol: false));
  final opening = TextEditingController();
  final seq = TextEditingController(text: e == null || (e['visit_seq'] as int) == 0 ? '' : '${e['visit_seq']}');
  String? salesmanId = e == null ? app.actor!.staffId : t('salesman_id');
  String? routeId = t('route_id');
  var business = (e?['business'] as int?) ?? 1;
  final b2 = app.db.setting('business2_name') ?? '';
  final routes = app.isFieldDevice ? <DbRow>[] : [...app.core.routes.routes()];
  final canRoutes = !app.isFieldDevice && app.can(Perm.routesManage);
  final salesmen = app.isFieldDevice ? <DbRow>[] : app.core.staff.all(kind: 'salesman');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text('${e == null ? context.tr('add') : 'Edit'} ${context.tr('customer')}'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(children: [
                TextFormField(key: const Key('c_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name')),
                    validator: (v) => (v ?? '').trim().isEmpty ? context.tr('name') : null),
                const SizedBox(height: 12),
                TextFormField(controller: shop, decoration: const InputDecoration(labelText: 'Shop name')),
                const SizedBox(height: 12),
                TextFormField(key: const Key('c_mobile'), controller: mobile, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: context.tr('mobile')),
                    validator: (v) => (v ?? '').trim().isEmpty || WhatsApp.normalize(v) != null ? null : 'Example: 03001234567'),
                const SizedBox(height: 12),
                TextFormField(controller: address, decoration: InputDecoration(labelText: context.tr('address'))),
                const SizedBox(height: 12),
                MoneyField(controller: limit, label: '${context.tr('credit_limit')} (0 = none)'),
                if (b2.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<int>(
                    segments: [
                      ButtonSegment(value: 1, label: Text(app.db.setting('business_name') ?? 'Business 1')),
                      ButtonSegment(value: 2, label: Text(b2)),
                    ],
                    selected: {business},
                    onSelectionChanged: (v) => set(() => business = v.first),
                  ),
                ],
                // Route and shop no. always show on the office; a new route can be made right here.
                if (!app.isFieldDevice) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        key: ValueKey('c_route_${routeId}_${routes.length}'),
                        initialValue: routeId,
                        decoration: InputDecoration(labelText: context.tr('route')),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('General (no route)')),
                          for (final r in routes) DropdownMenuItem(value: r['id'] as String, child: Text('${r['name']}')),
                          if (canRoutes) const DropdownMenuItem(value: '__new__', child: Text('+ New route')),
                        ],
                        onChanged: (v) async {
                          if (v == '__new__') {
                            final nameCtl = TextEditingController();
                            final rn = await showDialog<String>(
                              context: c,
                              builder: (d) => ZDialog(
                                title: const Text('New route'),
                                content: TextField(
                                  key: const Key('new_route_name'),
                                  controller: nameCtl,
                                  autofocus: true,
                                  decoration: const InputDecoration(labelText: 'Route name, e.g. Monday Main Bazar'),
                                  onSubmitted: (x) => Navigator.pop(d, x.trim()),
                                ),
                                actions: [
                                  OutlinedButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel'))),
                                  FilledButton(onPressed: () => Navigator.pop(d, nameCtl.text.trim()), child: Text(context.tr('save'))),
                                ],
                              ),
                            );
                            if (rn == null || rn.isEmpty || !c.mounted) {
                              set(() {});
                              return;
                            }
                            final id = guarded(c, () => app.core.routes.createRoute(app.actor!, name: rn));
                            if (id == null) return;
                            set(() {
                              routes
                                ..clear()
                                ..addAll(app.core.routes.routes());
                              routeId = id;
                              seq.text = '1';
                            });
                            return;
                          }
                          set(() {
                          routeId = v;
                          // Next shop number on that route; it can be changed.
                          if (v == null) {
                            seq.text = '';
                          } else if (v != e?['route_id']) {
                            final shops = app.core.routes.routeCustomers(v).where((r) => r['id'] != e?['id']);
                            final top = shops.fold<int>(0, (m, r) => (r['visit_seq'] as int? ?? 0) > m ? r['visit_seq'] as int : m);
                            seq.text = '${(top > shops.length ? top : shops.length) + 1}';
                          }
                        });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 110,
                      child: TextFormField(key: const Key('c_seq'), controller: seq, keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Shop no.')),
                    ),
                  ]),
                ],
                // 1.4.8: owner, admin and manager phones can give a new shop its previous balance (not salesmen).
                if (e == null && app.isFieldDevice && app.can(Perm.customersAll)) ...[
                  const SizedBox(height: 12),
                  MoneyField(key: const Key('c_opening'), controller: opening, label: context.tr('opening_balance')),
                ],
                if (!app.isFieldDevice) ...[
                  const SizedBox(height: 12),
                  if (e == null) MoneyField(key: const Key('c_opening'), controller: opening, label: context.tr('opening_balance')),
                  if (salesmen.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      initialValue: salesmanId,
                      decoration: const InputDecoration(labelText: 'Salesman'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('-')),
                        for (final s in salesmen) DropdownMenuItem(value: s['id'] as String, child: Text(s['name'] as String)),
                      ],
                      onChanged: (v) => set(() => salesmanId = v),
                    ),
                ],
              ]),
            ),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('c_save'),
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              final input = CustomerInput(
                name: name.text.trim(),
                shopName: shop.text.trim().isEmpty ? null : shop.text.trim(),
                mobile: mobile.text.trim().isEmpty ? null : mobile.text.trim(),
                whatsapp: mobile.text.trim().isEmpty ? null : mobile.text.trim(),
                address: address.text.trim().isEmpty ? null : address.text.trim(),
                creditLimit: paisa(limit),
                salesmanId: salesmanId,
                routeId: routeId,
                visitSeq: int.tryParse(seq.text.trim()) ?? 0,
                business: business,
                category: t('category') ?? 'general',
                priceTier: t('price_tier') ?? 'retail',
                billingMode: t('billing_mode') ?? 'per_delivery',
                deliveryDays: t('delivery_days') ?? '',
                paymentTermsDays: (e?['payment_terms_days'] as int?) ?? 0,
                areaId: t('area_id'),
                cityId: t('city_id'),
                notes: t('notes'),
                lat: (e?['lat'] as num?)?.toDouble(),
                lng: (e?['lng'] as num?)?.toDouble(),
              );
              if (e != null) {
                final r = guarded(c, () {
                  app.core.customers.update(app.actor!, e['id'] as String, input);
                  return true;
                });
                if (r != null && c.mounted) Navigator.pop(c, true);
                return;
              }
              Object? r;
              try {
                r = app.isFieldDevice
                    ? app.device.addCustomer(app.actor!, input, openingBalance: paisa(opening))
                    : app.core.customers.create(app.actor!, input, openingBalance: paisa(opening));
              } on ValidationError catch (e) {
                if (e.code != 'possible_duplicate') {
                  if (c.mounted) toast(c, e.message, error: true);
                  return;
                }
                if (!c.mounted || !await confirm(c, '${e.message}\n\nSave anyway?')) return;
                if (!c.mounted) return;
                r = guarded(c, () => app.isFieldDevice
                    ? app.device.addCustomer(app.actor!, input, openingBalance: paisa(opening), allowDuplicate: true)
                    : app.core.customers.create(app.actor!, input, openingBalance: paisa(opening), allowDuplicate: true));
              } catch (e) {
                if (c.mounted) toast(c, errorText(e), error: true);
                return;
              }
              if (r != null && c.mounted) {
                if (app.isFieldDevice) toast(c, 'Saved. The office will add this customer at the next sync.');
                Navigator.pop(c, true);
              }
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

class CustomerDetail extends StatefulWidget {
  final String customerId;
  const CustomerDetail({super.key, required this.customerId});
  @override
  State<CustomerDetail> createState() => _CustomerDetailState();
}

class _CustomerDetailState extends State<CustomerDetail> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final c = core.customers.get(widget.customerId);
    final bal = customerBalance(app, widget.customerId);
    final sees = app.seesBalance;
    final containers = app.isFieldDevice ? app.device.customerContainers(widget.customerId) : null;
    final held = app.isFieldDevice
        ? const <DbRow>[]
        : core.db.query(
            "SELECT t.name, SUM(b.qty) AS qty FROM container_balances b JOIN container_types t ON t.id = b.container_type_id "
            "WHERE b.holder_type = 'customer' AND b.holder_id = ? GROUP BY t.id HAVING SUM(b.qty) <> 0", [widget.customerId]);
    final business = app.businessName;
    final info = [c['code'], routeLabel(app, c), c['mobile'], c['address']].where((e) => e != null && '$e'.isNotEmpty).join(' • ');
    final actions = <(String, IconData, int, String, VoidCallback)>[
      if (app.can(Perm.salesCreate))
        ('sale_for_customer', Icons.add_shopping_cart_rounded, 2, context.tr('new_sale'),
            () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SaleScreen(customerId: widget.customerId)))),
      if (app.can(Perm.recoveryCreate))
        ('receive_payment', Icons.payments_rounded, 0, context.tr('recovery'), () async {
          await receivePayment(context, widget.customerId);
          setState(() {});
        }),
      if (sees && !app.isFieldDevice && app.featureOn('khata_pdf'))
        ('customer_statement', Icons.picture_as_pdf_rounded, 3, 'Khata PDF', () {
          final to = core.ctx.today();
          final from = '${to.substring(0, 7)}-01';
          showDocument(context,
              (l) => core.printing.statement(app.actor!, widget.customerId, core.customers.statement(widget.customerId, from: from, to: to),
                  from: from, to: to, lang: l),
              fileName: 'khata-${c['code']}-${to.substring(0, 7)}');
        }),
      if (app.can(Perm.salesReturn))
        ('sales_return', Icons.assignment_return_rounded, 6, context.tr('return_sale'), () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => AppScope(state: app, child: SalesReturnScreen(customerId: widget.customerId))));
          setState(() {});
        }),
      if (!app.isFieldDevice && sees && app.can(Perm.returnAuthorize) && bal > 0)
        ('khata_discount', Icons.percent_rounded, 4, 'Khata discount', () => _khataEntry(context, bal, refund: false)),
      if (!app.isFieldDevice && sees && app.can(Perm.refunds) && bal < 0)
        ('return_advance', Icons.undo_rounded, 2, 'Return advance', () => _khataEntry(context, -bal, refund: true)),
      if (sees && canSettle(app))
        ('khata_settle', Icons.balance_rounded, 1, 'Settlement', () async {
          if (await settleDialog(context, name: '${c['name']}', balance: bal, up: 'Shop owes us', down: 'Advance with us',
              save: (b, why) => core.settle.settleCustomer(app.actor!, widget.customerId, b, why))) setState(() {});
        }),
      ('customer_whatsapp', Icons.chat_rounded, 5, context.tr('whatsapp'),
          () => openWhatsApp(context, c['whatsapp'] as String? ?? c['mobile'] as String?,
              sees ? WhatsApp.render('reminder', app.lang, {'customer': c['name'], 'balance': bal, 'business': business}) : '')),
      if (app.can(Perm.productsManage) && !app.isFieldDevice)
        ('customer_prices', Icons.sell_rounded, 4, 'Special rates',
            () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => AppScope(state: app, child: CustomerPricesScreen(customerId: widget.customerId))))),
      if (!app.isFieldDevice && app.can(Perm.cloudManage) && app.cloud.linked && app.db.setting('shop_enabled') == '1')
        ('customer_shop_link', Icons.language_rounded, 3, context.tr('online_order_link'), () => shopLinkDialog(context, c)),
      if (app.can(Perm.customersManage) && !app.isFieldDevice)
        ('customer_edit', Icons.edit_rounded, 1, 'Edit', () async {
          if (await showCustomerForm(context, existing: c)) setState(() {});
        }),
      if (c['archived'] == 1 && !app.isFieldDevice && app.can(Perm.setup))
        ('customer_restore', Icons.restore_rounded, 2, 'Bring back', () {
          final ok = guarded(context, () {
            core.customers.setArchived(app.actor!, widget.customerId, false);
            return true;
          }, success: '${c['name']} is in the customer list again.');
          if (ok == true) setState(() {});
        })
      else if (app.can(Perm.customersManage) && !app.isFieldDevice && app.can(Perm.setup))
        ('customer_delete', Icons.delete_rounded, 6, 'Delete', () async {
          // Not while the khata is open (his ask, after 1.4.23); the core says why.
          if (core.customers.balance(widget.customerId) != 0) {
            guarded(context, () => core.customers.delete(app.actor!, widget.customerId));
            return;
          }
          if (!await confirm(context, 'Delete ${c['name']}? Old bills and payments stay in the reports, and the khata can still be opened under Customers > Deleted.') ||
              !context.mounted) {
            return;
          }
          final deleted = guarded(context, () => core.customers.delete(app.actor!, widget.customerId));
          if (deleted == null || !context.mounted) return;
          toast(context, deleted ? 'Deleted.' : 'Deleted. The old khata is under Customers > Deleted.');
          Navigator.of(context).pop();
        }),
      if (c['lat'] != null && c['lng'] != null)
        ('customer_map', Icons.map_rounded, 1, 'Map',
            () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${c['lat']},${c['lng']}'), mode: LaunchMode.externalApplication)),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return PageFrame(
      title: context.tr('khata'),
      body: ListView(padding: EdgeInsets.fromLTRB(wide ? 20 : 16, 4, wide ? 20 : 16, 24), children: [
        ZCard(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            LetterAvatar(c['name'] as String, size: 58),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
                if (info.isNotEmpty) Text(info, style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        if (!sees) ...[
          if (containers != null && containers != 0) Text('Bottles: $containers'),
          for (final h in held) Text('${h['name']}: ${h['qty']}'),
        ] else HeroBanner(
          label: context.tr('balance'),
          value: rs(bal),
          minis: [
            (context.tr('credit_limit'), (c['credit_limit'] as int) == 0 ? '-' : rs(c['credit_limit'])),
            if (containers != null && containers != 0) ('Bottles', '$containers'),
            for (final h in held) (h['name'] as String, '${h['qty']}'),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, cons) {
          final cols = cons.maxWidth > 700 ? 6 : 3;
          final w = (cons.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final a in actions)
              SizedBox(
                width: w,
                child: ZCard(
                  key: Key(a.$1),
                  padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
                  margin: const EdgeInsets.only(top: 10),
                  onTap: a.$5,
                  child: Column(children: [
                    Chip3D(icon: a.$2, colors: Z.chip(a.$3), size: 46),
                    const SizedBox(height: 12),
                    Text(a.$4, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                  ]),
                ),
              ),
          ]);
        }),
        if (app.isFieldDevice && app.can(Perm.salesCreate)) OldBills(customerId: widget.customerId),
        if (!app.isFieldDevice) ...[
          ProofList(customerId: widget.customerId),
          if (!sees) ...[
            // The khata shows the balance; this user gets the bills only.
            SectionTitle('Bills'),
            RowsTable(
              rows: core.db.query("SELECT id source_id, 'invoice' source_type, date, invoice_no, total FROM invoices WHERE customer_id = ? "
                  "AND status = 'posted' ORDER BY rowid DESC LIMIT 50", [widget.customerId]),
              columns: const ['date', 'invoice_no', 'total'],
              money: const {'total'},
              onTap: (r) => _editRecovery(context, r),
            ),
          ] else SectionTitle('Statement'),
          if (sees) RowsTable(
            rows: core.customers.statement(widget.customerId).reversed.take(200).toList(),
            columns: const ['date', 'entry_no', 'memo', 'debit', 'credit', 'balance'],
            money: const {'debit', 'credit', 'balance'},
            // Tap a bill to reprint or send it; any wrong entry to edit or delete (Owner/Admin).
            onTap: (r) => _editRecovery(context, r),
          ),
        ],
      ]),
    );
  }

  /// Khata discount (riayat), or giving a customer's advance back.
  Future<void> _khataEntry(BuildContext context, int max, {required bool refund}) async {
    final app = AppScope.read(context);
    final amount = TextEditingController();
    final reason = TextEditingController();
    var method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => ZDialog(
          title: Text(refund ? 'Return advance' : 'Khata discount'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(refund ? 'Advance with us: ${rs(max)}' : 'Balance: ${rs(max)}. The discount comes off the balance and off profit.'),
              MoneyField(key: const Key('ke_amount'), controller: amount, label: context.tr('amount'), required: true),
              if (refund)
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: InputDecoration(labelText: context.tr('method')),
                  items: [for (final m in Ledger.methods) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
                  onChanged: (v) => set(() => method = v!),
                ),
              TextField(key: const Key('ke_reason'), controller: reason, decoration: InputDecoration(labelText: context.tr('reason'))),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('ke_save'),
              onPressed: () {
                final r = guarded(d, () {
                  final a = paisa(amount), why = reason.text.trim();
                  if (a <= 0) throw ValidationError('amount_positive', 'Amount must be more than zero');
                  if (a > max) throw ValidationError('too_much', 'The most you can enter is ${rs(max)}');
                  if (why.length < 3) throw ValidationError('reason_required', 'Write a reason (3+ letters)');
                  return refund
                      ? app.core.sales.refundAdvance(app.actor!, customerId: widget.customerId, amount: a, method: method, reason: why)
                      : app.core.sales.creditNote(app.actor!, customerId: widget.customerId, amount: a, reason: why);
                });
                if (r != null) Navigator.pop(d, true);
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      toast(context, context.tr('saved'));
      setState(() {});
    }
  }

  Future<void> _editRecovery(BuildContext context, DbRow line) async {
    final app = AppScope.read(context);
    if (line['source_type'] == 'invoice') {
      final inv = app.core.db.one(
          "SELECT i.*, c.name party, u.display_name by_name FROM invoices i JOIN customers c ON c.id = i.customer_id "
          'LEFT JOIN users u ON u.id = i.created_by WHERE i.id = ?', [line['source_id']]);
      if (inv == null) return;
      final changed = await editEntry(context, {
        'type': 'invoice', 'id': inv['id'], 'status': inv['status'] == 'posted' ? '' : inv['status'],
        'amount': inv['total'], 'no': inv['invoice_no'], 'party': inv['party'], 'date': inv['date'], 'by_name': inv['by_name'],
      });
      if (changed && context.mounted) setState(() {});
      return;
    }
    // Khata discount, return, returned advance or opening balance (1.4.23).
    const other = {
      'credit_note': ('credit_note', 'credit_notes', 'note_no', 'amount'),
      'sales_return': ('sales_return', 'sales_returns', 'return_no', 'total'),
      'refund': ('refund', 'customer_refunds', 'refund_no', 'amount'),
    };
    final kind = other[line['source_type']];
    final opening = line['source_type'] == 'opening_customer' ? app.core.customers.opening(widget.customerId) : null;
    if (kind != null || opening != null) {
      final x = opening ?? app.core.db.one('SELECT x.*, u.display_name by_name FROM ${kind!.$2} x LEFT JOIN users u ON u.id = x.created_by '
          'WHERE x.id = ?', [line['source_id']]);
      if (x == null) return;
      final changed = await editEntry(context, {
        'type': kind?.$1 ?? 'opening', 'id': opening != null ? widget.customerId : x['id'], 'status': '',
        'amount': (x[kind?.$4 ?? 'amount'] as int).abs(), 'no': kind == null ? '' : x[kind.$3],
        'party': app.core.customers.get(widget.customerId)['name'], 'date': x['date'], 'by_name': x['by_name'],
      });
      if (changed && context.mounted) setState(() {});
      return;
    }
    if (line['source_type'] == 'settlement') {
      final e = app.core.settle.entries(entryId: line['id'] as String).firstOrNull;
      if (e != null && await editEntry(context, {...e, 'status': ''}) && context.mounted) setState(() {});
      return;
    }
    if (line['source_type'] != 'receipt') {
      toast(context, 'This line cannot be changed here.');
      return;
    }
    final r = app.core.db.one(
        "SELECT x.*, c.name party, u.display_name by_name FROM receipts x JOIN customers c ON c.id = x.customer_id "
        'LEFT JOIN users u ON u.id = x.created_by WHERE x.id = ?', [line['source_id']]);
    if (r == null) return;
    final changed = await editEntry(context, {
      'type': r['kind'] == 'sale_payment' ? 'payment' : 'recovery', 'id': r['id'], 'status': r['status'] == 'posted' ? '' : r['status'],
      'amount': r['amount'], 'no': r['receipt_no'], 'party': r['party'], 'date': r['date'], 'by_name': r['by_name'],
    });
    if (changed && context.mounted) setState(() {});
  }
}

/// Takes a payment from a customer (recovery). Recovery is not revenue; it
/// reduces what the customer owes.
Future<void> receivePayment(BuildContext context, String customerId) async {
  final app = AppScope.read(context);
  final amount = TextEditingController();
  final ref = TextEditingController();
  var method = 'cash';
  (double, double)? where;
  final form = GlobalKey<FormState>();
  final c = app.core.customers.get(customerId);
  final before = customerBalance(app, customerId);
  final saved = await showDialog<int>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => ZDialog(
        title: Text('${context.tr('recovery')} — ${c['name']}'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (app.seesBalance) Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Z.softOf(d), borderRadius: BorderRadius.circular(16)),
              child: Text('${context.tr('balance')}: ${rs(before)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Z.accent(d))),
            ),
            const SizedBox(height: 12),
            MoneyField(key: const Key('r_amount'), controller: amount, label: context.tr('amount'), required: true),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final m in ['cash', 'bank', 'jazzcash', 'easypaisa', 'cheque'])
                  ZPill(PrintLabels.of(m, app.lang), selected: method == m, onTap: () => set(() => method = m)),
              ]),
            ),
            if (method != 'cash') ...[
              const SizedBox(height: 12),
              TextFormField(controller: ref, decoration: const InputDecoration(labelText: 'Reference / cheque no.')),
            ],
            if (locationSupported) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final p = await currentLocation(d);
                  if (p != null) set(() => where = p);
                },
                icon: Icon(where == null ? Icons.my_location : Icons.check_circle),
                label: Text(where == null ? 'Add location' : 'Location added'),
              ),
            ],
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('r_save'),
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final amt = paisa(amount);
              final r = guarded(d, () => app.isFieldDevice
                  ? app.device.receive(app.actor!, customerId: customerId, amount: amt, method: method,
                      ref: ref.text.trim().isEmpty ? null : ref.text.trim(), lat: where?.$1, lng: where?.$2)
                  : app.db.tx(() {
                      final id = app.core.sales.recordReceipt(app.actor!, customerId: customerId, amount: amt, method: method,
                          ref: ref.text.trim().isEmpty ? null : ref.text.trim());
                      app.core.attachments.setLocation('receipt', id, where?.$1, where?.$2);
                      return id;
                    }));
              if (r != null) {
                if (!app.isFieldDevice) app.db.setSetting('last_receipt_id', r);
                Navigator.pop(d, amt);
              }
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    ),
  );
  if (saved == null || !context.mounted) return;
  toast(context, context.tr('receipt_saved'));
  final after = app.seesBalance ? customerBalance(app, customerId) : null;
  final business = app.businessName;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (s) => SafeArea(
      child: Wrap(children: [
        ListTile(title: Text('${context.tr('receipt_saved')}: ${rs(saved)}${after == null ? '' : ' • ${context.tr('balance')} ${rs(after)}'}')),
        if (!app.isFieldDevice)
          ListTile(
            leading: const Icon(Icons.print),
            title: Text(context.tr('print')),
            onTap: () {
              Navigator.pop(s);
              final id = app.db.setting('last_receipt_id')!;
              showDocument(context, (l) => app.core.printing.receipt(app.actor!, id, lang: l), fileName: 'receipt');
            },
          ),
        ListTile(
          key: const Key('wa_receipt'),
          leading: const Icon(Icons.receipt_long),
          title: Text(context.tr('wa_receipt')),
          onTap: () {
            Navigator.pop(s);
            final id = app.db.setting('last_receipt_id') ?? '';
            sendDocOnWhatsApp(context,
                phone: c['whatsapp'] as String? ?? c['mobile'] as String?,
                build: (l) => app.isFieldDevice
                    ? app.core.printing.phoneReceipt(customer: c['name'] as String, amount: saved, method: method, ref: ref.text.trim(),
                        balance: after, lang: l)
                    : app.core.printing.receipt(app.actor!, id, lang: l),
                fileName: 'receipt-${c['code']}-${app.core.ctx.today()}');
          },
        ),
        ListTile(
          key: const Key('wa_text'),
          leading: const Icon(Icons.chat_outlined),
          title: Text(context.tr('wa_text')),
          onTap: () {
            Navigator.pop(s);
            openWhatsApp(context, c['whatsapp'] as String? ?? c['mobile'] as String?,
                WhatsApp.render(after == null ? 'receipt_only' : 'receipt', app.lang, {'customer': c['name'], 'receipt_no': '', 'date': app.core.ctx.today(),
                  'amount': saved, 'balance': after, 'business': business}));
          },
        ),
        ListTile(
          key: const Key('sms_text'),
          leading: const Icon(Icons.sms_outlined),
          title: Text(context.tr('sms_text')),
          onTap: () {
            Navigator.pop(s);
            sendSms(context, c['mobile'] as String? ?? c['whatsapp'] as String?, '$business\nReceived: ${rs(saved)} (${app.core.ctx.today()})'
                '${after == null ? '' : '\nBalance: ${rs(after)}'}');
          },
        ),
      ]),
    ),
  );
}


/// The shop's own online order link (ZDM Cloud). Anyone with the link can
/// order for this shop, so it is sent only to the shop.
Future<void> shopLinkDialog(BuildContext context, DbRow c) async {
  final app = AppScope.read(context);
  final cid = c['id'] as String;
  final link = await guardedAsync(context, () => app.cloud.shopLink(app.actor!, cid));
  if (link == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (d) => ZDialog(
      title: Text(d.tr('online_order_link')),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(d.tr('shop_link_hint')),
          const SizedBox(height: 10),
          SelectableText(link, style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            if (!await confirm(d, d.tr('shop_link_remove')) || !d.mounted) return;
            final ok = await guardedAsync(d, () async {
              await app.cloud.removeShopLink(app.actor!, cid);
              return true;
            });
            if (ok == true && d.mounted) Navigator.pop(d);
          },
          child: Text(d.tr('remove'), style: const TextStyle(color: Colors.red)),
        ),
        OutlinedButton.icon(
          onPressed: () => openWhatsApp(d, c['whatsapp'] as String? ?? c['mobile'] as String?,
              '${app.db.setting('business_name') ?? ''}: ${d.tr('shop_link_message')}\n$link'),
          icon: const Icon(Icons.chat_rounded),
          label: Text(d.tr('whatsapp')),
        ),
        FilledButton(onPressed: () => Navigator.pop(d), child: Text(d.tr('close'))),
      ],
    ),
  );
}

/// "Route Monday #3", or "General route" when the customer has none.
String routeLabel(AppState app, Map<String, Object?> c) {
  if (c['route_id'] == null) return 'General route';
  final n = app.db.one('SELECT name FROM routes WHERE id = ?', [c['route_id']])?['name'];
  final seq = c['visit_seq'] as int? ?? 0;
  return 'Route ${n ?? '-'}${seq > 0 ? ' #$seq' : ''}';
}

/// Phone: the shop's last bills from the office. A tap shows what went
/// on it, and sends it again as a receipt picture on WhatsApp or prints it.
class OldBills extends StatelessWidget {
  final String customerId;
  const OldBills({super.key, required this.customerId});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final bills = app.device.oldBills(customerId);
    final c = app.core.customers.get(customerId);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(context.tr('old_bills')),
      if (bills.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text('No bills yet. They come from the office PC at the next sync.', style: TextStyle(color: Z.sub(context))),
        ),
      for (final b in bills)
        ZCard(
          key: Key('old_bill_${b['no']}'),
          margin: const EdgeInsets.only(bottom: 7),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () {
            PrintDoc doc(String l) => app.core.printing.phoneBill(b, customer: c['name'] as String, lang: l);
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (s) => SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(s).height * .85),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(title: Text('${b['no']} • ${b['d']}', style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${c['name']}')),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: BillItems(b),
                    ),
                  ),
                  ListTile(
                    key: const Key('old_bill_wa'),
                    leading: const Icon(Icons.receipt_long),
                    title: Text(context.tr('wa_receipt')),
                    onTap: () {
                      Navigator.pop(s);
                      sendDocOnWhatsApp(context, phone: c['whatsapp'] as String? ?? c['mobile'] as String?, build: doc, fileName: '${b['no']}');
                    },
                  ),
                  ListTile(
                    key: const Key('old_bill_print'),
                    leading: const Icon(Icons.print),
                    title: Text(context.tr('print')),
                    onTap: () {
                      Navigator.pop(s);
                      showDocument(context, doc, fileName: '${b['no']}');
                    },
                  ),
                  ]),
                ),
              ),
            );
          },
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${b['no']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${b['d']}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
              ]),
            ),
            Text(rs(b['t']), style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(width: 8),
            Icon(Icons.receipt_long, size: 20, color: Z.accent(context)),
          ]),
        ),
    ]);
  }
}
