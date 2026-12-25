import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/activity.dart';
import 'package:zdm_app/screens/insights.dart';
import 'package:zdm_app/screens/backup.dart';
import 'package:zdm_app/screens/customer_prices.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/screens/dashboard.dart';
import 'package:zdm_app/screens/expenses.dart';
import 'package:zdm_app/screens/field.dart';
import 'package:zdm_app/screens/field_team.dart';
import 'package:zdm_app/screens/cloud.dart';
import 'package:zdm_app/screens/license.dart';
import 'package:zdm_app/screens/manage.dart';
import 'package:zdm_app/screens/orders.dart';
import 'package:zdm_app/screens/products.dart';
import 'package:zdm_app/screens/purchases.dart';
import 'package:zdm_app/screens/returns.dart';
import 'package:zdm_app/screens/reports.dart';
import 'package:zdm_app/screens/sale.dart';
import 'package:zdm_app/screens/settings.dart';
import 'package:zdm_app/screens/shell.dart';
import 'package:zdm_app/screens/stock.dart';
import 'package:zdm_app/screens/stock_count.dart';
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
  testWidgets('real app and theme: every menu screen opens on PC and phone, in both languages', (tester) async {
    // Real fonts, so text widths are like on a device (the test font draws every letter as a wide square).
    await tester.runAsync(() async {
      for (final (family, files) in [
        ('Poppins', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Poppins-$w.ttf']),
        ('NotoSans', ['assets/fonts/NotoSans.ttf']),
        ('NotoNaskh', ['assets/fonts/NotoNaskhArabic.ttf']),
      ]) {
        final l = FontLoader(family);
        for (final f in files) {
          l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
        }
        await l.load();
      }
    });
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    addTearDown(tester.view.reset);
    const keys = ['dashboard', 'new_sale', 'customers', 'products', 'stock', 'purchases', 'orders', 'vehicles', 'expenses', 'water',
        'reports', 'manage', 'sync', 'backup', 'license', 'settings'];
    for (final lang in ['en', 'ur']) {
      s.setLang(lang);
      for (final (size, phone) in [(const Size(1400, 900), false), (const Size(400, 860), true)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(ZdmApp(key: UniqueKey(), state: s));
        await tester.pump();
        for (final k in keys) {
          // Pages sit inside menu groups: open the group, then its box.
          final hub = const {
            'customers': 'hub_customers', 'products': 'hub_goods', 'stock': 'hub_goods', 'purchases': 'hub_goods', 'water': 'hub_goods',
            'orders': 'hub_delivery', 'vehicles': 'hub_delivery', 'expenses': 'hub_money', 'reports': 'hub_reports',
            'manage': 'hub_settings', 'sync': 'hub_settings', 'backup': 'hub_settings', 'license': 'hub_settings', 'settings': 'hub_settings',
          }[k];
          final top = hub ?? k;
          if (phone) {
            if (find.byKey(Key('nav_$top')).evaluate().isEmpty) {
              await tester.tap(find.byKey(const Key('nav_more')));
              await tester.pump(const Duration(milliseconds: 400));
              if (find.byKey(Key('more_$top')).evaluate().isEmpty) continue;
              await tester.tap(find.byKey(Key('more_$top')));
            } else {
              await tester.tap(find.byKey(Key('nav_$top')));
            }
          } else {
            if (find.byKey(Key('nav_$top')).evaluate().isEmpty) continue;
            await tester.tap(find.byKey(Key('nav_$top')));
          }
          if (hub != null) {
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pump(const Duration(milliseconds: 400));
            if (find.byKey(Key('open_$k')).evaluate().isNotEmpty) await tester.tap(find.byKey(Key('open_$k')));
          }
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull, reason: '$k ($lang, ${phone ? 'phone' : 'pc'})');
        }
      }
    }
  });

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
      'manage': const ManageScreen(), 'dispatch': const DispatchScreen(), 'team': const TeamTodayScreen(), 'activity': const ActivityScreen(), 'insights': const InsightsScreen(), 'routes': const RoutesScreen(),
      'cloud': const CloudScreen(), 'owner_cloud': const OwnerCloudScreen(),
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

  testWidgets('credit first, then a cash sale with "Bill + old balance" clears everything', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final core = s.core;
    final pid = core.products.create(actor, ProductInput(name: 'Juice Box', sku: 'JB', baseUnit: 'Piece',
        purchasePrice: Money.fromRupees(30), retailPrice: Money.fromRupees(50), wholesalePrice: Money.fromRupees(50), distributorPrice: Money.fromRupees(50)));
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    core.stock.openingStock(actor, productId: pid, locationId: wh, baseQty: 100, unitCost: Money.fromRupees(30));
    final cid = core.customers.create(actor, CustomerInput(name: 'Bilal Store'));
    final unit = core.products.baseUnit(pid)['id'] as String;
    core.sales.createInvoice(actor, customerId: cid, kind: 'counter', locationId: wh, lines: [SaleLineInput(productId: pid, unitId: unit, qty: 4)]);
    expect(customerBalance(s, cid), Money.fromRupees(200));

    await tester.pumpWidget(host(s, SaleScreen(customerId: cid)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_line')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juice Box').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('full_payment')));
    await tester.tap(find.byKey(const Key('full_payment')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_sale')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_sale')));
    await tester.pumpAndSettle();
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

  testWidgets('cash to bank entry, activity search by bill number, credit day by day', (tester) async {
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
        lines: [SaleLineInput(productId: pid, unitId: unit, qty: 10)], payments: [PaymentInput('cash', Money.fromRupees(300))]);
    final no = s.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [inv])!['invoice_no'] as String;

    await tester.pumpWidget(host(s, const ManageScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cash_to_bank')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '200');
    await tester.tap(find.byKey(const Key('cash_bank_save')));
    await tester.pumpAndSettle();
    expect(core.ledger.balance(Acc.bank), Money.fromRupees(200));
    expect(core.ledger.balance(Acc.cash), Money.fromRupees(100));

    await tester.pumpWidget(host(s, const ActivityScreen()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qd_Today')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('act_search')), no);
    await tester.pumpAndSettle();
    expect(find.text('All days'), findsOneWidget);
    expect(find.text(no), findsWidgets);

    // New sale: type part of the name, pick the customer from the suggestions.
    await tester.pumpWidget(host(s, const SaleScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale_customer_search')), 'bil');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bilal Store').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_customer_clear')), findsOneWidget);
    // Keyboard: item code, Enter, quantity 3, Enter.
    await tester.enterText(find.byKey(const Key('sale_search')), 'JB');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale_qty')), '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_qty')), findsNothing);
    expect(find.textContaining('Rs 150'), findsWidgets);

    // Small product picture boxes when switched on in Settings.
    s.db.setSetting('sale_tiles', '1');
    await tester.pumpWidget(host(s, const SaleScreen(key: ValueKey('tiles'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cat_JB')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(host(s, const ReportsScreen(key: ValueKey('cd'), initialReport: 'credit_day')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report_error')), findsNothing);
    expect(find.text('Rs 200'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add customer: route box always shows, a new route is made right there, shop no. fills in', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    expect(s.core.routes.routes(), isEmpty);
    await tester.pumpWidget(host(s, const CustomersScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_customer')).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('c_name')), 'Abdul Aziz Karyana');
    await tester.tap(find.text('General (no route)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ New route').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new_route_name')), 'Monday Main Bazar');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Monday Main Bazar'), findsWidgets);
    await tester.tap(find.byKey(const Key('c_save')));
    await tester.pumpAndSettle();
    final c = s.db.one("SELECT * FROM customers WHERE name = 'Abdul Aziz Karyana'")!;
    expect(c['route_id'], isNotNull);
    expect(c['visit_seq'], 1);
    expect(find.textContaining('Route Monday Main Bazar #1'), findsWidgets);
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
    await tester.tap(find.byKey(Key('return_bill_${s.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [inv])!['invoice_no']}')));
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

  testWidgets('purchase order is received from its tab, stock count posts the shortage, special rate is used on sale', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final core = s.core;
    final pid = core.products.create(actor, ProductInput(name: 'Juice Box', sku: 'JB', baseUnit: 'Piece',
        purchasePrice: Money.fromRupees(30), retailPrice: Money.fromRupees(50), wholesalePrice: Money.fromRupees(50), distributorPrice: Money.fromRupees(50)));
    final unit = s.db.query('SELECT id FROM product_units WHERE product_id = ? AND is_base = 1', [pid]).single['id'] as String;
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    final sup = core.suppliers.create(actor, name: 'Fresh Foods');
    final po = core.purchases.createPO(actor, supplierId: sup,
        lines: [PurchaseLineInput(productId: pid, unitId: unit, qty: 100, price: Money.fromRupees(30))]);

    // Receive the order from the Purchase orders tab.
    await tester.pumpWidget(host(s, const PurchasesScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Purchase orders'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Fresh Foods'), findsOneWidget);
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('supplier_invoice')), 'FF-991');
    await tester.ensureVisible(find.byKey(const Key('save_purchase')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_purchase')));
    await tester.pumpAndSettle();
    expect(core.stock.onHand(pid, wh), 100);
    expect(s.db.one('SELECT status FROM purchase_orders WHERE id = ?', [po])!['status'], 'received');

    // Stock count: 97 on the shelf, 100 in the books.
    await tester.pumpWidget(host(s, StockCountScreen(locationId: wh)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start_count')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(Key('count_$pid')), '97');
    await tester.pumpAndSettle();
    expect(find.textContaining('difference -3'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('post_count')));
    await tester.tap(find.byKey(const Key('post_count')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes').last);
    await tester.pumpAndSettle();
    expect(core.stock.onHand(pid, wh), 97);
    expect(s.db.one("SELECT status FROM stock_counts")!['status'], 'posted');

    // Special rate Rs 45 for this customer.
    final cid = core.customers.create(actor, CustomerInput(name: 'Bilal Store'));
    await tester.pumpWidget(host(s, CustomerPricesScreen(customerId: cid)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_customer_price')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juice Box').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('customer_price_amount')), '45');
    await tester.tap(find.byKey(const Key('save_customer_price')));
    await tester.pumpAndSettle();
    expect(find.text(Money.format(Money.fromRupees(45))), findsOneWidget);
    expect(core.products.priceFor(pid, unit, customerId: cid), Money.fromRupees(45));
    final inv = core.sales.createInvoice(actor, customerId: cid, kind: 'counter', locationId: wh,
        lines: [SaleLineInput(productId: pid, unitId: unit, qty: 2)]);
    expect(core.sales.invoice(inv)['total'], Money.fromRupees(90));
  });

  testWidgets('barcode typed by a scanner adds its unit, and the signature is saved with the sale', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final core = s.core;
    final pid = core.products.create(actor, ProductInput(name: 'Juice Box', sku: 'JB', baseUnit: 'Piece', barcode: '8964000111',
        purchasePrice: Money.fromRupees(30), retailPrice: Money.fromRupees(50), wholesalePrice: Money.fromRupees(50), distributorPrice: Money.fromRupees(50),
        units: [const UnitDef('Carton', 24, barcode: '8964000999')]));
    final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    core.stock.openingStock(actor, productId: pid, locationId: wh, baseQty: 240, unitCost: Money.fromRupees(30));
    final cid = core.customers.create(actor, CustomerInput(name: 'Bilal Store'));

    await tester.pumpWidget(host(s, SaleScreen(customerId: cid)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_line')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pick_search')), '8964000111');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unit_0_Piece')), findsOneWidget); // Carton / Piece buttons; the piece barcode picked the piece, not the carton

    await tester.tap(find.byKey(const Key('sale_more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('proof_signature')));
    await tester.pumpAndSettle();
    final pad = tester.getCenter(find.byKey(const Key('signature_pad')));
    await tester.dragFrom(pad - const Offset(100, 0), const Offset(200, 30));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('signature_done')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.text('Signed'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sale_more_done')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_sale')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_sale')));
    await tester.pumpAndSettle();

    final inv = s.db.query('SELECT * FROM invoices').single;
    expect(core.stock.onHand(pid, wh), 239);
    final att = core.attachments.list('invoice', inv['id'] as String).single;
    expect(att['kind'], 'signature');
    final png = core.attachments.data(att['id'] as String)!;
    expect(png.sublist(1, 4), [80, 78, 71]); // "PNG"
  });

  testWidgets('company logo prints on documents, and F3 opens customers on Windows', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final actor = s.login('owner', 'secret123');
    final logo = File('android/app/src/main/res/mipmap-mdpi/ic_launcher.png').readAsBytesSync();
    expect(() => s.core.setup.setLogo(actor, [1, 2, 3, 4, 5, 6, 7, 8, 9]), throwsA(isA<ValidationError>()));
    s.core.setup.setLogo(actor, logo);
    expect(companyLogo(s.db), logo);
    await tester.pumpWidget(host(s, const SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sec_Company')));
    await tester.pumpAndSettle();
    expect(find.text('Company logo'), findsOneWidget);
    expect(find.text('Printed on invoices and receipts'), findsOneWidget);

    await tester.pumpWidget(host(s, const Shell()));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(find.byType(CustomersScreen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();
    expect(find.byType(ProductsScreen), findsOneWidget);
  });

  testWidgets('order booker phone: route visit with no-order reason, repeat order; office dispatches the order', (tester) async {
    await big(tester);
    final office = await newState(tester, setUp: true);
    final owner = office.login('owner', 'secret123');
    final oc = office.core;
    final wh = office.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
    final pid = oc.products.create(owner, ProductInput(name: 'Juice 250ml', sku: 'J25', baseUnit: 'Piece',
        purchasePrice: Money.fromRupees(40), retailPrice: Money.fromRupees(60), wholesalePrice: Money.fromRupees(60), distributorPrice: Money.fromRupees(60)));
    final unit = oc.products.baseUnit(pid)['id'] as String;
    oc.stock.openingStock(owner, productId: pid, locationId: wh, baseQty: 300, unitCost: Money.fromRupees(40));
    final staff = oc.staff.create(owner, name: 'Bilal', kind: 'salesman');
    final uid = oc.users.create(owner, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.orderBooker, pin: '1111', staffId: staff);
    final route = oc.routes.createRoute(owner, name: 'Model Town', salesmanId: staff, visitDays: '');
    final shop = oc.customers.create(owner, CustomerInput(name: 'Ahmad Store', routeId: route));
    final old = oc.orders.create(owner, customerId: shop, lines: [SaleLineInput(productId: pid, unitId: unit, qty: 12)]);
    oc.orders.approve(owner, old, wh);

    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    final phone = (await tester.runAsync(() async {
      final server = SyncServer(office.office);
      final port = await server.start(port: 0, address: null);
      try {
        final p = await AppState.memory(clock: clock);
        final qr = await office.office.startPairing(owner, deviceName: 'Bilal phone', userId: uid, host: '127.0.0.1');
        final req = await p.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>);
        final resp = await SyncClient('127.0.0.1', port).post('/zdm/pair', req);
        await p.device.finishPairing(qr, resp);
        return p;
      } finally {
        await server.stop();
      }
    }))!;
    addTearDown(phone.dispose);
    phone.login('bilal', '1111', pin: true);
    expect(phone.can(Perm.visitsCreate), isTrue);

    await tester.pumpWidget(host(phone, const RouteVisitsScreen()));
    await tester.pump();
    expect(find.text('Ahmad Store'), findsWidgets);
    await tester.tap(find.byKey(Key('visit_$shop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('visit_repeat')), findsOneWidget); // last order came with the snapshot
    await tester.tap(find.byKey(const Key('visit_no_order')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(noOrderReasons.first));
    await tester.pump();
    await tester.tap(find.byKey(const Key('no_order_save')));
    await tester.pumpAndSettle();
    expect(phone.db.query("SELECT * FROM outbox WHERE type = 'visit.log'"), hasLength(1));
    expect(phone.device.visitState(shop, oc.ctx.today()), 'no_order');

    // Repeat last order opens the order screen with the cart filled.
    await tester.tap(find.byKey(Key('visit_$shop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('visit_repeat')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Juice 250ml'), findsWidgets);
    expect(find.text('Rs 720'), findsWidgets); // 12 × Rs 60, as last time
    await tester.pumpWidget(const SizedBox()); // close the pushed order screen

    await tester.pumpWidget(host(phone, const MyDeliveriesScreen()));
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Office: the approved order goes on the van from the dispatch screen.
    final van = oc.vehicles.create(owner, number: 'LES-11');
    await tester.pumpWidget(host(office, const DispatchScreen()));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Ahmad Store'), findsWidgets);
    await tester.tap(find.text('Ahmad Store').first);
    await tester.pump();
    await tester.tap(find.byKey(const Key('dispatch_go')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes').last);
    await tester.pumpAndSettle();
    final o = office.db.one('SELECT status, vehicle_id, loading_id FROM orders WHERE id = ?', [old])!;
    expect(o['status'], 'loaded');
    expect(o['vehicle_id'], van);
    expect(o['loading_id'], isNotNull);

    await tester.pumpWidget(host(office, const TeamTodayScreen()));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('text size setting changes the app text scale', (tester) async {
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    s.setTextScale(1.3);
    await tester.pumpWidget(ZdmApp(state: s));
    await tester.pump();
    final ctx = tester.element(find.byType(Scaffold).first);
    expect(MediaQuery.textScalerOf(ctx).scale(10), closeTo(13, .5));
  });
  testWidgets('own Cloudflare setup opens from ZDM Cloud with the token box', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    await tester.pumpWidget(host(s, const CloudScreen()));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cf_setup')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cf_token')), findsOneWidget);
    expect(find.byKey(const Key('cf_run')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cf_token')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('menu groups open their pages; a feature switched off disappears', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    await tester.pumpWidget(host(s, const Shell()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav_hub_reports')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open_insights')), findsOneWidget);
    await tester.tap(find.byKey(const Key('open_reports')));
    await tester.pumpAndSettle();
    expect(find.byType(ReportsScreen), findsOneWidget);
    s.setFeature('insights', false);
    await tester.pumpWidget(host(s, Shell(key: UniqueKey())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav_hub_reports')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open_insights')), findsNothing);
    expect(find.byKey(const Key('open_reports')), findsOneWidget);
  });

  testWidgets('owner phone: office data copy opens every office screen, view only', (tester) async {
    await big(tester);
    final s = await newState(tester, setUp: true);
    final owner = s.login('owner', 'secret123');
    s.core.customers.create(owner, CustomerInput(name: 'Copy Shop'));
    final bytes = s.office.mirrorBytes();
    final f = File('${Directory.systemTemp.createTempSync('ov').path}/o.zdb')..writeAsBytesSync(bytes);
    final view = (await tester.runAsync(() => s.openOfficeView(path: f.path)))!;
    addTearDown(view.dispose);
    expect(view.viewOnly, isTrue);
    expect(view.isFieldDevice, isFalse);
    expect(view.core.customers.listFor(view.actor!).map((c) => c['name']), contains('Copy Shop'));
    expect(() => view.core.customers.create(view.actor!, CustomerInput(name: 'New')), throwsA(isA<ReadOnlyMode>()));
    await tester.pumpWidget(host(view, const Shell()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nav_hub_reports')), findsOneWidget);
    expect(find.byKey(const Key('nav_hub_customers')), findsOneWidget);
  });
}
