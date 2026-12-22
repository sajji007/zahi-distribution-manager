import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/screens/import_list.dart';
import 'package:zdm_app/screens/products.dart';
import 'package:zdm_app/screens/purchase_detail.dart';
import 'package:zdm_app/screens/purchases.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

void main() {
  late AppState s;
  late Actor owner;
  final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    s = (await tester.runAsync(() => AppState.memory(clock: clock)))!;
    addTearDown(s.dispose);
    s.core.setup.run(SetupInput(businessName: 'Test Traders', ownerName: 'Owner', phone: '03001234567', businessType: 'general',
        adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));
    owner = s.login('owner', 'secret123');
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(AppScope(state: s, child: MaterialApp(home: page)));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    // Further down a list on a phone.
    if (f.evaluate().isEmpty) await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [('PC', const Size(1400, 1000)), ('phone', const Size(400, 850))]) {
    testWidgets('$name: open a purchase bill, edit its rate, return goods, see the khata, delete a bill', (tester) async {
      await start(tester, size);
      final core = s.core;
      final pid = core.products.create(owner, ProductInput(name: 'Juice', sku: 'J', baseUnit: 'Piece', purchasePrice: 3000, retailPrice: 5000));
      final unit = core.products.baseUnit(pid)['id'] as String;
      final wh = core.stock.warehouses().first['id'] as String;
      final sup = core.suppliers.create(owner, name: 'Fresh Foods');
      String post(String no, int price) => core.purchases.post(owner, supplierId: sup, supplierInvoiceNo: no, warehouseId: wh,
          lines: [PurchaseLineInput(productId: pid, unitId: unit, qty: 10, price: price)]);
      post('F-1', 30000);

      await show(tester, const PurchasesScreen());
      expect(find.text('Purchase orders'), findsNothing); // off until switched on
      await tap(tester, find.textContaining('P-001', findRichText: true).first);
      await tap(tester, find.byKey(const Key('purchase_edit')));
      await tester.enterText(find.widgetWithText(TextFormField, '300').first, '30');
      await tap(tester, find.byKey(const Key('save_purchase')));
      await tester.enterText(find.byKey(const Key('ask_reason')), 'wrong rate');
      await tap(tester, find.byKey(const Key('ask_reason_ok')));
      expect(core.suppliers.balance(sup), 30000);
      final id = core.purchases.purchases().single['id'] as String;
      expect(core.purchases.purchase(id)['purchase_no'], 'P-001');

      await show(tester, PurchaseDetail(purchaseId: id));
      await tap(tester, find.byKey(const Key('purchase_return')));
      final line = core.purchases.lines(id).single['id'];
      await tester.enterText(find.byKey(Key('preturn_qty_$line')), '2');
      await tester.enterText(find.byKey(const Key('preturn_reason')), 'leaking');
      await tap(tester, find.byKey(const Key('save_preturn')));
      expect(core.stock.totalOnHand(pid), 8);
      expect(core.suppliers.balance(sup), 24000);

      final second = post('F-2', 3000);
      await show(tester, PurchaseDetail(purchaseId: second));
      await tap(tester, find.byKey(const Key('purchase_delete')));
      await tester.enterText(find.byKey(const Key('ask_reason')), 'entered twice');
      await tap(tester, find.byKey(const Key('ask_reason_ok')));
      expect(core.stock.totalOnHand(pid), 8);

      await show(tester, SupplierKhataScreen(supplierId: sup));
      expect(find.textContaining('Return to supplier: leaking', findRichText: true), findsWidgets);
      await tap(tester, find.textContaining('Purchase invoice F-1', findRichText: true).first);
      expect(find.byType(PurchaseDetail), findsOneWidget);
    });

    testWidgets('$name: khata discount, advance back and customers from a list', (tester) async {
      await start(tester, size);
      final core = s.core;
      final a = core.customers.create(owner, CustomerInput(name: 'Ali'), openingBalance: 50000);
      final b = core.customers.create(owner, CustomerInput(name: 'Bilal'), openingBalance: -20000);
      Future<void> entry(String cid, String key, String amount) async {
        await show(tester, CustomerDetail(customerId: cid));
        await tap(tester, find.byKey(Key(key)));
        await tester.enterText(find.byKey(const Key('ke_amount')), amount);
        await tester.enterText(find.byKey(const Key('ke_reason')), 'agreed');
        await tap(tester, find.byKey(const Key('ke_save')));
      }

      await entry(a, 'khata_discount', '900'); // more than the balance: refused
      expect(core.customers.balance(a), 50000);
      await entry(a, 'khata_discount', '100');
      expect(core.customers.balance(a), 40000);
      await entry(b, 'return_advance', '200');
      expect(core.customers.balance(b), 0);

      await show(tester, const CustomersScreen());
      expect(find.byKey(const Key('import_customers')), findsOneWidget);
      await show(tester, const ProductsScreen());
      expect(find.byKey(const Key('import_products')), findsOneWidget);
      final rows = core.sheetImport.customers(readSheet(utf8.encode('Name,Balance\nNoor,300\nAli,5\n')));
      await show(tester, ImportListScreen(customers: true, rows: rows));
      expect(find.textContaining('Already here'), findsOneWidget);
      await tap(tester, find.byKey(const Key('import_save')));
      expect(s.db.intOf('SELECT COUNT(*) FROM customers'), 3);
    });
  }
}
