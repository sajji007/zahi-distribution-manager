import 'dart:convert';
import 'dart:io' as io;
import 'dart:math';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';

import '../util/common.dart';

/// Encryption for device ↔ office sync (Wi-Fi and file packages).
///
/// * Pairing: X25519 key agreement + HKDF-SHA256 → one 256-bit key per
///   device. The one-time pairing code (shown as QR) is mixed into HKDF and
///   proves the device was in front of the office screen.
/// * Envelopes: AES-256-GCM with associated data binding the sender,
///   recipient, counter and time. Receivers reject counters they have
///   already seen (replay protection).
class SyncCrypto {
  static final _x = X25519();
  static final _aes = AesGcm.with256bits();
  static final _rnd = Random.secure();

  static List<int> randomBytes(int n) => List<int>.generate(n, (_) => _rnd.nextInt(256));

  /// Returns (privateSeedB64, publicKeyB64).
  static Future<({String priv, String pub})> newKeyPair() async {
    final seed = randomBytes(32);
    final kp = await _x.newKeyPairFromSeed(seed);
    final pub = await kp.extractPublicKey();
    return (priv: base64Encode(seed), pub: base64Encode(pub.bytes));
  }

  static Future<String> publicOf(String privB64) async {
    final kp = await _x.newKeyPairFromSeed(base64Decode(privB64));
    return base64Encode((await kp.extractPublicKey()).bytes);
  }

  /// Both sides compute the same key from their private key, the other's
  /// public key and the pairing code.
  static Future<String> deriveKey({required String myPrivB64, required String theirPubB64, required String code,
      required String deviceId}) async {
    final kp = await _x.newKeyPairFromSeed(base64Decode(myPrivB64));
    final shared = await _x.sharedSecretKey(
        keyPair: kp, remotePublicKey: SimplePublicKey(base64Decode(theirPubB64), type: KeyPairType.x25519));
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: shared, nonce: utf8.encode('zdm-pair:$code'), info: utf8.encode('zdm-sync-v1:$deviceId'));
    return base64Encode(await key.extractBytes());
  }

  /// Proof that the device knows the pairing code.
  static String pairingProof(String code, String devicePubB64, String deviceId) =>
      base64Encode(c.Hmac(c.sha256, utf8.encode(code)).convert(utf8.encode('$deviceId|$devicePubB64')).bytes);

  static bool constantEq(String a, String b) {
    final x = utf8.encode(a), y = utf8.encode(b);
    if (x.length != y.length) return false;
    var d = 0;
    for (var i = 0; i < x.length; i++) {
      d |= x[i] ^ y[i];
    }
    return d == 0;
  }

  static List<int> _aad(String from, String to, int counter, String ts, String kind) =>
      utf8.encode('zdm1|$kind|$from|$to|$counter|$ts');

  /// Seals a JSON body. [kind] separates LAN messages from file packages.
  static Future<Map<String, Object?>> seal({required String keyB64, required String from, required String to,
      required int counter, required String ts, required Object body, String kind = 'lan'}) async {
    final nonce = randomBytes(12);
    final plain = gzip(utf8.encode(jsonEncode(body)));
    final box = await _aes.encrypt(plain, secretKey: SecretKey(base64Decode(keyB64)), nonce: nonce,
        aad: _aad(from, to, counter, ts, kind));
    return {
      'zdm': 1, 'kind': kind, 'from': from, 'to': to, 'counter': counter, 'ts': ts,
      'nonce': base64Encode(nonce), 'ct': base64Encode(box.cipherText), 'mac': base64Encode(box.mac.bytes),
    };
  }

  static Future<Object?> open(Map<String, Object?> env, String keyB64) async {
    require(env['zdm'] == 1, 'bad_envelope', 'Not a ZDM sync message');
    try {
      final plain = await _aes.decrypt(
          SecretBox(base64Decode(env['ct'] as String),
              nonce: base64Decode(env['nonce'] as String), mac: Mac(base64Decode(env['mac'] as String))),
          secretKey: SecretKey(base64Decode(keyB64)),
          aad: _aad(env['from'] as String, env['to'] as String, env['counter'] as int, env['ts'] as String,
              env['kind'] as String));
      return jsonDecode(utf8.decode(gunzip(plain)));
    } on SecretBoxAuthenticationError {
      throw ValidationError('tampered', 'Sync data failed verification (wrong device key or modified data)');
    }
  }

  static List<int> gzip(List<int> b) => io.gzip.encode(b);
  static List<int> gunzip(List<int> b) => io.gzip.decode(b);
}
