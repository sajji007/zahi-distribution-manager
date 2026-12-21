import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/documents.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'customers.dart';

/// Shops with udhaar, oldest debt first, with a WhatsApp reminder for each
/// one (sent one by one; WhatsApp opens with the message, you tap Send).
class RecoveryListScreen extends StatefulWidget {
  const RecoveryListScreen({super.key});
  @override
  State<RecoveryListScreen> createState() => _RecoveryListScreenState();
}

class _RecoveryListScreenState extends State<RecoveryListScreen> {
  String? salesman;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.core.reports.recoveryList(app.actor!, salesmanId: salesman);
    final men = app.core.staff.all(kind: 'salesman');
    final today = app.core.ctx.today();
    final business = app.db.setting('business_name') ?? '';
    return PageFrame(
      title: context.tr('recovery_list'),
      actions: [
        // Printer settings "Deposit slips" on: day recovery and deposit
        // summary (company totals, Owner/Admin only).
        if (app.core.printing.depositSlips && app.can(Perm.totalsView))
          IconButton(
            key: const Key('recovery_summary'),
            tooltip: 'Recovery and deposit summary',
            icon: const Icon(Icons.receipt_long),
            onPressed: () => showDocument(context, (l) => app.core.printing.recoverySummary(app.actor!, today, lang: l),
                fileName: 'Recovery summary $today'),
          ),
      ],
      body: ListView(padding: EdgeInsets.all(Z.compact ? 10 : 20), children: [
        if (men.isNotEmpty)
          DropdownButtonFormField<String?>(
            key: const Key('recovery_salesman'),
            initialValue: salesman,
            decoration: const InputDecoration(labelText: 'Salesman'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('All')),
              for (final m in men) DropdownMenuItem<String?>(value: m['id'] as String, child: Text(m['name'] as String)),
            ],
            onChanged: (v) => setState(() => salesman = v),
          ),
        const SizedBox(height: 8),
        // The total udhaar is for the owner and admin only.
        Text(app.can(Perm.totalsView) ? '${rows.length} shops • ${rs(rows.fold<int>(0, (a, r) => a + (r['balance'] as int)))}' : '${rows.length} shops',
            style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
        const SizedBox(height: 6),
        if (rows.isEmpty) EmptyState(context.tr('no_data'), icon: Icons.savings_outlined),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ZCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetail(customerId: r['id'] as String)));
                setState(() {});
              },
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['customer']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text([r['route'], r['salesman'], '${r['oldest_days']} din purana'].where((x) => x != null).join(' • '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 12)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(rs(r['balance']), style: TextStyle(fontWeight: FontWeight.w800, color: Z.o2)),
                  if (app.db.setting('reminded:${r['id']}') == today)
                    Text('Reminder sent', style: TextStyle(fontSize: 11, color: Colors.green.shade700)),
                ]),
                IconButton(
                  key: Key('remind_${r['id']}'),
                  tooltip: 'WhatsApp reminder',
                  icon: const Icon(Icons.chat_rounded, color: Color(0xFF16A34A)),
                  onPressed: r['mobile'] == null
                      ? null
                      : () async {
                          await openWhatsApp(context, r['mobile'] as String?,
                              WhatsApp.render('reminder', app.lang, {'customer': r['customer'], 'balance': r['balance'], 'business': business}));
                          app.db.setSetting('reminded:${r['id']}', today);
                          if (mounted) setState(() {});
                        },
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
