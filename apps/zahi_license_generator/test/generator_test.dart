import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zahi_license_generator/generator.dart';
import 'package:zahi_license_generator/main.dart';
import 'package:zdm_license/zdm_license.dart';
import 'package:zdm_license/signing.dart' show LicenseSigner;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('zlg'));
  tearDown(() => dir.deleteSync(recursive: true));
  Generator gen() => Generator(File('${dir.path}/signing_key.json'), iterations: 1000);
  const code = 'ABCD-EFGH-JKLM-NPQR';

  test('key is created once, stays encrypted, and signs licenses the app accepts', () async {
    final g = gen();
    final pub = await g.createKey('correct horse 1', 'correct horse 1');
    final file = File('${dir.path}/signing_key.json').readAsStringSync();
    expect(file, isNot(contains('seed')));
    expect(file, contains(pub));
    await expectLater(gen().createKey('another pass 1', 'another pass 1'), throwsA(isA<LicenseError>()));

    final r = await g.issue(customerName: 'Sajid', businessName: 'Al Noor', phone: '0300', activationCode: 'abcd efgh jklm npqr',
        plan: 'standard', maxDevices: 3, days: 365, modules: ['water', 'sync']);
    final l = await LicenseVerifier(pub).verify(r.text);
    expect(l.machine, code);
    expect(l.maxDevices, 3);
    expect(l.modules, ['sync', 'water']);
    expect(l.expiresAt!.difference(l.issuedAt).inDays, 365);
    expect((await g.issued()).single['business'], 'Al Noor');

    final again = gen();
    await expectLater(again.unlock('wrong password'), throwsA(isA<LicenseError>()));
    await again.unlock('correct horse 1');
    expect(again.unlocked, isTrue);
  });

  test('a built-in key opens ready, cannot be locked or replaced, and signs licenses', () async {
    final seed = List<int>.generate(32, (i) => i * 7 % 256);
    final g = Generator(File('${dir.path}/signing_key.json'), builtInSeed: seed);
    await g.load();
    expect(g.builtIn, isTrue);
    expect(g.hasKey, isTrue);
    expect(g.unlocked, isTrue);
    g.lock();
    expect(g.unlocked, isTrue);
    final pub = g.publicKey!;
    expect(pub, await LicenseSigner(await LicenseSigner.fromSeed(seed)).publicKeyB64());
    await expectLater(g.createKey('correct horse 1', 'correct horse 1'), throwsA(isA<LicenseError>()));
    expect(File('${dir.path}/signing_key.json').existsSync(), isFalse);
    final r = await g.issue(customerName: 'Sajid', businessName: 'Al Noor', phone: '0300', activationCode: code,
        plan: 'basic', maxDevices: 1, days: 0);
    final l = await LicenseVerifier(pub).verify(r.text);
    expect(l.expiresAt, isNull);
  });

  test('bad input is refused before signing', () async {
    final g = gen();
    await g.createKey('correct horse 1', 'correct horse 1');
    Future<void> bad({String c = code, String plan = 'standard', int devices = 3, int days = 30, List<String> m = const []}) =>
        expectLater(g.issue(customerName: 'A', businessName: 'B', phone: '', activationCode: c, plan: plan, maxDevices: devices, days: days, modules: m),
            throwsA(isA<LicenseError>()));
    await bad(c: 'ABC');
    await bad(plan: 'free');
    await bad(devices: -1);
    await bad(days: -2);
    await bad(m: ['rockets']);
    expect(await g.issued(), isEmpty);
    g.lock();
    await bad();
  });

  testWidgets('first run: create key, then make a license from the screen', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = gen();
    await tester.pumpWidget(GeneratorApp(generator: g));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pass')), 'correct horse 1');
    await tester.enterText(find.byKey(const Key('pass2')), 'correct horse 1');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('go')));
      for (var i = 0; i < 50 && find.text('Done').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('customer')), 'Sajid');
    await tester.enterText(find.byKey(const Key('business')), 'Al Noor Water');
    await tester.enterText(find.byKey(const Key('code')), code);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('issue')));
      for (var i = 0; i < 50 && find.byKey(const Key('license_out')).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    final text = (tester.widget(find.byKey(const Key('license_out'))) as SelectableText).data!;
    final l = await tester.runAsync(() => LicenseVerifier(g.publicKey!).verify(text));
    expect(l!.businessName, 'Al Noor Water');
  });
}
