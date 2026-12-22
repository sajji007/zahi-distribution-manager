import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/purchases.dart';

import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  for (final (name, size) in [('PC', const Size(1400, 1000)), ('phone', const Size(430, 1100))]) {
    testWidgets('$name: main jobs open from the home page', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await newState(tester, setUp: true);
      s.login('owner', 'secret123');
      final c = s.core, o = s.actor!;
      final sup = c.suppliers.create(o, name: 'Fresh Foods', openingBalance: 500000);
      final cus = c.customers.create(o, CustomerInput(name: 'Ali Store'));
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await settle();
      }

      Finder quick(String k) => find.byKey(Key('quick_$k'));
      await tester.pumpWidget(ZdmApp(state: s));
      await settle();
      for (final k in ['new_sale', 'receive_payment', 'customers', 'orders', 'add_purchase', 'suppliers', 'pay_supplier', 'stock',
          'products', 'expenses', 'staff_salary', 'reports']) {
        expect(quick(k), findsOneWidget, reason: k);
      }

      await tap(quick('pay_supplier'));
      await tap(find.text('Fresh Foods').last);
      await tester.enterText(find.byType(TextFormField).first, '2000');
      await tap(find.text('Save'));
      expect(c.suppliers.balance(sup), 300000);

      await tap(quick('receive_payment'));
      await tap(find.text('Ali Store').last);
      expect(find.textContaining('Ali Store'), findsWidgets);
      await tap(find.text('Cancel'));
      expect(c.customers.balance(cus), 0);

      await tap(quick('add_purchase'));
      expect(find.byType(PurchaseForm), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle();

      await tap(quick('suppliers'));
      expect(find.text('Add supplier'), findsOneWidget);
      expect(find.text('Fresh Foods'), findsOneWidget);

      // Purchases switched off: its buttons go too.
      c.setup.setFeature(o, 'purchases', false);
      await tester.pumpWidget(ZdmApp(key: UniqueKey(), state: s));
      await settle();
      for (final k in ['add_purchase', 'suppliers', 'pay_supplier']) {
        expect(quick(k), findsNothing, reason: k);
      }
      expect(quick('new_sale'), findsOneWidget);
    });
  }
}
