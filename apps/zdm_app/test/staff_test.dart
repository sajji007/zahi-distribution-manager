import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/screens/manage.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

void main() {
  for (final (name, size) in [('PC', const Size(1400, 1000)), ('phone', const Size(400, 850))]) {
    testWidgets('$name: add staff, give money, month-end salary cuts it', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = (await tester.runAsync(() => AppState.memory(clock: FixedClock(DateTime.utc(2026, 12, 30, 5)))))!;
      addTearDown(s.dispose);
      s.core.setup.run(SetupInput(businessName: 'T', ownerName: 'Owner', phone: '03001234567', businessType: 'general',
          adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));
      s.login('owner', 'secret123');
      Future<void> tap(String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(AppScope(state: s, child: const MaterialApp(home: StaffScreen())));
      await tester.pumpAndSettle();
      await tap('add_staff');
      await tester.enterText(find.byKey(const Key('staff_name')), 'Asif');
      await tester.enterText(find.byKey(const Key('staff_salary')), '30000');
      await tap('staff_save');
      await tap('staff_Asif');
      await tap('staff_give');
      await tester.enterText(find.byKey(const Key('give_amount')), '8000');
      await tap('give_save');
      await tap('staff_pay_salary');
      expect(find.text('Left to pay: Rs 22,000'), findsOneWidget);
      await tap('sal_save');
      final id = s.core.staff.all().single['id'] as String;
      expect(s.core.staff.khataBalance(id), 0);
      expect(s.core.ledger.balance(Acc.cash), -3000000);
      // Asked again for the same month: nothing left.
      await tap('staff_pay_salary');
      expect(find.text('Left to pay: Rs 0'), findsOneWidget);
      await tap('sal_save');
      expect(s.core.ledger.balance(Acc.cash), -3000000);
      expect(find.byKey(const Key('sal_save')), findsOneWidget);
    });
  }
}
