import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/office_view.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  testWidgets('owner phone office: one slim line on top, and pages keep their room with big phone text and the keyboard open', (tester) async {
    await tester.runAsync(() async {
      final l = FontLoader('NotoSans')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/NotoSans.ttf').readAsBytesSync())));
      await l.load();
      final icons = File('/opt/fl/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    });
    final s = await newState(tester, setUp: true);
    s.login('owner', 'secret123');
    for (final n in ['Ali General Store', 'Bilal Traders', 'City Mart', 'Dawood Store', 'Eman Bakers']) {
      s.core.customers.create(s.actor!, CustomerInput(name: n), openingBalance: 1450000);
    }
    s.db.setSetting('office_view_at', '2026-12-23T07:41:00Z');
    final f = File('${Directory.systemTemp.createTempSync('ov').path}/o.zdb')..writeAsBytesSync(s.office.mirrorBytes());
    final view = (await tester.runAsync(() => s.openOfficeView(path: f.path)))!;
    addTearDown(view.dispose);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6; // his phone: very big text
    final k = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> shot(String n) async {
      final out = Platform.environment['OUT'];
      if (out == null) return;
      await tester.runAsync(() async {
        final img = await (k.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
        File('$out/$n.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    // Opened the way the phone does it: over the app, as its own page.
    await tester.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(state: s)));
    await settle();
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
        MaterialPageRoute<void>(builder: (_) => AppScope(state: view, child: const OfficeFrame())));
    await settle();
    final strip = find.byKey(const Key('office_strip'));
    expect(tester.getSize(strip).height, lessThanOrEqualTo(36));
    await shot('home');
    Finder inOffice(Finder f) => find.descendant(of: find.byType(OfficeFrame), matching: f);
    await tester.tap(inOffice(find.byKey(const Key('nav_hub_customers'))));
    await settle();
    await shot('hub');
    await tester.tap(inOffice(find.byKey(const Key('open_customers'))));
    await settle();
    await shot('customers');
    // Keyboard up while searching: shops are still on screen.
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.enterText(inOffice(find.byType(TextField)).first, 'ali');
    await settle();
    expect(inOffice(find.byKey(const Key('nav_hub_customers'))), findsNothing);
    final page = tester.getRect(inOffice(find.byType(ListView)).last);
    expect(page.height, greaterThan(400));
    expect(tester.getRect(inOffice(find.text('Ali General Store'))).bottom, lessThan(860 - 330));
    await shot('typing');
    tester.view.viewInsets = FakeViewPadding.zero;
    await settle();
    await tester.tap(inOffice(find.text('Ali General Store')));
    await settle();
    await shot('khata');
    expect(tester.takeException(), isNull);
    // Before unmounting, so nothing pending is left.
    await tester.pumpWidget(const SizedBox());
  });
}
