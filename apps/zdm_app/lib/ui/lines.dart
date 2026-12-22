import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import 'widgets.dart';

/// One product line in a stock form (purchase, loading, adjustment...).
class QtyLine {
  final DbRow product;
  DbRow unit;
  int qty;
  int price; // per unit, paisa (purchases only)
  String? batchNo;
  String? expiry;
  String? poLineId; // when receiving against a purchase order
  QtyLine(this.product, this.unit, {this.qty = 1, this.price = 0, this.poLineId});
  String get productId => product['id'] as String;
  String get unitId => unit['id'] as String;
  int get baseQty => qty * (unit['factor'] as int);
}

/// Editable list of product lines. [withPrice] adds a rate per unit,
/// [stockAt] shows what is on hand at that location.
class LinesEditor extends StatefulWidget {
  final List<QtyLine> lines;
  final bool withPrice;
  final bool withBatch;
  final String? stockAt;
  final VoidCallback? onChanged;
  const LinesEditor({super.key, required this.lines, this.withPrice = false, this.withBatch = false, this.stockAt, this.onChanged});
  @override
  State<LinesEditor> createState() => _LinesEditorState();
}

class _LinesEditorState extends State<LinesEditor> {
  void _changed() {
    setState(() {});
    widget.onChanged?.call();
  }

  Future<void> _add() async {
    final app = AppScope.read(context);
    final p = await pickRow(context, context.tr('product'), app.core.products.all(activeOnly: true), (r) => r['name'] as String,
        subtitle: (r) => '${r['sku']}', scan: productScan(app.core));
    if (p == null) return;
    final units = app.core.products.units(p['id'] as String);
    final unit = units.where((u) => u['id'] == p['scan_unit_id']).firstOrNull ??
        units.reduce((a, b) => (b['factor'] as int) > (a['factor'] as int) ? b : a);
    final price = widget.withPrice ? (unit['purchase_price'] as int?) ?? (p['purchase_price'] as int) * (unit['factor'] as int) : 0;
    widget.lines.add(QtyLine(p, unit, price: price));
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < widget.lines.length; i++) _tile(app, i),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(key: const Key('lines_add'), onPressed: _add, icon: const Icon(Icons.add), label: Text(context.tr('add_line'))),
      ),
    ]);
  }

  Widget _tile(AppState app, int i) {
    final l = widget.lines[i];
    final units = app.core.products.units(l.productId);
    final onHand = widget.stockAt == null ? null : app.core.stock.onHand(l.productId, widget.stockAt!);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(width: 200, child: Text(l.product['name'] as String, style: const TextStyle(fontWeight: FontWeight.bold))),
          SizedBox(
            width: 80,
            child: TextFormField(
              key: Key('line_qty_$i'),
              initialValue: '${l.qty}',
              decoration: InputDecoration(labelText: context.tr('qty')),
              keyboardType: TextInputType.number,
              onChanged: (v) {
                l.qty = int.tryParse(v) ?? 0;
                _changed();
              },
            ),
          ),
          DropdownButton<String>(
            value: l.unitId,
            items: [for (final u in units) DropdownMenuItem(value: u['id'] as String, child: Text('${u['name']} (${u['factor']})'))],
            onChanged: (v) {
              l.unit = units.firstWhere((u) => u['id'] == v);
              _changed();
            },
          ),
          if (widget.withPrice)
            SizedBox(
              width: 130,
              child: TextFormField(
                initialValue: l.price == 0 ? '' : Money.format(l.price).replaceAll('Rs ', ''),
                decoration: InputDecoration(labelText: '${context.tr('rate')} / ${l.unit['name']}', prefixText: 'Rs '),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) {
                  l.price = Money.parse(v) ?? 0;
                  _changed();
                },
              ),
            ),
          if (widget.withBatch && (l.product['track_batch'] as int? ?? 0) == 1) ...[
            SizedBox(
              width: 110,
              child: TextFormField(initialValue: l.batchNo, decoration: const InputDecoration(labelText: 'Batch'), onChanged: (v) => l.batchNo = v.trim().isEmpty ? null : v.trim()),
            ),
            SizedBox(
              width: 130,
              child: TextFormField(
                  initialValue: l.expiry,
                  decoration: const InputDecoration(labelText: 'Expiry (YYYY-MM-DD)'), onChanged: (v) => l.expiry = v.trim().isEmpty ? null : v.trim()),
            ),
          ],
          if (onHand != null) Text('${context.tr('stock')}: ${app.core.products.describeQty(l.productId, onHand)}'),
          if (widget.withPrice) Text(rs(l.price * l.qty), style: const TextStyle(fontWeight: FontWeight.bold)),
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                widget.lines.removeAt(i);
                _changed();
              }),
        ]),
      ),
    );
  }
}

/// Location dropdown: warehouses, optionally vehicles too.
class LocationPicker extends StatelessWidget {
  final String? value;
  final bool vehicles;
  final String label;
  final ValueChanged<String?> onChanged;
  const LocationPicker({super.key, required this.value, required this.onChanged, this.vehicles = false, this.label = ''});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final items = <DropdownMenuItem<String>>[
      for (final w in app.core.stock.warehouses()) DropdownMenuItem(value: w['id'] as String, child: Text(w['name'] as String)),
      if (vehicles)
        for (final v in app.core.vehicles.all())
          DropdownMenuItem(value: v['location_id'] as String, child: Text('${context.tr('vehicle')} ${v['number']}')),
    ];
    return DropdownButtonFormField<String>(
      initialValue: items.any((i) => i.value == value) ? value : null,
      decoration: InputDecoration(labelText: label.isEmpty ? context.tr('warehouse') : label),
      items: items,
      onChanged: onChanged,
    );
  }
}
