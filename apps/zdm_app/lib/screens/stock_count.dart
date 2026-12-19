import 'package:material_ui/material_ui.dart';

import '../state.dart';
import '../ui/widgets.dart';

/// Physical stock count for one warehouse or vehicle. Staff type what they
/// counted; on posting, the difference is booked as missing or found stock
/// with the reason, so the books match the shelf.
class StockCountScreen extends StatefulWidget {
  final String locationId;
  const StockCountScreen({super.key, required this.locationId});
  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  String? countId;
  final counted = <String, TextEditingController>{};
  final reason = TextEditingController(text: 'Monthly count');
  String filter = '';

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    countId = app.db.scalar<String>("SELECT id FROM stock_counts WHERE location_id = ? AND status = 'open' ORDER BY created_at DESC LIMIT 1",
        [widget.locationId]);
    if (countId != null) {
      for (final l in app.db.query('SELECT product_id, counted_qty FROM stock_count_lines WHERE count_id = ?', [countId])) {
        counted[l['product_id'] as String] = TextEditingController(text: '${l['counted_qty']}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final loc = core.stock.location(widget.locationId);
    final products = core.products.all(activeOnly: true)
        .where((p) => filter.isEmpty || '${p['name']} ${p['sku']}'.toLowerCase().contains(filter.toLowerCase()))
        .toList();
    return PageFrame(
      title: 'Stock count: ${loc['name']}',
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (countId == null)
          FilledButton.icon(
            key: const Key('start_count'),
            onPressed: () {
              final id = guarded(context, () => core.stock.startCount(app.actor!, widget.locationId));
              if (id != null) setState(() => countId = id);
            },
            icon: const Icon(Icons.fact_check),
            label: const Text('Start count'),
          )
        else ...[
          const Text('Type what is really on the shelf, in base units (bottles, pieces). Leave blank what you did not count.'),
          TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search'),
              onChanged: (v) => setState(() => filter = v)),
          const SizedBox(height: 8),
          for (final p in products)
            Builder(builder: (context) {
              final pid = p['id'] as String;
              final sys = core.stock.onHand(pid, widget.locationId);
              final c = counted.putIfAbsent(pid, TextEditingController.new);
              final n = int.tryParse(c.text.trim());
              final diff = n == null ? null : n - sys;
              return ListTile(
                dense: true,
                title: Text(p['name'] as String),
                subtitle: Text('In books: $sys${diff == null || diff == 0 ? '' : ' • difference ${diff > 0 ? '+' : ''}$diff'}',
                    style: TextStyle(color: diff == null || diff == 0 ? null : Theme.of(context).colorScheme.error)),
                trailing: SizedBox(
                  width: 110,
                  child: TextField(
                    key: Key('count_$pid'),
                    controller: c,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Counted'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              );
            }),
          const SizedBox(height: 8),
          TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason')),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(onPressed: () => _saveLines(context), icon: const Icon(Icons.save), label: const Text('Save and continue later')),
            FilledButton.icon(
              key: const Key('post_count'),
              onPressed: () async {
                if (!_saveLines(context)) return;
                if (!await confirm(context, 'Post the count? Differences will be booked as missing or found stock.')) return;
                if (!context.mounted) return;
                final ok = await withApproval(context, (ap) {
                  core.stock.postCount(app.actor!, countId!, reason.text.trim(), approver: ap);
                  return true;
                }, success: 'Count posted');
                if (ok == true && context.mounted) Navigator.of(context).maybePop();
              },
              icon: const Icon(Icons.done_all),
              label: const Text('Post count'),
            ),
          ]),
        ],
      ]),
    );
  }

  bool _saveLines(BuildContext context) {
    final app = AppScope.read(context);
    final r = guarded(context, () {
      for (final e in counted.entries) {
        final n = int.tryParse(e.value.text.trim());
        if (n != null) app.core.stock.recordCount(app.actor!, countId!, e.key, n);
      }
      return true;
    });
    return r == true;
  }
}
