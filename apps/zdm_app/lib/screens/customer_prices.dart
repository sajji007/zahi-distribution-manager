import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../state.dart';
import '../ui/zui.dart';
import '../ui/widgets.dart';

/// Special rates for one customer. A rate set here wins over the price tier
/// on every new sale to this customer.
class CustomerPricesScreen extends StatefulWidget {
  final String customerId;
  const CustomerPricesScreen({super.key, required this.customerId});
  @override
  State<CustomerPricesScreen> createState() => _CustomerPricesScreenState();
}

class _CustomerPricesScreenState extends State<CustomerPricesScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final c = core.customers.get(widget.customerId);
    final rows = core.products.customerPrices(widget.customerId);
    return PageFrame(
      title: 'Special rates: ${c['name']}',
      fab: FloatingActionButton.extended(
        key: const Key('add_customer_price'),
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add),
        label: const Text('Set rate'),
      ),
      body: rows.isEmpty
          ? const Center(child: Text('No special rates. This customer pays the normal price for their price tier.'))
          : ListView(children: [
              for (final r in rows)
                ListTile(
                  title: Text('${r['product']} (${r['unit']})'),
                  subtitle: Text('Normal: ${rs(core.products.priceFor(r['product_id'] as String, r['unit_id'] as String, customerId: widget.customerId, special: false))}'),
                  trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(rs(r['price']), style: Theme.of(context).textTheme.titleMedium),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await confirm(context, 'Remove this special rate?')) return;
                        if (!context.mounted) return;
                        guarded(context, () => core.products.removeCustomerPrice(
                            app.actor!, widget.customerId, r['product_id'] as String, r['unit_id'] as String));
                        setState(() {});
                      },
                    ),
                  ]),
                  onTap: () => _edit(context, productId: r['product_id'] as String, unitId: r['unit_id'] as String, price: r['price'] as int),
                ),
            ]),
    );
  }

  Future<void> _edit(BuildContext context, {String? productId, String? unitId, int? price}) async {
    final app = AppScope.read(context);
    final core = app.core;
    var pid = productId;
    if (pid == null) {
      final p = await pickRow(context, 'Product', core.products.all(activeOnly: true), (r) => r['name'] as String);
      if (p == null || !context.mounted) return;
      pid = p['id'] as String;
    }
    final units = core.products.pickUnits(pid, keep: unitId);
    var uid = unitId ?? units.first['id'] as String;
    final amount = TextEditingController(text: price == null ? '' : Money.format(price, symbol: false));
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) => ZDialog(
            title: Text(core.products.get(pid!)['name'] as String),
            content: Form(
              key: form,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DropdownButtonFormField<String>(
                  initialValue: uid,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: [for (final u in units) DropdownMenuItem(value: u['id'] as String, child: Text(u['name'] as String))],
                  onChanged: (v) => set(() => uid = v!),
                ),
                MoneyField(key: const Key('customer_price_amount'), controller: amount, label: 'Special rate', required: true),
              ]),
            ),
            actions: [
              OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(
                  key: const Key('save_customer_price'),
                  onPressed: () {
                    if (form.currentState!.validate()) Navigator.pop(ctx, true);
                  },
                  child: const Text('Save')),
            ],
          )),
    );
    if (ok != true || !context.mounted) return;
    guarded(context, () => core.products.setCustomerPrice(app.actor!, widget.customerId, pid!, uid, paisa(amount)), success: 'Rate saved');
    setState(() {});
  }
}
