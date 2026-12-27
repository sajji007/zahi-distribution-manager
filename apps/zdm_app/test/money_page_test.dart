import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/screens/money.dart';
import 'package:zdm_app/screens/purchase_detail.dart';
import 'package:zdm_app/screens/recovery_list.dart';
import 'package:zdm_app/screens/staff_khata.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_app/ui/widgets.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  for (final (size, tag) in [(const Size(1366, 768), 'pc'), (const Size(360, 740), 'phone')]) {
    testWidgets('cash and bank page, old balance, settlement, night count and late shops ($tag)', (tester) async {
      await tester.runAsync(() async {
        final l = FontLoader('Poppins');
        for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
          l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
        }
        await l.load();
        await (FontLoader('NotoSans')..addFont(rootBundle.load('assets/fonts/NotoSans.ttf'))).load();
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await newState(tester, setUp: true);
      s.login('owner', 'secret123');
      final c = s.core, o = s.actor!;
      final sup = c.suppliers.create(o, name: 'Fresh Foods');
      final ali = c.customers.create(o, CustomerInput(name: 'Ali Store'), openingBalance: 1030000);
      final man = c.staff.create(o, name: 'Bilal', kind: 'salesman', salary: 2000000);
      c.staff.giveMoney(o, staffId: man, amount: 100000);
      // Noor's udhaar is 40 days old.
      final noor = c.customers.create(o, CustomerInput(name: 'Noor Bakers'));
      c.customers.postOpening(o, noor, 500000, date: Clock.dateKey(DateTime.parse(c.ctx.today()).subtract(const Duration(days: 40))));
      final k = GlobalKey();
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Future<void> shot(String n) async {
        final out = Platform.environment['OUT'];
        if (out == null) return;
        await tester.runAsync(() async {
          final img = await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          File('$out/$n-$tag.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
        });
      }

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await settle();
        await tester.tap(f);
        await settle();
      }

      NavigatorState nav() => tester.state<NavigatorState>(find.byType(Navigator).first);
      Future<void> open(Widget w) async {
        nav().push(MaterialPageRoute<void>(builder: (_) => AppScope(state: s, child: w)));
        await settle();
      }

      Future<void> back() async {
        nav().pop();
        await settle();
      }

      await tester.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(state: s)));
      await settle();
      await shot('m-home');

      // Cash in bank on the home page opens the money page.
      await tap(find.text('Cash in bank'));
      expect(find.byType(MoneyScreen), findsOneWidget);
      await tap(find.byKey(const Key('real_money')));
      await tester.enterText(find.byKey(const Key('real_cash')), '30000');
      await tester.enterText(find.byKey(const Key('real_bank')), '100000');
      await settle();
      expect(find.textContaining('will be put in'), findsNWidgets(2));
      await shot('m-real');
      await tap(find.byKey(const Key('real_save')));
      expect((c.settle.money('cash'), c.settle.money('bank')), (3000000, 10000000));

      await tap(find.byKey(const Key('cash_count')));
      await tester.enterText(find.byKey(const Key('count_amount')), '29500');
      await settle();
      expect(find.text('${rs(50000)} short'), findsOneWidget);
      await shot('m-count');
      await tap(find.byKey(const Key('count_save')));
      expect((c.settle.cashCounts().single['counted'], c.settle.money('cash')), (2950000, 3000000));
      await shot('m-money');

      // A wrong amount is deleted from the list.
      await tap(find.textContaining('Bank set to the real amount').first);
      await tester.enterText(find.byKey(const Key('act_reason')), 'wrong');
      await tap(find.byKey(const Key('act_delete')));
      expect(c.settle.money('bank'), 0);
      await back();

      await open(SupplierKhataScreen(supplierId: sup));
      await tap(find.byKey(const Key('supplier_old_balance')));
      await tester.enterText(find.byKey(const Key('old_amount')), '50000');
      await settle();
      await shot('m-old');
      await tap(find.byKey(const Key('old_save')));
      expect(c.suppliers.balance(sup), 5000000);
      await back();

      await open(CustomerDetail(customerId: ali));
      await tap(find.byKey(const Key('khata_settle')));
      await tester.enterText(find.byKey(const Key('settle_amount')), '10000');
      await tester.enterText(find.byKey(const Key('settle_reason')), 'agreed');
      await settle();
      await shot('m-settle');
      await tap(find.byKey(const Key('settle_save')));
      expect(c.customers.balance(ali), 1000000);
      await tap(find.textContaining('Settlement: agreed').first);
      await tester.enterText(find.byKey(const Key('act_reason')), 'wrong');
      await tap(find.byKey(const Key('act_delete')));
      expect(c.customers.balance(ali), 1030000);
      await back();

      await open(StaffKhataScreen(staffId: man));
      await tap(find.byKey(const Key('staff_settle')));
      await tester.enterText(find.byKey(const Key('settle_amount')), '800');
      await tester.enterText(find.byKey(const Key('settle_reason')), 'agreed');
      await settle();
      await tap(find.byKey(const Key('settle_save')));
      expect(c.staff.khataBalance(man), -80000);
      await back();

      await tester.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: s)));
      await settle();
      expect(find.textContaining('1 shop(s) paid nothing for 15 days'), findsOneWidget);
      await tap(find.byKey(const Key('late_shops')));
      expect(find.byType(RecoveryListScreen), findsOneWidget);
      expect(find.text('Noor Bakers'), findsOneWidget);
      expect(find.text('Ali Store'), findsNothing);
      await shot('m-late');
      await tap(find.byKey(const Key('late_7')));
      expect(c.reports.lateDays, 7);
      await back();
      await tester.pump(const Duration(seconds: 5));

      // Everything switched off is gone.
      for (final f in ['bank_card', 'real_money', 'supplier_old_balance', 'khata_settlement', 'cash_count', 'late_payers']) {
        c.setup.setFeature(o, f, false);
      }
      await tester.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: s)));
      await settle();
      expect(find.text('Cash in bank'), findsNothing);
      expect(find.byKey(const Key('late_shops')), findsNothing);
      await tap(find.text('Cash in hand'));
      expect(find.byType(MoneyScreen), findsNothing);
      await open(SupplierKhataScreen(supplierId: sup));
      expect(find.byKey(const Key('supplier_old_balance')), findsNothing);
      await back();
      await open(CustomerDetail(customerId: ali));
      expect(find.byKey(const Key('khata_settle')), findsNothing);
      await back();
      await open(StaffKhataScreen(staffId: man));
      expect(find.byKey(const Key('staff_settle')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
