import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

/// One PC with two businesses and one owner phone, on real files over HTTP.
void main() {
  test('phone joins a second business, picks it at login, and both keep syncing whichever is open on the PC', () async {
    AppState.officePort = 47399;
    final pcDir = Directory.systemTemp.createTempSync('zdm_pc'), phDir = Directory.systemTemp.createTempSync('zdm_ph');
    final pc = await AppState.open(pcDir.path);
    void setUp_(String name) => pc.core.setup.run(SetupInput(businessName: name, ownerName: 'S', phone: '03001234567',
        businessType: 'general', adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));
    setUp_('Shop One');
    var o = pc.login('owner', 'secret123');
    pc.core.customers.create(o, CustomerInput(name: 'One Customer'));

    Future<Map<String, Object?>> code() async {
      if (pc.serverPort == null) await pc.startServer();
      final q = await pc.office.startPairing(pc.actor!, deviceName: 'Phone', userId: pc.actor!.userId, host: '127.0.0.1', port: 47399);
      return (jsonDecode(jsonEncode(q)) as Map).cast<String, Object?>();
    }

    Future<void> pair(ZdmCore c, DeviceSync d, Map<String, Object?> qr) async {
      await d.finishPairing(qr, await SyncClient('127.0.0.1', 47399).post('/zdm/pair', await d.pairingRequest(qr)));
      c.db
        ..setSetting('sync_office_host', '127.0.0.1')
        ..setSetting('sync_office_port', '47399');
    }

    final phone = await AppState.open(phDir.path);
    await pair(phone.core, phone.device, await code());
    phone.login('owner', 'secret123');
    List<Object?> names(AppState s) => [for (final c in s.core.customers.listFor(s.actor!)) c['name']];
    expect(names(phone), ['One Customer']);

    // The code of the same business again: refused, nothing changes.
    final again = await code();
    await expectLater(phone.checkNewOffice(again['office']), throwsA(isA<ZdmException>()));
    // A wrong code: nothing is left behind.
    await expectLater(phone.pairAnotherBusiness((c, d) => pair(c, d, {...again, 'code': 'WRONGONE'})), throwsA(anything));
    expect(phone.businesses.list.length, 1);
    expect(phDir.listSync().where((f) => f.path.contains('_new')), isEmpty);

    // Second business on the PC, then on the phone.
    await pc.addBusiness('Shop Two');
    setUp_('Shop Two');
    o = pc.login('owner', 'secret123');
    pc.core.customers.create(o, CustomerInput(name: 'Two Customer'));
    final two = await code();
    await phone.pairAnotherBusiness((c, d) => pair(c, d, two));
    expect(phone.actor, isNull); // login is asked
    expect([for (final b in phone.businesses.list) phone.businesses.nameOf(b)], ['Shop One', 'Shop Two']);
    phone.login('owner', 'secret123');
    expect(names(phone), ['Two Customer']);

    // PC shows business two; the phone's business one syncs all the same.
    await phone.switchBusiness('b1');
    phone.login('owner', 'secret123');
    expect(names(phone), ['One Customer']);
    expect(pc.businesses.current, 'b2');
    phone.device.setFeature(phone.actor!, 'recovery_list', false);
    await phone.syncNow();
    expect(phone.device.pendingEvents(), isEmpty);
    expect(await phone.refreshOfficeView(force: true), isTrue);
    expect(phone.officeViewPath, endsWith('office_view.zdb'));

    // And the other way round, after the PC opens business one.
    await pc.switchBusiness('b1');
    for (var i = 0; i < 50 && pc.serverPort == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    pc.login('owner', 'secret123');
    expect(pc.core.setup.featuresOff(), contains('recovery_list')); // came while closed
    await phone.switchBusiness('b2');
    phone.login('owner', 'secret123');
    await phone.syncNow();
    expect(phone.officeViewPath, endsWith('office_view_b2.zdb'));

    // Work left in business two is sent while business one is open.
    phone.device.setFeature(phone.actor!, 'recovery_list', false);
    await phone.switchBusiness('b1');
    for (var i = 0; i < 30; i++) {
      await phone.lanTick();
      final d = ZdmDatabase.open('${pcDir.path}/zdm_company_b2.db');
      final got = (d.setting('features_off') ?? '').contains('recovery_list');
      d.close();
      if (got) break;
      if (i == 29) fail('not sent');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    expect(phone.businessName, 'Shop One');

    // The business that is not open gets its daily backup too.
    int backups(ZdmDatabase d) => d.intOf("SELECT COUNT(*) FROM backup_history WHERE status = 'ok'");
    final d2 = ZdmDatabase.open('${pcDir.path}/zdm_company_b2.db');
    d2.exec('DELETE FROM backup_history');
    await pc.backupOthersIfDue();
    expect(backups(d2), 1);
    d2.close();

    // Off on the PC is off for every business.
    await pc.stopServer();
    await pc.switchBusiness('b2');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(pc.serverPort, isNull);

    phone.dispose();
    pc.dispose();
    phone.db.close();
    pc.db.close();
    pcDir.deleteSync(recursive: true);
    phDir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(seconds: 100)));
}
