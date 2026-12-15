import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';

import '../core.dart';
import '../db/database.dart';
import '../sales/sales.dart';
import '../security/permissions.dart';
import '../sync/device_sync.dart';
import '../sync/sync.dart';
import '../sync/sync_crypto.dart';
import '../util/common.dart';

/// ZDM Cloud: owner / admin email login, phone sync over the internet,
/// cloud backup and the online order page.
///
/// The server (Cloudflare Worker + D1, see /cloud in the repository) only
/// stores and forwards data it cannot read:
/// * phone ↔ office sync messages stay sealed with the per-phone key;
/// * the owner summary and backups are sealed with the company key [dk];
/// * [dk] is stored on the server only wrapped with a key made from the
///   owner's password on the device ("zdm-kek|email", PBKDF2).
/// The online order page is the exception: products and rates that the
/// owner publishes, and the orders shops place, are readable there.

/// HTTP access to ZDM Cloud. Tests plug in a fake or a local server.
abstract class CloudTransport {
  Future<Map<String, Object?>> call(String method, String path, {Map<String, Object?>? body, String? token});
}

class CloudError extends ZdmException {
  final int status;
  CloudError(this.status, String code, String message) : super(code, message);
}

class HttpCloudTransport implements CloudTransport {
  final Uri base;
  final Duration timeout;
  HttpCloudTransport(String url, {this.timeout = const Duration(seconds: 40)}) : base = Uri.parse(CloudCrypto.cleanUrl(url));

  @override
  Future<Map<String, Object?>> call(String method, String path, {Map<String, Object?>? body, String? token}) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await http.openUrl(method, base.resolve(path)).timeout(timeout);
      req.headers.contentType = ContentType.json;
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      Map<String, Object?> j;
      try {
        j = (jsonDecode(text) as Map).cast<String, Object?>();
      } catch (_) {
        throw CloudError(res.statusCode, 'cloud_bad_reply', 'ZDM Cloud gave an unexpected answer (${res.statusCode})');
      }
      if (res.statusCode >= 400) {
        throw CloudError(res.statusCode, j['error'] as String? ?? 'cloud_error', j['message'] as String? ?? 'ZDM Cloud error');
      }
      return j;
    } on SocketException {
      throw CloudError(0, 'cloud_unreachable', 'Internet or ZDM Cloud not reachable. Check the internet and try again.');
    } on HandshakeException {
      throw CloudError(0, 'cloud_unreachable', 'Secure connection to ZDM Cloud failed. Check the date/time and internet.');
    } on TimeoutException {
      throw CloudError(0, 'cloud_timeout', 'ZDM Cloud did not answer in time');
    } finally {
      http.close(force: true);
    }
  }
}

class CloudCrypto {
  /// Must match the web owner page (100 000, SHA-256). Lower only in tests.
  static int iterations = 100000;
  static final _aes = AesGcm.with256bits();

  static String cleanUrl(String u) {
    var t = u.trim();
    if (!t.startsWith('http://') && !t.startsWith('https://')) t = 'https://$t';
    while (t.endsWith('/')) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }

  static String normEmail(String e) => e.trim().toLowerCase();

  static bool validEmail(String e) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(normEmail(e));

  static Future<List<int>> _pbkdf2(String password, String salt) async {
    final k = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
        .deriveKeyFromPassword(password: password, nonce: utf8.encode(salt));
    return k.extractBytes();
  }

  /// The login value sent to the server, and the key that unwraps [dk].
  static Future<({String auth, List<int> kek})> fromPassword(String email, String password, {bool check = true}) async {
    final e = normEmail(email);
    require(validEmail(e), 'bad_email', 'Enter a valid email');
    if (check) require(password.length >= 8, 'weak_password', 'Cloud password must be at least 8 characters');
    final auth = await _pbkdf2(password, 'zdm-auth|$e');
    final kek = await _pbkdf2(password, 'zdm-kek|$e');
    return (auth: base64Encode(auth), kek: kek);
  }

  /// nonce(12) | ciphertext | tag(16), base64 — the WebCrypto AES-GCM layout.
  static Future<String> seal(List<int> key, List<int> plain, String aad) async {
    final nonce = SyncCrypto.randomBytes(12);
    final box = await _aes.encrypt(plain, secretKey: SecretKey(key), nonce: nonce, aad: utf8.encode(aad));
    return base64Encode([...nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  static Future<List<int>> open(List<int> key, String b64, String aad) async {
    final all = base64Decode(b64);
    require(all.length > 28, 'tampered', 'Cloud data is damaged');
    try {
      return await _aes.decrypt(
          SecretBox(all.sublist(12, all.length - 16), nonce: all.sublist(0, 12), mac: Mac(all.sublist(all.length - 16))),
          secretKey: SecretKey(key), aad: utf8.encode(aad));
    } on SecretBoxAuthenticationError {
      throw ValidationError('wrong_password', 'Email or password is wrong, or the cloud data was changed');
    }
  }

  static String tokenHash(String token) =>
      base64Url.encode(c.sha256.convert(utf8.encode(token)).bytes).replaceAll('=', '');

  static String newToken([int n = 32]) => base64Url.encode(SyncCrypto.randomBytes(n)).replaceAll('=', '');

  /// Password for cloud backup files, made from the company key, so the
  /// owner's email login is all that is needed on a new computer.
  static String backupSecret(List<int> dk) =>
      'cloud-${base64Url.encode(c.Hmac(c.sha256, dk).convert(utf8.encode('zdm-backup')).bytes).replaceAll('=', '')}';

  /// Pairing proof over the internet. It also binds the office key the
  /// phone was given, so the server cannot put itself in between.
  static String pairProof(String code, String devicePub, String deviceId, String officePub) =>
      base64Encode(c.Hmac(c.sha256, utf8.encode(code)).convert(utf8.encode('cloud|$deviceId|$devicePub|$officePub')).bytes);
}

/// Splits big messages into parts the server can store (≈0.9 MB each).
class CloudParts {
  static const size = 900000;
  static const maxParts = 60;

  static List<({String kind, String body})> split(String kind, String body) {
    if (body.length <= size) return [(kind: kind, body: body)];
    final n = (body.length / size).ceil();
    require(n <= maxParts, 'too_large', 'Data too large to send over the internet (photos?). Use Wi-Fi or a file.');
    final id = CloudCrypto.newToken(9);
    return [
      for (var i = 0; i < n; i++)
        (kind: 'part', body: jsonEncode({'m': id, 'k': kind, 'i': i, 'n': n, 'd': body.substring(i * size, min(body.length, (i + 1) * size))})),
    ];
  }

  /// Joins parts. Returns whole messages (in order) and the highest id
  /// that can be acknowledged (everything before an unfinished message).
  static ({List<Map<String, Object?>> messages, int ackUpto}) join(List<Map<String, Object?>> rows,
      {required DateTime now, Duration giveUpAfter = const Duration(hours: 2)}) {
    final out = <Map<String, Object?>>[];
    final groups = <String, List<Map<String, Object?>>>{};
    final order = <Object>[];
    for (final r in rows) {
      if (r['kind'] == 'part') {
        final p = (jsonDecode(r['body'] as String) as Map).cast<String, Object?>();
        final key = '${r['device_id']}|${p['m']}';
        if (!groups.containsKey(key)) order.add(key);
        (groups[key] ??= []).add({...r, 'p': p});
      } else {
        order.add(r);
      }
    }
    var ack = 0;
    for (final o in order) {
      if (o is Map<String, Object?>) {
        out.add(o);
        ack = max(ack, o['id'] as int);
        continue;
      }
      final g = groups[o]!;
      final p0 = g.first['p'] as Map<String, Object?>;
      final n = p0['n'] as int;
      final byI = {for (final x in g) (x['p'] as Map)['i'] as int: x};
      if (byI.length == n) {
        out.add({
          'id': g.map((x) => x['id'] as int).reduce(max), 'kind': p0['k'], 'device_id': g.first['device_id'],
          'nonce': g.first['nonce'], 'at': g.first['at'],
          'body': [for (var i = 0; i < n; i++) (byI[i]!['p'] as Map)['d'] as String].join(),
        });
        ack = max(ack, g.map((x) => x['id'] as int).reduce(max));
      } else {
        final at = DateTime.tryParse(g.first['at'] as String? ?? '');
        if (at != null && now.difference(at) > giveUpAfter) {
          ack = max(ack, g.map((x) => x['id'] as int).reduce(max)); // abandoned upload
          continue;
        }
        // Wait for the rest; nothing after this can be acknowledged yet.
        final firstId = g.map((x) => x['id'] as int).reduce(min);
        return (messages: out.where((m) => (m['id'] as int) < firstId).toList(), ackUpto: min(ack, firstId - 1));
      }
    }
    return (messages: out, ackUpto: ack);
  }
}

/// Office PC side of ZDM Cloud.
class OfficeCloud {
  final ZdmCore core;
  final OfficeSync sync;
  final CloudTransport Function(String url) transportFor;
  OfficeCloud(this.core, this.sync, {CloudTransport Function(String url)? transport})
      : transportFor = transport ?? ((u) => HttpCloudTransport(u));
  ZdmDatabase get db => core.db;

  bool get linked => db.setting('cloud_office_token') != null;
  String? get url => db.setting('cloud_url');
  String? get companyCode => db.setting('cloud_code');
  String? get ownerEmail => db.setting('cloud_owner_email');
  bool get autoSync => db.setting('cloud_auto') != '0';
  CloudTransport get _t => transportFor(url!);
  String get _token => db.setting('cloud_office_token')!;
  List<int> get _dk => base64Decode(db.setting('cloud_dk')!);

  void _log(String direction, String kind, String status, {String? deviceId, String? message}) {
    db.insert('cloud_log', {'id': Ids.newId(), 'at': core.ctx.now(), 'direction': direction, 'kind': kind,
      'device_id': deviceId, 'status': status, 'message': message});
    db.exec('DELETE FROM cloud_log WHERE id NOT IN (SELECT id FROM cloud_log ORDER BY at DESC LIMIT 500)');
  }

  List<Row> log({int limit = 100}) => db.query('SELECT * FROM cloud_log ORDER BY at DESC LIMIT ?', [limit]);

  Map<String, Object?> status() => {
        'linked': linked, 'url': url, 'code': companyCode, 'owner_email': ownerEmail, 'auto': autoSync,
        'last_ok': db.setting('cloud_last_ok'), 'last_error': db.setting('cloud_last_error'),
        'last_backup': db.setting('cloud_last_backup'), 'shop_enabled': db.setting('shop_enabled') == '1',
      };

  /// Creates the company in ZDM Cloud with the owner's email login.
  Future<void> register(Actor actor, {required String cloudUrl, required String email, required String password,
      String? ownerName}) async {
    actor.require(Perm.cloudManage);
    require(!linked, 'already_linked', 'This office is already linked to ZDM Cloud');
    final me = await sync.identity();
    final dk = SyncCrypto.randomBytes(32);
    final k = await CloudCrypto.fromPassword(email, password);
    final wrapped = await CloudCrypto.seal(k.kek, dk, 'zdm-wrap');
    final u = CloudCrypto.cleanUrl(cloudUrl);
    final r = await transportFor(u).call('POST', '/v1/company/register', body: {
      'name': db.setting('business_name') ?? 'ZDM', 'office_id': me.id, 'office_pub': me.pub,
      'email': CloudCrypto.normEmail(email), 'auth': k.auth, 'wrapped_key': wrapped, 'owner_name': ownerName,
    });
    db.tx(() {
      db.setSetting('cloud_url', u);
      db.setSetting('cloud_company_id', r['company_id'] as String);
      db.setSetting('cloud_code', r['code'] as String);
      db.setSetting('cloud_office_token', r['office_token'] as String);
      db.setSetting('cloud_dk', base64Encode(dk));
      db.setSetting('cloud_owner_email', CloudCrypto.normEmail(email));
    });
    core.ctx.audit(actor, 'cloud.register', details: {'email': CloudCrypto.normEmail(email)});
    _log('out', 'register', 'ok');
  }

  /// Links this PC again to an existing company after an owner login
  /// (for example after restoring a cloud backup on a new computer).
  void unlink(Actor actor) {
    actor.require(Perm.cloudManage);
    db.tx(() {
      for (final k in ['cloud_url', 'cloud_company_id', 'cloud_code', 'cloud_office_token', 'cloud_dk', 'cloud_owner_email',
        'cloud_last_ok', 'cloud_last_error', 'shop_enabled']) {
        db.exec('DELETE FROM settings WHERE key = ?', [k]);
      }
      db.exec("DELETE FROM settings WHERE key LIKE 'cloud_token:%'");
    });
    core.ctx.audit(actor, 'cloud.unlink');
  }

  void setAuto(Actor actor, bool on) {
    actor.require(Perm.cloudManage);
    db.setSetting('cloud_auto', on ? '1' : '0');
  }

  // ------------------------------------------------------------ logins
  Future<List<Map<String, Object?>>> users() async =>
      ((await _t.call('GET', '/v1/office/users', token: _token))['users'] as List).cast<Map>().map((m) => m.cast<String, Object?>()).toList();

  /// Adds a manager / admin web login. They see the live dashboard.
  Future<void> addLogin(Actor actor, {required String email, required String password, String role = 'viewer', String? name}) async {
    actor.require(Perm.cloudManage);
    final k = await CloudCrypto.fromPassword(email, password);
    await _t.call('POST', '/v1/office/users', token: _token, body: {
      'email': CloudCrypto.normEmail(email), 'auth': k.auth, 'wrapped_key': await CloudCrypto.seal(k.kek, _dk, 'zdm-wrap'),
      'role': role == 'admin' ? 'admin' : 'viewer', 'name': name,
    });
    core.ctx.audit(actor, 'cloud.login_add', details: {'email': CloudCrypto.normEmail(email), 'role': role});
  }

  Future<void> removeLogin(Actor actor, String email) async {
    actor.require(Perm.cloudManage);
    await _t.call('POST', '/v1/office/users/remove', token: _token, body: {'email': CloudCrypto.normEmail(email)});
    core.ctx.audit(actor, 'cloud.login_remove', details: {'email': CloudCrypto.normEmail(email)});
  }

  /// Changes the owner's email and/or password (done on the office PC).
  Future<void> changeOwner(Actor actor, {required String email, required String password, String? name}) async {
    actor.require(Perm.cloudManage);
    final k = await CloudCrypto.fromPassword(email, password);
    await _t.call('POST', '/v1/office/owner', token: _token, body: {
      'email': CloudCrypto.normEmail(email), 'auth': k.auth, 'wrapped_key': await CloudCrypto.seal(k.kek, _dk, 'zdm-wrap'), 'name': name,
    });
    db.setSetting('cloud_owner_email', CloudCrypto.normEmail(email));
    core.ctx.audit(actor, 'cloud.owner_change', details: {'email': CloudCrypto.normEmail(email)});
  }

  // ------------------------------------------------------------ phones
  Future<String> _ensureDeviceToken(String deviceId) async {
    final have = db.setting('cloud_token:$deviceId');
    if (have != null) return have;
    final t = CloudCrypto.newToken();
    await _t.call('POST', '/v1/office/device', token: _token, body: {'device_id': deviceId, 'token_hash': CloudCrypto.tokenHash(t)});
    db.setSetting('cloud_token:$deviceId', t);
    return t;
  }

  Future<void> _syncDeviceList() async {
    for (final d in db.query("SELECT id, status FROM devices")) {
      final id = d['id'] as String;
      if (d['status'] == 'active') {
        await _ensureDeviceToken(id);
      } else if (db.setting('cloud_token:$id') != null) {
        await _t.call('POST', '/v1/office/device/revoke', token: _token, body: {'device_id': id});
        db.exec('DELETE FROM settings WHERE key = ?', ['cloud_token:$id']);
        _log('out', 'revoke', 'ok', deviceId: id);
      }
    }
  }

  Future<void> _send(String deviceId, String kind, String body, {String? nonce, bool replace = false}) async {
    final parts = CloudParts.split(kind, body);
    for (final p in parts) {
      await _t.call('POST', '/v1/office/send', token: _token,
          body: {'device_id': deviceId, 'kind': p.kind, 'body': p.body, 'nonce': ?nonce, 'replace': replace && parts.length == 1});
    }
  }

  /// One round: phones' messages in, replies out, online orders, summary.
  /// The app calls this every half minute while ZDM Cloud is on.
  Future<Map<String, Object?>> poll({bool pushSummaryNow = false}) async {
    require(linked, 'not_linked', 'Link ZDM Cloud first');
    var handled = 0, errors = 0, webOrders = 0;
    try {
      await _syncDeviceList();
      final rows = ((await _t.call('GET', '/v1/office/inbox?after=0', token: _token))['messages'] as List)
          .cast<Map>().map((m) => m.cast<String, Object?>()).toList();
      final joined = CloudParts.join(rows, now: core.ctx.clock.nowUtc());
      final lastReply = <String, String>{};
      final lastError = <String, String>{};
      for (final m in joined.messages) {
        final dev = m['device_id'] as String?;
        if (m['kind'] == 'pair') {
          await _pair(m);
          handled++;
          continue;
        }
        if (m['kind'] != 'sync' || dev == null) continue;
        try {
          final env = (jsonDecode(m['body'] as String) as Map).cast<String, Object?>();
          require(env['from'] == dev, 'wrong_device', 'Message sender does not match');
          final reply = await sync.handle(env, via: 'cloud');
          lastReply[dev] = jsonEncode(reply);
          lastError.remove(dev);
          handled++;
          _log('in', 'sync', 'ok', deviceId: dev);
        } on ZdmException catch (e) {
          errors++;
          if (e.code != 'replay') lastError[dev] = e.message;
          _log('in', 'sync', 'error', deviceId: dev, message: e.message);
        }
      }
      // Each reply carries everything, so only the newest one is sent.
      for (final e in lastReply.entries) {
        await _send(e.key, 'reply', e.value, replace: true);
      }
      for (final e in lastError.entries) {
        if (!lastReply.containsKey(e.key)) await _send(e.key, 'error', jsonEncode({'message': e.value}));
      }
      if (joined.ackUpto > 0) await _t.call('POST', '/v1/office/ack', token: _token, body: {'upto': joined.ackUpto});
      if (db.setting('shop_enabled') == '1') webOrders = await _webOrders();
      final last = DateTime.tryParse(db.setting('cloud_summary_at') ?? '');
      if (pushSummaryNow || last == null || core.ctx.clock.nowUtc().difference(last) > const Duration(minutes: 2)) {
        await pushSummary();
      }
      db.setSetting('cloud_last_ok', core.ctx.now());
      db.exec("DELETE FROM settings WHERE key = 'cloud_last_error'");
    } on ZdmException catch (e) {
      db.setSetting('cloud_last_error', e.message);
      rethrow;
    }
    return {'handled': handled, 'errors': errors, 'web_orders': webOrders};
  }

  Future<void> _pair(Map<String, Object?> m) async {
    final dev = m['device_id'] as String;
    final nonce = m['nonce'] as String;
    Map<String, Object?> reply;
    try {
      final req = (jsonDecode(m['body'] as String) as Map).cast<String, Object?>();
      require(req['device_id'] == dev, 'bad_request', 'Bad pairing request');
      final existed = db.one('SELECT 1 FROM devices WHERE id = ?', [dev]) != null;
      require(!existed, 'already_paired', 'This phone is already paired');
      // Token first, so the first snapshot already carries it.
      await _ensureDeviceToken(dev);
      try {
        reply = await sync.completePairing({...req, 'proof_kind': 'cloud'});
      } catch (_) {
        await _t.call('POST', '/v1/office/device/revoke', token: _token, body: {'device_id': dev});
        db.exec('DELETE FROM settings WHERE key = ?', ['cloud_token:$dev']);
        rethrow;
      }
      _log('in', 'pair', 'ok', deviceId: dev);
    } on ZdmException catch (e) {
      reply = {'ok': false, 'error': e.code, 'message': e.message};
      _log('in', 'pair', 'error', deviceId: dev, message: e.message);
    }
    await _send(dev, 'pair_reply', jsonEncode(reply), nonce: nonce);
  }

  // ------------------------------------------------------------ owner summary
  Map<String, Object?> buildSummary() {
    final sys = Actor.system();
    final today = core.ctx.today();
    final aging = core.customers.aging()..sort((a, b) => (b['balance'] as int).compareTo(a['balance'] as int));
    return {
      'v': 1, 'at': core.ctx.now(), 'date': today, 'company': db.setting('business_name'),
      'dash': core.reports.dashboard(sys, date: today),
      'team': core.team.today(sys, today),
      'board': core.dispatch.boardCounts(today),
      'receivables_top': [
        for (final r in aging.where((r) => (r['balance'] as int) > 0).take(10)) {'name': r['name'], 'balance': r['balance']},
      ],
      'low_stock': [
        for (final r in core.stock.lowStock().take(15)) {'name': r['name'], 'qty_text': '${r['qty']} ${r['base_unit']}'},
      ],
      'web_orders_today': db.intOf("SELECT COUNT(*) FROM settings WHERE key LIKE 'web_order:%' AND value LIKE ?", ['%"date":"$today"%']),
    };
  }

  Future<void> pushSummary() async {
    final s = await CloudCrypto.seal(_dk, utf8.encode(jsonEncode(buildSummary())), 'zdm-summary');
    await _t.call('POST', '/v1/office/summary', token: _token, body: {'summary': s});
    db.setSetting('cloud_summary_at', core.ctx.now());
  }

  // ------------------------------------------------------------ cloud backup
  /// Makes a backup and keeps it in ZDM Cloud (the last five are kept).
  /// It opens with the owner's email login on any computer.
  Future<Map<String, Object?>> backupNow(Actor actor, {required String tempDir}) async {
    actor.require(Perm.backupManage);
    require(linked, 'not_linked', 'Link ZDM Cloud first');
    final res = await core.backups.create(actor, tempDir, secret: CloudCrypto.backupSecret(_dk), kind: 'cloud');
    final file = File(res.path);
    try {
      final b64 = base64Encode(await file.readAsBytes());
      const part = 1400000;
      final n = (b64.length / part).ceil();
      require(n <= 400, 'too_large', 'Data is too big for cloud backup');
      final id = Ids.newId();
      final label = '${db.setting('business_name') ?? 'ZDM'} · ${core.ctx.now().substring(0, 16)}';
      for (var i = 0; i < n; i++) {
        await _t.call('POST', '/v1/office/backup', token: _token, body: {
          'backup_id': id, 'part': i, 'total': n, 'label': label,
          'data': b64.substring(i * part, min(b64.length, (i + 1) * part)),
        });
      }
      db.setSetting('cloud_last_backup', core.ctx.now());
      _log('out', 'backup', 'ok', message: '${res.size} bytes');
      core.ctx.audit(actor, 'cloud.backup', details: {'size': res.size});
      return {'backup_id': id, 'size': res.size, 'parts': n};
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  bool get backupDue {
    final last = DateTime.tryParse(db.setting('cloud_last_backup') ?? '');
    return linked && (last == null || core.ctx.clock.nowUtc().difference(last) > const Duration(hours: 24));
  }

  // ------------------------------------------------------------ online orders
  String? shopLinkFor(String customerId) {
    final raw = db.setting('shop_link_raw:$customerId');
    return raw == null || !linked ? null : '$url/s/$companyCode/$raw';
  }

  List<Map<String, Object?>> _catalog() => [
        for (final p in db.query(
            "SELECT p.id, p.name, p.name_ur, p.sku, p.category, u.id unit_id, u.name unit, u.factor FROM products p "
            "JOIN product_units u ON u.product_id = p.id WHERE p.active = 1 AND u.allow_sale = 1 ORDER BY p.category, p.name, u.factor"))
          {...p, 'price': core.products.priceFor(p['id'] as String, p['unit_id'] as String)}
      ];

  Map<String, int> _pricesFor(String customerId, List<Map<String, Object?>> catalog) => {
        for (final p in catalog)
          '${p['id']}|${p['unit_id']}': core.products.priceFor(p['id'] as String, p['unit_id'] as String, customerId: customerId),
      };

  /// Turns the online order page on (publishing the product list and
  /// rates) or off.
  Future<void> publishShop(Actor actor, {required bool enabled, String? title}) async {
    actor.require(Perm.cloudManage);
    require(linked, 'not_linked', 'Link ZDM Cloud first');
    final catalog = enabled ? _catalog() : const <Map<String, Object?>>[];
    final stock = {for (final s in core.stock.stockSummary()) s['id']: s['qty']};
    for (final p in catalog) {
      p['in_stock'] = ((stock[p['id']] as int?) ?? 0) > 0;
      p.remove('factor');
    }
    await _t.call('POST', '/v1/office/shop', token: _token, body: {
      'enabled': enabled, 'title': title ?? db.setting('business_name'), 'catalog': ?(enabled ? jsonEncode({'products': catalog}) : null),
    });
    if (enabled) {
      for (final r in db.query("SELECT key, value FROM settings WHERE key LIKE 'shop_link:%'")) {
        final cid = r['value'] as String;
        final cust = db.one('SELECT name, shop_name FROM customers WHERE id = ?', [cid]);
        if (cust == null) continue;
        await _t.call('POST', '/v1/office/shop/link', token: _token, body: {
          'link_hash': (r['key'] as String).substring('shop_link:'.length), 'label': cust['shop_name'] ?? cust['name'],
          'prices': jsonEncode(_pricesFor(cid, catalog)),
        });
      }
    }
    db.setSetting('shop_enabled', enabled ? '1' : '0');
    db.setSetting('shop_published_at', core.ctx.now());
    core.ctx.audit(actor, 'cloud.shop', details: {'enabled': enabled});
  }

  /// Makes (or returns) the secret order link for one shop.
  Future<String> shopLink(Actor actor, String customerId) async {
    actor.require(Perm.cloudManage);
    require(linked, 'not_linked', 'Link ZDM Cloud first');
    final existing = shopLinkFor(customerId);
    if (existing != null) return existing;
    final cust = core.customers.get(customerId);
    final raw = CloudCrypto.newToken(24);
    final h = CloudCrypto.tokenHash(raw);
    await _t.call('POST', '/v1/office/shop/link', token: _token, body: {
      'link_hash': h, 'label': cust['shop_name'] ?? cust['name'], 'prices': jsonEncode(_pricesFor(customerId, _catalog())),
    });
    db.tx(() {
      db.setSetting('shop_link:$h', customerId);
      db.setSetting('shop_link_raw:$customerId', raw);
    });
    core.ctx.audit(actor, 'cloud.shop_link', entity: 'customer', entityId: customerId);
    return shopLinkFor(customerId)!;
  }

  Future<void> removeShopLink(Actor actor, String customerId) async {
    actor.require(Perm.cloudManage);
    final raw = db.setting('shop_link_raw:$customerId');
    if (raw == null) return;
    final h = CloudCrypto.tokenHash(raw);
    await _t.call('POST', '/v1/office/shop/unlink', token: _token, body: {'link_hash': h});
    db.exec('DELETE FROM settings WHERE key IN (?, ?)', ['shop_link:$h', 'shop_link_raw:$customerId']);
  }

  /// Online orders become normal booked orders, then their status is
  /// shown back on the shop's page.
  Future<int> _webOrders() async {
    var made = 0;
    final rows = ((await _t.call('GET', '/v1/office/web-orders', token: _token))['orders'] as List).cast<Map>();
    final sys = Actor.system();
    for (final r in rows) {
      final id = r['id'] as String;
      final cid = db.setting('shop_link:${r['link_hash']}');
      String status;
      String? note;
      if (cid == null) {
        status = 'rejected';
        note = 'This link is no longer active';
      } else {
        try {
          final b = (jsonDecode(r['body'] as String) as Map).cast<String, Object?>();
          final lines = <SaleLineInput>[
            for (final l in (b['lines'] as List).cast<Map>())
              SaleLineInput(
                  productId: l['product_id'] as String,
                  unitId: (l['unit_id'] as String?) ??
                      db.one('SELECT id FROM product_units WHERE product_id = ? AND is_base = 1', [l['product_id']])!['id'] as String,
                  qty: (l['qty'] as num).toInt()),
          ];
          final oid = 'web-$id';
          core.orders.create(sys, id: oid, customerId: cid, lines: lines,
              notes: ['Online order', if ((b['note'] as String?)?.isNotEmpty ?? false) b['note']].join(': '));
          final o = db.one('SELECT order_no, status FROM orders WHERE id = ?', [oid])!;
          db.setSetting('web_order:$id', jsonEncode({'order_id': oid, 'status': 'received', 'date': core.ctx.today()}));
          status = 'received';
          note = 'Order ${o['order_no']}';
          made++;
          _log('in', 'web_order', 'ok', message: o['order_no'] as String);
        } on ZdmException catch (e) {
          status = 'rejected';
          note = e.message;
          _log('in', 'web_order', 'error', message: e.message);
        }
      }
      await _t.call('POST', '/v1/office/web-orders/status', token: _token, body: {'id': id, 'status': status, 'note': note});
    }
    // Tell shops when their order moves on.
    for (final s in db.query("SELECT key, value FROM settings WHERE key LIKE 'web_order:%'")) {
      final j = (jsonDecode(s['value'] as String) as Map).cast<String, Object?>();
      if (const {'delivered', 'cancelled'}.contains(j['status'])) continue;
      final o = db.one('SELECT order_no, status FROM orders WHERE id = ?', [j['order_id']]);
      if (o == null) continue;
      final st = switch (o['status']) {
        'approved' || 'packed' => 'approved',
        'loaded' || 'out_for_delivery' || 'partially_delivered' => 'loaded',
        'delivered' || 'returned' => 'delivered',
        'cancelled' => 'cancelled',
        _ => 'received',
      };
      if (st != j['status']) {
        await _t.call('POST', '/v1/office/web-orders/status', token: _token,
            body: {'id': (s['key'] as String).substring('web_order:'.length), 'status': st, 'note': 'Order ${o['order_no']}'});
        db.setSetting(s['key'] as String, jsonEncode({...j, 'status': st}));
      }
    }
    return made;
  }
}

/// Phone side of ZDM Cloud: pair with company code + pair code, and sync
/// over the internet.
class DeviceCloud {
  final ZdmCore core;
  final DeviceSync sync;
  final CloudTransport Function(String url) transportFor;
  final Duration pollEvery;
  final int pollTimes;
  DeviceCloud(this.core, this.sync,
      {CloudTransport Function(String url)? transport, this.pollEvery = const Duration(seconds: 4), this.pollTimes = 12})
      : transportFor = transport ?? ((u) => HttpCloudTransport(u));
  ZdmDatabase get db => core.db;

  bool get ready => db.setting('cloud_url') != null && db.setting('cloud_device_token') != null;
  String? get url => db.setting('cloud_url');

  /// Pairs over the internet. The office PC must be on with ZDM Cloud,
  /// and the pair code must be fresh (made on the office screen).
  Future<void> pairByCode({required String cloudUrl, required String companyCode, required String pairCode,
      String? deviceId}) async {
    final u = CloudCrypto.cleanUrl(cloudUrl);
    final t = transportFor(u);
    final code = pairCode.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final kp = await SyncCrypto.newKeyPair();
    final id = deviceId ?? 'dev-${Ids.newId()}';
    final nonce = CloudCrypto.newToken(18);
    final cc = companyCode.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    // The proof binds the office key the phone was given, so a changed key
    // on the way makes pairing fail instead of letting anyone listen in.
    final info = await t.call('GET', '/v1/pair/office?code=$cc');
    final officePub = info['office_pub'] as String;
    await t.call('POST', '/v1/pair/request', body: {
      'code': cc, 'device_id': id, 'nonce': nonce,
      'body': jsonEncode({'device_id': id, 'device_pub': kp.pub, 'proof': CloudCrypto.pairProof(code, kp.pub, id, officePub)}),
    });
    db.setSetting('sync_pending_priv', kp.priv);
    db.setSetting('sync_device_id', id);
    Map<String, Object?>? reply;
    for (var i = 0; i < 30 && reply == null; i++) {
      final r = await t.call('GET', '/v1/pair/reply?company=${Uri.encodeQueryComponent(info['company_id'] as String)}'
          '&device_id=${Uri.encodeQueryComponent(id)}&nonce=$nonce');
      final m = r['reply'] as Map?;
      if (m != null) {
        reply = (jsonDecode(m['body'] as String) as Map).cast<String, Object?>();
        break;
      }
      await Future<void>.delayed(pollEvery);
    }
    require(reply != null, 'office_offline', 'Office PC did not answer. Keep ZDM open there with ZDM Cloud on, and try again.');
    require(reply!['ok'] == true, reply['error'] as String? ?? 'pair_failed', reply['message'] as String? ?? 'Pairing failed');
    db.setSetting('cloud_url', u);
    await sync.finishPairing({'office_pub': officePub, 'code': code, 'host': '', 'port': ''}, reply);
  }

  Future<void> _send(String kind, String body) async {
    for (final p in CloudParts.split(kind, body)) {
      await transportFor(url!).call('POST', '/v1/device/send', token: db.setting('cloud_device_token'),
          body: {'kind': p.kind, 'body': p.body});
    }
  }

  /// Picks up office replies waiting in the cloud. Returns the result of
  /// the newest reply, or null when none is there.
  Future<Map<String, Object?>?> fetchReplies() async {
    final t = transportFor(url!);
    final r = await t.call('GET', '/v1/device/inbox?after=0', token: db.setting('cloud_device_token'));
    final rows = (r['messages'] as List).cast<Map>().map((m) => m.cast<String, Object?>()).toList();
    if (r['office_seen'] != null) db.setSetting('cloud_office_seen', r['office_seen'] as String);
    if (rows.isEmpty) return null;
    final joined = CloudParts.join(rows, now: core.ctx.clock.nowUtc());
    Map<String, Object?>? result;
    String? error;
    for (final m in joined.messages) {
      if (m['kind'] == 'reply') {
        try {
          result = await sync.handleReply((jsonDecode(m['body'] as String) as Map).cast<String, Object?>());
        } on ZdmException catch (e) {
          if (e.code != 'replay') error = e.message; // an older reply than one already used
        }
      } else if (m['kind'] == 'error') {
        error = ((jsonDecode(m['body'] as String) as Map)['message'] as String?) ?? 'Office could not take the data';
      }
    }
    if (joined.ackUpto > 0) await t.call('POST', '/v1/device/ack', token: db.setting('cloud_device_token'), body: {'upto': joined.ackUpto});
    if (result == null && error != null) throw ZdmException('office_error', error);
    if (result != null) db.setSetting('sync_via', 'cloud');
    return result;
  }

  /// Sends unsent work and waits a little for the office's answer. When
  /// the office PC is busy or off, the answer arrives with the next sync.
  Future<Map<String, Object?>> syncNow() async {
    require(ready, 'cloud_not_ready', 'Internet sync is not set up on this phone yet. Sync once on office Wi-Fi.');
    await fetchReplies();
    final env = await sync.buildMessage();
    await _send('sync', jsonEncode(env));
    for (var i = 0; i < pollTimes; i++) {
      await Future<void>.delayed(pollEvery);
      final r = await fetchReplies();
      if (r != null) return {...r, 'waiting': false};
    }
    return {'waiting': true, 'office_seen': db.setting('cloud_office_seen')};
  }
}

/// Owner / admin email login from any phone or PC (view only).
class OwnerCloud {
  final CloudTransport transport;
  String? _session;
  List<int>? _dk;
  Map<String, Object?>? company;
  String? role;
  OwnerCloud(this.transport);

  bool get signedIn => _session != null;

  Future<void> login(String email, String password) async {
    final e = CloudCrypto.normEmail(email);
    require(CloudCrypto.validEmail(e), 'bad_email', 'Enter a valid email');
    final k = await CloudCrypto.fromPassword(e, password, check: false);
    final r = await transport.call('POST', '/v1/owner/login', body: {'email': e, 'auth': k.auth});
    _dk = await CloudCrypto.open(k.kek, r['wrapped_key'] as String, 'zdm-wrap');
    _session = r['session'] as String;
    company = (r['company'] as Map).cast<String, Object?>();
    role = r['role'] as String?;
  }

  /// The newest summary the office PC sent (null until it sends one).
  Future<Map<String, Object?>?> summary() async {
    require(signedIn, 'not_signed_in', 'Sign in first');
    final r = await transport.call('GET', '/v1/owner/summary', token: _session);
    company = (r['company'] as Map).cast<String, Object?>();
    final s = company!['summary'] as String?;
    if (s == null) return null;
    return (jsonDecode(utf8.decode(await CloudCrypto.open(_dk!, s, 'zdm-summary'))) as Map).cast<String, Object?>();
  }

  Future<List<Map<String, Object?>>> backups() async {
    require(signedIn, 'not_signed_in', 'Sign in first');
    return ((await transport.call('GET', '/v1/owner/backups', token: _session))['backups'] as List)
        .cast<Map>().map((m) => m.cast<String, Object?>()).toList();
  }

  /// Downloads a cloud backup to [path] and returns the password that
  /// opens it with the normal restore.
  Future<String> downloadBackup(String backupId, String path) async {
    require(signedIn, 'not_signed_in', 'Sign in first');
    final first = await transport.call('GET', '/v1/owner/backup?id=${Uri.encodeQueryComponent(backupId)}&part=0', token: _session);
    final n = first['total'] as int;
    final sb = StringBuffer(first['data'] as String);
    for (var i = 1; i < n; i++) {
      sb.write((await transport.call('GET', '/v1/owner/backup?id=${Uri.encodeQueryComponent(backupId)}&part=$i', token: _session))['data']);
    }
    await File(path).writeAsBytes(base64Decode(sb.toString()), flush: true);
    return CloudCrypto.backupSecret(_dk!);
  }

  Future<void> logout() async {
    if (_session != null) {
      try {
        await transport.call('POST', '/v1/owner/logout', token: _session);
      } catch (_) {}
    }
    _session = null;
    _dk = null;
    company = null;
  }
}
