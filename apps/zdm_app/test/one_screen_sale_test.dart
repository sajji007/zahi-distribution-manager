import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/activity.dart';
import 'package:zdm_app/screens/settings.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_app/ui/documents.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show host, newState;

/// New Sale on one screen (1.4.18): on the PC products, cart, payment and
/// Save all show at once; on the phone products first, then the payment page.
void main() {
  Future<void> fonts(WidgetTester t) => t.runAsync(() async {
        for (final (family, files) in [
          ('Poppins', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Poppins-$w.ttf']),
          ('NotoSans', ['assets/fonts/NotoSans.ttf']),
          ('MaterialIcons', ['/opt/fl/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']),
        ]) {
          final l = FontLoader(family);
          for (final f in files.where((f) => File(f).existsSync())) {
            l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
          }
          await l.load();
        }
      });

  final k = GlobalKey();
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> shot(WidgetTester t, String n) async {
    final out = Platform.environment['OUT'];
    if (out == null) return;
    await t.runAsync(() async {
      final img = await (k.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
      File('$out/$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  }

  String fill(AppState s) {
    final o = s.actor!, c = s.core;
    final wh = c.stock.warehouses().first['id'] as String;
    for (final (n, u, r, q) in [
      ('Milk Pack 1L', 'Pack', 280, 240), ('Milk Pack 250ml', 'Pack', 75, 410), ('Yogurt 1kg', 'Piece', 260, 62), ('Cream 200ml', 'Piece', 190, 95),
      ('Butter 200g', 'Piece', 420, 48), ('Ghee 1kg', 'Piece', 580, 130), ('Lassi 250ml', 'Piece', 90, 88), ('Cheese Slice', 'Pack', 650, 37),
      ('Tea Whitener', 'Pack', 60, 210), ('Flavoured Milk', 'Piece', 110, 150), ('Powder 390g', 'Pack', 520, 75), ('Raita 250g', 'Piece', 120, 44),
    ]) {
      final p = c.products.create(o, ProductInput(sku: n.replaceAll(' ', ''), name: n, baseUnit: u, purchasePrice: r * 80, retailPrice: r * 100,
          wholesalePrice: r * 100, distributorPrice: r * 100, units: [if (n == 'Ghee 1kg') const UnitDef('Carton', 12)]));
      c.stock.openingStock(o, productId: p, locationId: wh, baseQty: q, unitCost: r * 80);
    }
    return c.customers.create(o, CustomerInput(name: 'Ali General Store', mobile: '03001234567'), openingBalance: 1450000);
  }

  testWidgets('PC: customer, products, cart, payment and Save on one screen at every window size', (t) async {
    await fonts(t);
    final s = await newState(t, setUp: true);
    s.login('owner', 'secret123');
    final shop = fill(s);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    for (final size in const [Size(1400, 860), Size(1366, 700), Size(1024, 640), Size(1920, 1040)]) {
      t.view.physicalSize = size;
      await t.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: s)));
      await settle(t);
      await t.tap(find.byKey(const Key('nav_new_sale')));
      await settle(t);
      await t.enterText(find.byKey(const Key('sale_customer_search')), 'ali');
      await settle(t);
      await t.tap(find.text('Ali General Store').last);
      await settle(t);
      for (final p in ['MilkPack1L', 'MilkPack250ml', 'Yogurt1kg', 'Ghee1kg']) {
        final tile = find.byKey(Key('cat_$p'));
        await t.drag(find.byType(GridView), const Offset(0, 3000));
        await settle(t);
        await t.dragUntilVisible(tile, find.byType(GridView), const Offset(0, -50));
        await t.ensureVisible(tile);
        await settle(t);
        await t.tap(tile);
        await settle(t);
      }
      await t.enterText(find.byKey(const Key('qty_0')), '10');
      await t.enterText(find.byKey(const Key('rate_1')), '70');
      await t.enterText(find.byKey(const Key('sale_cash')), '1000');
      await settle(t);
      await shot(t, 'pc-${size.width.toInt()}');
      expect(t.takeException(), isNull, reason: '$size');
      final page = Offset.zero & size;
      for (final key in ['sale_customer', 'sale_search', if (size.height > 640) 'qty_0', 'save_sale', 'sale_cash', 'sale_digital', 'sale_discount', 'full_payment', 'sale_more']) {
        final r = t.getRect(find.byKey(Key(key)));
        expect(page.contains(r.topLeft) && page.contains(r.bottomRight - const Offset(1, 1)), isTrue, reason: '$key at $size: $r');
      }
      expect(find.textContaining('Save sale   Rs 10,090'), findsOneWidget); // 2800 + 70 + 260 + 6960
    }
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    await settle(t);
    final inv = s.db.query('SELECT * FROM invoices').single;
    expect((inv['total'], inv['paid_at_sale']), (1009000, 100000));
    expect(s.core.customers.balance(shop), 1450000 + 909000);
  });

  testWidgets('phone: pick with + Add, pay on the next page, big text fits; an old bill can be sent again', (t) async {
    await fonts(t);
    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    final pc = await newState(t, setUp: true);
    final o = pc.login('owner', 'secret123');
    final shop = fill(pc);
    final p = pc.db.one("SELECT id FROM products WHERE sku = 'Ghee1kg'")!['id'] as String;
    pc.core.sales.createInvoice(o, customerId: shop, kind: 'counter', locationId: pc.core.stock.warehouses().first['id'] as String,
        lines: [SaleLineInput(productId: p, unitId: pc.core.products.baseUnit(p)['id'] as String, qty: 2)]);
    final phone = await newState(t);
    Future<void> sync(SyncClient c) async => phone.device.handleReply(await c.post('/zdm/sync', await phone.device.buildMessage()));
    await t.runAsync(() async {
      final server = SyncServer(pc.office);
      final port = await server.start(port: 0);
      final qr = await pc.office.startPairing(o, deviceName: 'P', userId: o.userId, host: '127.0.0.1', port: port);
      final c = SyncClient('127.0.0.1', port);
      await phone.device.finishPairing(qr, await c.post('/zdm/pair', await phone.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>)));
      await sync(c);
      await server.stop();
    });
    phone.login('owner', 'secret123');
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(400, 860);
    for (final scale in [1.6, 1.0]) {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      await t.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: phone)));
      await settle(t);
      await t.tap(find.byKey(const Key('nav_new_sale')).first);
      await settle(t);
      await t.enterText(find.byKey(const Key('sale_customer_search')), 'ali');
      await settle(t);
      await t.tap(find.text('Ali General Store').last);
      await settle(t);
      await t.tap(find.byKey(const Key('add_Butter200g')));
      await settle(t);
      await t.tap(find.byKey(const Key('add_CheeseSlice')));
      await settle(t);
      await t.enterText(find.byKey(const Key('qty_0')), '10');
      await settle(t);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(t);
      await shot(t, 'phone1-$scale');
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('sale_next')));
      await settle(t);
      // Change the second item's rate from the payment page.
      await t.tap(find.byKey(const Key('pay_line_1')));
      await settle(t);
      await t.enterText(find.byKey(const Key('line_rate')), '600');
      await t.tap(find.byKey(const Key('line_done')));
      await settle(t);
      await t.enterText(find.byKey(const Key('sale_cash')), '1000');
      await settle(t);
      await shot(t, 'phone2-$scale');
      expect(t.takeException(), isNull);
      expect(find.text('Rs 4,800'), findsWidgets); // 10 x 420 + 600
      if (scale != 1.0) continue;
      // Back goes to the products with the cart as it was.
      await t.tap(find.byTooltip('Back'));
      await settle(t);
      expect(find.byKey(const Key('sale_next')), findsOneWidget);
      await t.tap(find.byKey(const Key('sale_next')));
      await settle(t);
      await t.tap(find.byKey(const Key('save_sale')));
      await settle(t);
      expect(find.byKey(const Key('wa_receipt')), findsOneWidget);
      expect(phone.db.query("SELECT 1 FROM outbox WHERE type = 'invoice.create'"), hasLength(1));
      await t.tapAt(const Offset(200, 60));
      await settle(t);
    }
    // Customer page: the bill made on the PC is there to send again.
    await t.tap(find.byKey(const Key('nav_customers')).first);
    await settle(t);
    await t.tap(find.text('Ali General Store').first);
    await settle(t);
    final bill = find.byKey(const Key('old_bill_INV-001'));
    await t.ensureVisible(bill);
    await settle(t);
    await shot(t, 'phone3');
    await t.tap(bill);
    await settle(t);
    expect(find.byKey(const Key('old_bill_wa')), findsOneWidget);
    // The items that went on the bill show above the buttons.
    expect(find.descendant(of: find.byKey(const Key('bill_items')), matching: find.text('Ghee 1kg')), findsOneWidget);
    expect(find.text('2 Piece × 580'), findsOneWidget);
    await shot(t, 'phone4');
    expect(t.takeException(), isNull);
  });

  testWidgets('PC: a bill tapped in the khata shows its items, also a long bill', (t) async {
    await fonts(t);
    final s = await newState(t, setUp: true);
    final o = s.login('owner', 'secret123'), shop = fill(s), c = s.core;
    final wh = c.stock.warehouses().first['id'] as String;
    String sell(int items, int qty) => c.sales.createInvoice(o, customerId: shop, kind: 'counter', locationId: wh, lines: [
          for (final p in s.db.query('SELECT id FROM products ORDER BY name LIMIT ?', [items]))
            SaleLineInput(productId: p['id'] as String, unitId: c.products.baseUnit(p['id'] as String)['id'] as String, qty: qty),
        ]);
    sell(12, 1);
    final id = sell(1, 10);
    c.sales.salesReturn(o, invoiceId: id, reason: 'extra',
        lines: [(invoiceLineId: s.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [id])!['id'] as String, baseQty: 4, condition: 'good')]);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1366, 700);
    for (final no in ['INV-002', 'INV-001']) {
      await t.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: s)));
      await settle(t);
      final ctx = t.element(find.byKey(const Key('nav_new_sale')));
      final inv = s.db.one('SELECT * FROM invoices WHERE invoice_no = ?', [no])!;
      editEntry(ctx, {'type': 'invoice', 'id': inv['id'], 'status': '', 'amount': inv['total'], 'no': no, 'party': 'Ali General Store',
        'date': inv['date'], 'by_name': 'x'});
      await settle(t);
      await shot(t, 'pc-bill-$no');
      expect(t.takeException(), isNull);
      expect(find.descendant(of: find.byKey(const Key('bill_items')), matching: find.textContaining('Butter 200g')), findsOneWidget);
      if (no == 'INV-002') {
        expect(find.text('10 Piece × 420'), findsOneWidget);
        expect(find.text('Rs 2,520'), findsOneWidget); // 4,200 less 4 returned
      }
      expect(find.byKey(const Key('act_print')), findsOneWidget);
    }
  });

  testWidgets('Fresh start: only ticked things are cleared, with owner password, typed ZERO and a backup', (t) async {
    await fonts(t);
    final s = await newState(t, setUp: true);
    s.login('owner', 'secret123');
    final shop = fill(s);
    final dir = Directory.systemTemp.createTempSync('fresh');
    addTearDown(() => dir.deleteSync(recursive: true));
    s.db.setSetting('backup_dir', dir.path);
    final value = s.core.stock.inventoryValue();
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(900, 1000);
    await t.pumpWidget(RepaintBoundary(key: k, child: host(s, const Scaffold(body: SingleChildScrollView(padding: EdgeInsets.all(20), child: FreshStartBox())))));
    await settle(t);
    bool on(String n) => t.widget<CheckboxListTile>(find.byKey(Key('fresh_$n'))).value!;
    Future<void> tick(String n) async {
      await t.tap(find.byKey(Key('fresh_$n')));
      await settle(t);
    }

    expect([for (final n in ['sales', 'supplier', 'cash', 'staff', 'stock', 'udhaar', 'customers']) on(n)], [true, true, true, true, false, false, false]);
    await shot(t, 'fresh');
    await tick('customers');
    expect(on('udhaar'), isTrue); // the list goes only with its udhaar
    await tick('udhaar');
    expect(on('customers'), isFalse);

    Future<void> go(String word) async {
      await t.tap(find.byKey(const Key('reset_stock_profit')));
      await settle(t);
      await t.enterText(find.byKey(const Key('approve_user')), 'owner');
      await t.enterText(find.byKey(const Key('approve_pin')), 'secret123');
      await t.tap(find.byKey(const Key('approve_ok')));
      await settle(t);
      await t.enterText(find.byType(TextField).last, word);
      await t.tap(find.text('Save').last);
      for (var i = 0; i < 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await go('no');
    expect(s.db.setting('fresh_at'), isNull);
    await go('zero');
    expect(s.db.setting('fresh_at'), isNotNull);
    expect(dir.listSync(), isNotEmpty);
    expect(s.core.customers.balance(shop), 1450000);
    expect(s.core.stock.inventoryValue(), value);
    expect(t.takeException(), isNull);
  });

  test('the Windows copy command quotes the file name', () {
    final c = copyPictureCommand(r"D:\Ali's Data\Bills\INV-001.png").last;
    expect(c, contains(r"$i = [System.Drawing.Image]::FromFile('D:\Ali''s Data\Bills\INV-001.png');"));
    expect(c, contains(r'SetImage($i)'));
  });
}
