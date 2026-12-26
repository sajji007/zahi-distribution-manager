import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart';

/// "Customers: all" ticked on the PC shows every route's shops on the
/// salesman's phone after a sync, without logging out; unticked goes back.
void main() {
  testWidgets('a permission changed on the PC works on the phone after a sync', (t) async {
    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    await t.runAsync(() async {
      final pc = await AppState.memory();
      final c = pc.core;
      c.setup.run(SetupInput(businessName: 'Test Traders', ownerName: 'S', phone: '03001234567', address: 'A',
          businessType: 'general', adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));
      final o = pc.login('owner', 'secret123');
      final mine = c.staff.create(o, name: 'Asif', kind: 'salesman');
      final other = c.staff.create(o, name: 'Bilal', kind: 'salesman');
      final r1 = c.routes.createRoute(o, name: '1', salesmanId: other);
      final r2 = c.routes.createRoute(o, name: '2', salesmanId: mine);
      for (var i = 0; i < 3; i++) {
        c.customers.create(o, CustomerInput(name: 'One $i', mobile: '0300123456$i', routeId: r1));
        c.customers.create(o, CustomerInput(name: 'Two $i', mobile: '0300123457$i', routeId: r2));
      }
      final uid = c.users.create(o, username: 'asif', displayName: 'Asif', role: DefaultRoles.salesman, password: 'secret123', staffId: mine);
      final server = SyncServer(pc.office);
      final port = await server.start(port: 0);
      final phone = await AppState.memory();
      final qr = await pc.office.startPairing(o, deviceName: 'P', userId: uid, host: '127.0.0.1', port: port);
      await phone.device.finishPairing(qr, await SyncClient('127.0.0.1', port)
          .post('/zdm/pair', await phone.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>)));
      await phone.syncNow();
      phone.login('asif', 'secret123');
      int shops() => phone.core.customers.listFor(phone.actor!).length;
      expect(shops(), 3);

      c.users.setRole(o, uid, DefaultRoles.salesman, extra: [Perm.customersAll]);
      await phone.lanTick(force: true); // by itself, every 5 seconds
      expect(shops(), 6);

      c.users.setRole(o, uid, DefaultRoles.salesman);
      await phone.syncNow();
      expect(shops(), 3);
      await server.stop();
      phone.dispose();
      pc.dispose();
    });
  });
}
