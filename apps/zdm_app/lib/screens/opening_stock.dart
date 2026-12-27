import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';

/// Old godown stock (his ask, after 1.4.23): every product on one page. The
/// owner types what is really there and saves. Cash, supplier khata and profit
/// do not change; a wrong figure is put right by typing the right one.
class OpeningStockScreen extends StatefulWidget {
  final String locationId;
  const OpeningStockScreen({super.key, required this.locationId});
  @override
  State<OpeningStockScreen> createState() => _OpeningStockScreenState();
}

class _OpeningStockScreenState extends State<OpeningStockScreen> {
  final pieces = <String, TextEditingController>{};
  final cartons = <String, TextEditingController>{};
  final rates = <String, TextEditingController>{};
  String filter = '';

  @override
  void dispose() {
    for (final c in [...pieces.values, ...cartons.values, ...rates.values]) {
      c.dispose();
    }
    super.dispose();
  }

  /// What was typed, in pieces; null when both boxes are empty.
  int? _typed(String pid, int factor) {
    final p = pieces[pid]?.text.trim() ?? '', c = cartons[pid]?.text.trim() ?? '';
    if (p.isEmpty && c.isEmpty) return null;
    // Anything that is not a plain number is left alone, never read as 0.
    final np = p.isEmpty ? 0 : int.tryParse(p), nc = c.isEmpty ? 0 : int.tryParse(c);
    if (np == null || nc == null || np < 0 || nc < 0) return null;
    return nc * factor + np;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final all = core.products.all(activeOnly: true);
    final lines = <({String productId, int realQty, int rate, int per})>[];
    final info = <String, ({int have, int factor, String? ctn, int? real})>{};
    var added = 0, removed = 0;
    for (final p in all) {
      final pid = p['id'] as String;
      final ctn = core.products.carton(pid);
      final factor = ctn?['factor'] as int? ?? 1;
      rates.putIfAbsent(pid, () {
        final r = ctn == null
            ? p['purchase_price'] as int? ?? 0
            : ctn['purchase_price'] as int? ?? (p['purchase_price'] as int? ?? 0) * factor;
        return TextEditingController(text: r == 0 ? '' : Money.format(r, symbol: false).replaceAll(',', ''));
      });
      final have = core.stock.onHand(pid, widget.locationId), real = _typed(pid, factor);
      info[pid] = (have: have, factor: factor, ctn: ctn?['name'] as String?, real: real);
      if (real == null || real == have) continue;
      final rate = paisa(rates[pid]!);
      lines.add((productId: pid, realQty: real, rate: rate, per: factor));
      if (real > have) {
        added += Money.mulDiv(rate, real - have, factor);
      } else {
        removed += core.stock.costOf(pid, have - real);
      }
    }
    final f = filter.toLowerCase();
    final shown = [for (final p in all) if (f.isEmpty || '${p['name']} ${p['sku']}'.toLowerCase().contains(f)) p];

    Widget box(String key, TextEditingController c, String label, double w, {bool money = false}) => SizedBox(
          width: w,
          child: money
              ? MoneyField(key: Key(key), controller: c, label: label, onChanged: (_) => setState(() {}))
              : IntField(key: Key(key), controller: c, label: label, onChanged: (_) => setState(() {})),
        );

    Widget row(DbRow p) {
      final pid = p['id'] as String;
      final i = info[pid]!;
      final diff = i.real == null ? 0 : i.real! - i.have;
      return ZCard(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 260,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('In the app now: ${core.products.qtyText(pid, i.have)}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              if (diff != 0)
                Text(diff > 0 ? '+${core.products.qtyText(pid, diff)} will be added' : '${core.products.qtyText(pid, -diff)} will be taken off',
                    style: TextStyle(color: diff > 0 ? Z.chip(0).last : Z.red, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (i.ctn != null) box('open_ctn_$pid', cartons.putIfAbsent(pid, TextEditingController.new), i.ctn!, 92),
          box('open_qty_$pid', pieces.putIfAbsent(pid, TextEditingController.new), '${p['base_unit']}', 92),
          box('open_rate_$pid', rates[pid]!, i.ctn == null ? 'Purchase rate' : '${i.ctn} rate', 140, money: true),
        ]),
      );
    }

    return PageFrame(
      title: context.tr('opening_stock'),
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.all(12), children: [
            const Text('Type what is really in the godown now. Leave an item empty to keep it as it is.',
                style: TextStyle(fontWeight: FontWeight.w600)),
            Text('Cash, supplier khata and profit do not change. New goods from a supplier go in Add purchase.',
                style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
            const SizedBox(height: 10),
            TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search'),
                onChanged: (v) => setState(() => filter = v)),
            const SizedBox(height: 10),
            for (final p in shown) row(p),
          ]),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(color: Z.card(context), border: Border(top: BorderSide(color: Z.lineOf(context)))),
            child: Row(children: [
              Expanded(
                child: Text(
                    lines.isEmpty
                        ? 'Nothing typed yet'
                        : '${lines.length} item(s)${added > 0 ? ' • stock value +${rs(added)}' : ''}${removed > 0 ? ' • -${rs(removed)}' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('opening_save'),
                onPressed: lines.isEmpty ? null : () => _save(lines, added, removed),
                child: Text(context.tr('save')),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Future<void> _save(List<({String productId, int realQty, int rate, int per})> lines, int added, int removed) async {
    final app = AppScope.read(context);
    final ok = await confirm(context, 'Save the stock of ${lines.length} item(s)?'
        '${added > 0 ? '\nStock value goes up by ${rs(added)}.' : ''}${removed > 0 ? '\nStock value goes down by ${rs(removed)}.' : ''}'
        '\nCash, supplier khata and profit stay the same.');
    if (!ok || !mounted) return;
    final n = guarded(context, () => app.core.stock.setOpeningStock(app.actor!, locationId: widget.locationId, lines: lines));
    if (n == null || !mounted) return;
    toast(context, context.tr('saved'));
    // The boxes are emptied; the new stock shows under each name.
    setState(() {
      for (final c in [...pieces.values, ...cartons.values]) {
        c.clear();
      }
    });
  }
}
