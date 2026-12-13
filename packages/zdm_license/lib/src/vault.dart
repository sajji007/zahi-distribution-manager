import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'license.dart';

/// The Zahi Tech signing key, kept in one file encrypted with a password
/// that only Zahi Tech knows (PBKDF2-SHA256 + AES-256-GCM).
///
/// The file lives on the License Generator PC (Windows: %APPDATA%\ZahiTech\
/// LicenseGenerator\signing_key.json) and a backup copy that Zahi Tech
/// keeps offline. It must never be put in a repository or a customer build.
class KeyVault {
  static const format = 'zdm-signing-key-v1';
  static const defaultIterations = 200000;

  final String publicKeyB64;
  final Map<String, Object?> _file;
  KeyVault._(this.publicKeyB64, this._file);

  static List<int> _random(int n) {
    final r = Random.secure();
    return List<int>.generate(n, (_) => r.nextInt(256));
  }

  static Future<SecretKey> _kdf(String password, List<int> salt, int iterations) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  /// Creates a new signing key. Returns the vault; call [save] to write it.
  static Future<KeyVault> create(String password, {int iterations = defaultIterations, DateTime? now}) async {
    if (password.length < 10) {
      throw const LicenseError('weak_password', 'Use a password of at least 10 characters');
    }
    final seed = _random(32);
    final kp = await Ed25519().newKeyPairFromSeed(seed);
    final pub = encodeB64((await kp.extractPublicKey()).bytes);
    final salt = _random(16);
    final key = await _kdf(password, salt, iterations);
    final box = await AesGcm.with256bits().encrypt(seed, secretKey: key, nonce: _random(12), aad: utf8.encode('$format|$pub'));
    return KeyVault._(pub, {
      'format': format,
      'public_key': pub,
      'kdf': 'pbkdf2-sha256',
      'iterations': iterations,
      'salt': encodeB64(salt),
      'nonce': encodeB64(box.nonce),
      'ciphertext': encodeB64(box.cipherText),
      'mac': encodeB64(box.mac.bytes),
      'created_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    });
  }

  static KeyVault parse(String json) {
    final Map<String, Object?> j;
    try {
      j = (jsonDecode(json) as Map).cast<String, Object?>();
    } catch (_) {
      throw const LicenseError('bad_key_file', 'This is not a Zahi Tech signing key file');
    }
    if (j['format'] != format) throw const LicenseError('bad_key_file', 'This is not a Zahi Tech signing key file');
    return KeyVault._(j['public_key'] as String, j);
  }

  static Future<KeyVault> load(File f) async => parse(await f.readAsString());

  String toJson() => const JsonEncoder.withIndent('  ').convert(_file);

  /// Writes the file; on Windows the folder is the user's own AppData.
  Future<void> save(File f) async {
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(toJson(), flush: true);
    await tmp.rename(f.path);
  }

  /// Decrypts the key with the password and returns a signer.
  Future<LicenseSigner> unlock(String password) async {
    final key = await _kdf(password, decodeB64(_file['salt'] as String), (_file['iterations'] as num).toInt());
    final List<int> seed;
    try {
      seed = await AesGcm.with256bits().decrypt(
          SecretBox(decodeB64(_file['ciphertext'] as String),
              nonce: decodeB64(_file['nonce'] as String), mac: Mac(decodeB64(_file['mac'] as String))),
          secretKey: key,
          aad: utf8.encode('$format|$publicKeyB64'));
    } on SecretBoxAuthenticationError {
      throw const LicenseError('wrong_password', 'Wrong password');
    }
    final signer = LicenseSigner(await LicenseSigner.fromSeed(seed));
    if (await signer.publicKeyB64() != publicKeyB64) {
      throw const LicenseError('bad_key_file', 'Key file is damaged');
    }
    return signer;
  }

  /// Default key path for the License Generator on this computer.
  static String defaultPath() {
    final env = Platform.environment;
    final base = env['APPDATA'] ?? '${env['HOME'] ?? '.'}/.config';
    final sep = Platform.pathSeparator;
    return '$base${sep}ZahiTech${sep}LicenseGenerator${sep}signing_key.json';
  }
}

/// Record of every license issued, one JSON line each, next to the key.
class IssuedLicenses {
  final File file;
  IssuedLicenses(this.file);

  Future<void> add(License l, String text) async {
    await file.parent.create(recursive: true);
    await file.writeAsString('${jsonEncode({...l.toJson(), 'text': text})}\n', mode: FileMode.append, flush: true);
  }

  Future<List<Map<String, Object?>>> all() async {
    if (!await file.exists()) return [];
    return [
      for (final line in await file.readAsLines())
        if (line.trim().isNotEmpty) (jsonDecode(line) as Map).cast<String, Object?>()
    ];
  }

  Future<String> csv() async {
    String q(Object? v) {
      var s = '${v ?? ''}';
      if (s.startsWith(RegExp(r'[=+\-@]'))) s = "'$s";
      return '"${s.replaceAll('"', '""')}"';
    }

    final rows = await all();
    final cols = ['id', 'customer', 'business', 'phone', 'plan', 'machine', 'max_devices', 'issued_at', 'expires_at', 'notes'];
    return '﻿${cols.join(',')}\r\n${rows.map((r) => cols.map((c) => q(r[c])).join(',')).join('\r\n')}\r\n';
  }
}
