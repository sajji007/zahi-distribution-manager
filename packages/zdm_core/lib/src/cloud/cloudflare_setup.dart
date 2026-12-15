// Puts ZDM Cloud on the customer's OWN free Cloudflare account, straight
// from the office PC. The customer (or the dealer, in front of them) makes a
// free Cloudflare account with the customer's email, makes an API token and
// pastes it here. The token is used only for this setup and never saved.
//
// What it does (Cloudflare REST API, free plan only):
//   1. finds the account the token belongs to
//   2. makes the D1 database "zdm-cloud" (once) and its tables
//   3. uploads the ZDM Cloud server as the Worker "zdm-cloud" with the database
//   4. makes sure the account has a workers.dev name and turns the link on
//   5. sets the daily clean-up schedule
// Running it again later updates the server and keeps all data.
import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'cloud.dart' show CloudError;
import 'cloud_bundle.g.dart';

class CloudflareAccount {
  final String id, name;
  const CloudflareAccount(this.id, this.name);
}

class CloudflareSetupResult {
  final String url, accountId, accountName, databaseId, subdomain;
  final bool newDatabase;
  const CloudflareSetupResult({required this.url, required this.accountId, required this.accountName,
      required this.databaseId, required this.subdomain, required this.newDatabase});
}

class CloudflareSetup {
  static const scriptName = 'zdm-cloud';
  static const databaseName = 'zdm-cloud';
  static const tokenHelpUrl = 'https://dash.cloudflare.com/profile/api-tokens';

  final Uri api;
  final String token;
  final Duration timeout;
  CloudflareSetup(String token, {String api = 'https://api.cloudflare.com/client/v4', this.timeout = const Duration(seconds: 60)})
      : token = token.trim(),
        api = Uri.parse(api.endsWith('/') ? api : '$api/');

  /// Accounts this token can reach (usually one).
  Future<List<CloudflareAccount>> accounts() async {
    final r = await _call('GET', 'accounts?per_page=50');
    final list = (r as List?) ?? const [];
    return [for (final a in list) CloudflareAccount('${(a as Map)['id']}', '${a['name'] ?? a['id']}')];
  }

  /// The whole setup. [onStep] gets a short step key for the progress text:
  /// account, database, tables, server, link, schedule, done.
  Future<CloudflareSetupResult> deploy({String? accountId, String? companyName, void Function(String step)? onStep}) async {
    if (token.length < 20) throw CloudError(0, 'cf_token', 'Paste the Cloudflare API token');
    void step(String s) => onStep?.call(s);

    step('account');
    final accs = await accounts();
    if (accs.isEmpty) throw CloudError(0, 'cf_no_account', 'This token cannot reach any Cloudflare account');
    final acc = accountId == null ? accs.first : accs.firstWhere((a) => a.id == accountId, orElse: () => accs.first);
    final a = 'accounts/${acc.id}';

    step('database');
    var newDb = false;
    final dbs = (await _call('GET', '$a/d1/database?name=$databaseName') as List?) ?? const [];
    String? dbId;
    for (final d in dbs) {
      if ((d as Map)['name'] == databaseName) dbId = '${d['uuid']}';
    }
    if (dbId == null) {
      final made = await _call('POST', '$a/d1/database', body: {'name': databaseName}) as Map;
      dbId = '${made['uuid']}';
      newDb = true;
    }

    step('tables');
    for (final sql in schemaStatements()) {
      await _call('POST', '$a/d1/database/$dbId/query', body: {'sql': sql});
    }

    step('server');
    await _uploadScript(a, dbId);

    step('link');
    final sub = await _ensureSubdomain(a, companyName);
    await _call('POST', '$a/workers/scripts/$scriptName/subdomain', body: {'enabled': true, 'previews_enabled': false});

    step('schedule');
    await _call('PUT', '$a/workers/scripts/$scriptName/schedules', body: [
      {'cron': cloudCron}
    ]);

    step('done');
    return CloudflareSetupResult(
        url: 'https://$scriptName.$sub.workers.dev', accountId: acc.id, accountName: acc.name,
        databaseId: dbId, subdomain: sub, newDatabase: newDb);
  }

  /// Checks that the new link answers. A brand-new workers.dev name can
  /// take a minute or two before it works.
  static Future<bool> waitUntilLive(String url, {int tries = 12, Duration gap = const Duration(seconds: 10)}) async {
    for (var i = 0; i < tries; i++) {
      final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final req = await http.getUrl(Uri.parse('$url/v1/health'));
        final res = await req.close().timeout(const Duration(seconds: 15));
        final text = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200 && text.contains('zdm-cloud')) return true;
      } catch (_) {
        // not yet
      } finally {
        http.close(force: true);
      }
      if (i < tries - 1) await Future<void>.delayed(gap);
    }
    return false;
  }

  static List<String> schemaStatements() {
    final text = utf8.decode(base64.decode(cloudSchemaSqlB64));
    final noComments = text.split('\n').where((l) => !l.trimLeft().startsWith('--')).join('\n');
    return [
      for (final s in noComments.split(';'))
        if (s.trim().isNotEmpty) s.trim()
    ];
  }

  Future<void> _uploadScript(String a, String dbId) async {
    final boundary = 'zdm${Random.secure().nextInt(1 << 32).toRadixString(16)}${DateTime.now().microsecondsSinceEpoch}';
    final meta = {
      'main_module': 'index.js',
      'compatibility_date': cloudCompatibilityDate,
      'bindings': [
        {'type': 'd1', 'name': 'DB', 'id': dbId}
      ],
    };
    final out = BytesBuilder();
    void part(String name, String type, List<int> data) {
      out.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$name"; filename="$name"\r\n'
          'Content-Type: $type\r\n\r\n'));
      out.add(data);
      out.add(utf8.encode('\r\n'));
    }

    part('metadata', 'application/json', utf8.encode(jsonEncode(meta)));
    part('index.js', 'application/javascript+module', base64.decode(cloudIndexJsB64));
    part('pages.js', 'application/javascript+module', base64.decode(cloudPagesJsB64));
    out.add(utf8.encode('--$boundary--\r\n'));
    await _call('PUT', '$a/workers/scripts/$scriptName', raw: out.takeBytes(), contentType: 'multipart/form-data; boundary=$boundary');
  }

  Future<String> _ensureSubdomain(String a, String? companyName) async {
    try {
      final r = await _call('GET', '$a/workers/subdomain');
      final s = r is Map ? '${r['subdomain'] ?? ''}' : '';
      if (s.isNotEmpty) return s;
    } on CloudError catch (e) {
      if (e.code == 'cf_auth') rethrow;
      // no workers.dev name yet: make one below
    }
    final base = _slug(companyName ?? '');
    final rnd = Random.secure();
    for (var i = 0; i < 4; i++) {
      final tail = List.generate(4, (_) => 'abcdefghjkmnpqrstuvwxyz23456789'[rnd.nextInt(31)]).join();
      final name = base.isEmpty ? 'zdm-$tail' : '$base-$tail';
      try {
        final r = await _call('PUT', '$a/workers/subdomain', body: {'subdomain': name});
        final s = r is Map ? '${r['subdomain'] ?? name}' : name;
        return s;
      } on CloudError catch (e) {
        if (e.code == 'cf_auth' || i == 3) rethrow;
      }
    }
    throw CloudError(0, 'cf_subdomain', 'Could not choose a workers.dev name');
  }

  static String _slug(String s) {
    final t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return t.length > 20 ? t.substring(0, 20).replaceAll(RegExp(r'-+$'), '') : t;
  }

  Future<Object?> _call(String method, String path, {Object? body, List<int>? raw, String? contentType}) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await http.openUrl(method, api.resolve(path)).timeout(timeout);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (raw != null) {
        req.headers.set(HttpHeaders.contentTypeHeader, contentType!);
        req.contentLength = raw.length;
        req.add(raw);
      } else if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      Map<String, Object?> j;
      try {
        j = (jsonDecode(text) as Map).cast<String, Object?>();
      } catch (_) {
        throw CloudError(res.statusCode, 'cf_bad_reply', 'Cloudflare gave an unexpected answer (${res.statusCode})');
      }
      if (res.statusCode >= 400 || j['success'] == false) {
        final errs = (j['errors'] as List?) ?? const [];
        final msg = errs.isEmpty ? 'Cloudflare error (${res.statusCode})' : errs.map((e) => (e as Map)['message']).join('; ');
        if (res.statusCode == 401 || res.statusCode == 403) {
          throw CloudError(res.statusCode, 'cf_auth',
              'The Cloudflare token was refused or lacks a permission (Workers Scripts Edit, D1 Edit, Account Settings Read). $msg');
        }
        throw CloudError(res.statusCode, 'cf_error', msg);
      }
      return j['result'];
    } on SocketException {
      throw CloudError(0, 'cloud_unreachable', 'Internet or Cloudflare not reachable. Check the internet and try again.');
    } on HandshakeException {
      throw CloudError(0, 'cloud_unreachable', 'Secure connection to Cloudflare failed. Check the date/time and internet.');
    } on TimeoutException {
      throw CloudError(0, 'cloud_timeout', 'Cloudflare did not answer in time');
    } finally {
      http.close(force: true);
    }
  }
}
