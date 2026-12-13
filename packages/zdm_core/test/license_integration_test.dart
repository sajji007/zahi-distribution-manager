import 'dart:convert';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';
import 'package:zdm_license/signing.dart' show KeyVault, LicenseSigner;

import 'helpers.dart';

void main() {
  PasswordHasher.iterations = 1000;
  late LicenseSigner signer;
  late String pub;

  setUpAll(() async {
    final v = await KeyVault.create('test signing password', iterations: 1000);
    pub = v.publicKeyB64;
    signer = await v.unlock('test signing password');
  });

  ZdmCore open(FixedClock clock, String id, {ZdmDatabase? db}) =>
      ZdmCore.open(db ?? ZdmDatabase.memory(), clock: clock, deviceId: id, licensePublicKey: pub);

  License lic(String machine, DateTime now, {int days = 365, int devices = 2, List<String> modules = const []}) => License(
      id: 'L-test', customerName: 'Ali', businessName: 'Ali Traders', phone: '03001234567', plan: 'standard',
      machine: machine, maxDevices: devices, modules: modules, issuedAt: now, expiresAt: now.add(Duration(days: days)));

  test('trial end makes the company read-only, but reports and exports still work; a license restores writing', () async {
    final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));
    final core = open(clock, 'office-pc');
    final owner = Actor.system();
    final wh = core.stock.createWarehouse(owner, 'Main');
    expect((await core.refreshLicense()).status, LicenseStatus.trial);
    clock.advance(const Duration(days: 15));
    expect((await core.refreshLicense()).status, LicenseStatus.trialEnded);
    expect(() => core.stock.createWarehouse(owner, 'Second'), throwsA(isA<ReadOnlyMode>()));
    expect(core.stock.warehouses().map((r) => r['id']), contains(wh));
    expect(core.reports.trialBalance(owner), isNotNull);
    final code = core.license.activationCode;
    await core.activateLicense(owner, await signer.sign(lic(code, clock.nowUtc())));
    expect(core.license.state.status, LicenseStatus.active);
    core.stock.createWarehouse(owner, 'Second');
    expect(core.stock.warehouses().length, 2);
  });

  test('turning the clock back is caught from the audit log', () async {
    final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));
    final core = open(clock, 'office-pc');
    core.stock.createWarehouse(Actor.system(), 'Main');
    await core.refreshLicense();
    clock.set(DateTime.utc(2026, 12, 1));
    expect((await core.refreshLicense()).status, LicenseStatus.clockTampered);
    expect(() => core.stock.createWarehouse(Actor.system(), 'X'), throwsA(isA<ReadOnlyMode>()));
  });

  test('license limits field devices and modules; phones get the office license by sync', () async {
    final w = World();
    final clock = w.clock;
    final db = ZdmDatabase.memory();
    final office = open(clock, 'office-pc', db: db);
    final owner = Actor.system();
    office.stock.createWarehouse(owner, 'Main');
    await office.activateLicense(owner,
        await signer.sign(lic(office.license.activationCode, clock.nowUtc(), devices: 1, modules: ['sales', 'inventory'])));
    expect(office.setup.moduleOn('water'), isFalse);
    expect(() => office.setup.setModule(owner, 'water', true),
        throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'module_not_licensed')));

    final os = OfficeSync(office);
    final staff = office.staff.create(owner, name: 'Asif', kind: 'salesman');
    final uid = office.users.create(owner, username: 'asif', displayName: 'Asif', role: DefaultRoles.salesman, pin: '4321', staffId: staff);
    Future<ZdmCore> pairPhone(String id) async {
      final phone = open(clock, id);
      final ds = DeviceSync(phone);
      final qr = await os.startPairing(owner, deviceName: id, userId: uid, host: '127.0.0.1');
      final req = await ds.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>);
      await ds.finishPairing(qr, await os.completePairing(req));
      return phone;
    }

    final phone = await pairPhone('phone-1');
    clock.advance(const Duration(days: 20));
    final st = await phone.refreshLicense();
    expect(st.status, LicenseStatus.active, reason: 'phone runs under the office license, not its own trial');
    await expectLater(pairPhone('phone-2'), throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'device_limit')));
  });
}
