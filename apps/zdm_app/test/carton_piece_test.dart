import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/products.dart';
import 'package:zdm_app/screens/purchases.dart';
import 'package:zdm_app/screens/sale.dart';
import 'package:zdm_app/screens/stock.dart';
import 'package:zdm_app/screens/stock_count.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

/// Carton and piece in one product (1.4.21), from the product form to the bill.
void main() {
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

  testWidgets('product form, purchase, New Sale on PC and phone size, stock count and the switch', (t) async {
    await fonts(t);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1366, 900);
    final s = await newState(t, setUp: true);
    final o = s.login('owner', 'secret123');
    final c = s.core;
    final wh = c.stock.warehouses().first['id'] as String;
    Future<void> open(Widget page) async {
      await t.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: s)));
      await settle(t);
      t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => AppScope(state: s, child: Material(child: page))));
      await settle(t);
    }

    Future<void> type(String key, String v) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.enterText(find.byKey(Key(key)), v);
      await settle(t);
    }

    // Product form: 1 carton = 24 pieces, opening stock 2 cartons + 5 pieces.
    await open(Builder(builder: (c) => TextButton(onPressed: () => showProductForm(c), child: const Text('go'))));
    await t.tap(find.text('go'));
    await settle(t);
    await type('p_name', 'Soap');
    await type('p_sku', 'SOAP');
    await type('p_retail', '50');
    await type('p_carton', '24');
    await type('p_carton_cost', '1000');
    await type('p_carton_sale', '1100');
    await type('p_opening_ctn', '2');
    await type('p_opening', '5');
    await shot(t, 'form');
    await t.tap(find.byKey(const Key('p_save')));
    await settle(t);
    final p = c.products.search('SOAP').single;
    final pid = p['id'] as String;
    expect(p['purchase_price'], 4167);
    expect(c.stock.onHand(pid, wh), 53);
    expect(c.stock.inventoryValue(), Money.mulDiv(100000, 53, 24));
    c.products.create(o, ProductInput(name: 'Tea', sku: 'TEA', baseUnit: 'Pack', retailPrice: 6000, wholesalePrice: 6000, distributorPrice: 6000));

    // Editing keeps the carton; its old rates are filled in.
    await open(Builder(builder: (c) => TextButton(onPressed: () => showProductForm(c, existing: p), child: const Text('go'))));
    await t.tap(find.text('go'));
    await settle(t);
    expect(find.text('24'), findsOneWidget);
    await t.tap(find.byKey(const Key('p_save')));
    await settle(t);
    expect(c.products.carton(pid)!['sale_price'], 110000);
    expect(c.products.units(pid), hasLength(2));

    // Purchase: 1 carton + 5 pieces in one line.
    c.suppliers.create(o, name: 'Maker');
    await open(const PurchaseForm());
    await t.ensureVisible(find.byKey(const Key('lines_add')));
    await t.tap(find.byKey(const Key('lines_add')));
    await settle(t);
    await t.tap(find.text('Soap').last);
    await settle(t);
    await type('line_loose_0', '5');
    expect(find.text(Money.format(100000 + 5 * 4167)), findsWidgets);
    await shot(t, 'purchase');

    // New Sale on the PC: a carton and three pieces of the same product.
    final shop = c.customers.create(o, CustomerInput(name: 'Ali Store'));
    await open(SaleScreen(customerId: shop));
    await t.tap(find.byKey(const Key('cat_SOAP_Carton')));
    await settle(t);
    await t.tap(find.byKey(const Key('cat_SOAP_Piece')));
    await settle(t);
    await type('qty_1', '3');
    await shot(t, 'sale-pc');
    expect(t.takeException(), isNull);
    expect(find.textContaining('Rs 1,250'), findsWidgets);
    // Together more than the stock: 2 cartons + 6 pieces of 53.
    await type('qty_0', '2');
    await type('qty_1', '6');
    expect(find.textContaining('Not enough stock here (2 ctn 5 pc)'), findsWidgets);
    await type('qty_0', '1');
    await type('qty_1', '3');
    // The button changes the unit and its rate.
    await t.tap(find.byKey(const Key('unit_1_Carton')));
    await settle(t);
    await t.tap(find.byKey(const Key('unit_1_Piece')));
    await settle(t);
    await t.tap(find.byKey(const Key('save_sale')));
    await settle(t);
    final inv = s.db.query('SELECT * FROM invoices').single;
    expect(inv['total'], 125000);
    expect(c.stock.onHand(pid, wh), 26);

    // Phone size: Carton and Piece on their own rows.
    t.view.physicalSize = const Size(360, 780);
    await open(SaleScreen(customerId: shop));
    await t.tap(find.byKey(const Key('add_SOAP_Carton')));
    await settle(t);
    await t.tap(find.byKey(const Key('add_SOAP_Piece')));
    await settle(t);
    await shot(t, 'sale-phone');
    expect(t.takeException(), isNull);
    expect(find.textContaining('1 ctn 2 pc'), findsWidgets);

    // Low stock says there is no full carton.
    t.view.physicalSize = const Size(1366, 900);
    c.stock.adjust(o, locationId: wh, kind: 'missing', reason: 'test', lines: [(productId: pid, baseQty: 6, batchId: null)]);
    s.db.exec('UPDATE products SET min_stock = 48 WHERE id = ?', [pid]);
    await open(const LowStockPlanScreen());
    expect(find.textContaining('No full carton, only 20 pieces • minimum 2 ctn'), findsOneWidget);

    // Stock count: 1 carton + 2 pieces on the shelf.
    await open(StockCountScreen(locationId: wh));
    await t.tap(find.byKey(const Key('start_count')));
    await settle(t);
    await type('count_ctn_$pid', '1');
    await type('count_$pid', '2');
    expect(find.textContaining('In books: 20 pc • difference +6 pc'), findsOneWidget);

    // Switched off: pieces only.
    s.setFeature('carton_piece', false);
    await open(SaleScreen(customerId: shop));
    expect(find.byKey(const Key('cat_SOAP')), findsOneWidget);
    expect(find.byKey(const Key('cat_SOAP_Carton')), findsNothing);
    expect(t.takeException(), isNull);
  });
}
