import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

/// Deleting a phone on the PC (1.4.19): it hands over what it still has, its
/// old data is cleared, and a fresh QR starts it clean. Real files over HTTP.
void main() {
  late Directory pcDir, phDir;
  late AppState pc, phone;
  const port = 47398;

  void setUpBusiness(String name) => pc.core.setup.run(SetupInput(businessName: name, ownerName: 'S', phone: '03001234567',
      businessType: 'general', adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));

  Future<Map<String, Object?>> code() async {
    if (pc.serverPort == null) await pc.startServer();
    final q = await pc.office.startPairing(pc.actor!, deviceName: 'Phone', userId: pc.actor!.userId, host: '127.0.0.1', port: port);
    return (jsonDecode(jsonEncode(q)) as Map).cast<String, Object?>();
  }

  Future<void> pair(DeviceSync d, Map<String, Object?> qr) async =>
      d.finishPairing(qr, await SyncClient('127.0.0.1', port).post('/zdm/pair', await d.pairingRequest(qr)));

  String customer(String name) => pc.core.customers.create(pc.actor!, CustomerInput(name: name));
  void receive(String c, int amount) => phone.device.receive(phone.actor!, customerId: c, amount: amount);
  String key() => pc.db.query("SELECT id, status, key_b64 FROM devices ORDER BY paired_at, rowid").map((d) => '${d['status']}:${d['key_b64'] != null}').join(' ');

  Future<void> start() async {
    HttpOverrides.global = null; // real HTTP, not the test one
    AppState.officePort = port;
    pcDir = Directory.systemTemp.createTempSync('zdm_pc');
    phDir = Directory.systemTemp.createTempSync('zdm_ph');
    pc = await AppState.open(pcDir.path);
    setUpBusiness('Shop One');
    pc.login('owner', 'secret123');
    phone = await AppState.open(phDir.path);
  }

  Future<void> stop() async {
    await pc.stopServer();
    phone.dispose();
    pc.dispose();
  }

  test('unsent payment reaches the office first, then the phone is empty; a fresh QR works', () async {
    await start();
    final c = customer('One Customer');
    await pair(phone.device, await code());
    phone.login('owner', 'secret123');
    phone.setPalette('indigo');
    await phone.syncNow();
    expect(phone.hasOfficeView, isTrue);
    receive(c, 50000);
    pc.office.removeDevice(pc.actor!, phone.device.deviceId!);
    expect(pc.office.devices(), isEmpty);

    expect(await phone.syncNow(), AppState.removedText);
    expect(pc.core.customers.balance(c), -50000);
    expect(key(), 'deleted:false'); // its key ended
    expect((phone.isSetUp, phone.actor, phone.clearedByOffice), (false, null, true));
    expect(phone.db.intOf('SELECT COUNT(*) FROM customers'), 0);
    expect(phone.palette, 'indigo');
    expect([for (final f in phDir.listSync()) f.path.split('/').last].where((f) => f == 'zdm_company.db' || f.endsWith('.zdb')), isEmpty);

    await pair(phone.device, await code());
    phone.login('owner', 'secret123');
    expect(phone.core.customers.listFor(phone.actor!).single['name'], 'One Customer');
    receive(c, 10000);
    await phone.lanTick();
    expect(pc.core.customers.balance(c), -60000);
    // Opened again after closing the app: still the new pairing.
    final again = await AppState.open(phDir.path);
    expect(again.isFieldDevice, isTrue);
    again.dispose();
    await stop();
  });

  test('only the deleted business is cleared from a phone with two', () async {
    await start();
    customer('One Customer');
    await pair(phone.device, await code());
    final first = phone.device.deviceId!;
    await pc.addBusiness('Shop Two');
    setUpBusiness('Shop Two');
    pc.login('owner', 'secret123');
    customer('Two Customer');
    final two = await code();
    await phone.pairAnotherBusiness((c, d) => pair(d, two));
    await pc.switchBusiness('b1');
    pc.login('owner', 'secret123');
    if (pc.serverPort == null) await pc.startServer();
    pc.office.removeDevice(pc.actor!, first);
    await phone.lanTick();
    expect(phone.businesses.list.length, 2); // business two is open and stays

    await phone.switchBusiness('b1');
    await phone.lanTick();
    expect([for (final b in phone.businesses.list) b['id']], ['b2']);
    phone.login('owner', 'secret123');
    expect(phone.core.customers.listFor(phone.actor!).single['name'], 'Two Customer');
    await stop();
  });

  test('a phone the office shut out before: a fresh QR replaces it and its unsent work comes along once', () async {
    await start();
    final c = customer('One Customer');
    await pair(phone.device, await code());
    phone.login('owner', 'secret123');
    receive(c, 20000);
    await phone.syncNow();
    phone.db.exec("UPDATE outbox SET status = 'sent'"); // the answer got lost
    receive(c, 30000);
    // As 1.4.18 deleted a phone: no key left.
    pc.db.exec("UPDATE devices SET status = 'deleted', key_b64 = NULL");
    await phone.lanTick();
    expect(phone.refusedByOffice, isTrue);
    expect(phone.isSetUp, isTrue); // nothing is cleared by a refusal
    final qr = await code();
    await phone.checkNewOffice(qr['office']);
    await phone.pairAnotherBusiness((c, d) => pair(d, qr));
    expect(phone.businesses.list.length, 1);
    phone.login('owner', 'secret123');
    await phone.lanTick();
    expect(phone.device.pendingEvents(), isEmpty);
    expect(pc.core.customers.balance(c), -50000);
    receive(c, 1000);
    await phone.lanTick();
    expect(pc.core.customers.balance(c), -51000);
    await stop();
  });

  testWidgets('the cleared phone opens on the QR page and says why', (t) async {
    final s = (await t.runAsync(() => AppState.memory()))!;
    addTearDown(s.dispose);
    s.clearedByOffice = true;
    await t.pumpWidget(ZdmApp(state: s));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('phone_cleared')), findsOneWidget);
    expect(find.text('Connect to office'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
