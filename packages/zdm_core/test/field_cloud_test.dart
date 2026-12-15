import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

class Phone {
  final ZdmCore core;
  final DeviceSync sync;
  Phone(this.core) : sync = DeviceSync(core);
  factory Phone.create(FixedClock clock, String id) => Phone(ZdmCore.open(ZdmDatabase.memory(), clock: clock, deviceId: id));
}

/// Runs the real ZDM Cloud worker (cloud/src) on a local Node server.
/// Skipped where Node 22 with node:sqlite is not installed.
Future<(Process, String)?> startCloud() async {
  final server = File('../../cloud/test/server.mjs');
  if (!server.existsSync()) return null;
  for (final node in ['node', '/opt/node22/bin/node']) {
    try {
      final port = 18000 + DateTime.now().microsecond % 2000;
      final p = await Process.start(node, ['--experimental-sqlite', '--no-warnings', server.path, '$port']);
      final ready = Completer<bool>();
      p.stdout.transform(utf8.decoder).listen((t) {
        if (t.contains('ready') && !ready.isCompleted) ready.complete(true);
      });
      p.stderr.transform(utf8.decoder).listen((t) => stderr.write(t));
      unawaited(p.exitCode.then((_) {
        if (!ready.isCompleted) ready.complete(false);
      }));
      if (await ready.future.timeout(const Duration(seconds: 10), onTimeout: () => false)) return (p, 'http://127.0.0.1:$port');
      p.kill();
    } on ProcessException {
      continue;
    }
  }
  return null;
}

void main() {
  PasswordHasher.iterations = 1000;
  CloudCrypto.iterations = 1000;
  BackupService.iterations = 1000;

  late World w;
  late ZdmCore office;
  late OfficeSync os;
  late SyncServer server;
  late SyncClient client;
  late String product, unit, vehicle, driverStaff, bookerStaff, bookerUser, driverUser, route, shopA, shopB;

  setUp(() async {
    w = World();
    office = w.core;
    os = OfficeSync(office);
    product = w.product('Juice 250ml', costRs: 40, priceRs: 60);
    unit = w.baseUnit(product);
    w.opening(product, 500);
    bookerStaff = office.staff.create(w.owner, name: 'Bilal', kind: 'salesman');
    driverStaff = office.staff.create(w.owner, name: 'Dawood', kind: 'driver');
    bookerUser = office.users.create(w.owner, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.orderBooker,
        pin: '1111', staffId: bookerStaff);
    driverUser = office.users.create(w.owner, username: 'dawood', displayName: 'Dawood', role: DefaultRoles.driver,
        pin: '2222', staffId: driverStaff);
    vehicle = office.vehicles.create(w.owner, number: 'LES-11', driverId: driverStaff);
    final today = DateTime.parse(office.ctx.today()).weekday;
    route = office.routes.createRoute(w.owner, name: 'Model Town', salesmanId: bookerStaff, visitDays: '$today');
    shopA = w.customer('Ahmad Store', routeId: route, mobile: '03001111111');
    shopB = w.customer('Bari Mart', routeId: route, mobile: '03002222222');
    server = SyncServer(os);
    client = SyncClient('127.0.0.1', await server.start(port: 0));
  });
  tearDown(() => server.stop());

  Future<(Phone, Actor)> pair(String name, String user, String pin, {String? vehicleId}) async {
    final f = Phone.create(w.clock, 'phone-$name');
    final qr = await os.startPairing(w.owner, deviceName: name, userId: user == 'bilal' ? bookerUser : driverUser,
        vehicleId: vehicleId, host: '127.0.0.1');
    final req = await f.sync.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>);
    await f.sync.finishPairing(qr, await client.post('/zdm/pair', req));
    return (f, f.core.users.login(user, pin, pin: true, deviceId: f.sync.deviceId));
  }

  Future<Map<String, Object?>> lanSync(Phone f) async => f.sync.handleReply(await client.post('/zdm/sync', await f.sync.buildMessage()));

  test('1.2 roles: order booker exists and older built-in roles get the new permissions once', () {
    final db = office.db;
    expect(db.one('SELECT 1 FROM roles WHERE name = ?', [DefaultRoles.orderBooker]), isNotNull);
    List<String> perms(String role) =>
        (jsonDecode(db.scalar<String>('SELECT permissions FROM roles WHERE name = ?', [role])!) as List).cast<String>();
    expect(perms(DefaultRoles.manager), containsAll([Perm.dispatchManage, Perm.teamView, Perm.visitsCreate]));
    // A company from 1.1: Manager lacks the new permissions, no upgrade mark.
    db.exec('UPDATE roles SET permissions = ? WHERE name = ?',
        [jsonEncode(perms(DefaultRoles.manager).where((p) => p != Perm.dispatchManage).toList()), DefaultRoles.manager]);
    db.exec("DELETE FROM settings WHERE key = 'roles_v12'");
    office.users.seedRoles();
    office.users.markRolesUpgraded();
    expect(perms(DefaultRoles.manager), contains(Perm.dispatchManage));
    // After the upgrade an owner's own change is kept.
    db.exec('UPDATE roles SET permissions = ? WHERE name = ?',
        [jsonEncode(perms(DefaultRoles.manager).where((p) => p != Perm.dispatchManage).toList()), DefaultRoles.manager]);
    office.users.seedRoles();
    expect(perms(DefaultRoles.manager), isNot(contains(Perm.dispatchManage)));
  });

  test('order booker: route plan, visits with reason, booking, repeat last order', () async {
    final (f, booker) = await pair('Bilal phone', 'bilal', '1111');
    final today = f.core.ctx.today();
    final plan = f.sync.routePlan(booker, today);
    expect(plan.map((c) => c['name']), containsAll(['Ahmad Store', 'Bari Mart']));
    expect(plan.every((c) => c['visit'] == null), isTrue);
    expect(() => f.sync.logVisit(booker, customerId: shopB, outcome: 'no_order'), throwsA(isA<ValidationError>()));
    f.sync.logVisit(booker, customerId: shopB, outcome: 'no_order', reason: 'Shop closed', lat: 31.48, lng: 74.32);
    final oid = f.sync.bookOrder(booker, customerId: shopA, lines: [SaleLineInput(productId: product, unitId: unit, qty: 24)]);
    f.sync.logVisit(booker, customerId: shopA, outcome: 'order', orderId: oid, amount: w.rs(1440), lat: 31.49, lng: 74.33);
    expect(f.sync.visitState(shopA, today), 'order');
    expect(f.sync.visitState(shopB, today), 'no_order');
    expect(f.sync.bookedToday(today).count, 1);
    expect((await lanSync(f))['applied'], 3);

    final visits = office.visits.forDate(today);
    expect(visits.map((v) => v['outcome']), containsAll(['order', 'no_order']));
    expect(visits.firstWhere((v) => v['outcome'] == 'no_order')['reason'], 'Shop closed');
    expect(office.db.one('SELECT lat FROM customers WHERE id = ?', [shopB])!['lat'], closeTo(31.48, 1e-9));
    final team = office.team.today(w.owner, today).firstWhere((r) => r['name'] == 'Bilal');
    expect(team['visits'], 2);
    expect(team['productive'], 1);
    expect(team['orders'], 1);
    expect(team['order_value'], w.rs(1440));
    expect(team['lat'], isNotNull);
    // After sync the phone still shows today's visits (from the office).
    expect(f.sync.visitState(shopA, today), 'order');
    // Repeat last order comes from the snapshot.
    expect(f.sync.lastLines(shopA).single['qty'], 24);
  });

  test('dispatch to a vehicle, delivery and part delivery from the driver phone', () async {
    final (b, booker) = await pair('Bilal phone', 'bilal', '1111');
    final o1 = b.sync.bookOrder(booker, customerId: shopA, lines: [SaleLineInput(productId: product, unitId: unit, qty: 10)]);
    final o2 = b.sync.bookOrder(booker, customerId: shopB, lines: [SaleLineInput(productId: product, unitId: unit, qty: 20)]);
    await lanSync(b);
    os.revoke(w.owner, b.sync.deviceId!); // trial license: one phone at a time
    for (final o in [o1, o2]) {
      office.orders.approve(w.owner, o, w.warehouse);
    }
    expect(office.dispatch.readyOrders().length, 2);
    expect(office.dispatch.loadSummary([o1, o2]).single['base_qty'], 30);
    final manager = w.role(DefaultRoles.manager);
    office.dispatch.dispatch(manager, orderIds: [o1, o2], vehicleId: vehicle, warehouseId: w.warehouse);
    final today = office.ctx.today();
    expect(office.dispatch.boardCounts(today)['on_road'], 2);
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle)), 30);

    final (d, driver) = await pair('Dawood phone', 'dawood', '2222', vehicleId: vehicle);
    final mine = d.sync.myDeliveries();
    expect(mine.map((o) => o['customer_name']), containsAll(['Ahmad Store', 'Bari Mart']));
    expect(mine.firstWhere((o) => o['id'] == o1)['remaining'], w.rs(600));
    d.sync.deliverOrder(driver, orderId: o1, payments: [PaymentInput('cash', w.rs(600))], lat: 31.5, lng: 74.3);
    final line2 = d.sync.remainingLines(o2).single;
    d.sync.deliverOrder(driver, orderId: o2, delivered: {line2['id'] as String: 15});
    expect(d.sync.remainingLines(o2).single['remaining'], 5);
    expect(() => d.sync.deliverOrder(driver, orderId: o1), throwsA(isA<ValidationError>()));
    final r = await lanSync(d);
    expect(r['applied'], 2, reason: '$r');
    expect(office.orders.get(o1)['status'], 'delivered');
    expect(office.orders.get(o1)['delivered_at'], isNotNull);
    expect(office.orders.get(o2)['status'], 'partially_delivered');
    expect(office.customers.balance(shopB), w.rs(900));
    expect(office.stock.onHand(product, office.vehicles.locationOf(vehicle)), 5);
    final counts = office.dispatch.boardCounts(today);
    expect(counts['delivered'], 1);
    expect(counts['partial'], 1);
    // Sending again changes nothing.
    d.core.db.exec("UPDATE outbox SET status = 'pending'");
    await lanSync(d);
    expect(office.db.intOf('SELECT COUNT(*) FROM invoices'), 2);
  });

  group('ZDM Cloud', () {
    Process? proc;
    String? url;
    setUpAll(() async {
      final s = await startCloud();
      if (s != null) (proc, url) = s;
    });
    tearDownAll(() => proc?.kill());

    test('owner login, internet pairing and sync, backup and online order', () async {
      if (url == null) {
        markTestSkipped('Node 22 not installed');
        return;
      }
      final cloud = OfficeCloud(office, os);
      await cloud.register(w.owner, cloudUrl: url!, email: 'Owner@Zahi.pk', password: 'secret-pass-1');
      expect(cloud.linked, isTrue);
      expect(cloud.companyCode, matches(RegExp(r'^[A-Z0-9]{8}$')));

      // Owner login before the first summary, then after it.
      final owner = OwnerCloud(HttpCloudTransport(url!));
      await expectLater(owner.login('owner@zahi.pk', 'wrong-password'), throwsA(isA<ZdmException>()));
      await owner.login('owner@zahi.pk', 'secret-pass-1');
      expect(await owner.summary(), isNull);
      await cloud.poll(pushSummaryNow: true);
      final sum = (await owner.summary())!;
      expect(sum['company'], office.db.setting('business_name'));
      expect((sum['dash'] as Map)['orders_pending'], 0);

      // Manager login (view only).
      await cloud.addLogin(w.owner, email: 'manager@zahi.pk', password: 'manager-pass', role: 'admin', name: 'Kashif');
      final m = OwnerCloud(HttpCloudTransport(url!));
      await m.login('manager@zahi.pk', 'manager-pass');
      expect(m.role, 'admin');
      expect(await m.summary(), isNotNull);

      // Pair a phone over the internet with company code + pair code.
      final phone = Phone.create(w.clock, 'phone-net');
      final dc = DeviceCloud(phone.core, phone.sync, pollEvery: const Duration(milliseconds: 150), pollTimes: 40);
      final qr = await os.startPairing(w.owner, deviceName: 'Bilal net', userId: bookerUser);
      final pairing = dc.pairByCode(cloudUrl: url!, companyCode: cloud.companyCode!, pairCode: qr['code'] as String);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await cloud.poll();
      await pairing;
      expect(phone.sync.paired, isTrue);
      expect(dc.ready, isTrue, reason: 'snapshot carried the cloud token');
      final booker = phone.core.users.login('bilal', '1111', pin: true, deviceId: phone.sync.deviceId);

      // A wrong pair code is refused by the office.
      final bad = Phone.create(w.clock, 'phone-bad');
      final badCloud = DeviceCloud(bad.core, bad.sync, pollEvery: const Duration(milliseconds: 150), pollTimes: 40);
      final badPair = badCloud.pairByCode(cloudUrl: url!, companyCode: cloud.companyCode!, pairCode: 'WRONGCOD');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await cloud.poll();
      await expectLater(badPair, throwsA(isA<ZdmException>()));

      final oid = phone.sync.bookOrder(booker, customerId: shopA, lines: [SaleLineInput(productId: product, unitId: unit, qty: 12)]);
      phone.sync.logVisit(booker, customerId: shopA, outcome: 'order', orderId: oid);
      final syncing = dc.syncNow();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final pr = await cloud.poll(pushSummaryNow: true);
      expect(pr['handled'], 1);
      final res = await syncing;
      expect(res['applied'], 2, reason: '$res');
      expect(office.orders.get(oid)['status'], isNotNull);
      expect(office.db.one('SELECT via FROM devices WHERE id = ?', [phone.sync.deviceId])!['via'], 'cloud');
      expect(((await owner.summary())!['team'] as List).any((t) => (t as Map)['name'] == 'Bilal' && t['orders'] == 1), isTrue);

      // Blocking the phone at the office also blocks it in the cloud.
      // (checked at the end)

      // Cloud backup opens with the owner's email login on a "new PC".
      final tmp = await Directory.systemTemp.createTemp('zdm-cloud-');
      await cloud.backupNow(w.owner, tempDir: tmp.path);
      final list = await owner.backups();
      expect(list.single['complete'], isTrue);
      final path = '${tmp.path}/restore.zdmbak';
      final secret = await owner.downloadBackup(list.single['backup_id'] as String, path);
      final plain = await BackupService.decrypt(path, secret);
      expect(plain.length, greaterThan(1000));
      await tmp.delete(recursive: true);

      // Online order page: publish, give a shop its link, order, see status.
      await cloud.publishShop(w.owner, enabled: true);
      final link = await cloud.shopLink(w.owner, shopB);
      final path2 = Uri.parse(link).path; // /s/CODE/token
      final api = '$url/v1/shop/${path2.split('/')[2]}/${path2.split('/')[3]}';
      final http = HttpClient();
      Future<Map<String, Object?>> j(String method, String u, [Object? body]) async {
        final rq = await http.openUrl(method, Uri.parse(u));
        rq.headers.contentType = ContentType.json;
        if (body != null) rq.write(jsonEncode(body));
        final rs = await rq.close();
        return (jsonDecode(await rs.transform(utf8.decoder).join()) as Map).cast<String, Object?>();
      }

      final cat = await j('GET', api);
      expect(cat['shop'], 'Bari Mart');
      final p0 = ((cat['catalog'] as Map)['products'] as List).first as Map;
      expect(p0['price'], w.rs(60));
      await j('POST', '$api/order', {'id': 'web-1', 'lines': [{'product_id': p0['id'], 'unit_id': p0['unit_id'], 'qty': 6}], 'note': 'Kal subah'});
      expect((await cloud.poll())['web_orders'], 1);
      final webOrder = office.orders.get('web-web-1');
      expect(webOrder['customer_id'], shopB);
      expect(webOrder['notes'], contains('Kal subah'));
      var mine = await j('GET', '$api/orders');
      expect(((mine['orders'] as List).first as Map)['status'], 'received');
      office.orders.approve(w.owner, 'web-web-1', w.warehouse);
      await cloud.poll();
      mine = await j('GET', '$api/orders');
      expect(((mine['orders'] as List).first as Map)['status'], 'approved');
      http.close(force: true);

      os.revoke(w.owner, phone.sync.deviceId!);
      await cloud.poll();
      await expectLater(dc.syncNow(), throwsA(isA<ZdmException>()));
      await owner.logout();
    });
  });

  test('big messages are split and joined', () {
    final body = 'x' * (CloudParts.size * 2 + 10);
    final parts = CloudParts.split('sync', body);
    expect(parts.length, 3);
    final now = DateTime.utc(2026, 12, 15);
    final rows = [
      for (var i = 0; i < parts.length; i++)
        {'id': i + 1, 'kind': parts[i].kind, 'body': parts[i].body, 'device_id': 'd1', 'at': now.toIso8601String()},
    ];
    final whole = CloudParts.join(rows, now: now);
    expect(whole.messages.single['body'], body);
    expect(whole.ackUpto, 3);
    // Missing part: nothing acknowledged yet, unless it is old.
    final partial = CloudParts.join(rows.take(2).toList(), now: now);
    expect(partial.messages, isEmpty);
    expect(partial.ackUpto, 0);
    expect(CloudParts.join(rows.take(2).toList(), now: now.add(const Duration(hours: 3))).ackUpto, 2);
  });
}
