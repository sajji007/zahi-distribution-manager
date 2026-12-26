import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../core.dart';
import '../db/database.dart';
import '../parties/parties.dart';
import '../sales/attachments.dart';
import '../sales/sales.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import 'sync_crypto.dart';
import '../cloud/cloud.dart' show CloudCrypto;

/// Event types a field device may send. Each maps to one office service
/// call with ids chosen on the device, so replays are harmless.
const syncEventTypes = {
  'invoice.create', 'order.create', 'order.deliver', 'order.failed', 'receipt.create', 'expense.create',
  'empties.collect', 'closing.submit', 'customer.create', 'visit.log', 'feature.set',
};

String eventHash(String eventId, String type, int seq, Object payload) =>
    sha256Hex(utf8.encode(canonicalJson({'id': eventId, 'type': type, 'seq': seq, 'payload': payload})));

/// Office (authoritative) side of sync. The office database is the master;
/// devices send events, the office applies them through the normal
/// services (same permissions, stock and credit checks) and replies with
/// results and a fresh snapshot.
class OfficeSync {
  final ZdmCore core;
  OfficeSync(this.core);
  ZdmDatabase get db => core.db;

  static const pairingMinutes = 10;

  Future<({String id, String pub})> identity() async {
    var priv = db.setting('sync_office_priv');
    if (priv == null) {
      final kp = await SyncCrypto.newKeyPair();
      priv = kp.priv;
      db.setSetting('sync_office_priv', kp.priv);
      db.setSetting('sync_office_pub', kp.pub);
      db.setSetting('sync_office_id', 'office-${Ids.newId()}');
    }
    return (id: db.setting('sync_office_id')!, pub: db.setting('sync_office_pub')!);
  }

  /// Is this message from a phone of this business?
  bool isFor(Map<String, Object?> env) =>
      env['to'] is String && env['to'] == db.setting('sync_office_id') &&
      db.one('SELECT 1 FROM devices WHERE id = ?', ['${env['from']}']) != null;

  /// Was this pairing code made in this business?
  bool isPairing(Map<String, Object?> req) =>
      req['code'] is String && db.setting('pairing:${req['code']}') != null;

  /// Starts pairing a device for a user (and vehicle). Returns the text
  /// to show as a QR code; it contains no secret key.
  Future<Map<String, Object?>> startPairing(Actor actor, {required String deviceName, required String userId,
      String kind = 'field', String? vehicleId, String? host, int port = 47321}) async {
    actor.require(Perm.syncManage);
    final me = await identity();
    final code = List.generate(8, (_) => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[SyncCrypto.randomBytes(1)[0] % 32]).join();
    final expires = core.ctx.clock.nowUtc().add(const Duration(minutes: pairingMinutes)).toIso8601String();
    db.setSetting('pairing:$code', jsonEncode({
      'expires': expires, 'name': deviceName, 'kind': kind, 'user_id': userId, 'vehicle_id': vehicleId,
    }));
    core.ctx.audit(actor, 'sync.pair_start', details: {'device': deviceName, 'user': userId});
    return {'zdm_pair': 1, 'office': me.id, 'office_pub': me.pub, 'code': code, 'host': host, 'port': port,
      'company': db.setting('business_name') ?? 'ZDM'};
  }

  /// Completes pairing. [req] comes from [DeviceSync.pairingRequest].
  Future<Map<String, Object?>> completePairing(Map<String, Object?> req) async {
    final cloud = req['proof_kind'] == 'cloud';
    final officePub = (await identity()).pub;
    // Over the internet the code itself is never sent; the office finds
    // which open pairing the proof was made with.
    final code = cloud ? _cloudCode(req, officePub) : req['code'] as String? ?? '';
    final pending = db.setting('pairing:$code');
    require(pending != null, 'bad_code', 'Pairing code is wrong or already used');
    final p = jsonDecode(pending!) as Map<String, Object?>;
    if ((p['expires'] as String).compareTo(core.ctx.clock.nowUtc().toIso8601String()) < 0) {
      db.exec('DELETE FROM settings WHERE key = ?', ['pairing:$code']);
      throw ValidationError('code_expired', 'Pairing code expired; start pairing again');
    }
    final devId = req['device_id'] as String;
    final devPub = req['device_pub'] as String;
    final expected = cloud ? CloudCrypto.pairProof(code, devPub, devId, officePub) : SyncCrypto.pairingProof(code, devPub, devId);
    require(SyncCrypto.constantEq(expected, req['proof'] as String? ?? ''), 'bad_proof', 'Pairing proof failed');
    final key = await SyncCrypto.deriveKey(
        myPrivB64: db.setting('sync_office_priv')!, theirPubB64: devPub, code: code, deviceId: devId);
    final limit = core.ctx.deviceLimit();
    if (limit != null) {
      final active = db.intOf("SELECT COUNT(*) FROM devices WHERE status = 'active' AND id <> ?", [devId]);
      if (active >= limit) {
        throw ValidationError('device_limit', 'Your license allows $limit field devices. Block an old device or upgrade the license.');
      }
    }
    final n = db.intOf('SELECT COUNT(*) FROM devices') + 1;
    final prefix = 'D$n';
    final user = core.users.actorFor(p['user_id'] as String);
    db.tx(() {
      db.exec('DELETE FROM settings WHERE key = ?', ['pairing:$code']);
      db.insert('devices', {
        'id': devId, 'name': p['name'], 'kind': p['kind'], 'user_id': user.userId, 'staff_id': user.staffId,
        'vehicle_id': p['vehicle_id'], 'key_b64': key, 'number_prefix': prefix, 'paired_at': core.ctx.now(),
      });
      core.ctx.audit(Actor.system(), 'sync.paired', entity: 'device', entityId: devId, details: {'name': p['name']});
    });
    final me = await identity();
    return {'ok': true, 'office': me.id, 'device_id': devId, 'number_prefix': prefix,
      'first': await _seal(devId, {'results': const [], 'snapshot': snapshotFor(devId)})};
  }

  String _cloudCode(Map<String, Object?> req, String officePub) {
    final devId = req['device_id'] as String? ?? '';
    final devPub = req['device_pub'] as String? ?? '';
    for (final r in db.query("SELECT key FROM settings WHERE key LIKE 'pairing:%'")) {
      final code = (r['key'] as String).substring('pairing:'.length);
      if (SyncCrypto.constantEq(CloudCrypto.pairProof(code, devPub, devId, officePub), req['proof'] as String? ?? '')) return code;
    }
    throw ValidationError('bad_code', 'Pairing code is wrong, expired or already used');
  }

  Row device(String id) {
    final d = db.one('SELECT * FROM devices WHERE id = ?', [id]);
    if (d == null) throw ValidationError('unknown_device', 'This device is not paired with this office');
    if (d['status'] != 'active') throw ValidationError('device_revoked', 'This device has been blocked by the office');
    return d;
  }

  void revoke(Actor actor, String deviceId) {
    actor.require(Perm.syncManage);
    db.exec("UPDATE devices SET status = 'revoked', key_b64 = NULL WHERE id = ?", [deviceId]);
    core.ctx.audit(actor, 'sync.revoke', entity: 'device', entityId: deviceId);
  }

  /// Takes a phone off the list for good (e.g. the same phone paired twice).
  /// What it already sent stays. Its bill-number prefix is not given to a new
  /// phone. His ask (1.4.19): the phone also loses its old record. The next
  /// time it reaches the office it may only hand over work not sent yet; it
  /// gets no data back, clears itself and its key ends ([_leaving]). A blocked
  /// phone (e.g. a lost one) has no key any more and stays shut out.
  void removeDevice(Actor actor, String deviceId) {
    actor.require(Perm.syncManage);
    db.exec("UPDATE devices SET status = 'deleted' WHERE id = ?", [deviceId]);
    core.ctx.audit(actor, 'sync.remove', entity: 'device', entityId: deviceId);
  }

  List<Row> devices() => db.query(
      "SELECT id, name, kind, user_id, vehicle_id, number_prefix, last_seen, status, paired_at FROM devices WHERE status <> 'deleted' ORDER BY paired_at");

  /// The app version a phone last synced with: 'old' is before 1.4.19, null
  /// is no sync since this PC was updated.
  String? appOf(String deviceId) => db.setting('device_app:$deviceId');

  Future<Map<String, Object?>> _seal(String deviceId, Object body, {String kind = 'lan'}) async {
    final d = db.one('SELECT key_b64 FROM devices WHERE id = ?', [deviceId])!;
    final counter = db.uncounted(() => db.nextNo('office_out:$deviceId', ''));
    return SyncCrypto.seal(keyB64: d['key_b64'] as String, from: (await identity()).id, to: deviceId,
        counter: int.parse(counter), ts: core.ctx.now(), body: body, kind: kind);
  }

  /// A deleted phone that has not cleared itself yet.
  Row? _leaving(String id) => db.one("SELECT * FROM devices WHERE id = ? AND status = 'deleted' AND key_b64 IS NOT NULL", [id]);

  Future<Map<String, Object?>> _open(Map<String, Object?> env, {required String kind, String via = 'wifi', bool leaving = false}) async {
    require(env['kind'] == kind, 'bad_kind', 'Unexpected sync message type');
    final devId = env['from'] as String;
    final d = (leaving ? _leaving(devId) : null) ?? device(devId);
    require(env['to'] == (await identity()).id, 'wrong_office', 'This data is for a different office');
    final counter = env['counter'] as int;
    final last = d['last_counter'] as int;
    // Wi-Fi messages must be strictly newer. File packages can arrive out
    // of order; they are de-duplicated by package id and every event is
    // idempotent, so an old package cannot apply anything twice.
    if (kind == 'lan' || kind == 'apply') require(counter > last, 'replay', 'Old or repeated sync message was rejected');
    final body = await SyncCrypto.open(env, d['key_b64'] as String) as Map<String, Object?>;
    db.uncounted(() => db.exec('UPDATE devices SET last_counter = MAX(last_counter, ?), last_seen = ?, via = ? WHERE id = ?',
        [counter, core.ctx.now(), via, devId]));
    return body;
  }

  /// One exchange (Wi-Fi, or internet through ZDM Cloud when [via] is
  /// 'cloud'): device events in, results + snapshot out.
  Future<Map<String, Object?>> handle(Map<String, Object?> env, {String via = 'wifi'}) async {
    final body = await _open(env, kind: 'lan', via: via, leaving: true);
    final devId = env['from'] as String;
    if (_leaving(devId) != null) {
      // An app from before 1.4.19 cannot clear itself: refused, as before.
      if (body['can_clear'] != true) device(devId);
      final results = applyAll(devId, (body['events'] as List).cast<Map<String, Object?>>());
      final reply = await _seal(devId, {'results': results, 'removed': true});
      if (body['cleared'] == true) db.exec('UPDATE devices SET key_b64 = NULL WHERE id = ?', [devId]);
      return reply;
    }
    final results = applyAll(devId, (body['events'] as List).cast<Map<String, Object?>>());
    // Device also asks about events that were in conflict earlier.
    for (final id in ((body['check'] as List?) ?? const []).cast<String>()) {
      final r = db.one('SELECT status, result FROM inbox WHERE event_id = ? AND device_id = ?', [id, devId]);
      if (r != null) results.add({'id': id, 'status': r['status'], 'message': r['result']});
    }
    // Which app the phone runs (his ask, 1.4.19); older apps do not say it.
    final app = body['app'] as String? ?? 'old';
    if (db.setting('device_app:$devId') != app) db.uncounted(() => db.setSetting('device_app:$devId', app));
    final snapshot = {...snapshotFor(devId), ..._extras(devId, (body['have'] as Map?)?.cast<String, Object?>())};
    // The base tells an owner phone when its office copy is out of date.
    return _seal(devId, {'results': results, 'snapshot': snapshot, 'base': officeBase});
  }

  List<Map<String, Object?>> _usualLines(List<String> ids) {
    if (ids.isEmpty) return const [];
    final from = DateTime.parse(core.ctx.today()).subtract(const Duration(days: 28)).toIso8601String().substring(0, 10);
    final out = <Map<String, Object?>>[];
    for (final id in ids) {
      final rows = db.query(
          "SELECT product_id, SUM(q) q FROM ("
          "SELECT l.product_id, l.base_qty q FROM order_lines l JOIN orders o ON o.id = l.order_id "
          "WHERE o.customer_id = ? AND o.status <> 'cancelled' AND o.date >= ? "
          "UNION ALL SELECT l.product_id, l.base_qty q FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
          "WHERE i.customer_id = ? AND i.status = 'posted' AND i.order_id IS NULL AND i.date >= ?) GROUP BY product_id",
          [id, from, id, from]);
      for (final r in rows) {
        final weekly = ((r['q'] as int) / 4).ceil();
        if (weekly > 0) out.add({'customer_id': id, 'product_id': r['product_id'], 'qty': weekly});
      }
    }
    return out;
  }

  /// A full copy of the office data for an owner/admin phone, so it can
  /// show every office screen (view only). Passwords, PINs, sync keys and
  /// cloud tokens are removed from the copy before it leaves the PC.
  Future<Map<String, Object?>> mirror(Map<String, Object?> env) async {
    await _open(env, kind: 'mirror');
    final devId = env['from'] as String;
    final dev = device(devId);
    final actor = core.users.actorFor(dev['user_id'] as String, deviceId: devId);
    require(actor.can(Perm.totalsView) && actor.can(Perm.reportsView), 'not_allowed', 'Only the owner or admin phone gets office data');
    final base = officeBase;
    final bytes = mirrorBytes();
    return _seal(devId, {'db': base64Encode(bytes), 'at': core.ctx.now(), 'base': base, 'edit': actor.can(Perm.setup)}, kind: 'mirror');
  }

  /// Marks the office data as it is now; changes with every write.
  String get officeBase => '${db.session}:${db.writeSeq}';

  /// Owner/admin phone working on its office copy: the writes it made are
  /// run here, but only when the office data has not changed since the
  /// phone's copy ([base]); otherwise the phone brings fresh data and the
  /// person does it again. All or nothing.
  Future<Map<String, Object?>> applyOffice(Map<String, Object?> env) async {
    final body = await _open(env, kind: 'apply');
    final devId = env['from'] as String;
    final dev = device(devId);
    final actor = core.users.actorFor(dev['user_id'] as String, deviceId: devId);
    require(actor.can(Perm.setup) && actor.can(Perm.totalsView), 'not_allowed', 'Only the owner or admin phone can make office changes');
    String status = 'ok';
    String? message;
    if (body['base'] != officeBase) {
      status = 'stale';
    } else {
      final stmts = [for (final s in (body['statements'] as List)) (s as List).cast<Object?>()];
      try {
        core.ctx.guardWrite();
        db.tx(() {
          for (final st in stmts) {
            final sql = st.first as String;
            final args = st.sublist(1);
            if (!officeStatementAllowed(sql, args)) {
              if (sql.startsWith('INSERT INTO settings')) continue;
              throw ValidationError('not_allowed', 'This change can only be made on the office PC');
            }
            db.exec(sql, args);
          }
        });
      } on ZdmException catch (e) {
        status = 'failed';
        message = e.message;
      } catch (e) {
        status = 'failed';
        message = 'The office PC could not save this change';
      }
    }
    return _seal(devId, {'status': status, 'message': message, 'base': officeBase}, kind: 'apply');
  }

  /// The office database copied and cleaned of secrets.
  List<int> mirrorBytes() {
    final dir = Directory.systemTemp.createTempSync('zdm_mirror');
    final path = '${dir.path}${Platform.pathSeparator}office.zdb';
    try {
      db.raw.execute('VACUUM INTO ?', [path]);
      final copy = sqlite3.open(path);
      try {
        copy.execute("DELETE FROM settings WHERE key LIKE 'sync%' OR key LIKE 'pairing:%' OR key LIKE 'cloud%' "
            "OR key LIKE '%priv%' OR key LIKE '%token%' OR key LIKE '%secret%' OR key LIKE '%recovery%' OR key LIKE '%password%' "
            "OR key = 'office_sync_on' OR key LIKE 'backup_copy%'");
        copy.execute("UPDATE users SET password_hash = NULL, pin_hash = NULL");
        copy.execute('UPDATE devices SET key_b64 = NULL');
        copy.execute('VACUUM');
      } finally {
        copy.dispose();
      }
      return File(path).readAsBytesSync();
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  /// File package from a device (USB / shared folder / WhatsApp file).
  /// With [preview] nothing is applied; a summary is returned.
  Future<Map<String, Object?>> importPackage(List<int> bytes, {bool preview = false}) async {
    final env = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    final devId = env['from'] as String;
    final d = device(devId);
    if (preview) {
      final body = await SyncCrypto.open(env, d['key_b64'] as String) as Map<String, Object?>;
      final ev = (body['events'] as List).cast<Map<String, Object?>>();
      final already = db.one('SELECT 1 FROM imported_packages WHERE package_id = ?', [body['package_id']]) != null;
      final counts = <String, int>{};
      for (final e in ev) {
        counts[e['type'] as String] = (counts[e['type']] ?? 0) + 1;
      }
      return {'device': d['name'], 'package_id': body['package_id'], 'already_imported': already, 'events': ev.length,
        'by_type': counts, 'new_events': ev.where((e) => db.one('SELECT 1 FROM inbox WHERE event_id = ?', [e['id']]) == null).length};
    }
    final body = await _open(env, kind: 'file', via: 'file');
    final pid = body['package_id'] as String;
    if (db.one('SELECT 1 FROM imported_packages WHERE package_id = ?', [pid]) != null) {
      return {'already_imported': true, 'package_id': pid};
    }
    final results = applyAll(devId, (body['events'] as List).cast<Map<String, Object?>>());
    db.insert('imported_packages', {
      'package_id': pid, 'device_id': devId, 'direction': 'in', 'imported_at': core.ctx.now(),
      'summary': jsonEncode({'events': results.length}),
    });
    return {'already_imported': false, 'package_id': pid, 'results': results};
  }

  /// Package for a device: latest results for its events + snapshot.
  Future<List<int>> exportPackage(String deviceId) async {
    device(deviceId);
    final results = [
      for (final r in db.query("SELECT event_id, status, result FROM inbox WHERE device_id = ? ORDER BY seq", [deviceId]))
        {'id': r['event_id'], 'status': r['status'], 'message': r['result']},
    ];
    final pid = Ids.newId();
    final env = await _seal(deviceId, {'package_id': pid, 'results': results, 'snapshot': snapshotFor(deviceId)}, kind: 'file');
    db.insert('imported_packages', {'package_id': pid, 'device_id': deviceId, 'direction': 'out',
      'imported_at': core.ctx.now(), 'summary': jsonEncode({'results': results.length})});
    return utf8.encode(jsonEncode(env));
  }

  List<Map<String, Object?>> applyAll(String deviceId, List<Map<String, Object?>> events) {
    events.sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
    return [for (final e in events) applyEvent(deviceId, e)];
  }

  /// Applies one event exactly once. Business errors become conflicts the
  /// office resolves; they are never silently dropped.
  Map<String, Object?> applyEvent(String deviceId, Map<String, Object?> e, {Actor? approver}) {
    final id = e['id'] as String;
    final prev = db.one('SELECT status, result, hash FROM inbox WHERE event_id = ?', [id]);
    final hash = eventHash(id, e['type'] as String, e['seq'] as int, e['payload']!);
    if (prev != null) {
      if (prev['hash'] != hash) {
        return {'id': id, 'status': 'conflict', 'message': 'Event id reused with different content'};
      }
      if (prev['status'] != 'conflict' || approver == null) {
        return {'id': id, 'status': prev['status'], 'message': prev['result'], 'duplicate': true};
      }
    }
    if (e['hash'] != hash) return {'id': id, 'status': 'rejected', 'message': 'Event failed integrity check'};
    String status;
    String? message;
    try {
      db.tx(() {
        message = _dispatch(deviceId, e['type'] as String, (e['payload'] as Map).cast<String, Object?>(), e['user_id'] as String?,
            approver: approver);
      });
      status = 'applied';
      if (prev != null) {
        db.exec("UPDATE sync_conflicts SET status = 'resolved', resolved_by = ?, resolved_at = ? WHERE event_id = ?",
            [approver?.userId, core.ctx.now(), id]);
      }
    } on ZdmException catch (err) {
      status = 'conflict';
      message = '${err.code}: ${err.message}';
      if (db.one('SELECT 1 FROM sync_conflicts WHERE event_id = ?', [id]) == null) {
        db.insert('sync_conflicts', {
          'id': Ids.newId(), 'event_id': id, 'device_id': deviceId, 'type': e['type'], 'reason': message,
          'payload': jsonEncode(e), 'created_at': core.ctx.now(),
        });
      } else {
        db.exec('UPDATE sync_conflicts SET reason = ? WHERE event_id = ?', [message, id]);
      }
    }
    if (prev == null) {
      db.insert('inbox', {'event_id': id, 'device_id': deviceId, 'seq': e['seq'], 'type': e['type'], 'hash': hash,
        'received_at': core.ctx.now(), 'status': status, 'result': message});
    } else {
      db.exec('UPDATE inbox SET status = ?, result = ? WHERE event_id = ?', [status, message, id]);
    }
    return {'id': id, 'status': status, 'message': message};
  }

  List<Row> conflicts({String status = 'open'}) =>
      db.query('SELECT c.*, d.name device FROM sync_conflicts c LEFT JOIN devices d ON d.id = c.device_id WHERE c.status = ? ORDER BY c.created_at', [status]);

  /// Office decision on a conflict: retry (after fixing stock etc., with
  /// the resolver as approver for limits) or reject with a note.
  Map<String, Object?> resolve(Actor actor, String conflictId, {required bool retry, String? note}) {
    actor.require(Perm.syncManage);
    final c = db.one('SELECT * FROM sync_conflicts WHERE id = ?', [conflictId]) ??
        (throw ValidationError('not_found', 'Conflict not found'));
    require(c['status'] == 'open', 'closed', 'Conflict already handled');
    final e = (jsonDecode(c['payload'] as String) as Map).cast<String, Object?>();
    if (retry) {
      final r = applyEvent(c['device_id'] as String, e, approver: actor);
      if (r['status'] == 'applied') db.exec('UPDATE sync_conflicts SET note = ? WHERE id = ?', [note, conflictId]);
      core.ctx.audit(actor, 'sync.conflict_retry', entity: 'conflict', entityId: conflictId, details: {'result': r['status']});
      return r;
    }
    require(note != null && note.trim().length >= 3, 'note_required', 'Write why this entry is rejected');
    db.exec("UPDATE sync_conflicts SET status = 'rejected', resolved_by = ?, resolved_at = ?, note = ? WHERE id = ?",
        [actor.userId, core.ctx.now(), note, conflictId]);
    db.exec("UPDATE inbox SET status = 'rejected', result = ? WHERE event_id = ?", ['Rejected by office: $note', c['event_id']]);
    core.ctx.audit(actor, 'sync.conflict_reject', entity: 'conflict', entityId: conflictId, details: {'note': note});
    return {'id': c['event_id'], 'status': 'rejected', 'message': note};
  }

  String? _dispatch(String deviceId, String type, Map<String, Object?> p, String? userId, {Actor? approver}) {
    require(syncEventTypes.contains(type), 'bad_type', 'Unknown event $type');
    // Also work of a phone deleted or blocked since; who may send is checked
    // when the message is opened.
    final dev = db.one('SELECT * FROM devices WHERE id = ?', [deviceId]) ?? device(deviceId);
    final actor = core.users.actorFor(userId ?? dev['user_id'] as String, deviceId: deviceId);
    String? vehicleLoc() {
      final v = p['vehicle_id'] as String? ?? dev['vehicle_id'] as String?;
      return v == null ? null : core.vehicles.locationOf(v);
    }

    List<SaleLineInput> lines() => [for (final l in (p['lines'] as List)) SaleLineInput.fromJson((l as Map).cast())];
    List<PaymentInput> pays() => [for (final x in (p['payments'] as List? ?? const [])) PaymentInput.fromJson((x as Map).cast())];
    Map<String, int> empties() => ((p['empties'] as Map?) ?? const {}).cast<String, int>();
    final lat = (p['lat'] as num?)?.toDouble(), lng = (p['lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      db.exec('UPDATE devices SET last_lat = ?, last_lng = ?, last_loc_at = ? WHERE id = ? AND (last_loc_at IS NULL OR last_loc_at < ?)',
          [lat, lng, p['at'] ?? core.ctx.now(), deviceId, p['at'] ?? core.ctx.now()]);
      // A sale, recovery or visit at a shop with no map point marks it.
      if (p['customer_id'] is String && type != 'customer.create') {
        db.exec('UPDATE customers SET lat = ?, lng = ?, rev = rev + 1 WHERE id = ? AND lat IS NULL', [lat, lng, p['customer_id']]);
      }
    }
    switch (type) {
      case 'invoice.create':
        final vloc = vehicleLoc();
        final loc = vloc ?? (p['location_id'] as String?) ?? _phoneWarehouse() ?? (throw ValidationError('no_location', 'No stock location'));
        // Without a vehicle the phone sold from the warehouse, not a van.
        final kind = vloc == null && (p['kind'] as String? ?? 'van') == 'van' ? 'counter' : (p['kind'] as String? ?? 'van');
        final iid = core.sales.createInvoice(actor, id: p['id'] as String, customerId: p['customer_id'] as String,
            kind: kind, locationId: loc, lines: lines(), payments: pays(), emptiesCollected: empties(),
            invoiceDiscount: p['invoice_discount'] as int? ?? 0, notes: p['notes'] as String?, date: p['date'] as String?,
            invoiceNo: p['invoice_no'] as String?, deviceId: deviceId, creditApprover: approver);
        core.attachments.addAll(actor, 'invoice', iid,
            [for (final a in (p['attachments'] as List? ?? const [])) AttachmentInput.fromJson((a as Map).cast())]);
        core.attachments.setLocation('invoice', iid, (p['lat'] as num?)?.toDouble(), (p['lng'] as num?)?.toDouble());
        return iid;
      case 'order.create':
        return core.orders.create(actor, id: p['id'] as String, customerId: p['customer_id'] as String, lines: lines(),
            deliveryDate: p['delivery_date'] as String?, notes: p['notes'] as String?, orderNo: p['order_no'] as String?,
            deviceId: deviceId, creditApprover: approver);
      case 'order.deliver':
        final loc = vehicleLoc() ?? (throw ValidationError('no_location', 'No vehicle for delivery'));
        // An order dispatched on this phone's vehicle may be delivered by
        // its driver even when the shop is on someone else's route.
        final ord = core.orders.get(p['order_id'] as String);
        final onMyVehicle = ord['vehicle_id'] != null && ord['vehicle_id'] == dev['vehicle_id'];
        final deliverer = onMyVehicle && actor.can(Perm.deliveryRun)
            ? Actor(userId: actor.userId, displayName: actor.displayName, roleName: actor.roleName,
                permissions: {...actor.permissions, Perm.customersAll}, staffId: actor.staffId, deviceId: actor.deviceId)
            : actor;
        final did = core.orders.deliver(deliverer, p['order_id'] as String, locationId: loc, payments: pays(), emptiesCollected: empties(),
            deliveryKey: p['delivery_key'] as String, invoiceId: p['invoice_id'] as String?,
            delivered: (p['delivered'] as Map?)?.cast<String, int>(), creditApprover: approver);
        core.attachments.addAll(actor, 'invoice', did,
            [for (final a in (p['attachments'] as List? ?? const [])) AttachmentInput.fromJson((a as Map).cast())]);
        core.attachments.setLocation('invoice', did, lat, lng);
        return did;
      case 'order.failed':
        final fo = core.orders.get(p['order_id'] as String);
        require(fo['vehicle_id'] == dev['vehicle_id'] || core.customers.canAccess(actor, core.customers.get(fo['customer_id'] as String)),
            'not_yours', 'This order is not on your vehicle');
        core.orders.deliveryFailed(actor, p['order_id'] as String, p['reason'] as String);
        return null;
      case 'receipt.create':
        final rid = core.sales.recordReceipt(actor, id: p['id'] as String, customerId: p['customer_id'] as String,
            amount: p['amount'] as int, method: p['method'] as String, vehicleId: p['vehicle_id'] as String? ?? dev['vehicle_id'] as String?,
            ref: p['ref'] as String?, date: p['date'] as String?, deviceId: deviceId);
        core.attachments.setLocation('receipt', rid, (p['lat'] as num?)?.toDouble(), (p['lng'] as num?)?.toDouble());
        return rid;
      case 'expense.create':
        return core.expenses.create(actor, id: p['id'] as String, categoryId: p['category_id'] as String,
            amount: p['amount'] as int, method: p['method'] as String? ?? 'cash',
            vehicleId: p['vehicle_id'] as String? ?? dev['vehicle_id'] as String?, description: p['description'] as String?,
            date: p['date'] as String?, deviceId: deviceId);
      case 'empties.collect':
        final loc = vehicleLoc() ?? (throw ValidationError('no_location', 'No vehicle'));
        return core.containers.collectEmpties(actor, typeId: p['type_id'] as String, customerId: p['customer_id'] as String,
            locationId: loc, qty: p['qty'] as int, txnId: p['id'] as String);
      case 'closing.submit':
        return core.vehicles.submitClosing(actor, vehicleId: p['vehicle_id'] as String? ?? dev['vehicle_id'] as String,
            date: p['date'] as String, handedCash: p['handed_cash'] as int, explanation: p['explanation'] as String?);
      case 'feature.set':
        core.setup.setFeature(actor, p['key'] as String, p['on'] == true);
        return null;
      case 'visit.log':
        return core.visits.log(actor, id: p['id'] as String, customerId: p['customer_id'] as String,
            outcome: p['outcome'] as String, reason: p['reason'] as String?, orderId: p['order_id'] as String?,
            amount: p['amount'] as int? ?? 0, notes: p['notes'] as String?, lat: lat, lng: lng, date: p['date'] as String?,
            at: p['at'] as String?, deviceId: deviceId);
      case 'customer.create':
        final c = (p['customer'] as Map).cast<String, Object?>();
        if (db.one('SELECT 1 FROM customers WHERE id = ?', [p['id']]) != null) return p['id'] as String;
        final opening = p['opening_balance'] as int? ?? 0;
        if (opening != 0) actor.require(Perm.customersAll);
        return core.customers.create(actor, CustomerInput.fromJson(c), id: p['id'] as String,
            allowDuplicate: p['allow_duplicate'] == true, openingBalance: opening);
    }
    return null;
  }

  /// The warehouse a phone without a vehicle sells from (the first active one).
  String? _phoneWarehouse() {
    final w = core.stock.warehouses();
    return w.isEmpty ? null : w.first['id'] as String;
  }

  /// Master data and balances a field device needs to work offline.
  Map<String, Object?> _ownerView(Actor actor) {
    final d = core.ctx.today();
    return {
      'at': core.ctx.now(),
      'dash': core.reports.dashboard(actor, date: d),
      'top_due': () {
        if (!actor.can(Perm.balanceView)) return const <Row>[];
        final rows = [
          for (final c in db.query('SELECT c.id, c.name, c.shop_name, r.name route FROM customers c LEFT JOIN routes r ON r.id = c.route_id WHERE c.archived = 0'))
            {...c, 'balance': core.customers.balance(c['id'] as String)},
        ]..removeWhere((r) => (r['balance'] as int) <= 0);
        rows.sort((x, y) => (y['balance'] as int).compareTo(x['balance'] as int));
        return rows.take(15).toList();
      }(),
      'by_salesman': core.reports.sales(actor, groupBy: 'salesman', from: d, to: d),
    };
  }

  final _bills = <String, Map<String, Object?>>{};

  /// Bigger things a phone keeps: the logo and payment QR for its bills, and
  /// the last bills of its shops. Each has a mark; it is sent only when the
  /// phone's own mark ([have]) is a different one, not at every sync.
  Map<String, Object?> _extras(String deviceId, Map<String, Object?>? have) {
    if (have == null) return const {}; // an older phone
    final out = <String, Object?>{};
    final art = {for (final k in ['company_logo', 'print_qr']) k: db.setting(k) ?? ''};
    final artMark = sha256Hex(utf8.encode(art.values.join('|')));
    if (have['art'] != artMark) out['art'] = {'mark': artMark, 'data': art};
    final actor = core.users.actorFor(device(deviceId)['user_id'] as String, deviceId: deviceId);
    final mine = {for (final c in core.customers.listFor(actor)) c['id']};
    final since = Clock.dateKey(DateTime.parse(core.ctx.today()).subtract(const Duration(days: 60)));
    final ids = <String>[], keys = <String>[];
    for (final r in db.query(
        "SELECT id, customer_id, (SELECT COALESCE(GROUP_CONCAT(return_no), '') FROM sales_returns s WHERE s.invoice_id = b.id) back FROM ("
        'SELECT id, customer_id, ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY rowid DESC) n FROM invoices '
        "WHERE status = 'posted' AND date >= ?) b WHERE n <= 5", [since])) {
      if (!mine.contains(r['customer_id'])) continue;
      ids.add(r['id'] as String);
      keys.add('${r['id']}:${r['back']}');
    }
    final hide = !actor.can(Perm.balanceView);
    final billMark = sha256Hex(utf8.encode('${keys.join(',')}${hide ? '|hide' : ''}'));
    if (have['bills'] != billMark) {
      _bills.removeWhere((k, _) => !keys.contains(k) && _bills.length > 5000);
      out['bills'] = {
        'mark': billMark,
        'data': [
          for (var i = 0; i < ids.length; i++)
            () {
              final b = _bills[keys[i]] ??= core.printing.billFor(ids[i]);
              // Without the old balance: what is left of this bill alone.
              return hide ? {...b, 'hide': 1, 'b': (b['t'] as int) - (b['cr'] as int) - (b['p'] as int)} : b;
            }(),
        ],
      };
    }
    // Last rate of each product to each own shop (1.4.19). Worked out again
    // only when a bill was made, changed or cancelled.
    if (have.containsKey('rates')) {
      final b = db.one("SELECT MAX(rowid) n, COUNT(*) c, SUM(status = 'posted') p FROM invoices")!;
      final quick = '${b['n']}|${b['c']}|${b['p']}|${core.ctx.today()}|${Object.hashAll(mine)}';
      var r = _rates[deviceId];
      if (r == null || r.quick != quick) {
        final data = jsonEncode([
          for (final x in core.sales.lastRates([for (final id in mine) id as String]))
            [x['customer_id'], x['product_id'], x['price'], x['unit_name'], x['date']],
        ]);
        r = _rates[deviceId] = (quick: quick, mark: sha256Hex(utf8.encode(data)), data: data);
      }
      if (have['rates'] != r.mark) out['rates'] = {'mark': r.mark, 'data': r.data};
    }
    return out;
  }

  final Map<String, ({String quick, String mark, String data})> _rates = {};

  Map<String, Object?> snapshotFor(String deviceId) {
    final dev = device(deviceId);
    final actor = core.users.actorFor(dev['user_id'] as String, deviceId: deviceId);
    final vehicleId = dev['vehicle_id'] as String?;
    final customers = [...core.customers.listFor(actor)];
    // Shops whose orders are loaded on this vehicle, for the driver.
    if (vehicleId != null) {
      final have = {for (final c in customers) c['id']};
      for (final r in db.query(
          "SELECT DISTINCT customer_id FROM orders WHERE vehicle_id = ? AND status IN ('loaded','out_for_delivery','partially_delivered')",
          [vehicleId])) {
        if (have.add(r['customer_id'])) customers.add(core.customers.get(r['customer_id'] as String));
      }
    }
    final ids = [for (final c in customers) c['id'] as String];
    final idList = ids.isEmpty ? "''" : ids.map((_) => '?').join(',');
    // A phone with a vehicle sells from that vehicle; a phone without one
    // (manager, order booker selling direct) sells from the main warehouse.
    final stockLoc = vehicleId != null ? core.vehicles.locationOf(vehicleId) : _phoneWarehouse();
    final allocation = stockLoc == null
        ? <Row>[]
        : db.query('SELECT product_id, SUM(qty) qty FROM stock_balances WHERE location_id = ? GROUP BY product_id HAVING SUM(qty) > 0',
            [stockLoc]);
    final user = db.one('SELECT * FROM users WHERE id = ?', [dev['user_id']])!;
    return {
      'at': core.ctx.now(),
      'device': {'id': deviceId, 'number_prefix': dev['number_prefix'], 'vehicle_id': vehicleId, 'user_id': dev['user_id'],
        'stock_location_id': stockLoc},
      // Field devices run under the office's signed license.
      'license': db.setting('license_text'),
      'settings': {
        for (final k in ['business_name', 'phone', 'address', 'city', 'ntn', 'language', 'modules', 'workflows', 'invoice_footer',
          'allow_extra_empties', 'discount_max:${actor.roleName}', 'login_hours', 'features_off',
          // Bills sent from the phone look like the office ones.
          'strn', 'receipt_footer', 'print_header', 'print_thanks', 'print_font', 'print_font_scale', 'print_style_a4', 'print_style_roll',
          'print_roll_items', 'print_layout', 'print_qr_label', for (final p in ['logo', 'qr', 'address', 'phone', 'thanks', 'previous', 'paid', 'salesman']) 'print_show_$p'])
          k: db.setting(k),
        // 1.4.19: this user may not see what customers owe.
        'hide_balance': actor.can(Perm.balanceView) ? '0' : '1',
        'purchase_orders_on': core.setup.featureOn('reorder_low_stock') ? '1' : '0',
      },
      'tables': {
        'roles': db.query('SELECT * FROM roles WHERE id = ?', [user['role_id']]),
        'staff': db.query('SELECT id, name, phone, kind, created_at FROM staff'),
        'users': [user],
        'cities': db.query('SELECT * FROM cities'),
        'zones': db.query('SELECT * FROM zones'),
        'areas': db.query('SELECT * FROM areas'),
        'accounts': db.query('SELECT * FROM accounts'),
        'locations': db.query("SELECT * FROM locations WHERE type <> 'warehouse' AND (vehicle_id IS NULL OR vehicle_id = ?)", [vehicleId]),
        'vehicles': db.query('SELECT * FROM vehicles WHERE id = ?', [vehicleId]),
        'routes': db.query('SELECT * FROM routes WHERE active = 1'),
        'container_types': db.query('SELECT * FROM container_types WHERE active = 1'),
        'suppliers': db.query('SELECT id, code, name, created_at FROM suppliers'),
        'products': db.query('SELECT * FROM products WHERE active = 1'),
        'product_units': db.query('SELECT u.* FROM product_units u JOIN products p ON p.id = u.product_id WHERE p.active = 1'),
        'customers': customers.map((c) => db.one('SELECT * FROM customers WHERE id = ?', [c['id']])!).toList(),
        'customer_prices': db.query('SELECT * FROM customer_prices WHERE customer_id IN ($idList)', ids),
        'schemes': db.query("SELECT * FROM schemes WHERE active = 1"),
        'expense_categories': db.query('SELECT * FROM expense_categories WHERE active = 1'),
        'orders': db.query(
            "SELECT * FROM orders WHERE status IN ('approved','packed','loaded','out_for_delivery','partially_delivered') "
            "AND (vehicle_id = ? OR customer_id IN ($idList))", [vehicleId, ...ids]),
        'order_lines': db.query(
            "SELECT l.* FROM order_lines l JOIN orders o ON o.id = l.order_id WHERE o.status IN ('approved','packed','loaded','out_for_delivery','partially_delivered') "
            "AND (o.vehicle_id = ? OR o.customer_id IN ($idList))", [vehicleId, ...ids]),
      },
      'allocation': allocation,
      // Internet sync details (the whole snapshot is sealed for this phone).
      'cloud': db.setting('cloud_url') == null || db.setting('cloud_token:$deviceId') == null
          ? null
          : {'url': db.setting('cloud_url'), 'token': db.setting('cloud_token:$deviceId'), 'code': db.setting('cloud_code')},
      // What each shop ordered last time (for "repeat last order").
      'last_lines': [
        for (final id in ids)
          ...() {
            final last = db.one(
                "SELECT id FROM orders WHERE customer_id = ? AND status <> 'cancelled' ORDER BY created_at DESC LIMIT 1", [id]);
            if (last == null) return const <Map<String, Object?>>[];
            return [
              for (final l in db.query('SELECT product_id, unit_id, SUM(qty) qty FROM order_lines WHERE order_id = ? GROUP BY product_id, unit_id',
                  [last['id']]))
                {'customer_id': id, 'product_id': l['product_id'], 'unit_id': l['unit_id'], 'qty': l['qty']},
            ];
          }(),
      ],
      // 1.4.8: what each shop usually takes in a week (last 4 weeks of
      // orders and bills), for the booker's "Usual order".
      'usual_lines': _usualLines(ids),
      'visits_done': [
        for (final v in db.query('SELECT customer_id, date, outcome FROM visits WHERE date = ? ORDER BY at', [core.ctx.today()]))
          if (ids.contains(v['customer_id'])) v,
      ],
      // Owner/admin phones get the office summary (company totals).
      'owner': actor.can(Perm.totalsView) && actor.can(Perm.reportsView) ? _ownerView(actor) : null,
      'balances': [
        for (final id in ids)
          {
            // Not sent at all to a user who may not see it.
            'customer_id': id, 'balance': actor.can(Perm.balanceView) ? core.customers.balance(id) : 0,
            'containers': db.intOf("SELECT COALESCE(SUM(qty),0) FROM container_balances WHERE holder_type = 'customer' AND holder_id = ?", [id]),
          }
      ],
    };
  }
}



/// Settings that belong to one computer (sync keys, cloud, license, look,
/// backups); an owner phone's office copy never sends changes to these.
bool officeOnlySetting(String key) {
  final k = key.toLowerCase();
  return k.startsWith('sync') || k.startsWith('pairing:') || k.startsWith('cloud') || k.contains('priv') ||
      k.contains('token') || k.contains('secret') || k.contains('recovery') || k.contains('password') ||
      k == 'office_sync_on' || k.startsWith('backup') || k.startsWith('license') || k.startsWith('office_') ||
      k.startsWith('ui_') || k.startsWith('theme') || k.startsWith('lan_') || k.startsWith('last_') ||
      k.startsWith('local_') || k == 'text_scale' || k == 'lang' || k == 'auto_lock_minutes';
}

/// What an owner phone may change in the office data.
bool officeStatementAllowed(String sql, List<Object?> args) {
  final s = sql.trimLeft();
  final upper = s.toUpperCase();
  if (!(upper.startsWith('INSERT INTO ') || upper.startsWith('UPDATE ') || upper.startsWith('DELETE FROM '))) return false;
  if (sql.contains(';')) return false;
  final table = RegExp(r'^(?:INSERT INTO|UPDATE|DELETE FROM)\s+([A-Za-z_][A-Za-z0-9_]*)', caseSensitive: false).firstMatch(s)?.group(1)?.toLowerCase();
  if (table == null || const {'devices', 'inbox', 'outbox', 'sqlite_master', 'sqlite_sequence'}.contains(table)) return false;
  if (table == 'settings') return args.isNotEmpty && args.first is String && !officeOnlySetting(args.first as String);
  return true;
}

/// The statements of [batch] that go to the office (device-only settings
/// are left on the phone).
List<List<Object?>> officeSendable(List<List<Object?>> batch) => [
      for (final st in batch)
        if (!((st.first as String).startsWith('INSERT INTO settings') && !officeStatementAllowed(st.first as String, st.sublist(1)))) st
    ];
