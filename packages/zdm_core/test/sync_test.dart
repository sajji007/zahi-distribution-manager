import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';
import 'package:zdm_license/signing.dart' show LicenseSigner;

import 'helpers.dart';

class Field {
  final ZdmCore core;
  final DeviceSync sync;
  Field(this.core) : sync = DeviceSync(core);
  factory Field.create(FixedClock clock, String id) =>
      Field(ZdmCore.open(ZdmDatabase.memory(), clock: clock, deviceId: id));
}

void main() {
  PasswordHasher.iterations = 1000;
  late World w;
  late ZdmCore office;
  late OfficeSync os;
  late SyncServer server;
  late SyncClient client;
  late String product, unit, vehicle, staff, userId, cust, other;

  late LicenseSigner signer;

  setUp(() async {
    // Test-only signing key (never a Zahi Tech key).
    signer = LicenseSigner(await LicenseSigner.fromSeed(List<int>.filled(32, 7)));
    w = World(licensePublicKey: await signer.publicKeyB64());
    office = w.core;
    os = OfficeSync(office);
    product = w.product('Water 1.5L', costRs: 50, priceRs: 150);
    unit = w.baseUnit(product);
    w.opening(product, 200);
    staff = office.staff.create(w.owner, name: 'Asif', kind: 'salesman');
    userId = office.users.create(w.owner, username: 'asif', displayName: 'Asif', role: DefaultRoles.salesman,
        pin: '4321', staffId: staff);
    vehicle = office.vehicles.create(w.owner, number: 'LEA-77', salesmanId: staff);
    final ld = office.vehicles.createLoading(w.owner, vehicleId: vehicle, warehouseId: w.warehouse,
        lines: [LoadLine(product, unit, 50)]);
    office.vehicles.confirmLoading(w.owner, ld);
    cust = w.customer('Assigned Shop', salesmanId: staff, openingRs: 2000, mobile: '03005555555');
    other = w.customer('Not Mine', mobile: '03006666666');
    server = SyncServer(os);
    final port = await server.start(port: 0, address: null);
    client = SyncClient('127.0.0.1', port);
  });

  tearDown(() => server.stop());

  Future<(Field, Actor)> pair() async {
    final f = Field.create(w.clock, 'phone-1');
    final qr = await os.startPairing(w.owner, deviceName: 'Asif phone', userId: userId, vehicleId: vehicle, host: '127.0.0.1');
    final req = await f.sync.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>);
    final resp = await client.post('/zdm/pair', req);
    await f.sync.finishPairing(qr, resp);
    final actor = f.core.users.login('asif', '4321', pin: true, deviceId: f.sync.deviceId);
    return (f, actor);
  }

  Future<Map<String, Object?>> lanSync(Field f) async =>
      f.sync.handleReply(await client.post('/zdm/sync', await f.sync.buildMessage()));

  test('pairing over Wi-Fi gives the phone its vehicle stock and only its customers', () async {
    office.orders.create(w.owner, customerId: cust, lines: [SaleLineInput(productId: product, unitId: w.baseUnit(product), qty: 8)]);
    final (f, actor) = await pair();
    // Usual order: 8 in the last 4 weeks is 2 a week.
    expect(f.sync.usualLines(cust).single['qty'], 2);
    expect(f.sync.available(product), 50);
    expect(f.core.customers.listFor(actor).map((r) => r['id']), [cust]);
    expect(f.sync.customerBalance(cust), w.rs(2000));
    expect(f.sync.ownerView(), isNull); // staff never get company totals
    expect(actor.can(Perm.totalsView), isFalse);
    expect(() => f.sync.addCustomer(actor, CustomerInput(name: 'Fake Shop'), openingBalance: w.rs(100)), throwsA(anything));
    expect(os.devices().single['status'], 'active');
  });

  test('staff phone gets no company totals; admin phone gets all shops and the office summary', () async {
    final admin = office.users.create(w.owner, username: 'boss', displayName: 'Boss', role: DefaultRoles.admin, pin: '9999');
    final g = Field.create(w.clock, 'phone-a');
    final qr = await os.startPairing(w.owner, deviceName: 'Boss phone', userId: admin, host: '127.0.0.1');
    await g.sync.finishPairing(qr, await client.post('/zdm/pair', await g.sync.pairingRequest(qr)));
    final actor = g.core.users.login('boss', '9999', pin: true, deviceId: g.sync.deviceId);
    expect(actor.can(Perm.totalsView), isTrue);
    expect(g.core.customers.listFor(actor).map((r) => r['id']).toSet(), {cust, other});
    final o = g.sync.ownerView()!;
    expect((o['dash'] as Map)['receivables'], w.rs(2000));
    expect((o['top_due'] as List).first['name'], 'Assigned Shop');
    // Owner/admin phone switches a feature off; the office follows after sync.
    g.sync.setFeature(actor, 'insights', false);
    expect(g.core.setup.featureOn('insights'), isFalse);
    expect(office.setup.featureOn('insights'), isTrue);
    await g.sync.handleReply(await client.post('/zdm/sync', await g.sync.buildMessage()));
    expect(office.setup.featureOn('insights'), isFalse);
    expect(g.core.setup.featureOn('insights'), isFalse);
    expect(g.core.setup.featureOn('reports'), isTrue);
    // A new shop added on the owner phone keeps its previous balance at the office.
    final nc = g.sync.addCustomer(actor, CustomerInput(name: 'New Phone Shop', mobile: '03001112223'), openingBalance: w.rs(750));
    expect(g.sync.customerBalance(nc), w.rs(750));
    await g.sync.handleReply(await client.post('/zdm/sync', await g.sync.buildMessage()));
    expect(office.customers.balance(nc), w.rs(750));
    // The owner/admin phone gets a view-only copy of all office data,
    // without passwords, PINs or sync keys.
    final bytes = await g.sync.fetchMirror(client);
    final tmp = File('${Directory.systemTemp.createTempSync('m').path}/o.zdb')..writeAsBytesSync(bytes);
    final m = ZdmDatabase.open(tmp.path);
    expect(m.intOf('SELECT COUNT(*) FROM customers'), 3);
    expect(m.setting('sync_office_priv'), isNull);
    expect(m.intOf('SELECT COUNT(*) FROM users WHERE password_hash IS NOT NULL OR pin_hash IS NOT NULL'), 0);
    expect(m.setting('business_name'), office.db.setting('business_name'));
    m.close();
    // Working on the copy: changes go to the office PC as they are made.
    final base = g.core.db.setting('office_view_base')!;
    expect(g.core.db.setting('office_view_edit'), '1');
    final mc = ZdmCore.open(ZdmDatabase.open(tmp.path), clock: w.clock);
    final batches = <List<List<Object?>>>[];
    mc.db
      ..journaling = true
      ..onJournal = batches.add;
    final ma = mc.users.actorFor(admin);
    mc.customers.update(ma, cust, CustomerInput(name: 'Renamed On Phone', salesmanId: staff));
    mc.db.setSetting('sync_office_host', '1.2.3.4'); // device-only setting: never sent
    // A sync with nothing new (phones do this every 30 seconds) changes nothing.
    await g.sync.handleReply(await client.post('/zdm/sync', await g.sync.buildMessage()));
    final send = [for (final b in batches) ...officeSendable(b)];
    expect(send.where((st) => (st.first as String).contains('settings')), isEmpty);
    batches.clear();
    final r = await g.sync.sendOfficeChanges(client, base, send);
    expect(r['status'], 'ok');
    expect(office.customers.get(cust)['name'], 'Renamed On Phone');
    // The office changed after that: an old copy is refused, nothing saved.
    office.customers.update(w.owner, cust, CustomerInput(name: 'Office Name', salesmanId: staff));
    mc.customers.update(ma, cust, CustomerInput(name: 'Late Phone Name', salesmanId: staff));
    final r2 = await g.sync.sendOfficeChanges(client, r['base'] as String, [for (final b in batches) ...b]);
    expect(r2['status'], 'stale');
    expect(office.customers.get(cust)['name'], 'Office Name');
    expect(officeStatementAllowed('UPDATE devices SET key_b64 = ?', const ['x']), isFalse);
    expect(officeStatementAllowed('INSERT INTO settings(key, value) VALUES (?, ?)', const ['sync_key', 'x']), isFalse);
    mc.db.close();
  });

  test('a manager phone with no vehicle sees warehouse stock and sells from the warehouse', () async {
    final mgrStaff = office.staff.create(w.owner, name: 'Ayan', kind: 'manager');
    final mgr = office.users.create(w.owner, username: 'ayan', displayName: 'Ayan', role: DefaultRoles.manager,
        pin: '5555', staffId: mgrStaff);
    final f = Field.create(w.clock, 'phone-m');
    final qr = await os.startPairing(w.owner, deviceName: 'Ayan phone', userId: mgr, host: '127.0.0.1');
    await f.sync.finishPairing(qr, await client.post('/zdm/pair', await f.sync.pairingRequest(qr)));
    final actor = f.core.users.login('ayan', '5555', pin: true, deviceId: f.sync.deviceId);
    expect(f.sync.available(product), 150); // 200 opening - 50 loaded on the van
    final sale = f.sync.sell(actor, customerId: other, lines: [SaleLineInput(productId: product, unitId: unit, qty: 10)]);
    expect(f.sync.available(product), 140);
    expect(() => f.sync.sell(actor, customerId: other, lines: [SaleLineInput(productId: product, unitId: unit, qty: 141)]),
        throwsA(isA<ValidationError>()));
    await lanSync(f);
    expect(office.stock.onHand(product, w.warehouse), 140);
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle)), 50);
    expect(office.sales.invoice(sale.id)['kind'], 'counter');
  });

  test('offline sale and recovery sync to the office exactly once', () async {
    final (f, actor) = await pair();
    final sale = f.sync.sell(actor, customerId: cust,
        lines: [SaleLineInput(productId: product, unitId: unit, qty: 10)], payments: [PaymentInput('cash', w.rs(1000))]);
    f.sync.receive(actor, customerId: cust, amount: w.rs(500));
    expect(sale.total, w.rs(1500));
    expect(f.sync.available(product), 40);
    expect(f.sync.customerBalance(cust), w.rs(2000 + 500 - 500));
    expect(() => f.sync.sell(actor, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 41)]),
        throwsA(isA<ValidationError>()));
    expect(() => f.sync.receive(actor, customerId: other, amount: 100), throwsA(isA<ZdmException>()));

    final r = await lanSync(f);
    expect(r['applied'], 2);
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle)), 40);
    expect(office.customers.balance(cust), w.rs(2000));
    expect(office.sales.invoice(sale.id)['invoice_no'], startsWith('D1-'));
    expect(f.sync.available(product), 40);

    // Sending the same events again (e.g. lost reply) changes nothing.
    f.core.db.exec("UPDATE outbox SET status = 'pending'");
    final again = await lanSync(f);
    expect(again['applied'], 2);
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle)), 40);
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 1);
    expect(office.db.intOf("SELECT COUNT(*) FROM receipts WHERE kind = 'recovery'"), 1);
  });

  test('signature, photo and GPS point from the phone reach the office once', () async {
    final (f, actor) = await pair();
    final sig = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
    final photo = Uint8List.fromList(List<int>.generate(3000, (i) => i % 251));
    final sale = f.sync.sell(actor, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 2)],
        attachments: [AttachmentInput('signature', 'image/png', sig), AttachmentInput('photo', 'image/jpeg', photo)],
        lat: 31.5204, lng: 74.3587);
    final rcp = f.sync.receive(actor, customerId: cust, amount: w.rs(100), lat: 31.52, lng: 74.35);
    expect((await lanSync(f))['applied'], 2);
    final list = office.attachments.list('invoice', sale.id);
    expect(list.map((r) => r['kind']), ['photo', 'signature']);
    expect(office.attachments.data(list.last['id'] as String), sig);
    expect(office.attachments.data(list.first['id'] as String), photo);
    final inv = office.db.one('SELECT lat, lng FROM invoices WHERE id = ?', [sale.id])!;
    expect(inv['lat'], closeTo(31.5204, 1e-9));
    expect(inv['lng'], closeTo(74.3587, 1e-9));
    expect(office.db.one('SELECT lat FROM receipts WHERE id = ?', [rcp])!['lat'], closeTo(31.52, 1e-9));
    // The shop gets the first point; the later receipt point does not move it.
    expect(office.customers.get(cust)['lat'], closeTo(31.5204, 1e-9));
    // Re-sent events add nothing.
    f.core.db.exec("UPDATE outbox SET status = 'pending'");
    await lanSync(f);
    expect(office.db.intOf('SELECT COUNT(*) FROM attachments'), 2);
    // Bad input is refused.
    expect(() => office.attachments.add(w.owner, 'invoice', sale.id, AttachmentInput('photo', 'application/pdf', sig)),
        throwsA(isA<ValidationError>()));
    expect(() => office.attachments.add(w.owner, 'invoice', 'nope', AttachmentInput('photo', 'image/jpeg', sig)),
        throwsA(isA<ValidationError>()));
  });

  test('replayed or tampered messages are rejected', () async {
    final (f, actor) = await pair();
    f.sync.receive(actor, customerId: cust, amount: w.rs(100));
    final msg = await f.sync.buildMessage();
    await client.post('/zdm/sync', msg);
    await expectLater(client.post('/zdm/sync', msg), throwsA(predicate((e) => e is ZdmException && e.code == 'replay')));
    final tampered = await f.sync.buildMessage();
    final ct = base64Decode(tampered['ct'] as String)..[0] ^= 1;
    tampered['ct'] = base64Encode(ct);
    await expectLater(client.post('/zdm/sync', tampered), throwsA(predicate((e) => e is ZdmException && e.code == 'tampered')));
    expect(office.db.intOf("SELECT COUNT(*) FROM receipts WHERE kind = 'recovery'"), 1);
  });

  test('wrong pairing code and revoked device are refused', () async {
    final f = Field.create(w.clock, 'phone-x');
    final qr = await os.startPairing(w.owner, deviceName: 'X', userId: userId, vehicleId: vehicle);
    final req = await f.sync.pairingRequest(qr);
    req['code'] = 'WRONGCODE';
    await expectLater(client.post('/zdm/pair', req), throwsA(isA<ZdmException>()));
    final (g, actor) = await pair();
    os.revoke(w.owner, g.sync.deviceId!);
    g.sync.receive(actor, customerId: cust, amount: 100);
    await expectLater(lanSync(g), throwsA(predicate((e) => e is ZdmException && e.code == 'device_revoked')));
  });

  test('a phone paired twice can be deleted from the list; it is told to clear itself and a new phone gets a new prefix', () async {
    final (g, actor) = await pair();
    final id = g.sync.deviceId!;
    final prefix = os.devices().firstWhere((d) => d['id'] == id)['number_prefix'];
    os.removeDevice(w.owner, id);
    expect(os.devices().where((d) => d['id'] == id), isEmpty);
    final before = g.core.db.intOf('SELECT COUNT(*) FROM customers');
    await lanSync(g);
    expect((g.sync.removedByOffice, g.core.db.intOf('SELECT COUNT(*) FROM customers')), (true, before));
    final (h, _) = await pair();
    expect(os.devices().firstWhere((d) => d['id'] == h.sync.deviceId)['number_prefix'], isNot(prefix));
  });

  test('stock changed at office before sync → conflict, office decides', () async {
    final (f, actor) = await pair();
    f.sync.sell(actor, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 10)],
        payments: [PaymentInput('cash', w.rs(1500))]);
    // Meanwhile the office unloads 45 bottles from the vehicle.
    office.vehicles.unload(w.owner, vehicleId: vehicle, warehouseId: w.warehouse, lines: [(productId: product, baseQty: 45)]);
    final r = await lanSync(f);
    expect(r['conflicts'], 1);
    expect(f.sync.pendingEvents().single['status'], 'conflict');
    final c = os.conflicts().single;
    expect(c['reason'], contains('insufficient_stock'));
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 0);
    // Office puts the stock back and retries: applied once.
    final ld = office.vehicles.createLoading(w.owner, vehicleId: vehicle, warehouseId: w.warehouse, lines: [LoadLine(product, unit, 45)], kind: 'additional');
    office.vehicles.confirmLoading(w.owner, ld);
    expect(os.resolve(w.owner, c['id'] as String, retry: true)['status'], 'applied');
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 1);
    final r2 = await lanSync(f);
    expect(r2['applied'], 1);
    expect(f.sync.pendingEvents(), isEmpty);
    expect(f.sync.available(product), 40);
  });

  test('file package: preview, import once, duplicate import ignored, reply package', () async {
    final (f, actor) = await pair();
    f.sync.sell(actor, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 5)],
        payments: [PaymentInput('cash', w.rs(750))]);
    f.sync.expense(actor, categoryId: f.core.db.scalar<String>("SELECT id FROM expense_categories WHERE name = 'Fuel'")!, amount: w.rs(300));
    final pkg = await f.sync.exportPackage();
    final preview = await os.importPackage(pkg, preview: true);
    expect(preview['events'], 2);
    expect(preview['already_imported'], false);
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 0);
    final res = await os.importPackage(pkg);
    expect((res['results'] as List).where((x) => (x as Map)['status'] == 'applied').length, 2);
    final dup = await os.importPackage(pkg);
    expect(dup['already_imported'], true);
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 1);
    expect(office.db.intOf("SELECT COUNT(*) FROM expenses WHERE status = 'pending'"), 1); // salesman can't self-approve
    final back = await os.exportPackage(f.sync.deviceId!);
    final r = await f.sync.importPackage(back);
    expect(r['applied'], 2);
    expect(await f.sync.importPackage(back), {'already_imported': true});
    expect(f.sync.available(product), 45);
  });

  test('two phones sell offline at the same time; both sync once, each from its own vehicle', () async {
    final now = w.clock.nowUtc();
    await office.activateLicense(w.owner, await signer.sign(License(id: 'T1', customerName: 'Test', businessName: 'Test',
        phone: '', plan: 'standard', machine: office.license.state.activationCode, maxDevices: 3, modules: const [],
        issuedAt: now, expiresAt: now.add(const Duration(days: 30)))));
    final (f1, a1) = await pair();
    final staff2 = office.staff.create(w.owner, name: 'Bilal', kind: 'salesman');
    final user2 = office.users.create(w.owner, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.salesman,
        pin: '9876', staffId: staff2);
    final vehicle2 = office.vehicles.create(w.owner, number: 'LEB-12', salesmanId: staff2);
    final ld = office.vehicles.createLoading(w.owner, vehicleId: vehicle2, warehouseId: w.warehouse, lines: [LoadLine(product, unit, 30)]);
    office.vehicles.confirmLoading(w.owner, ld);
    final cust2 = w.customer('Bilal Shop', salesmanId: staff2);
    final f2 = Field.create(w.clock, 'phone-2');
    final qr = await os.startPairing(w.owner, deviceName: 'Bilal phone', userId: user2, vehicleId: vehicle2, host: '127.0.0.1');
    await f2.sync.finishPairing(qr, await client.post('/zdm/pair', await f2.sync.pairingRequest(qr)));
    final a2 = f2.core.users.login('bilal', '9876', pin: true, deviceId: f2.sync.deviceId);

    // Both offline at once.
    final s1 = f1.sync.sell(a1, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 20)],
        payments: [PaymentInput('cash', w.rs(3000))]);
    final s2 = f2.sync.sell(a2, customerId: cust2, lines: [SaleLineInput(productId: product, unitId: unit, qty: 25)]);
    expect(f2.sync.available(product), 5);
    expect(() => f2.sync.sell(a2, customerId: cust2, lines: [SaleLineInput(productId: product, unitId: unit, qty: 6)]),
        throwsA(isA<ValidationError>()));

    // Phone 2 syncs first, then phone 1; the first reply to phone 1 is lost.
    await lanSync(f2);
    await client.post('/zdm/sync', await f1.sync.buildMessage());
    await lanSync(f1);
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle)), 30);
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle2)), 5);
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 2);
    final no1 = office.sales.invoice(s1.id)['invoice_no'] as String;
    final no2 = office.sales.invoice(s2.id)['invoice_no'] as String;
    expect(no1.split('-').first, isNot(no2.split('-').first));
    expect(office.customers.balance(cust2), w.rs(25 * 150));
    expect(office.ledger.trialBalance().fold<int>(0, (s, r) => s + (r['debit'] as int) - (r['credit'] as int)), 0);
  });

  test('phone gets the logo, payment QR and last bills of its own shops, once, and prints an old bill like the office', () async {
    office.db.setSetting('company_logo', base64Encode([1, 2, 3]));
    office.db.setSetting('print_qr', base64Encode([4, 5]));
    String sell(String c, int qty) => office.sales.createInvoice(w.owner, customerId: c, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: product, unitId: unit, qty: qty)], payments: [PaymentInput('cash', w.rs(100))]);
    final ids = [for (var i = 1; i <= 6; i++) sell(cust, i)];
    sell(other, 3);
    final (f, _) = await pair();
    await lanSync(f);
    final bills = f.sync.oldBills(cust);
    expect(bills, hasLength(5)); // the newest five
    expect(f.sync.oldBills(other), isEmpty);
    final mine = f.core.printing.phoneBill(bills.first, customer: 'Assigned Shop'), theirs = office.printing.invoice(w.owner, ids.last);
    expect([mine.logo, mine.qr, mine.qrLabel], [theirs.logo, theirs.qr, theirs.qrLabel]);
    expect(mine.logo, [1, 2, 3]);
    expect([for (final t in mine.totals) '${t.label} ${t.value}'], [for (final t in theirs.totals) '${t.label} ${t.value}']);
    expect([for (final l in mine.lines) '${l.name} ${l.qty} ${l.amount}'], [for (final l in theirs.lines) '${l.name} ${l.qty} ${l.amount}']);

    // Nothing changed: not sent again. A return changes that bill.
    Future<Map> reply() async {
      final env = await os.handle(await f.sync.buildMessage());
      return (await SyncCrypto.open(env, f.core.db.setting('sync_key')!) as Map)['snapshot'] as Map;
    }

    var s = await reply();
    expect((s.containsKey('art'), s.containsKey('bills')), (false, false));
    final line = office.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [ids.last])!['id'] as String;
    office.sales.salesReturn(w.owner, invoiceId: ids.last, reason: 'extra', lines: [(invoiceLineId: line, baseQty: 2, condition: 'good')]);
    s = await reply();
    expect((s.containsKey('art'), s.containsKey('bills')), (false, true));
    await lanSync(f);
    expect(f.sync.oldBills(cust).first['cr'], w.rs(300));
    // The logo taken off in the office goes from the phone too.
    office.db.exec("DELETE FROM settings WHERE key = 'company_logo'");
    await lanSync(f);
    expect(f.core.printing.phoneBill(bills.first, customer: 'x').logo, isNull);
  });

  test('a discount given on the phone reaches the office bill', () async {
    final (f, actor) = await pair();
    final boss = Actor(userId: actor.userId, displayName: 'x', roleName: 'x', permissions: {...actor.permissions, Perm.salesDiscount}, staffId: staff);
    final r = f.sync.sell(boss, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 4)], invoiceDiscount: w.rs(50));
    expect(r.total, w.rs(550));
    final p = jsonDecode(f.core.db.one("SELECT payload FROM outbox WHERE type = 'invoice.create'")!['payload'] as String) as Map;
    expect((p['payload'] as Map)['invoice_discount'], w.rs(50));
  });

  test('user permission "see customer credit": without it the phone gets no balance, and bills and reports leave it out', () async {
    String sell(int qty) => office.sales.createInvoice(w.owner, customerId: cust, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: product, unitId: unit, qty: qty)], payments: [PaymentInput('cash', w.rs(100))]);
    final inv = sell(2);
    office.db.exec('UPDATE customers SET credit_limit = ? WHERE id = ?', [w.rs(2300), cust]);
    final (f, _) = await pair();
    await lanSync(f);
    expect((f.sync.hidesBalance, f.sync.customerBalance(cust)), (false, w.rs(2200)));
    List<String> labels(PrintDoc d) => [for (final t in d.totals) t.label];
    expect(labels(f.core.printing.phoneBill(f.sync.oldBills(cust).single, customer: 'x')), containsAll(['Previous balance', 'Total due', 'Total balance']));

    // Unticked for this user: at the next sync the phone has no balance at all.
    office.users.setRole(w.owner, userId, DefaultRoles.salesman, denied: [Perm.balanceView]);
    await lanSync(f);
    expect((f.sync.hidesBalance, f.sync.customerBalance(cust)), (true, 0));
    expect(f.core.db.query('SELECT 1 FROM m_customer_balances WHERE balance <> 0'), isEmpty);
    final old = f.sync.oldBills(cust).single;
    expect(old['b'], w.rs(200)); // this bill alone, not the 2,000 from before
    final hidden = labels(f.core.printing.phoneBill(old, customer: 'x'));
    expect(hidden, containsAll(['Subtotal', 'Total', 'Paid']));
    for (final l in ['Previous balance', 'Total due', 'Total balance']) {
      expect(hidden, isNot(contains(l)));
    }
    final user = office.users.actorFor(userId);
    expect(labels(office.printing.invoice(user, inv)), isNot(contains('Previous balance')));
    expect(labels(office.printing.invoice(w.owner, inv)), contains('Previous balance'));
    expect(() => office.printing.statement(user, cust, const [], from: '2026-01-01', to: '2026-01-31'), throwsA(isA<PermissionDenied>()));

    // He still sells and collects. Over the credit limit: the office decides.
    final actor = f.core.users.actorFor(userId, deviceId: f.sync.deviceId);
    f.sync.receive(actor, customerId: cust, amount: w.rs(150));
    f.sync.sell(actor, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 3)]);
    await lanSync(f);
    expect(office.customers.balance(cust), w.rs(2050));
    expect(office.db.intOf("SELECT COUNT(*) FROM sync_conflicts WHERE status = 'open'"), 1);

    // Ticked again: it comes back.
    office.users.setRole(w.owner, userId, DefaultRoles.salesman);
    await lanSync(f);
    expect(f.sync.hidesBalance, isFalse);
    expect(f.sync.customerBalance(cust), greaterThan(w.rs(2000)));
  });

  test('update to 1.4.19: everyone who saw customers still sees the credit; an unticked user stays unticked', () {
    final db = office.db;
    db.exec("UPDATE roles SET permissions = REPLACE(permissions, '\"customers.balance\",', '')");
    office.db.insert('roles', {'id': 'own', 'name': 'Own role', 'permissions': jsonEncode([Perm.customersView]), 'created_at': office.ctx.now()});
    db.exec("DELETE FROM settings WHERE key = 'roles_v1419'");
    expect(office.users.actorFor(userId).can(Perm.balanceView), isFalse);
    office.users.seedRoles();
    office.users.markRolesUpgraded();
    expect(office.users.actorFor(userId).can(Perm.balanceView), isTrue);
    expect(office.users.rolePermissions('Own role'), contains(Perm.balanceView));
    expect(office.users.rolePermissions(DefaultRoles.warehouse), isNot(contains(Perm.balanceView)));
    office.users.setRole(w.owner, userId, DefaultRoles.salesman, denied: [Perm.balanceView]);
    office.users.seedRoles();
    expect(office.users.actorFor(userId).can(Perm.balanceView), isFalse);
  });

  test('a deleted phone may hand over its last work only: no data back, no office copy, and a conflict can still be settled', () async {
    final (f, actor) = await pair();
    final id = f.sync.deviceId!;
    f.sync.receive(actor, customerId: cust, amount: w.rs(500));
    f.sync.sell(actor, customerId: cust, lines: [SaleLineInput(productId: product, unitId: unit, qty: 10)]);
    office.vehicles.unload(w.owner, vehicleId: vehicle, warehouseId: w.warehouse, lines: [(productId: product, baseQty: 45)]);
    os.removeDevice(w.owner, id);
    w.customer('Later Shop', salesmanId: staff);
    await lanSync(f);
    expect((f.sync.removedByOffice, f.sync.hasUnsent), (true, false));
    expect(f.core.customers.listFor(actor).length, 1);
    expect(office.customers.balance(cust), w.rs(1500));
    final c = os.conflicts().single;
    office.vehicles.confirmLoading(w.owner, office.vehicles.createLoading(w.owner, vehicleId: vehicle, warehouseId: w.warehouse, lines: [LoadLine(product, unit, 20)]));
    expect(os.resolve(w.owner, c['id'] as String, retry: true)['status'], 'applied');
    // Cleared: shut out for good.
    await client.post('/zdm/sync', await f.sync.buildMessage(cleared: true));
    await expectLater(lanSync(f), throwsA(predicate((e) => e is ZdmException && e.code == 'device_revoked')));
  });

  test('a blocked phone stays shut out also after it is deleted', () async {
    final (f, _) = await pair();
    os.revoke(w.owner, f.sync.deviceId!);
    os.removeDevice(w.owner, f.sync.deviceId!);
    await expectLater(lanSync(f), throwsA(predicate((e) => e is ZdmException && e.code == 'device_revoked')));
    expect(f.sync.removedByOffice, isFalse);
  });

  test('last rate per shop and item, on the PC and on the phone; the office knows the app version of a phone', () async {
    String sell(String c, int rate, String date) {
      return office.sales.createInvoice(w.owner, customerId: c, kind: 'counter', locationId: w.warehouse, date: date,
          lines: [SaleLineInput(productId: product, unitId: unit, qty: 1, price: w.rs(rate))]);
    }
    List<Object?> of(List<Map<String, Object?>> r) => [for (final x in r) x['price']];
    final today = office.ctx.today();
    sell(cust, 140, today);
    final newest = sell(cust, 130, today);
    sell(other, 99, today);
    expect(of(office.sales.lastRates([cust])), [w.rs(130)]);
    DeviceSync.appVersion = null;
    final (f, _) = await pair();
    expect(os.appOf(f.sync.deviceId!), isNull);
    await lanSync(f);
    expect(os.appOf(f.sync.deviceId!), 'old');
    expect(of(f.sync.lastRates(cust)), [w.rs(130)]);
    expect(f.sync.lastRates(cust).single['unit_name'], isNotEmpty);
    expect(f.sync.lastRates(other), isEmpty); // not his shop
    DeviceSync.appVersion = '1.4.19';
    addTearDown(() => DeviceSync.appVersion = null);
    office.sales.cancelInvoice(w.owner, newest, 'wrong rate');
    await lanSync(f);
    expect(of(f.sync.lastRates(cust)), [w.rs(140)]);
    expect(os.appOf(f.sync.deviceId!), '1.4.19');
    // Nothing changed: not sent again.
    final mark = f.core.db.setting('m_rates_mark');
    f.core.db.setSetting('m_rates', '[]');
    await lanSync(f);
    expect((f.core.db.setting('m_rates'), f.core.db.setting('m_rates_mark')), ('[]', mark));
  });
}
