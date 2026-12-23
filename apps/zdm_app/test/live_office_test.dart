import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

/// A real office server and an owner phone on real files, over HTTP.
void main() {
  test('office copy on the owner phone stays live by itself, and a change made on an old copy recovers', () async {
    final office = await AppState.memory();
    office.core.setup.run(SetupInput(businessName: 'Test', ownerName: 'S', phone: '03001234567', businessType: 'general',
        adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));
    final o = office.login('owner', 'secret123');
    final oc = office.core;
    final shop = oc.customers.create(o, CustomerInput(name: 'First Shop'));
    final server = SyncServer(office.office);
    final port = await server.start(port: 0);
    final dir = Directory.systemTemp.createTempSync('zdm_phone');
    final path = '${dir.path}/phone.db';
    final phone = AppState(ZdmCore.open(ZdmDatabase.open(path)), dataDir: dir.path, dbPath: path);
    final qr = await office.office.startPairing(o, deviceName: 'Owner phone', userId: o.userId, host: '127.0.0.1', port: port);
    await phone.device.finishPairing(qr, await SyncClient('127.0.0.1', port)
        .post('/zdm/pair', await phone.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>)));
    phone.actor = phone.core.users.actorFor(o.userId);
    phone.db
      ..setSetting('sync_office_host', '127.0.0.1')
      ..setSetting('sync_office_port', '$port');
    await phone.syncNow();
    final view = await phone.openOfficeView();
    expect(view.viewOnly, isFalse);
    List<Object?> names(AppState s) => [for (final c in s.core.customers.listFor(s.actor!)) c['name']];

    // Only the phone's own 5-second timer runs from here on.
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 80 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(ok(), isTrue);
    }

    // New on the PC: shows on the open copy, same database, nothing reopened.
    final db = view.db;
    oc.customers.create(o, CustomerInput(name: 'Second Shop'));
    await until(() => names(view).contains('Second Shop'));
    expect(identical(db, view.db), isTrue);

    // Changed on the phone: reaches the PC, and the copy keeps it.
    view.core.customers.update(view.actor!, shop, CustomerInput(name: 'Renamed'));
    await until(() => oc.customers.get(shop)['name'] == 'Renamed');
    await until(() => view.officeStatus.value == 'saved');
    expect(view.core.customers.get(shop)['name'], 'Renamed');

    // Both change at the same moment: the PC wins, and the phone goes on by itself.
    oc.customers.create(o, CustomerInput(name: 'Third Shop'));
    view.core.customers.update(view.actor!, shop, CustomerInput(name: 'Too Late'));
    await until(() => view.officeStatus.value == 'again');
    expect(names(view), containsAll(['Third Shop', 'Renamed']));
    expect(oc.customers.get(shop)['name'], 'Renamed');
    view.core.customers.update(view.actor!, shop, CustomerInput(name: 'Now Fine'));
    await until(() => oc.customers.get(shop)['name'] == 'Now Fine');

    phone.officeViewClosed(view);
    view.dispose();
    phone.dispose();
    office.dispose();
    await server.stop();
  }, timeout: const Timeout(Duration(seconds: 90)));
}
