import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

void main() {
  BackupService.iterations = 1000;
  PasswordHasher.iterations = 1000;
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('zdmbak'));
  tearDown(() async => dir.delete(recursive: true));

  test('backup, check, restore with safety copy; wrong code and changed file are refused', () async {
    final dbPath = '${dir.path}/company.db';
    final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));
    var core = ZdmCore.open(ZdmDatabase.open(dbPath), clock: clock, deviceId: 'pc');
    final owner = Actor.system();
    core.db.setSetting('business_name', 'Ali Traders');
    core.stock.createWarehouse(owner, 'Main');
    final svc = BackupService(core.ctx);
    final code = svc.recoveryCode();
    expect(code, matches(RegExp(r'^[A-Z2-9]{4}(-[A-Z2-9]{4}){5}$')));
    expect(svc.recoveryCode(), code);
    expect(svc.autoDue(), isTrue);
    final b = await svc.create(owner, '${dir.path}/backups', kind: 'auto');
    expect(svc.autoDue(), isFalse);
    expect(svc.history().first['status'], 'ok');
    final info = await BackupService.inspect(b.path);
    expect(info.company, 'Ali Traders');
    expect(info.schemaVersion, ZdmDatabase.latestVersion);
    expect(await File(b.path).readAsString(encoding: latin1), isNot(contains('Main')), reason: 'data is encrypted');

    // Work done after the backup.
    core.stock.createWarehouse(owner, 'Second');
    core.db.raw.dispose();

    await expectLater(BackupService.decrypt(b.path, 'wrong-code'), throwsA(isA<ZdmException>().having((e) => e.code, 'code', 'wrong_backup_code')));
    final bytes = await File(b.path).readAsBytes();
    final bad = File('${dir.path}/changed.zdmbak');
    await bad.writeAsBytes([...bytes.sublist(0, bytes.length - 40), bytes[bytes.length - 40] ^ 1, ...bytes.sublist(bytes.length - 39)]);
    await expectLater(BackupService.decrypt(bad.path, code), throwsA(isA<ZdmException>()));
    await File('${dir.path}/junk.zdmbak').writeAsString('hello world, not a backup at all');
    await expectLater(BackupService.inspect('${dir.path}/junk.zdmbak'), throwsA(isA<ZdmException>().having((e) => e.code, 'code', 'not_backup')));

    final safety = await BackupService.restore(backupPath: b.path, secret: code.toLowerCase().replaceAll('-', ' '),
        dbPath: dbPath, safetyDir: '${dir.path}/safety');
    expect(safety, isNotNull);
    core = ZdmCore.open(ZdmDatabase.open(dbPath), clock: clock, deviceId: 'pc');
    expect(core.stock.warehouses().map((w) => w['name']), ['Main']);
    final before = ZdmCore.open(ZdmDatabase.open(safety!), clock: clock, deviceId: 'pc');
    expect(before.stock.warehouses().length, 2, reason: 'safety copy keeps the data from before the restore');
    core.db.raw.dispose();
    before.db.raw.dispose();
  });

  test('password backups, pruning and drive choice', () async {
    final core = ZdmCore.open(ZdmDatabase.memory(), clock: FixedClock(DateTime.utc(2026, 12, 12, 5)), deviceId: 'pc');
    final svc = BackupService(core.ctx);
    final owner = Actor.system();
    expect(() => svc.create(owner, dir.path, secret: '123'), throwsA(isA<ValidationError>()));
    final b = await svc.create(owner, dir.path, secret: 'my secret pw');
    expect((await BackupService.decrypt(b.path, 'my secret pw')).isNotEmpty, isTrue);
    await expectLater(BackupService.decrypt(b.path, svc.recoveryCode()), throwsA(isA<ZdmException>()));
    final salesman = Actor(userId: 'u', displayName: 's', roleName: DefaultRoles.salesman,
        permissions: DefaultRoles.definitions[DefaultRoles.salesman]!.toSet());
    expect(() => svc.create(salesman, dir.path), throwsA(isA<PermissionDenied>()));

    for (var i = 0; i < 5; i++) {
      await File('${dir.path}/ZDM-backup-2026120${i + 1}050000-auto-abcde$i.zdmbak').writeAsString('x');
    }
    expect(await BackupService.prune(dir.path, keep: 2), 3);
    expect(await File(b.path).exists(), isTrue, reason: 'manual backups are kept');

    expect(BackupService.preferredDir(windows: true, dirExists: (d) => d == r'E:\', documents: r'C:\Users\a\Documents'),
        r'E:\ZahiTech\ZDM Backups');
    expect(BackupService.preferredDir(windows: true, dirExists: (d) => false, documents: r'C:\Users\a\Documents'),
        r'C:\Users\a\Documents\ZahiTech\ZDM Backups');
  });
}
