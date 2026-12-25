import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/screens/reports.dart';
import 'package:zdm_app/screens/returns.dart';
import 'package:zdm_app/screens/sale.dart';
import 'package:zdm_app/screens/settings.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show host, newState;

/// User permission "see customer credit" (1.4.19): without it no screen shows
/// what a customer owes, and work goes on as before.
void main() {
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  /// No text on the page tells the balance (Rs 7,777 before, or after work).
  void clean(WidgetTester t, String where) {
    final texts = [
      for (final w in t.widgetList<RichText>(find.byType(RichText))) w.text.toPlainText(),
    ];
    for (final x in texts) {
      expect(RegExp(r'7,777|8,197|7,677|Balance|owes|Previous').hasMatch(x), isFalse, reason: '$where: $x');
    }
    expect(t.takeException(), isNull, reason: where);
  }

  (String, String) data(AppState s) {
    final o = s.actor!, c = s.core;
    final p = c.products.create(o, ProductInput(sku: 'MILK', name: 'Milk', baseUnit: 'Pack', purchasePrice: 30000, retailPrice: 42000, wholesalePrice: 42000, distributorPrice: 42000));
    c.stock.openingStock(o, productId: p, locationId: c.stock.warehouses().first['id'] as String, baseQty: 100, unitCost: 30000);
    final staff = c.staff.create(o, name: 'Asif', kind: 'salesman');
    final shop = c.customers.create(o, CustomerInput(name: 'Ali Store', mobile: '03001234567', salesmanId: staff), openingBalance: 777700);
    return (shop, c.users.create(o, username: 'asif', displayName: 'Asif', role: DefaultRoles.salesman, password: 'secret123', staffId: staff));
  }

  testWidgets('owner unticks the credit for one user on the user page', (t) async {
    final s = await newState(t, setUp: true);
    s.login('owner', 'secret123');
    final (_, uid) = data(s);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1400, 6000);
    await t.pumpWidget(host(s, const SettingsScreen()));
    await settle(t);
    final users = find.text('Users');
    if (find.byKey(const Key('user_asif')).evaluate().isEmpty) {
      await t.tap(users.first);
      await settle(t);
    }
    await t.tap(find.byKey(const Key('user_asif')));
    await settle(t);
    final tick = find.byKey(const Key('perm_balance'));
    expect(t.widget<CheckboxListTile>(tick).value, isTrue);
    await t.tap(tick);
    await settle(t);
    await t.tap(find.byKey(const Key('edit_user_save')));
    await settle(t);
    expect(s.core.users.access(uid).denied, [Perm.balanceView]);
    expect(s.core.users.actorFor(uid).can(Perm.balanceView), isFalse);
  });

  testWidgets('PC: customers, khata, sale, return and reports without the credit', (t) async {
    final s = await newState(t, setUp: true);
    final o = s.login('owner', 'secret123');
    final (shop, _) = data(s);
    final m = s.core.users.create(o, username: 'manager', displayName: 'M', role: DefaultRoles.manager, password: 'secret123');
    final p = s.db.one('SELECT id FROM products')!['id'] as String;
    s.core.sales.createInvoice(o, customerId: shop, kind: 'counter', locationId: s.core.stock.warehouses().first['id'] as String,
        lines: [SaleLineInput(productId: p, unitId: s.core.products.baseUnit(p)['id'] as String, qty: 1)]);
    s.core.users.setRole(o, m, DefaultRoles.manager, denied: [Perm.balanceView]);
    s.login('manager', 'secret123');
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1400, 1600);
    final report = [for (final k in ReportsScreen.keys) if (const ['top_customers', 'dormant_15', 'credit_day'].contains(k)) k];
    for (final (name, page) in <(String, Widget)>[
      ('customers', const CustomersScreen()), ('khata', CustomerDetail(customerId: shop)), ('sale', SaleScreen(customerId: shop)),
      ('return', SalesReturnScreen(customerId: shop)), for (final r in report) (r, ReportsScreen(initialReport: r)),
    ]) {
      await t.pumpWidget(host(s, KeyedSubtree(key: UniqueKey(), child: page)));
      await settle(t);
      clean(t, name);
      if (name == 'khata') {
        // The bills are there, and open.
        await t.tap(find.text('INV-001'));
        await settle(t);
        expect(find.byKey(const Key('bill_items')), findsOneWidget);
        clean(t, 'bill');
        await t.tap(find.text('Cancel'));
        await settle(t);
      }
    }
    // The owner sees all of it.
    s.login('owner', 'secret123');
    await t.pumpWidget(host(s, KeyedSubtree(key: UniqueKey(), child: CustomerDetail(customerId: shop))));
    await settle(t);
    expect(find.textContaining('8,197'), findsWidgets);
  });

  testWidgets('salesman phone: shops, sale and payment without the credit; extra cash is not lost', (t) async {
    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    final pc = await newState(t, setUp: true);
    final o = pc.login('owner', 'secret123');
    final (shop, uid) = data(pc);
    pc.core.users.setRole(o, uid, DefaultRoles.salesman, denied: [Perm.balanceView]);
    final phone = await newState(t);
    final server = SyncServer(pc.office);
    late SyncClient c;
    Future<void> sync() async => phone.device.handleReply(await c.post('/zdm/sync', await phone.device.buildMessage()));
    await t.runAsync(() async {
      final port = await server.start(port: 0);
      final qr = await pc.office.startPairing(o, deviceName: 'P', userId: uid, host: '127.0.0.1', port: port);
      c = SyncClient('127.0.0.1', port);
      await phone.device.finishPairing(qr, await c.post('/zdm/pair', await phone.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>)));
      await sync();
    });
    phone.login('asif', 'secret123');
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(420, 900);
    await t.pumpWidget(ZdmApp(key: UniqueKey(), state: phone));
    await settle(t);
    clean(t, 'home');
    await t.pumpWidget(host(phone, const CustomersScreen()));
    await settle(t);
    expect(find.text('Ali Store'), findsWidgets);
    clean(t, 'customers');
    await t.tap(find.text('Ali Store').first);
    await settle(t);
    clean(t, 'khata');
    await t.tap(find.byKey(const Key('sale_for_customer')));
    await settle(t);
    await t.tap(find.byKey(const Key('add_MILK')));
    await settle(t);
    await t.tap(find.byKey(const Key('sale_next')));
    await settle(t);
    await t.enterText(find.byKey(const Key('sale_cash')), '520'); // the bill is 420
    await settle(t);
    clean(t, 'payment');
    expect(find.text('Extra, goes to khata'), findsOneWidget);
    await t.tap(find.byKey(const Key('save_sale')));
    await settle(t);
    clean(t, 'saved');
    await t.runAsync(sync);
    expect(pc.core.customers.balance(shop), 767700);
    await t.runAsync(server.stop);
  });
}
