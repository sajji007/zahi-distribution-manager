import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  testWidgets('a customer who owes cannot be deleted; a deleted one can be opened and brought back', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    final c = s.core, o = s.actor!;
    final ali = c.customers.create(o, CustomerInput(name: 'Ali Store'), openingBalance: 445000);
    c.customers.create(o, CustomerInput(name: 'Bilal Store'));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await settle();
      await tester.tap(f);
      await settle();
    }

    await tester.pumpWidget(ZdmApp(state: s));
    await settle();
    tester.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: s, child: const CustomersScreen())));
    await settle();
    expect(find.byKey(const Key('cust_deleted')), findsNothing);
    await tap(find.text('Ali Store'));
    await tap(find.byKey(const Key('customer_delete')));
    expect(find.textContaining('still owes Rs 4,450'), findsOneWidget);
    expect(c.customers.get(ali)['archived'], 0);
    await tester.pump(const Duration(seconds: 8));
    await settle();

    c.sales.recordReceipt(o, customerId: ali, amount: 445000, method: 'cash');
    await tap(find.byKey(const Key('customer_delete')));
    await tap(find.text('Yes'));
    expect(c.customers.get(ali)['archived'], 1);
    await tester.pump(const Duration(seconds: 8));
    await settle();
    expect(find.text('Ali Store'), findsNothing);
    await tap(find.byKey(const Key('cust_deleted')));
    expect(find.text('Bilal Store'), findsNothing);
    await tap(find.text('Ali Store'));
    await tap(find.byKey(const Key('customer_restore')));
    expect(c.customers.get(ali)['archived'], 0);
    expect(find.byKey(const Key('customer_delete')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
