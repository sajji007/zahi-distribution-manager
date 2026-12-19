import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import 'documents.dart';
import 'widgets.dart';
import 'zui.dart';

/// Sends one message to many shops one by one: each row opens WhatsApp
/// with the message filled in, and you tap Send there. Nothing goes by itself.
Future<void> sendToShops(BuildContext context, {required String title, required String Function(DbRow customer) text}) async {
  final app = AppScope.read(context);
  final shops = app.core.customers.listFor(app.actor!).where((c) => (c['mobile'] as String? ?? '').isNotEmpty).toList();
  final sent = <String>{};
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => StatefulBuilder(
      builder: (c, set) => PageFrame(
        title: title,
        body: ListView(padding: EdgeInsets.all(Z.compact ? 10 : 16), children: [
          Text('${sent.length} of ${shops.length} sent. Tap WhatsApp for each shop, then Send in WhatsApp.',
              style: TextStyle(color: Z.sub(c), fontSize: 12.5)),
          const SizedBox(height: 8),
          if (shops.isEmpty) EmptyState(c.tr('no_data'), icon: Icons.chat_outlined),
          for (final s in shops)
            ZRow(
              leading: Icon(sent.contains(s['id']) ? Icons.check_circle_rounded : Icons.store_rounded,
                  color: sent.contains(s['id']) ? Colors.green : Z.sub(c)),
              title: s['name'] as String,
              subtitle: s['mobile'] as String?,
              trailing: IconButton(
                key: Key('send_${s['id']}'),
                icon: const Icon(Icons.chat_rounded, color: Color(0xFF16A34A)),
                onPressed: () async {
                  await openWhatsApp(c, s['whatsapp'] as String? ?? s['mobile'] as String?, text(s));
                  set(() => sent.add(s['id'] as String));
                },
              ),
            ),
        ]),
      ),
    ),
  ));
}

/// Today's rate list as a WhatsApp message.
String rateListText(AppState app) {
  final b = StringBuffer('${app.db.setting('business_name') ?? ''}\nRate list ${app.core.ctx.today()}\n');
  for (final p in app.core.products.all(activeOnly: true)) {
    b.writeln('${p['name']}: ${Money.format(p['retail_price'] as int)}');
  }
  return b.toString().trim();
}

/// Short summary of today for the owner's WhatsApp.
String daySummaryText(AppState app, Map<String, Object?> d) {
  String m(String k) => Money.format(d[k] as int? ?? 0);
  return [
    '${app.db.setting('business_name') ?? ''}: ${d['date']}',
    'Sale: ${m('sales_today')} (${d['invoices_today']} bills)',
    'Cash sale: ${m('cash_sales_today')}, Udhaar: ${m('credit_sales_today')}',
    'Recovery: ${m('recovery_today')}',
    'Expenses: ${m('expenses_today')}',
    if (d['cash_in_hand'] != null) 'Cash in hand: ${m('cash_in_hand')}',
    if (d['receivables'] != null) 'Total udhaar in market: ${m('receivables')}',
    if (d['net_profit_month'] != null) 'Profit this month: ${m('net_profit_month')}',
  ].join('\n');
}
