import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';
import '../ui/proof.dart';
import 'customer_prices.dart';
import 'returns.dart';
import 'sale.dart';

int customerBalance(AppState app, String id) => app.isFieldDevice ? app.device.customerBalance(id) : app.core.customers.balance(id);

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.core.customers.listFor(app.actor!, q: q);
    return PageFrame(
      title: context.tr('customers'),
      fab: app.can(Perm.customersManage)
          ? FloatingActionButton.extended(
              key: const Key('add_customer'),
              onPressed: () async {
                if (await showCustomerForm(context)) setState(() {});
              },
              icon: const Icon(Icons.person_add),
              label: Text(context.tr('add')))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search')), onChanged: (v) => setState(() => q = v)),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(context.tr('no_data')))
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (c, i) {
                    final r = rows[i];
                    final bal = customerBalance(app, r['id'] as String);
                    return ListTile(
                      leading: CircleAvatar(child: Text((r['name'] as String).characters.first.toUpperCase())),
                      title: Text(r['name'] as String),
                      subtitle: Text([r['code'], r['shop_name'], r['mobile']].where((e) => e != null && '$e'.isNotEmpty).join(' • ')),
                      trailing: Text(rs(bal), style: TextStyle(color: bal > 0 ? Colors.red.shade700 : null, fontWeight: FontWeight.bold)),
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetail(customerId: r['id'] as String)));
                        setState(() {});
                      },
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

Future<bool> showCustomerForm(BuildContext context) async {
  final app = AppScope.read(context);
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final shop = TextEditingController();
  final mobile = TextEditingController();
  final address = TextEditingController();
  final limit = TextEditingController();
  final opening = TextEditingController();
  String? salesmanId = app.actor!.staffId;
  final salesmen = app.isFieldDevice ? <DbRow>[] : app.core.staff.all(kind: 'salesman');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('${context.tr('add')} ${context.tr('customer')}'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(children: [
                TextFormField(key: const Key('c_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name')),
                    validator: (v) => (v ?? '').trim().isEmpty ? context.tr('name') : null),
                const SizedBox(height: 8),
                TextFormField(controller: shop, decoration: const InputDecoration(labelText: 'Shop name')),
                const SizedBox(height: 8),
                TextFormField(key: const Key('c_mobile'), controller: mobile, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: context.tr('mobile')),
                    validator: (v) => (v ?? '').trim().isEmpty || WhatsApp.normalize(v) != null ? null : 'Example: 03001234567'),
                const SizedBox(height: 8),
                TextFormField(controller: address, decoration: InputDecoration(labelText: context.tr('address'))),
                const SizedBox(height: 8),
                MoneyField(controller: limit, label: '${context.tr('credit_limit')} (0 = none)'),
                if (!app.isFieldDevice) ...[
                  const SizedBox(height: 8),
                  MoneyField(key: const Key('c_opening'), controller: opening, label: context.tr('opening_balance')),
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
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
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
              );
              Object? r;
              try {
                r = app.isFieldDevice
                    ? app.device.addCustomer(app.actor!, input)
                    : app.core.customers.create(app.actor!, input, openingBalance: paisa(opening));
              } on ValidationError catch (e) {
                if (e.code != 'possible_duplicate') {
                  if (c.mounted) toast(c, e.message, error: true);
                  return;
                }
                if (!c.mounted || !await confirm(c, '${e.message}\n\nSave anyway?')) return;
                r = guarded(c, () => app.isFieldDevice
                    ? app.device.addCustomer(app.actor!, input, allowDuplicate: true)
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
    final containers = app.isFieldDevice ? app.device.customerContainers(widget.customerId) : null;
    final held = app.isFieldDevice
        ? const <DbRow>[]
        : core.db.query(
            "SELECT t.name, SUM(b.qty) AS qty FROM container_balances b JOIN container_types t ON t.id = b.container_type_id "
            "WHERE b.holder_type = 'customer' AND b.holder_id = ? GROUP BY t.id HAVING SUM(b.qty) <> 0", [widget.customerId]);
    final business = core.db.setting('business_name') ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(c['name'] as String)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          StatCard(label: context.tr('balance'), value: rs(bal), icon: Icons.account_balance_wallet, color: bal > 0 ? Colors.red : Colors.green),
          StatCard(label: context.tr('credit_limit'), value: (c['credit_limit'] as int) == 0 ? '-' : rs(c['credit_limit']), icon: Icons.speed),
          if (containers != null && containers != 0) StatCard(label: 'Bottles', value: '$containers', icon: Icons.water_drop),
          for (final h in held) StatCard(label: h['name'] as String, value: '${h['qty']}', icon: Icons.water_drop),
        ]),
        const SizedBox(height: 8),
        Text([c['code'], c['mobile'], c['address']].where((e) => e != null && '$e'.isNotEmpty).join(' • ')),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (app.can(Perm.salesCreate))
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SaleScreen(customerId: widget.customerId))),
              icon: const Icon(Icons.point_of_sale),
              label: Text(context.tr('new_sale')),
            ),
          if (app.can(Perm.recoveryCreate))
            FilledButton.tonalIcon(
              key: const Key('receive_payment'),
              onPressed: () async {
                await receivePayment(context, widget.customerId);
                setState(() {});
              },
              icon: const Icon(Icons.payments),
              label: Text(context.tr('recovery')),
            ),
          if (app.can(Perm.salesReturn))
            OutlinedButton.icon(
              key: const Key('sales_return'),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => AppScope(state: app, child: SalesReturnScreen(customerId: widget.customerId))));
                setState(() {});
              },
              icon: const Icon(Icons.assignment_return),
              label: Text(context.tr('returns')),
            ),
          if (c['lat'] != null && c['lng'] != null)
            OutlinedButton.icon(
              key: const Key('customer_map'),
              onPressed: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${c['lat']},${c['lng']}'),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.map),
              label: const Text('Map'),
            ),
          if (app.can(Perm.productsManage) && !app.isFieldDevice)
            OutlinedButton.icon(
              key: const Key('customer_prices'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => AppScope(state: app, child: CustomerPricesScreen(customerId: widget.customerId)))),
              icon: const Icon(Icons.sell),
              label: const Text('Special rates'),
            ),
          OutlinedButton.icon(
            onPressed: () => openWhatsApp(context, c['whatsapp'] as String? ?? c['mobile'] as String?,
                WhatsApp.render('reminder', app.lang, {'customer': c['name'], 'balance': bal, 'business': business})),
            icon: const Icon(Icons.chat),
            label: Text(context.tr('whatsapp')),
          ),
        ]),
        if (!app.isFieldDevice) ...[
          ProofList(customerId: widget.customerId),
          const SizedBox(height: 20),
          Text('Statement', style: Theme.of(context).textTheme.titleMedium),
          RowsTable(
            rows: core.customers.statement(widget.customerId).reversed.take(200).toList(),
            columns: const ['date', 'entry_no', 'memo', 'debit', 'credit', 'balance'],
            money: const {'debit', 'credit', 'balance'},
          ),
        ],
      ]),
    );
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
      builder: (d, set) => AlertDialog(
        title: Text('${context.tr('recovery')} — ${c['name']}'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${context.tr('balance')}: ${rs(before)}'),
            const SizedBox(height: 12),
            MoneyField(key: const Key('r_amount'), controller: amount, label: context.tr('amount'), required: true),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: InputDecoration(labelText: context.tr('method')),
              items: [for (final m in ['cash', 'bank', 'jazzcash', 'easypaisa', 'cheque']) DropdownMenuItem(value: m, child: Text(PrintLabels.of(m, app.lang)))],
              onChanged: (v) => set(() => method = v!),
            ),
            if (method != 'cash') ...[
              const SizedBox(height: 8),
              TextFormField(controller: ref, decoration: const InputDecoration(labelText: 'Reference / cheque no.')),
            ],
            if (locationSupported) ...[
              const SizedBox(height: 8),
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
          TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel'))),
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
  final after = customerBalance(app, customerId);
  final business = app.db.setting('business_name') ?? '';
  await showModalBottomSheet<void>(
    context: context,
    builder: (s) => SafeArea(
      child: Wrap(children: [
        ListTile(title: Text('${context.tr('receipt_saved')}: ${rs(saved)} • ${context.tr('balance')} ${rs(after)}')),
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
          leading: const Icon(Icons.chat),
          title: Text(context.tr('whatsapp')),
          onTap: () {
            Navigator.pop(s);
            openWhatsApp(context, c['whatsapp'] as String? ?? c['mobile'] as String?,
                WhatsApp.render('receipt', app.lang, {'customer': c['name'], 'receipt_no': '', 'date': app.core.ctx.today(),
                  'amount': saved, 'balance': after, 'business': business}));
          },
        ),
      ]),
    ),
  );
}
