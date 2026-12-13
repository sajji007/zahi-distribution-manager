import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// What is written at the start of a backup file (readable without the code).
class BackupInfo {
  final int version;
  final String createdAt;
  final String company;
  final int schemaVersion;
  final String kind;
  final int plainSize;
  final String plainSha256;
  BackupInfo(this.version, this.createdAt, this.company, this.schemaVersion, this.kind, this.plainSize, this.plainSha256);
}

class BackupResult {
  final String path;
  final int size;
  final String sha256;
  BackupResult(this.path, this.size, this.sha256);
}

/// Encrypted, compressed company backups.
///
/// File: `ZDMBAK1\n` + one header JSON line + AES-256-GCM(gzip(database)).
/// The header is authenticated as part of the encryption, so it cannot be
/// changed either. The key comes from the backup recovery code (shown once to
/// the owner) or from a password they choose, via PBKDF2-SHA256.
class BackupService {
  static const magic = 'ZDMBAK1';

  /// Lower only in tests.
  static int iterations = 120000;

  final Ctx ctx;
  BackupService(this.ctx);
  ZdmDatabase get db => ctx.db;

  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// The owner writes this down. It opens every automatic backup, also on a
  /// new computer after this one is lost.
  String recoveryCode() {
    var c = db.setting('backup_recovery_code');
    if (c == null) {
      final r = Random.secure();
      final chars = List.generate(24, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
      c = [for (var i = 0; i < 24; i += 4) chars.substring(i, i + 4)].join('-');
      db.setSetting('backup_recovery_code', c);
    }
    return c;
  }

  static String normalizeSecret(String s) {
    final t = s.trim();
    final compact = t.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (compact.length == 24 && RegExp(r'^[A-Z2-9]+$').hasMatch(compact)) {
      return [for (var i = 0; i < 24; i += 4) compact.substring(i, i + 4)].join('-');
    }
    return t;
  }

  static Future<SecretKey> _key(String secret, List<int> salt, int iter) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iter, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(normalizeSecret(secret))), nonce: salt);

  static List<int> _rand(int n) {
    final r = Random.secure();
    return List.generate(n, (_) => r.nextInt(256));
  }

  static String _q(String p) => "'${p.replaceAll("'", "''")}'";

  /// Makes a backup in [dir]. [secret] is a password; without it the
  /// recovery code is used. [kind]: manual, auto, before_restore.
  Future<BackupResult> create(Actor actor, String dir, {String? secret, String kind = 'manual'}) async {
    if (kind == 'manual') actor.require(Perm.backupManage);
    if (secret != null && secret.length < 6) {
      throw ValidationError('weak_password', 'Backup password must be at least 6 characters');
    }
    final id = Ids.newId();
    final at = ctx.now();
    try {
      await Directory(dir).create(recursive: true);
      final stamp = at.substring(0, 19).replaceAll(RegExp(r'[^0-9]'), '');
      final name = 'ZDM-backup-$stamp-${kind == 'auto' ? 'auto' : 'manual'}-${id.substring(0, 6)}.zdmbak';
      final out = File('$dir${Platform.pathSeparator}$name');
      final tmpDb = File('${out.path}.db.tmp');
      if (await tmpDb.exists()) await tmpDb.delete();
      // VACUUM INTO writes a consistent copy while the app keeps running.
      db.raw.execute('VACUUM INTO ${_q(tmpDb.path)}');
      final plain = await tmpDb.readAsBytes();
      await tmpDb.delete();
      final header = utf8.encode(jsonEncode({
        'v': 1, 'created_at': at, 'company': db.setting('business_name') ?? '', 'schema': db.schemaVersion,
        'kind': kind, 'size': plain.length, 'sha256': sha256Hex(plain), 'kdf': 'pbkdf2-sha256',
        'iter': iterations, 'salt': base64.encode(_rand(16)), 'nonce': base64.encode(_rand(12)),
        'key': secret == null ? 'recovery_code' : 'password',
      }));
      final h = jsonDecode(utf8.decode(header)) as Map<String, Object?>;
      final key = await _key(secret ?? recoveryCode(), base64.decode(h['salt'] as String), iterations);
      final box = await AesGcm.with256bits()
          .encrypt(gzip.encode(plain), secretKey: key, nonce: base64.decode(h['nonce'] as String), aad: header);
      final bytes = BytesBuilder(copy: false)
        ..add(utf8.encode('$magic\n'))
        ..add(header)
        ..add([10])
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      final all = bytes.takeBytes();
      final tmp = File('${out.path}.tmp');
      await tmp.writeAsBytes(all, flush: true);
      await tmp.rename(out.path);
      // Read back and check before calling it done.
      final info = await inspect(out.path);
      if (info.plainSha256 != h['sha256']) throw ZdmException('backup_verify', 'Backup could not be read back');
      final res = BackupResult(out.path, all.length, sha256Hex(all));
      db.insert('backup_history', {'id': id, 'at': at, 'kind': kind, 'path': out.path, 'size': all.length,
        'sha256': res.sha256, 'status': 'ok', 'message': null});
      db.setSetting('last_backup_at', at);
      ctx.audit(actor, 'backup.create', details: {'kind': kind, 'size': all.length});
      return res;
    } catch (e) {
      db.insert('backup_history', {'id': id, 'at': at, 'kind': kind, 'path': dir, 'size': null, 'sha256': null,
        'status': 'failed', 'message': '$e'});
      rethrow;
    }
  }

  static (Map<String, Object?>, List<int>, List<int>) _split(List<int> bytes) {
    final head = utf8.encode('$magic\n');
    if (bytes.length < head.length + 20 || utf8.decode(bytes.sublist(0, head.length), allowMalformed: true) != '$magic\n') {
      throw ZdmException('not_backup', 'This file is not a Zahi Distribution Manager backup');
    }
    final nl = bytes.indexOf(10, head.length);
    if (nl < 0) throw ZdmException('backup_damaged', 'Backup file is damaged');
    final header = bytes.sublist(head.length, nl);
    final Map<String, Object?> h;
    try {
      h = (jsonDecode(utf8.decode(header)) as Map).cast<String, Object?>();
    } catch (_) {
      throw ZdmException('backup_damaged', 'Backup file is damaged');
    }
    return (h, header, bytes.sublist(nl + 1));
  }

  static Future<BackupInfo> inspect(String path) async {
    final (h, _, _) = _split(await File(path).readAsBytes());
    return BackupInfo((h['v'] as num).toInt(), h['created_at'] as String, h['company'] as String? ?? '',
        (h['schema'] as num).toInt(), h['kind'] as String? ?? '', (h['size'] as num).toInt(), h['sha256'] as String);
  }

  /// Decrypts and checks a backup; returns the plain database bytes.
  static Future<List<int>> decrypt(String path, String secret) async {
    final (h, header, body) = _split(await File(path).readAsBytes());
    if (body.length < 16) throw ZdmException('backup_damaged', 'Backup file is damaged');
    final key = await _key(secret, base64.decode(h['salt'] as String), (h['iter'] as num).toInt());
    final List<int> zipped;
    try {
      zipped = await AesGcm.with256bits().decrypt(
          SecretBox(body.sublist(0, body.length - 16),
              nonce: base64.decode(h['nonce'] as String), mac: Mac(body.sublist(body.length - 16))),
          secretKey: key, aad: header);
    } on SecretBoxAuthenticationError {
      throw ZdmException('wrong_backup_code', 'The recovery code or password is wrong, or the file was changed');
    }
    final plain = gzip.decode(zipped);
    if (sha256Hex(plain) != h['sha256']) throw ZdmException('backup_damaged', 'Backup check failed');
    return plain;
  }

  /// Restores [backupPath] over the database file at [dbPath]. The app must
  /// close the database first. The current data is first copied to
  /// [safetyDir], so a wrong restore can be undone. Returns that copy's path.
  static Future<String?> restore({required String backupPath, required String secret, required String dbPath,
      required String safetyDir, DateTime? now}) async {
    final plain = await decrypt(backupPath, secret);
    final tmp = File('$dbPath.restore.tmp');
    await tmp.writeAsBytes(plain, flush: true);
    final check = sqlite3.open(tmp.path);
    try {
      final ok = check.select('PRAGMA integrity_check').first.values.first;
      final v = check.select('PRAGMA user_version').first.values.first as int;
      if (ok != 'ok') throw ZdmException('backup_damaged', 'Backup database failed its integrity check');
      if (v > ZdmDatabase.latestVersion) {
        throw ZdmException('db_too_new', 'This backup is from a newer version of the app. Update the app first.');
      }
      if (check.select("SELECT 1 FROM sqlite_master WHERE name = 'settings'").isEmpty) {
        throw ZdmException('not_backup', 'Backup does not contain company data');
      }
    } catch (_) {
      check.dispose();
      await tmp.delete();
      rethrow;
    }
    check.dispose();
    String? safety;
    final cur = File(dbPath);
    if (await cur.exists()) {
      await Directory(safetyDir).create(recursive: true);
      final stamp = (now ?? DateTime.now()).toUtc().toIso8601String().substring(0, 19).replaceAll(RegExp(r'[^0-9]'), '');
      safety = '$safetyDir${Platform.pathSeparator}before-restore-$stamp.db';
      final old = sqlite3.open(dbPath);
      try {
        old.execute('VACUUM INTO ${_q(safety)}');
      } finally {
        old.dispose();
      }
      for (final f in [cur, File('$dbPath-wal'), File('$dbPath-shm')]) {
        if (await f.exists()) await f.delete();
      }
    }
    await tmp.rename(dbPath);
    return safety;
  }

  /// Keeps the newest [keep] automatic backups in [dir]; manual backups are
  /// never removed.
  static Future<int> prune(String dir, {int keep = 30}) async {
    final d = Directory(dir);
    if (!await d.exists()) return 0;
    final autos = [
      await for (final f in d.list())
        if (f is File && RegExp(r'ZDM-backup-\d{14}-auto-[0-9a-f]{6}\.zdmbak$').hasMatch(f.path)) f
    ]..sort((a, b) => b.path.compareTo(a.path));
    var n = 0;
    for (final f in autos.skip(keep)) {
      await f.delete();
      n++;
    }
    return n;
  }

  /// Windows: prefer drive E:, then D:, then Documents, because C: is lost
  /// first when Windows is reinstalled. Android: the app's documents folder.
  static String preferredDir({required bool windows, required bool Function(String) dirExists, required String documents}) {
    if (windows) {
      for (final d in [r'E:\', r'D:\']) {
        if (dirExists(d)) return '${d}ZahiTech\\ZDM Backups';
      }
      return '$documents\\ZahiTech\\ZDM Backups';
    }
    return '$documents/ZDM Backups';
  }

  /// True when an automatic backup is due (none yet, or the last is older
  /// than [every]).
  bool autoDue({Duration every = const Duration(hours: 24)}) {
    final last = db.one("SELECT MAX(at) AS at FROM backup_history WHERE status = 'ok'")?['at'] as String?;
    if (last == null) return true;
    return ctx.clock.nowUtc().difference(DateTime.parse(last).toUtc()) >= every;
  }

  List<Row> history() => db.query('SELECT * FROM backup_history ORDER BY at DESC LIMIT 200');
}
