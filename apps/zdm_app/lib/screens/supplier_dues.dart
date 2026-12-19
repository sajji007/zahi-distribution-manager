import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';

/// What is owed to each supplier and when it is due, soonest first.
class SupplierDuesScreen extends StatelessWidget {
  const SupplierDuesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.core.purchases.supplierDues(app.actor!);
    return PageFrame(
      title: context.tr('supplier_dues'),
      body: ListView(padding: EdgeInsets.all(Z.compact ? 10 : 20), children: [
        if (rows.isEmpty) EmptyState(context.tr('no_data'), icon: Icons.event_available),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ZCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['supplier']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('Due ${r['due_date']} • oldest bill ${r['oldest_purchase']}', style: TextStyle(color: Z.sub(context), fontSize: 12)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(rs(r['balance']), style: const TextStyle(fontWeight: FontWeight.w800)),
                  StatusBadge(_left(r['days_left'] as int), color: (r['days_left'] as int) <= 0 ? Colors.red : (r['days_left'] as int) <= 3 ? Z.o2 : Z.g2),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }

  static String _left(int d) => d < 0 ? '${-d} days late' : d == 0 ? 'Due today' : '$d days left';
}
