import 'dart:io';

import 'package:test/test.dart';
import 'package:zdm_license/signing.dart';
import 'package:zdm_license/zdm_license.dart';

class MapStore implements LicenseStore {
  final m = <String, String>{};
  DateTime? first, last;
  @override
  String? get(String k) => m[k];
  @override
  void set(String k, String v) => m[k] = v;
  @override
  DateTime? earliestActivity() => first;
  @override
  DateTime? latestActivity() => last;
}

void main() {
  late LicenseSigner signer;
  late String pub;
  const deviceId = 'device-abc';
  final code = ActivationCode.forDevice(deviceId);
  var now = DateTime.utc(2026, 12, 12, 5);

  setUpAll(() async {
    final vault = await KeyVault.create('correct horse battery', iterations: 1000);
    pub = vault.publicKeyB64;
    signer = await vault.unlock('correct horse battery');
  });

  License lic({String? machine, DateTime? expires, int devices = 3, List<String> modules = const []}) => License(
      id: 'L1', customerName: 'Ali', businessName: 'Ali Traders', phone: '03001234567', plan: 'standard',
      machine: machine ?? code, maxDevices: devices, modules: modules, issuedAt: now, expiresAt: expires);

  LicenseGuard guard(MapStore s) => LicenseGuard(store: s, verifier: LicenseVerifier(pub), deviceId: deviceId, now: () => now);

  setUp(() => now = DateTime.utc(2026, 12, 12, 5));

  test('activation code is stable, grouped and normalizes', () {
    expect(code, ActivationCode.forDevice(deviceId));
    expect(ActivationCode.looksValid(code), isTrue);
    expect(ActivationCode.normalize(code.toLowerCase().replaceAll('-', ' ')), code);
    expect(ActivationCode.forDevice('other'), isNot(code));
  });

  test('signed license verifies; any change is rejected', () async {
    final text = await signer.sign(lic());
    final l = await LicenseVerifier(pub).verify(text);
    expect(l.businessName, 'Ali Traders');
    final parts = text.split('.');
    final payload = String.fromCharCodes(decodeB64(parts[1])).replaceAll('"max_devices":3', '"max_devices":99');
    final forged = '${parts[0]}.${encodeB64(payload.codeUnits)}.${parts[2]}';
    expect(() => LicenseVerifier(pub).verify(forged), throwsA(isA<LicenseError>().having((e) => e.code, 'code', 'bad_signature')));
    final other = await (await KeyVault.create('another password!', iterations: 1000)).unlock('another password!');
    final otherText = await other.sign(lic());
    expect(() => LicenseVerifier(pub).verify(otherText), throwsA(isA<LicenseError>()));
    expect(() => LicenseVerifier('').verify(text), throwsA(isA<LicenseError>().having((e) => e.code, 'code', 'no_public_key')));
    expect(() => LicenseVerifier(pub).verify('hello'), throwsA(isA<LicenseError>().having((e) => e.code, 'code', 'bad_format')));
  });

  test('vault: wrong password fails, file round-trips', () async {
    final v = await KeyVault.create('a long password', iterations: 1000);
    expect(() => v.unlock('wrong password!'), throwsA(isA<LicenseError>().having((e) => e.code, 'code', 'wrong_password')));
    final again = KeyVault.parse(v.toJson());
    expect(await (await again.unlock('a long password')).publicKeyB64(), v.publicKeyB64);
    expect(v.toJson().contains('seed'), isFalse);
    expect(() => KeyVault.create('short'), throwsA(isA<LicenseError>()));
  });

  test('trial: 14 days, then read-only; deleting the start does not restart it', () async {
    final s = MapStore();
    var st = await guard(s).refresh();
    expect(st.status, LicenseStatus.trial);
    expect(st.daysLeft, 14);
    expect(guard(s).deviceLimit(), 1);
    s.first = now;
    now = now.add(const Duration(days: 13, hours: 1));
    st = await guard(s).refresh();
    expect(st.status, LicenseStatus.trial);
    expect(st.daysLeft, 1);
    expect(st.expiringSoon, isTrue);
    now = now.add(const Duration(hours: 23));
    final g = guard(s);
    st = await g.refresh();
    expect(st.status, LicenseStatus.trialEnded);
    expect(g.writeBlockReason(), contains('trial has ended'));
    s.m.remove('lic_trial_start');
    s.m.remove('lic_last_seen');
    expect((await guard(s).refresh()).status, LicenseStatus.trialEnded);
  });

  test('clock set back is detected; small drift is tolerated', () async {
    final s = MapStore()..last = now;
    now = now.subtract(const Duration(hours: 1));
    expect((await guard(s).refresh()).status, LicenseStatus.trial);
    now = now.subtract(const Duration(days: 3));
    final g = guard(s);
    expect((await g.refresh()).status, LicenseStatus.clockTampered);
    expect(g.writeBlockReason(), contains('date and time'));
    now = DateTime.utc(2026, 12, 12, 6);
    expect((await guard(s).refresh()).status, LicenseStatus.trial);
  });

  test('activate: right machine works; limits come from the license', () async {
    final s = MapStore();
    final g = guard(s);
    final l = await g.activate(await signer.sign(lic(expires: now.add(const Duration(days: 30)), devices: 5, modules: ['sales', 'inventory'])));
    expect(l.maxDevices, 5);
    expect(g.state.status, LicenseStatus.active);
    expect(g.state.daysLeft, 30);
    expect(g.deviceLimit(), 5);
    expect(g.licensedModules(), {'sales', 'inventory'});
    expect(g.writeBlockReason(), isNull);
    now = now.add(const Duration(days: 31));
    expect((await g.refresh()).status, LicenseStatus.expired);
    expect(g.writeBlockReason(), contains('expired'));
    expect(g.deviceLimit(), LicenseGuard.trialDeviceLimit);
  });

  test('wrong machine, expired and tampered stored text are refused', () async {
    final s = MapStore();
    final g = guard(s);
    final other = ActivationCode.forDevice('someone-else');
    expect(() async => g.activate(await signer.sign(lic(machine: other))),
        throwsA(isA<LicenseError>().having((e) => e.code, 'code', 'wrong_machine')));
    expect(() async => g.activate(await signer.sign(lic(expires: now.subtract(const Duration(days: 1))))),
        throwsA(isA<LicenseError>().having((e) => e.code, 'code', 'expired')));
    // A license copied with the database to another PC stops working there.
    s.set('license_text', await signer.sign(lic(machine: other)));
    expect((await g.refresh()).status, LicenseStatus.wrongMachine);
    s.set('license_text', '${await signer.sign(lic())}x');
    expect((await g.refresh()).status, LicenseStatus.invalid);
    // Lifetime license.
    await g.activate(await signer.sign(lic()));
    expect(g.state.daysLeft, isNull);
    expect(g.state.message, contains('lifetime'));
  });

  test('command-line tool: init, issue, verify, list', () async {
    final dir = await Directory.systemTemp.createTemp('zdmlic');
    final key = '${dir.path}/signing_key.json';
    final env = {'ZDM_KEY_PASSWORD': 'tool test password'};
    Future<ProcessResult> run(List<String> a) =>
        Process.run(Platform.resolvedExecutable, ['run', 'bin/zdm_license_tool.dart', ...a, '--key', key], environment: env);
    var r = await run(['init-key']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final pubKey = (r.stdout as String).trim().split('\n').last.trim();
    r = await run(['init-key']);
    expect(r.exitCode, 1);
    r = await run(['issue', '--code', code, '--customer', 'Ali', '--business', 'Ali Traders', '--devices', '2', '--days', '365']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final text = (r.stdout as String).trim();
    final l = await LicenseVerifier(pubKey).verify(text);
    expect(l.maxDevices, 2);
    expect(l.machine, code);
    r = await run(['verify', '--text', text]);
    expect(r.stdout, contains('Valid.'));
    r = await run(['list']);
    expect(r.stdout, contains('Ali Traders'));
    expect(await File(key).readAsString(), isNot(contains(text)));
    await dir.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
