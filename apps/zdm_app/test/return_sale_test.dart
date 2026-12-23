import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  for (final (name, size) in [('PC', const Size(1400, 1000)), ('phone', const Size(400, 900))]) {
    testWidgets('$name: return sale by customer name, then by bill number, in bags', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await newState(tester, setUp: true);
      s.login('owner', 'secret123');
      final c = s.core, o = s.actor!;
      final pid = c.products.create(o, ProductInput(name: 'Milk Powder', sku: 'MP', baseUnit: 'Packet',
          purchasePrice: 3000, retailPrice: 5000, wholesalePrice: 5000, distributorPrice: 5000, units: [UnitDef('Bag', 20)]));
      final bag = s.db.one("SELECT id FROM product_units WHERE product_id = ? AND name = 'Bag'", [pid])!['id'] as String;
      final wh = c.stock.warehouses().first['id'] as String;
      c.stock.openingStock(o, productId: pid, locationId: wh, baseQty: 1000, unitCost: 3000);
      final ali = c.customers.create(o, CustomerInput(name: 'Ali Store'));
      c.customers.create(o, CustomerInput(name: 'Bilal Store'));
      final inv = c.sales.createInvoice(o, customerId: ali, kind: 'counter', locationId: wh, lines: [SaleLineInput(productId: pid, unitId: bag, qty: 10)]);
      final no = s.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [inv])!['invoice_no'] as String;
      final line = s.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv])!['id'] as String;
      final bill = c.customers.balance(ali);
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      Future<void> tap(String k) async {
        await tester.ensureVisible(find.byKey(Key(k)));
        await settle();
        await tester.tap(find.byKey(Key(k)));
        await settle();
      }

      await tester.pumpWidget(ZdmApp(state: s));
      await settle();
      await tap('quick_new_sale');
      await tap('sale_return');
      await tester.enterText(find.byKey(const Key('return_search')), 'ali');
      await settle();
      expect(find.text('Bilal Store'), findsNothing);
      await tap('return_customer_${c.customers.get(ali)['code']}');
      await tap('return_bill_$no');
      // More than sold is refused.
      await tester.enterText(find.byKey(Key('return_qty_$line')), '11');
      await settle();
      expect(find.textContaining('can come back'), findsOneWidget);
      await tester.enterText(find.byKey(Key('return_qty_$line')), '5');
      await settle();
      await tap('save_return');
      expect(find.text('Return saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap('return_done');
      expect(c.customers.balance(ali), bill ~/ 2);
      expect(c.stock.onHand(pid, wh), 900);

      // Next one by bill number: everything that is left.
      await tester.enterText(find.byKey(const Key('return_search')), '${int.parse(RegExp(r'\d+$').firstMatch(no)![0]!)}');
      await settle();
      await tap('return_bill_$no');
      await tester.ensureVisible(find.text('Return all'));
      await tester.tap(find.text('Return all'));
      await settle();
      expect(tester.widget<TextFormField>(find.descendant(of: find.byKey(Key('return_qty_$line')), matching: find.byType(TextFormField))).controller!.text, '5');
      await tap('save_return');
      await tap('return_done');
      expect(c.customers.balance(ali), 0);
      expect(c.stock.onHand(pid, wh), 1000);
    });
  }
}
