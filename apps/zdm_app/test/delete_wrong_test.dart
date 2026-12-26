import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/activity.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  testWidgets('owner deletes a khata discount and an opening balance from the khata, a return from Activity', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    final c = s.core, o = s.actor!;
    final pid = c.products.create(o, ProductInput(name: 'Milk', sku: 'M', baseUnit: 'Packet',
        purchasePrice: 3000, retailPrice: 5000, wholesalePrice: 5000, distributorPrice: 5000));
    final wh = c.stock.warehouses().first['id'] as String;
    c.stock.openingStock(o, productId: pid, locationId: wh, baseQty: 100, unitCost: 3000);
    final ali = c.customers.create(o, CustomerInput(name: 'Ali Store'), openingBalance: 100000);
    final inv = c.sales.createInvoice(o, customerId: ali, kind: 'counter', locationId: wh,
        lines: [SaleLineInput(productId: pid, unitId: c.products.baseUnit(pid)['id'] as String, qty: 10)]);
    c.sales.salesReturn(o, invoiceId: inv, reason: 'Extra goods', lines: [
      (invoiceLineId: s.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv])!['id'] as String, baseQty: 4, condition: 'good'),
    ]);
    c.sales.creditNote(o, customerId: ali, amount: 70000, reason: 'old balance');
    expect(c.customers.balance(ali), 60000);

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> delete(Finder row) async {
      await tester.ensureVisible(row);
      await settle();
      await tester.tap(row);
      await settle();
      await tester.enterText(find.byKey(const Key('act_reason')), 'wrong entry');
      await tester.tap(find.byKey(const Key('act_delete')));
      await settle();
      expect(find.text('Deleted.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await settle();
    }

    await tester.pumpWidget(ZdmApp(state: s));
    await settle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => AppScope(state: s, child: CustomerDetail(customerId: ali))));
    await settle();
    await delete(find.textContaining('Credit note').first);
    expect(c.customers.balance(ali), 130000);
    expect(find.textContaining('Credit note'), findsNothing);
    await delete(find.text('Opening balance').first);
    expect(c.customers.balance(ali), 30000);

    nav.push(MaterialPageRoute<void>(builder: (_) => AppScope(state: s, child: const ActivityScreen())));
    await settle();
    await delete(find.text('Sale return').first);
    expect((c.customers.balance(ali), c.stock.onHand(pid, wh)), (50000, 90));
    expect(find.text('Sale return'), findsNothing);
    await tester.tap(find.text('Change log'));
    await settle();
    expect(find.textContaining('Ali Store'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
