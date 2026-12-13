import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/backup.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/screens/dashboard.dart';
import 'package:zdm_app/screens/expenses.dart';
import 'package:zdm_app/screens/field.dart';
import 'package:zdm_app/screens/license.dart';
import 'package:zdm_app/screens/manage.dart';
import 'package:zdm_app/screens/orders.dart';
import 'package:zdm_app/screens/products.dart';
import 'package:zdm_app/screens/purchases.dart';
import 'package:zdm_app/screens/returns.dart';
import 'package:zdm_app/screens/reports.dart';
import 'package:zdm_app/screens/sale.dart';
import 'package:zdm_app/screens/settings.dart';
import 'package:zdm_app/screens/stock.dart';
import 'package:zdm_app/screens/sync.dart';
import 'package:zdm_app/screens/vehicles.dart';
import 'package:zdm_app/screens/water.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));

Future<AppState> newState(WidgetTester tester, {bool setUp = false}) async {
  final s = (await tester.runAsync(() => AppState.memory(clock: clock)))!;
  addTearDown(s.dispose);
  if (setUp) {
    s.core.setup.run(SetupInput(
        businessName: 'Test Traders', ownerName: 'Sajid', phone: '03001234567', businessType: 'general',
        adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main Warehouse'));
  }
  return s;
}

Widget host(AppState s, Widget page) => AppScope(state: s, child: MaterialApp(home: page));

Future<void> big(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('setup wizard creates the company and shows the login screen', (tester) async {
    await big(tester);
    final s = await newState(tester);
    await tester.pumpWidget(ZdmApp(state: s));
    expect(find.byKey(const Key('business')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('business')), 'Al Noor Water');
    await tester.enterText(find.byKey(const Key('owner')), 'Sajid');
    await tester.enterText(find.byKey(const Key('phone')), '03001234567');
    for (final i in [0, 1]) {
      await tester.ensureVisible(find.byKey(Key('wizard_next_$i')));
    await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('wizard_next_$i')));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byKey(const Key('password')), 'secret123');
    await tester.enterText(find.byKey(const Key('password2')), 'secret123');
    await tester.ensureVisible(find.byKey(const Key('wizard_next_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('wizard_next_2')));
    await tester.pumpAndSettle();

    expect(find.text('I have written it down'), findsOneWidget);
    expect(s.core.setup.isSetUp, isTrue);
    expect(s.core.setup.company()['business_name'], 'Al Noor Water');
    await tester.tap(find.text('I have written it down'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login_user')), findsOneWidget);

    // Wrong password is refused, right one opens the app.
    await tester.enterText(find.byKey(const Key('login_user')), 'owner');
    await tester.enterText(find.byKey(const Key('login_secret')), 'wrong-pass');
    await tester.tap(find.byKey(const Key('login_button')));
    await tester.pumpAndSettle();
    expect(s.actor, isNull);
    await tester.enterText(find.byKey(const Key('login_secret')), 'secret123');
    await tester.tap(find.byKey(const Key('login_button')));
    await tester.pumpAndSettle();
    expect(s.actor?.roleName, 'Owner');
    expect(find.byKey(const Key('login_user')), findsNothing);
  });

  testWidgets('every owner screen opens without errors', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    final pages = <String, Widget>{
      'dashboard': const DashboardScreen(), 'sale': const SaleScreen(), 'customers': const CustomersScreen(),
      'products': const ProductsScreen(), 'stock': const StockScreen(), 'purchases': const PurchasesScreen(),
      'orders': const OrdersScreen(), 'vehicles': const VehiclesScreen(), 'expenses': const ExpensesScreen(),
      'water': const WaterScreen(), 'reports': const ReportsScreen(), 'sync': const SyncScreen(),
      'backup': const BackupScreen(), 'license': const LicenseScreen(), 'settings': const SettingsScreen(),
      'manage': const ManageScreen(),
    };
    for (final lang in ['en', 'ur']) {
      s.setLang(lang);
      for (final e in pages.entries) {
        await tester.pumpWidget(host(s, Directionality(textDirection: lang == 'ur' ? TextDirection.rtl : TextDirection.ltr, child: e.value)));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '${e.key} ($lang)');
        expect(find.byType(Scaffold), findsWidgets, reason: e.key);
      }
    }
  });

  testWidgets('add a product with opening stock from the products screen', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    await tester.pumpWidget(host(s, const ProductsScreen()));
    await tester.tap(find.byKey(const Key('add_product')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('p_name')), 'Mineral Water 1.5L');
    await tester.enterText(find.byKey(const Key('p_sku')), 'MW15');
    await tester.enterText(find.byKey(const Key('p_unit')), 'Bottle');
    await tester.enterText(find.byKey(const Key('p_cost')), '40');
    await tester.enterText(find.byKey(const Key('p_retail')), '60');
    await tester.enterText(find.byKey(const Key('p_opening')), '120');
    await tester.tap(find.byKey(const Key('p_save')));
    await tester.pumpAndSettle();

    final p = s.db.query("SELECT * FROM products WHERE sku = 'MW15'").single;
    expect(p['retail_price'], 6000); // Rs 60.00 in paisa
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    expect(s.core.stock.onHand(p['id'] as String, wh), 120);
    expect(find.text('Mineral Water 1.5L'), findsOneWidget);
  });

  testWidgets('counter sale from the sale screen reduces stock and records cash', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final core = s.core;
    final pid = core.products.create(actor, ProductInput(name: 'Juice Box', sku: 'JB', baseUnit: 'Piece',
        purchasePrice: Money.fromRupees(30), retailPrice: Money.fromRupees(50), wholesalePrice: Money.fromRupees(50), distributorPrice: Money.fromRupees(50)));
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    core.stock.openingStock(actor, productId: pid, locationId: wh, baseQty: 100, unitCost: Money.fromRupees(30));
    final cid = core.customers.create(actor, CustomerInput(name: 'Bilal Store'));

    await tester.pumpWidget(host(s, SaleScreen(customerId: cid)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_line')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juice Box').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('qty_0')), '10');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale_cash')), '500');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_sale')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_sale')));
    await tester.pumpAndSettle();

    final inv = s.db.query('SELECT * FROM invoices').single;
    expect(inv['total'], Money.fromRupees(500));
    expect(core.stock.onHand(pid, wh), 90);
    expect(customerBalance(s, cid), 0);
  });

  testWidgets('paired phone shows its vehicle stock and sends a closing', (tester) async {
    await big(tester);
    final office = await newState(tester, setUp: true);
    final owner = office.login('owner', 'secret123');
    final oc = office.core;
    final wh = office.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    final pid = oc.products.create(owner, ProductInput(name: 'Water 19L', sku: 'W19', baseUnit: 'Bottle',
        purchasePrice: Money.fromRupees(60), retailPrice: Money.fromRupees(120), wholesalePrice: Money.fromRupees(120), distributorPrice: Money.fromRupees(120)));
    oc.stock.openingStock(owner, productId: pid, locationId: wh, baseQty: 200, unitCost: Money.fromRupees(60));
    final staff = oc.staff.create(owner, name: 'Asif', kind: 'salesman');
    final uid = oc.users.create(owner, username: 'asif', displayName: 'Asif', role: DefaultRoles.salesman, pin: '4321', staffId: staff);
    final vehicle = oc.vehicles.create(owner, number: 'LEA-77', salesmanId: staff);
    final ld = oc.vehicles.createLoading(owner, vehicleId: vehicle, warehouseId: wh,
        lines: [LoadLine(pid, oc.products.baseUnit(pid)['id'] as String, 50)]);
    oc.vehicles.confirmLoading(owner, ld);

    // The test framework replaces real HTTP with a fake; this test talks to
    // a real local sync server, so it uses the real client.
    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    final phone = (await tester.runAsync(() async {
      final server = SyncServer(office.office);
      final port = await server.start(port: 0, address: null);
      try {
        final p = await AppState.memory(clock: clock);
        final qr = await office.office.startPairing(owner, deviceName: 'Asif phone', userId: uid, vehicleId: vehicle, host: '127.0.0.1');
        final req = await p.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>);
        final resp = await SyncClient('127.0.0.1', port).post('/zdm/pair', req);
        await p.device.finishPairing(qr, resp);
        return p;
      } finally {
        await server.stop();
      }
    }))!;
    addTearDown(phone.dispose);
    expect(phone.isFieldDevice, isTrue);
    phone.login('asif', '4321', pin: true);

    await tester.pumpWidget(host(phone, const FieldTodayScreen()));
    await tester.pump();
    expect(find.text('Water 19L'), findsOneWidget);
    expect(phone.device.available(pid), 50);

    await tester.pumpWidget(host(phone, const FieldExpenseScreen()));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(host(phone, const FieldClosingScreen()));
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.tap(find.byKey(const Key('submit_closing')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes').last);
    await tester.pumpAndSettle();
    expect(phone.db.query("SELECT * FROM outbox WHERE type = 'closing.submit'"), hasLength(1));
  });

  testWidgets('every report runs on real data, and the manage screen saves routes, staff, schemes and journals', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final core = s.core;
    final pid = core.products.create(actor, ProductInput(name: 'Juice Box', sku: 'JB', baseUnit: 'Piece',
        purchasePrice: Money.fromRupees(30), retailPrice: Money.fromRupees(50), wholesalePrice: Money.fromRupees(50), distributorPrice: Money.fromRupees(50)));
    final unit = s.db.query('SELECT id FROM product_units WHERE product_id = ? AND is_base = 1', [pid]).single['id'] as String;
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    core.stock.openingStock(actor, productId: pid, locationId: wh, baseQty: 100, unitCost: Money.fromRupees(30));
    final cid = core.customers.create(actor, CustomerInput(name: 'Bilal Store'));
    core.vehicles.create(actor, number: 'LES-123');
    core.sales.createInvoice(actor, customerId: cid, kind: 'counter', locationId: wh,
        lines: [SaleLineInput(productId: pid, unitId: unit, qty: 10)], payments: [PaymentInput('cash', Money.fromRupees(300))]);

    for (final key in ReportsScreen.keys) {
      await tester.pumpWidget(host(s, ReportsScreen(key: ValueKey(key), initialReport: key)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: key);
      expect(find.byKey(const Key('report_error')), findsNothing, reason: key);
    }
    // The balance sheet must balance after a part-paid sale.
    await tester.pumpWidget(host(s, const ReportsScreen(key: ValueKey('bs2'), initialReport: 'bs')));
    await tester.pump();
    expect(find.text('balanced'), findsOneWidget);
    expect(find.text('NOT BALANCED'), findsNothing);

    // Staff, route, scheme and a capital journal through the screens' own services.
    final sm = core.staff.create(actor, name: 'Asif', kind: 'salesman', salesCommissionBp: 200);
    final rid = core.routes.createRoute(actor, name: 'Gulberg', salesmanId: sm, visitDays: '1,4');
    core.routes.setVisitSequence(actor, rid, [cid]);
    core.schemes.create(actor, name: '10+1', type: 'buy_x_get_y', productId: pid, buyBaseQty: 10, freeBaseQty: 1,
        startDate: '2026-12-01', endDate: '2026-12-31');
    core.ledger.manualJournal(actor, date: '2026-12-12', memo: 'Owner capital',
        lines: [JLine.dr(Acc.cash, Money.fromRupees(5000)), JLine.cr(Acc.capital, Money.fromRupees(5000))]);

    await tester.pumpWidget(host(s, const ManageScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Gulberg'), findsOneWidget);
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Asif'), findsOneWidget);
    await tester.tap(find.text('Schemes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Buy 10 get 1 free'), findsOneWidget);
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Owner capital'), 300, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('Owner capital'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final tb = core.ledger.trialBalance();
    expect(tb.fold<int>(0, (a, r) => a + (r['debit'] as int)), tb.fold<int>(0, (a, r) => a + (r['credit'] as int)));
  });

  testWidgets('sales return from the customer: good stock back, damaged kept apart, khata credited', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final core = s.core;
    final pid = core.products.create(actor, ProductInput(name: 'Juice Box', sku: 'JB', baseUnit: 'Piece',
        purchasePrice: Money.fromRupees(30), retailPrice: Money.fromRupees(50), wholesalePrice: Money.fromRupees(50), distributorPrice: Money.fromRupees(50)));
    final unit = s.db.query('SELECT id FROM product_units WHERE product_id = ? AND is_base = 1', [pid]).single['id'] as String;
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    core.stock.openingStock(actor, productId: pid, locationId: wh, baseQty: 100, unitCost: Money.fromRupees(30));
    final cid = core.customers.create(actor, CustomerInput(name: 'Bilal Store'));
    final inv = core.sales.createInvoice(actor, customerId: cid, kind: 'counter', locationId: wh,
        lines: [SaleLineInput(productId: pid, unitId: unit, qty: 10)]);
    expect(customerBalance(s, cid), Money.fromRupees(500));
    final line = s.db.query('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv]).single['id'] as String;

    await tester.pumpWidget(host(s, SalesReturnScreen(customerId: cid)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('return_invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Rs').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(Key('return_qty_$line')), '3');
    await tester.enterText(find.byKey(const Key('return_reason')), 'Leaking packs');
    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Damaged').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_return')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_return')));
    await tester.pumpAndSettle();

    expect(s.db.query('SELECT * FROM sales_returns').length, 1);
    expect(core.stock.onHand(pid, wh), 90); // damaged packs do not go back to sellable stock
    expect(core.stock.onHand(pid, core.stock.systemLocation('damaged')), 3);
    expect(customerBalance(s, cid), Money.fromRupees(350));
  });
}
