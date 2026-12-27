import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/ui/zui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

/// PC colours (his pick, after 1.4.23): dark, readable sets on the PC only.
void main() {
  tearDown(() {
    Z.desktop = true;
    Z.compact = false;
    Z.apply(null);
  });

  test('PC: Navy Blue by default, old sets turn into new ones; the phone keeps its own', () {
    Z.desktop = true;
    expect(Z.choices.length, 7);
    expect([for (final n in [null, 'indigo', 'hara', 'teal', 'gold', 'sky', 'maroon', 'x']) Z.keyFor(n)],
        ['navy', 'navy', 'green', 'teal_dark', 'black', 'blue', 'maroon', 'navy']);
    expect(fitTextScale(const MediaQueryData(size: Size(1366, 768)), 1), 1.08);
    Z.desktop = false;
    expect([for (final n in [null, 'navy', 'hara']) Z.keyFor(n)], ['indigo', 'indigo', 'hara']);
    Z.apply('navy');
    expect(Z.g2, const Color(0xFF4F46E5));
    expect(zdmTheme(Brightness.light, urdu: false).textTheme.bodyMedium!.fontFamily, 'Poppins');
    expect(fitTextScale(const MediaQueryData(size: Size(1366, 768)), 1), 1.0);
  });

  test('every PC set: text, small text and white on the main colour are easy to read', () {
    double lum(Color c) => c.computeLuminance();
    double contrast(Color a, Color b) {
      final x = lum(a), y = lum(b);
      return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
    }

    Z.desktop = true;
    Z.compact = false;
    for (final k in Z.pcPalettes.keys) {
      Z.apply(k);
      expect(contrast(Z.ink, Z.bg), greaterThan(14), reason: k);
      expect(contrast(Z.muted, Z.bg), greaterThan(7), reason: k);
      expect(contrast(Colors.white, Z.g2), greaterThan(5), reason: k);
      if (Z.darkMenu case final m?) expect(contrast(Colors.white, m.$1), greaterThan(12), reason: k);
    }
  });

  testWidgets('the owner changes the colour in Settings', (tester) async {
    await tester.runAsync(() async {
      await (FontLoader('NotoSans')..addFont(rootBundle.load('assets/fonts/NotoSans.ttf'))).load();
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    final a = s.actor!, c = s.core;
    for (final (i, n) in ['Bilal Store', 'Madina Karyana', 'Noor Bakers'].indexed) {
      c.customers.create(a, CustomerInput(name: n, mobile: '0300123456$i'), openingBalance: 500000 * (i + 1));
      c.products.create(a, ProductInput(name: 'Item $i', sku: 'P$i', baseUnit: 'Piece', purchasePrice: 1000, retailPrice: 1200));
    }
    final k = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> tap(String key) async {
      await tester.ensureVisible(find.byKey(Key(key)).first);
      await settle();
      await tester.tap(find.byKey(Key(key)).first);
      await settle();
    }

    Future<void> shot(String n) async {
      final out = Platform.environment['OUT'];
      if (out == null) return;
      await tester.runAsync(() async {
        final img = await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.3);
        File('$out/$n.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(state: s)));
    await settle();
    expect((s.palette, Z.g2), ('navy', const Color(0xFF1E40AF)));
    await shot('n-home');
    for (final (nav, box, name) in [('hub_customers', 'open_customers', 'n-cust'), ('new_sale', '', 'n-sale'), ('hub_goods', 'open_stock', 'n-stock'), ('hub_reports', 'open_reports', 'n-reports')]) {
      await tap('nav_$nav');
      if (box.isNotEmpty && find.byKey(Key(box)).evaluate().isNotEmpty) await tap(box);
      if (name.isNotEmpty) await shot(name);
    }
    await tap('nav_hub_settings');
    await tap('open_settings');
    if (find.byKey(const Key('palette_green')).evaluate().isEmpty) {
      await tester.ensureVisible(find.text('Language and look').first);
      await settle();
      await tester.tap(find.text('Language and look').first);
      await settle();
    }
    await shot('n-settings');
    await tap('palette_green');
    expect((s.palette, Z.g2), ('green', const Color(0xFF047857)));
    await shot('n-green');
    // Every set and the biggest text: the home page still fits.
    for (final p in Z.pcPalettes.keys) {
      s.setPalette(p);
      s.setTextScale(1.3);
      await settle();
      await tap('nav_dashboard');
    }
    expect(tester.takeException(), isNull);
  });
}
