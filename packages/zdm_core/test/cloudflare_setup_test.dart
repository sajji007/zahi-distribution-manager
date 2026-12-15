// Checks the "own Cloudflare" setup against a fake Cloudflare API on this
// computer. The real Cloudflare API has not been called from here.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import '../tool/gen_cloud_bundle.dart' as gen;

class FakeCloudflare {
  late HttpServer server;
  final calls = <String>[];
  final queries = <String>[];
  final dbs = <Map<String, String>>[];
  String? subdomain;
  Map<String, Object?>? metadata;
  final modules = <String, String>{};
  Object? schedules;
  bool scriptOnDev = false;
  String token = 'tok-0123456789abcdefghijklmnop';

  String get url => 'http://127.0.0.1:${server.port}/client/v4';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
  }

  Future<void> _handle(HttpRequest r) async {
    final p = r.uri.path.replaceFirst('/client/v4/', '');
    calls.add('${r.method} $p');
    final bytes = await r.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    void send(Object? result, {int status = 200, String? err}) {
      r.response.statusCode = status;
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(err == null
          ? {'success': true, 'errors': [], 'result': result}
          : {'success': false, 'errors': [{'code': 1, 'message': err}], 'result': null}));
      r.response.close();
    }

    if (r.headers.value('authorization') != 'Bearer $token') return send(null, status: 403, err: 'Authentication error');
    const a = 'accounts/acc1';
    if (r.method == 'GET' && p == 'accounts') return send([{'id': 'acc1', 'name': 'Rehman Traders'}]);
    if (r.method == 'GET' && p == '$a/d1/database') return send(dbs.where((d) => d['name'] == r.uri.queryParameters['name']).toList());
    if (r.method == 'POST' && p == '$a/d1/database') {
      final d = {'uuid': 'db-${dbs.length + 1}', 'name': '${jsonDecode(utf8.decode(bytes))['name']}'};
      dbs.add(d);
      return send(d);
    }
    if (r.method == 'POST' && p.startsWith('$a/d1/database/') && p.endsWith('/query')) {
      queries.add('${jsonDecode(utf8.decode(bytes))['sql']}');
      return send([{'success': true}]);
    }
    if (r.method == 'PUT' && p == '$a/workers/scripts/zdm-cloud') {
      final ct = r.headers.contentType!;
      final boundary = ct.parameters['boundary']!;
      final body = latin1.decode(bytes);
      for (final part in body.split('--$boundary')) {
        final m = RegExp(r'name="([^"]+)"').firstMatch(part);
        if (m == null) continue;
        final content = part.substring(part.indexOf('\r\n\r\n') + 4, part.length - 2);
        final text = utf8.decode(latin1.encode(content));
        if (m.group(1) == 'metadata') {
          metadata = (jsonDecode(text) as Map).cast<String, Object?>();
        } else {
          modules[m.group(1)!] = text;
        }
      }
      return send({'id': 'zdm-cloud'});
    }
    if (r.method == 'GET' && p == '$a/workers/subdomain') {
      if (subdomain == null) return send(null, status: 404, err: 'subdomain not found');
      return send({'subdomain': subdomain});
    }
    if (r.method == 'PUT' && p == '$a/workers/subdomain') {
      subdomain = '${jsonDecode(utf8.decode(bytes))['subdomain']}';
      return send({'subdomain': subdomain});
    }
    if (r.method == 'POST' && p == '$a/workers/scripts/zdm-cloud/subdomain') {
      scriptOnDev = jsonDecode(utf8.decode(bytes))['enabled'] == true;
      return send({'enabled': scriptOnDev});
    }
    if (r.method == 'PUT' && p == '$a/workers/scripts/zdm-cloud/schedules') {
      schedules = jsonDecode(utf8.decode(bytes));
      return send({'schedules': schedules});
    }
    send(null, status: 404, err: 'not found $p');
  }
}

void main() {
  test('the server copy inside the app matches cloud/ (run tool/gen_cloud_bundle.dart if not)', () {
    expect(File('lib/src/cloud/cloud_bundle.g.dart').readAsStringSync(), gen.bundleSource());
  });

  test('schema is split into whole statements', () {
    final s = CloudflareSetup.schemaStatements();
    expect(s.length, greaterThanOrEqualTo(10));
    expect(s.every((x) => x.startsWith('CREATE')), isTrue);
  });

  test('puts ZDM Cloud on the customer\'s own Cloudflare account, and a second run only updates it', () async {
    final cf = FakeCloudflare();
    await cf.start();
    addTearDown(() => cf.server.close(force: true));

    final steps = <String>[];
    final r = await CloudflareSetup(cf.token, api: cf.url).deploy(companyName: 'Rehman Traders & Co', onStep: steps.add);
    expect(steps, ['account', 'database', 'tables', 'server', 'link', 'schedule', 'done']);
    expect(r.accountName, 'Rehman Traders');
    expect(r.newDatabase, isTrue);
    expect(r.subdomain, startsWith('rehman-traders-co-'));
    expect(r.url, 'https://zdm-cloud.${r.subdomain}.workers.dev');
    expect(cf.queries.length, CloudflareSetup.schemaStatements().length);
    expect(cf.metadata!['main_module'], 'index.js');
    expect(cf.metadata!['bindings'], [
      {'type': 'd1', 'name': 'DB', 'id': 'db-1'}
    ]);
    expect(cf.modules['index.js'], File('../../cloud/src/index.js').readAsStringSync());
    expect(cf.modules['pages.js'], File('../../cloud/src/pages.js').readAsStringSync());
    expect(cf.scriptOnDev, isTrue);
    expect((cf.schedules as List).single, {'cron': '17 3 * * *'});

    // Second run (app update): same database and name, nothing new made.
    cf.calls.clear();
    final r2 = await CloudflareSetup(cf.token, api: cf.url).deploy();
    expect(r2.newDatabase, isFalse);
    expect(r2.databaseId, 'db-1');
    expect(r2.url, r.url);
    expect(cf.calls.where((c) => c == 'POST accounts/acc1/d1/database'), isEmpty);
    expect(cf.calls.where((c) => c == 'PUT accounts/acc1/workers/subdomain'), isEmpty);
  });

  test('a wrong token gives a clear message', () async {
    final cf = FakeCloudflare();
    await cf.start();
    addTearDown(() => cf.server.close(force: true));
    await expectLater(CloudflareSetup('wrong-token-0123456789abcdef', api: cf.url).deploy(),
        throwsA(isA<CloudError>().having((e) => e.code, 'code', 'cf_auth')));
    await expectLater(CloudflareSetup('short', api: cf.url).deploy(), throwsA(isA<CloudError>().having((e) => e.code, 'code', 'cf_token')));
  });
}
