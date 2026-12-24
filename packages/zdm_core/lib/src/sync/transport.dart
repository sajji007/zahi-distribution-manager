import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../util/common.dart';
import 'sync.dart';

/// Office Wi-Fi sync server (plain HTTP on the local network; every body
/// is end-to-end encrypted per device, pairing is protected by the QR code).
class SyncServer {
  final OfficeSync office;
  HttpServer? _server;
  final int maxBody;
  /// Called after a phone synced or paired, so the office screen refreshes.
  final void Function()? onSynced;
  /// The other businesses on this PC: their phones get an answer too,
  /// whichever business is open on the screen.
  final List<OfficeSync> Function()? others;
  SyncServer(this.office, {this.maxBody = 20 * 1024 * 1024, this.onSynced, this.others});

  /// The business a message is for. Anything unclear goes to the open one,
  /// which checks it and refuses it as before.
  OfficeSync _for(String path, Map<String, Object?> body) {
    for (final o in others?.call() ?? const <OfficeSync>[]) {
      if (path == '/zdm/pair' ? o.isPairing(body) : o.isFor(body)) return o;
    }
    return office;
  }

  int? get port => _server?.port;
  bool get running => _server != null;

  Future<int> start({int port = 47321, InternetAddress? address}) async {
    _server = await HttpServer.bind(address ?? InternetAddress.anyIPv4, port);
    _server!.listen(_handle);
    return _server!.port;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response..headers.contentType = ContentType.json;
    try {
      if (req.method != 'POST') {
        res.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final chunks = <int>[];
      await for (final c in req) {
        chunks.addAll(c);
        if (chunks.length > maxBody) throw ValidationError('too_large', 'Sync data too large');
      }
      final body = (jsonDecode(utf8.decode(chunks)) as Map).cast<String, Object?>();
      final office = _for(req.uri.path, body);
      final Object out = switch (req.uri.path) {
        '/zdm/pair' => await office.completePairing(body),
        '/zdm/sync' => await office.handle(body),
        '/zdm/mirror' => await office.mirror(body),
        '/zdm/apply' => await office.applyOffice(body),
        '/zdm/ping' => {'ok': true, 'office': (await office.identity()).id},
        _ => throw ValidationError('not_found', 'Unknown address'),
      };
      res.write(jsonEncode(out));
      if (req.uri.path != '/zdm/ping') onSynced?.call();
    } on ZdmException catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'error': e.code, 'message': e.message}));
    } catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'error': 'bad_request', 'message': 'Invalid sync request'}));
    } finally {
      await res.close();
    }
  }

  /// IPv4 addresses of this PC to show in the pairing QR.
  static Future<List<String>> localAddresses() async => [
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in i.addresses)
            if (!a.isLoopback) a.address
      ];
}

class SyncClient {
  final String host;
  final int port;
  final Duration timeout;
  SyncClient(this.host, this.port, {this.timeout = const Duration(seconds: 30)});

  Future<Map<String, Object?>> post(String path, Map<String, Object?> body) async {
    final http = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await http.post(host, port, path).timeout(timeout);
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      final j = (jsonDecode(text) as Map).cast<String, Object?>();
      if (res.statusCode != 200) throw ZdmException(j['error'] as String? ?? 'sync_error', j['message'] as String? ?? 'Sync failed');
      return j;
    } on SocketException {
      throw ZdmException('office_unreachable', 'Office computer not reachable on Wi-Fi. Check that both are on the same network.');
    } on TimeoutException {
      throw ZdmException('timeout', 'Office computer did not answer in time');
    } finally {
      http.close(force: true);
    }
  }
}
