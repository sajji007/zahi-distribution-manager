// Renders the main screens to PNG files for a visual check of the design.
// Run: flutter test --update-goldens shots/shots_test.dart
// Not part of the normal test run.
import 'dart:io';

import 'package:flutter/painting.dart' show debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

final clock = FixedClock(DateTime.utc(2026, 12, 14, 6));

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  await load('Poppins', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Poppins-$w.ttf']);
  await load('NotoSans', ['assets/fonts/NotoSans.ttf']);
  await load('NotoNaskh', ['assets/fonts/NotoNaskhArabic.ttf']);
  await load('MaterialIcons', ['/opt/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  await load('Noto Color Emoji', ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf']);
}

Future<AppState> seeded(WidgetTester tester) async {
  final s = (await tester.runAsync(() => AppState.memory(clock: clock)))!;
  s.core.setup.run(SetupInput(
      businessName: 'Al Noor Traders', ownerName: 'Sajjad', phone: '03001234567', businessType: 'beverages',
      adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main Warehouse'));
  final a = s.login('owner', 'secret123');
  final c = s.core;
  final wh = s.db.query('SELECT id FROM locations WHERE type = ?', ['warehouse']).first['id'] as String;
  final items = [
    ('Pepsi 1.5L', 'Drinks', 150, 180, 240),
    ('Mineral Water 500ml', 'Water', 25, 40, 600),
    ('Lays Masala Chips', 'Snacks', 40, 50, 300),
    ('Fresh Milk 1L', 'Dairy', 200, 230, 80),
    ('Tapal Tea 190g', 'Tea', 380, 420, 6),
    ('Rio Biscuit', 'Snacks', 20, 25, 500),
    ('Dalda Cooking Oil 1L', 'Grocery', 520, 560, 40),
    ('Surf Excel 1kg', 'Grocery', 560, 600, 0),
    ('Sprite 1.5L', 'Drinks', 150, 180, 120),
    ('Nestle Juice 200ml', 'Drinks', 45, 60, 260),
  ];
  final ids = <String>[];
  for (final (n, cat, cost, price, open) in items) {
    final id = c.products.create(a, ProductInput(name: n, sku: n.substring(0, 3).toUpperCase() + '${ids.length}', baseUnit: 'Piece', category: cat,
        purchasePrice: Money.fromRupees(cost), retailPrice: Money.fromRupees(price), wholesalePrice: Money.fromRupees(price - 5),
        distributorPrice: Money.fromRupees(price - 10), minStock: 10));
    if (open > 0) c.stock.openingStock(a, productId: id, locationId: wh, baseQty: open, unitCost: Money.fromRupees(cost));
    ids.add(id);
  }
  final custs = [
    for (final (i, n) in ['Bilal General Store', 'Madina Karyana', 'Ali Traders', 'Rehman Super Mart', 'Shah Jee Store', 'Noor Bakers'].indexed)
      c.customers.create(a, CustomerInput(name: n, mobile: '0300${1234560 + i * 7}'))
  ];
  String unit(String pid) => c.products.baseUnit(pid)['id'] as String;
  for (var day = 6; day >= 0; day--) {
    clock.set(DateTime.utc(2026, 12, 14 - day, 6));
    for (var k = 0; k < 2 + (day * 7 % 4); k++) {
      const pool = [0, 1, 2, 3, 5, 8, 9];
      final p1 = ids[pool[(day + k) % 7]], p2 = ids[pool[(day * 3 + k + 1) % 7]];
      final q = 2 + (day * 5 + k * 3) % 5;
      c.sales.createInvoice(a, customerId: custs[(day + k) % custs.length], kind: 'counter', locationId: wh,
          lines: [SaleLineInput(productId: p1, unitId: unit(p1), qty: q), SaleLineInput(productId: p2, unitId: unit(p2), qty: q + 2)],
          payments: k.isEven ? [PaymentInput('cash', Money.fromRupees(100))] : []);
    }
  }
  clock.set(DateTime.utc(2026, 12, 14, 6));
  if (Platform.environment['SHOTS_DARK'] == '1') s.db.setSetting('ui_theme', 'dark');
  if (Platform.environment['SHOTS_LOOK'] != null) s.db.setSetting('ui_look', Platform.environment['SHOTS_LOOK']!);
  return s;
}

Future<void> shot(WidgetTester tester, AppState s, String name, Size size, {Widget? home, bool login = true}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  await tester.pumpWidget(home == null ? ZdmApp(state: s) : AppScope(state: s, child: home));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(find.byType(home == null ? ZdmApp : AppScope).first, matchesGoldenFile('out/$name.png'));
}

const phone = Size(400, 860);
const pc = Size(1440, 900);

void main() {
  setUpAll(loadFonts);

  testWidgets('screens', (tester) async {
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    addTearDown(tester.view.reset);
    final s = await seeded(tester);
    final names = (Platform.environment['SHOTS'] ?? '').split(',').where((e) => e.isNotEmpty).toSet();
    bool want(String n) => names.isEmpty || names.contains(n);

    Future<void> tap(String key) async {
      await tester.tap(find.byKey(Key(key)).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    s.logout();
    if (want('login')) {
      await shot(tester, s, 'login_phone', phone);
      await shot(tester, s, 'login_pc', pc);
    }
    s.login('owner', 'secret123');
    for (final (key, nav) in [
      ('dashboard', null),
      ('products', 'nav_products'),
      ('customers', 'nav_customers'),
      ('new_sale', 'nav_new_sale'),
      ('stock', 'nav_stock'),
      ('reports', 'nav_reports'),
      ('settings', 'nav_settings'),
      ('purchases', 'nav_purchases'),
      ('orders', 'nav_orders'),
      ('vehicles', 'nav_vehicles'),
      ('expenses', 'nav_expenses'),
      ('manage', 'nav_manage'),
      ('sync', 'nav_sync'),
      ('backup', 'nav_backup'),
      ('license', 'nav_license'),
    ]) {
      if (!want(key)) continue;
      tester.view.physicalSize = pc * 2;
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(ZdmApp(state: s));
      await tester.pump();
      if (nav != null) await tap(nav);
      await expectLater(find.byType(ZdmApp), matchesGoldenFile('out/${key}_pc.png'));
      tester.view.physicalSize = phone * 2;
      await tester.pump(const Duration(milliseconds: 400));
      if (nav != null && find.byKey(Key(nav)).evaluate().isEmpty) {
        await tap('nav_more');
        await tap('more_$key');
      }
      await tester.pump(const Duration(milliseconds: 400));
      await expectLater(find.byType(ZdmApp), matchesGoldenFile('out/${key}_phone.png'));
    }
    for (final hub in ['hub_customers', 'hub_goods', 'hub_settings']) {
      if (!want(hub)) continue;
      tester.view.physicalSize = pc * 2;
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(ZdmApp(state: s));
      await tester.pump();
      await tap('nav_$hub');
      await expectLater(find.byType(ZdmApp), matchesGoldenFile('out/${hub}_pc.png'));
      tester.view.physicalSize = phone * 2;
      await tester.pump(const Duration(milliseconds: 400));
      if (find.byKey(Key('nav_$hub')).evaluate().isEmpty) {
        await tap('nav_more');
        await tap('more_$hub');
      } else {
        await tap('nav_$hub');
      }
      await expectLater(find.byType(ZdmApp), matchesGoldenFile('out/${hub}_phone.png'));
    }
    for (final (hub, page) in [('hub_settings', 'settings'), ('hub_customers', 'recovery_list'), ('hub_reports', 'reports')]) {
      if (!want('in_$page')) continue;
      tester.view.physicalSize = pc * 2;
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(ZdmApp(state: s));
      await tester.pump();
      await tap('nav_$hub');
      await tap('open_$page');
      await expectLater(find.byType(ZdmApp), matchesGoldenFile('out/${page}_in_hub_pc.png'));
    }
    if (want('more')) {
      tester.view.physicalSize = phone * 2;
      await tester.pumpWidget(ZdmApp(state: s));
      await tester.pump();
      await tap('nav_more');
      await expectLater(find.byType(ZdmApp), matchesGoldenFile('out/more_phone.png'));
    }
    if (want('setup')) {
      final fresh = (await tester.runAsync(() => AppState.memory(clock: clock)))!;
      await shot(tester, fresh, 'setup_phone', phone);
      await shot(tester, fresh, 'setup_pc', pc);
    }
  });

  testWidgets('paired owner phone', (tester) async {
    if ((Platform.environment['SHOTS'] ?? '').isNotEmpty && !(Platform.environment['SHOTS'] ?? '').contains('paired')) return;
    addTearDown(tester.view.reset);
    final s = await seeded(tester);
    s.db.setSetting('sync_key', 'shot');
    s.db.setSetting('sync_device_id', 'shot-phone');
    s.db.setSetting('sync_office_host', '192.168.1.5');
    s.db.setSetting('lan_auto_sync', 'off');
    s.login('owner', 'secret123');
    await shot(tester, s, 'paired_owner_phone', phone);
  });
}
