import 'dart:convert';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';

/// A signed license as issued by the Zahi Tech License Generator.
///
/// Text form: `ZDM1.<base64url(payload json)>.<base64url(ed25519 signature)>`.
/// The signature covers the exact payload bytes, so nothing in the payload
/// can be changed without the private key, which never leaves Zahi Tech.
class License {
  final String id;
  final String customerName;
  final String businessName;
  final String phone;

  /// trial / basic / standard / professional / enterprise.
  final String plan;

  /// Activation code of the office PC this license is bound to, or `*`
  /// for a license that works on any PC (rare, for support use).
  final String machine;
  final int maxDevices;

  /// Modules allowed; empty list means all modules.
  final List<String> modules;
  final DateTime issuedAt;

  /// Null means lifetime.
  final DateTime? expiresAt;
  final String notes;

  License({
    required this.id,
    required this.customerName,
    required this.businessName,
    required this.phone,
    required this.plan,
    required this.machine,
    required this.maxDevices,
    required this.modules,
    required this.issuedAt,
    required this.expiresAt,
    this.notes = '',
  });

  Map<String, Object?> toJson() => {
        'v': 1,
        'id': id,
        'customer': customerName,
        'business': businessName,
        'phone': phone,
        'plan': plan,
        'machine': machine,
        'max_devices': maxDevices,
        'modules': modules,
        'issued_at': issuedAt.toUtc().toIso8601String(),
        'expires_at': expiresAt?.toUtc().toIso8601String(),
        'notes': notes,
      };

  factory License.fromJson(Map<String, Object?> j) {
    if (j['v'] != 1) throw const LicenseError('unsupported_version', 'This license is for a different version');
    return License(
      id: j['id'] as String,
      customerName: j['customer'] as String? ?? '',
      businessName: j['business'] as String? ?? '',
      phone: j['phone'] as String? ?? '',
      plan: j['plan'] as String? ?? 'standard',
      machine: j['machine'] as String,
      maxDevices: (j['max_devices'] as num).toInt(),
      modules: ((j['modules'] as List?) ?? const []).cast<String>(),
      issuedAt: DateTime.parse(j['issued_at'] as String).toUtc(),
      expiresAt: j['expires_at'] == null ? null : DateTime.parse(j['expires_at'] as String).toUtc(),
      notes: j['notes'] as String? ?? '',
    );
  }
}

class LicenseError implements Exception {
  final String code;
  final String message;
  const LicenseError(this.code, this.message);
  @override
  String toString() => 'LicenseError($code): $message';
}

String _b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');
List<int> _unb64(String s) => base64Url.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));

/// Short code the customer reads out or sends on WhatsApp so Zahi Tech can
/// issue a license for that office PC. It is derived from the install's
/// device id and is not secret.
class ActivationCode {
  static final _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// 16 characters in 4 groups, e.g. `K7QM-2XHD-9PLA-TT4C`.
  static String forDevice(String deviceId) {
    final h = c.sha256.convert(utf8.encode('zdm-activation-v1:$deviceId')).bytes;
    final buf = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i > 0 && i % 4 == 0) buf.write('-');
      buf.write(_alphabet[h[i] % _alphabet.length]);
    }
    return buf.toString();
  }

  static String normalize(String code) {
    final s = code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (s.length != 16) return code.trim().toUpperCase();
    return [for (var i = 0; i < 16; i += 4) s.substring(i, i + 4)].join('-');
  }

  static bool looksValid(String code) => RegExp(r'^[A-Z2-9]{4}(-[A-Z2-9]{4}){3}$').hasMatch(normalize(code));
}

/// Verifies license text with the Zahi Tech public key compiled into the app.
class LicenseVerifier {
  final String publicKeyB64;
  LicenseVerifier(this.publicKeyB64);

  /// True when the build has a public key. A build without one can only run
  /// in trial mode; it can never accept a license.
  bool get configured => publicKeyB64.trim().isNotEmpty;

  Future<License> verify(String text) async {
    if (!configured) {
      throw const LicenseError('no_public_key', 'This build cannot activate licenses (no Zahi Tech public key)');
    }
    final parts = text.trim().replaceAll(RegExp(r'\s+'), '').split('.');
    if (parts.length != 3 || parts[0] != 'ZDM1') {
      throw const LicenseError('bad_format', 'This is not a Zahi Distribution Manager license');
    }
    final List<int> payload;
    final List<int> sig;
    try {
      payload = _unb64(parts[1]);
      sig = _unb64(parts[2]);
    } catch (_) {
      throw const LicenseError('bad_format', 'License text is damaged');
    }
    final ok = await Ed25519().verify(payload,
        signature: Signature(sig, publicKey: SimplePublicKey(_unb64(publicKeyB64.trim()), type: KeyPairType.ed25519)));
    if (!ok) throw const LicenseError('bad_signature', 'License signature is not valid');
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(payload));
    } catch (_) {
      throw const LicenseError('bad_format', 'License text is damaged');
    }
    return License.fromJson((j as Map).cast<String, Object?>());
  }
}

/// Signs licenses. Used only by the Zahi Tech License Generator; the
/// customer app never contains a private key.
class LicenseSigner {
  final SimpleKeyPair _key;
  LicenseSigner(this._key);

  static Future<SimpleKeyPair> fromSeed(List<int> seed) => Ed25519().newKeyPairFromSeed(seed);

  Future<String> sign(License l) async {
    final payload = utf8.encode(jsonEncode(l.toJson()));
    final sig = await Ed25519().sign(payload, keyPair: _key);
    return 'ZDM1.${_b64(payload)}.${_b64(sig.bytes)}';
  }

  Future<String> publicKeyB64() async => _b64((await _key.extractPublicKey()).bytes);
}

String encodeB64(List<int> b) => _b64(b);
List<int> decodeB64(String s) => _unb64(s);
