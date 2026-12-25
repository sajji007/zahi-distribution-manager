import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/sync.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show host, newState;

/// 1.4.19 (his picks): the customer's last rate on New Sale, and which app
/// version each phone runs. With OUT=dir it also writes screenshots.
void main() {
  final k = GlobalKey();
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> fonts(WidgetTester t) => t.runAsync(() async {
        final m = (jsonDecode(utf8.decode((await rootBundle.load('FontManifest.json')).buffer.asUint8List())) as List).cast<Map<String, Object?>>();
        for (final f in m) {
          final l = FontLoader(f['family'] as String);
          for (final a in (f['fonts'] as List)) {
            l.addFont(rootBundle.load((a as Map)['asset'] as String));
          }
          await l.load();
        }
      });

  Future<void> shot(WidgetTester t, String name) async {
    final out = Platform.environment['OUT'];
    if (out == null) return;
    await t.runAsync(() async {
      final img = await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final b = await img.toByteData(format: ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
    });
  }

  test('the app version is the same everywhere', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
    expect(File('../../installer/zdm_setup.iss').readAsStringSync(), contains('#define AppVersion "$appVersion"'));
    expect(File('../../docs/RELEASE_NOTES.md').readAsStringSync(), contains('## $appVersion ('));
  });

  testWidgets('last rate shows on the PC cart and on the phone; the Sync screen shows an old and a new app', (t) async {
    await fonts(t);
    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    final pc = await newState(t, setUp: true);
    final o = pc.login('owner', 'secret123'), c = pc.core;
    final wh = c.stock.warehouses().first['id'] as String;
    final ids = <String>[];
    for (final (n, r) in [('Milk Pack 1L', 280), ('Butter 200g', 420)]) {
      final p = c.products.create(o, ProductInput(sku: n.replaceAll(' ', ''), name: n, baseUnit: 'Pcs', purchasePrice: r * 80, retailPrice: r * 100,
          wholesalePrice: r * 100, distributorPrice: r * 100, units: [const UnitDef('Carton', 12)]));
      c.stock.openingStock(o, productId: p, locationId: wh, baseQty: 500, unitCost: r * 80);
      ids.add(p);
    }
    final shop = c.customers.create(o, CustomerInput(name: 'Ali General Store', mobile: '03001234567'));
    c.customers.create(o, CustomerInput(name: 'New Shop'));
    c.sales.createInvoice(o, customerId: shop, kind: 'counter', locationId: wh,
        lines: [SaleLineInput(productId: ids[0], unitId: c.products.baseUnit(ids[0])['id'] as String, qty: 2, price: 27500)]);

    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1366, 760);
    Future<void> sale(AppState s, String customer, {bool phone = false}) async {
      await t.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(key: UniqueKey(), state: s)));
      await settle(t);
      await t.tap(find.byKey(const Key('nav_new_sale')).first);
      await settle(t);
      await t.enterText(find.byKey(const Key('sale_customer_search')), customer);
      await settle(t);
      await t.tap(find.text(customer).last);
      await settle(t);
      for (final sku in ['MilkPack1L', 'Butter200g']) {
        await t.tap(find.byKey(Key(phone ? 'add_${sku}_Carton' : 'cat_$sku')));
        await settle(t);
      }
    }

    await sale(pc, 'Ali General Store');
    expect(find.textContaining('Last rate: 275 / Pcs ('), findsOneWidget);
    expect(find.byKey(Key('last_rate_${ids[1]}')), findsNothing); // never sold to him
    await shot(t, 'pc-last-rate');
    await sale(pc, 'New Shop');
    expect(find.textContaining('Last rate'), findsNothing);

    pc.core.ctx.deviceLimit = () => null; // the free trial allows one phone
    final phone = await newState(t);
    await t.runAsync(() async {
      final server = SyncServer(pc.office);
      final port = await server.start(port: 0);
      final cl = SyncClient('127.0.0.1', port);
      for (final (i, d) in [phone.device, (await AppState.memory()).device].indexed) {
        final qr = await pc.office.startPairing(o, deviceName: ['Ali phone', 'Bilal phone'][i], userId: o.userId, host: '127.0.0.1', port: port);
        await d.finishPairing(qr, await cl.post('/zdm/pair', await d.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>)));
        DeviceSync.appVersion = i == 0 ? appVersion : null;
        await d.handleReply(await cl.post('/zdm/sync', await d.buildMessage()));
      }
      DeviceSync.appVersion = appVersion;
      await server.stop();
    });
    phone.login('owner', 'secret123');
    t.view.physicalSize = const Size(400, 860);
    await sale(phone, 'Ali General Store', phone: true);
    expect(find.textContaining('Last rate: 275 / Pcs ('), findsOneWidget);
    await shot(t, 'phone-last-rate');
    await t.tap(find.byKey(const Key('sale_next')));
    await settle(t);
    expect(find.textContaining('Last rate: 275 / Pcs ('), findsWidgets);
    expect(t.takeException(), isNull);

    t.view.physicalSize = const Size(1100, 620);
    await t.pumpWidget(RepaintBoundary(key: k, child: host(pc, const SyncScreen())));
    await settle(t);
    expect(find.textContaining('App $appVersion', findRichText: true), findsOneWidget);
    expect(find.textContaining('Old app: install $appVersion', findRichText: true), findsOneWidget);
    await shot(t, 'pc-sync');
    expect(t.takeException(), isNull);
  });
}
