// Screenshots for design review. Not part of the normal test run:
//   flutter test --update-goldens shots/shots_test.dart
import 'dart:io';

import 'package:flutter/painting.dart' show debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zahi_license_generator/generator.dart';
import 'package:zahi_license_generator/main.dart';

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  await load('Poppins', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Poppins-$w.ttf']);
  await load('NotoSans', ['../zdm_app/assets/fonts/NotoSans.ttf']);
  await load('Consolas', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf']);
  await load('MaterialIcons', ['/opt/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
}

void main() {
  setUpAll(loadFonts);
  testWidgets('generator', (tester) async {
    debugDisableShadows = false;
    tester.view.physicalSize = const Size(2880, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('zlgs');
    final g = Generator(File('${dir.path}/signing_key.json'), iterations: 1000);
    await tester.pumpWidget(GeneratorApp(generator: g));
    await tester.pumpAndSettle();
    await expectLater(find.byType(GeneratorApp), matchesGoldenFile('out/create.png'));
    await tester.runAsync(() async {
      await g.createKey('correct horse 1', 'correct horse 1');
      g.lock();
    });
    await tester.pumpWidget(GeneratorApp(key: UniqueKey(), generator: g));
    await tester.pumpAndSettle();
    await expectLater(find.byType(GeneratorApp), matchesGoldenFile('out/unlock.png'));
    await tester.runAsync(() async {
      await g.unlock('correct horse 1');
      for (final (b, c, code, d) in [
        ('Al Noor Traders', 'Sajid', 'ABCD-EFGH-JKLM-NPQR', 365),
        ('Madina Water', 'Bilal', 'BCDE-FGHJ-KLMN-PQRS', 20),
        ('City Foods', 'Rehman', 'CDEF-GHJK-LMNP-QRST', 0),
      ]) {
        await g.issue(customerName: c, businessName: b, phone: '03001234567', activationCode: code, plan: 'standard', maxDevices: 3, days: d, modules: []);
      }
    });
    await tester.pumpWidget(GeneratorApp(key: UniqueKey(), generator: g));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('customer')), 'Sajid');
    await tester.enterText(find.byKey(const Key('business')), 'Al Noor Traders');
    await tester.enterText(find.byKey(const Key('code')), 'ABCD-EFGH-JKLM-NPQR');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('issue')));
      for (var i = 0; i < 50 && find.byKey(const Key('license_out')).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await expectLater(find.byType(GeneratorApp), matchesGoldenFile('out/issue.png'));
    await tester.tap(find.byKey(const Key('tab_1')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    await expectLater(find.byType(GeneratorApp), matchesGoldenFile('out/issued.png'));
    await tester.tap(find.byKey(const Key('tab_2')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(GeneratorApp), matchesGoldenFile('out/key.png'));
    debugDisableShadows = true;
  });
}
