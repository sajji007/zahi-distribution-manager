import 'dart:io';

import 'package:zdm_license/signing.dart';

import 'signing_seed.dart';

/// Modules a license can switch on. Same names as the customer app
/// (zdm_core `allModules`); an empty choice means all modules.
const licenseModules = <String>[
  'purchases', 'batches_expiry', 'routes', 'vehicles', 'orders', 'schemes', 'containers', 'deposits',
  'water', 'subscriptions', 'dispensers', 'commissions', 'expenses', 'accounting', 'sync', 'whatsapp',
  'thermal_printing', 'gps', 'barcode', 'tax', 'multi_warehouse', 'credit_limits',
];

const licensePlans = <String>['basic', 'standard', 'professional', 'enterprise'];

/// Everything the License Generator does, without any screen. The private
/// key stays encrypted in [keyFile] on this PC and is only decrypted in
/// memory after the password is typed.
class Generator {
  final File keyFile;
  final IssuedLicenses log;
  final int iterations;
  final DateTime Function() now;
  KeyVault? vault;
  LicenseSigner? _signer;

  /// Zahi Tech signing key put into this build (GitHub secret
  /// ZDM_LICENSE_SIGNING_SEED, base64url of the 32-byte Ed25519 seed). When
  /// set, the Generator needs no key file or password: it can issue licenses
  /// as soon as it opens. Such a build must never be given to a customer.
  final List<int>? builtInSeed;
  String? _builtInPub;

  Generator(this.keyFile, {this.iterations = KeyVault.defaultIterations, DateTime Function()? now, this.builtInSeed})
      : log = IssuedLicenses(File('${keyFile.parent.path}${Platform.pathSeparator}issued_licenses.jsonl')),
        now = now ?? (() => DateTime.now().toUtc());

  static const _seedB64 = String.fromEnvironment('ZDM_LICENSE_SIGNING_SEED');

  factory Generator.standard() {
    final seed = _seedB64.trim().isNotEmpty ? _seedB64.trim() : zahiTechSigningSeed.trim();
    return Generator(File(KeyVault.defaultPath()), builtInSeed: seed.isEmpty ? null : decodeB64(seed));
  }

  bool get builtIn => builtInSeed != null;
  bool get hasKey => builtIn || vault != null || keyFile.existsSync();
  bool get unlocked => _signer != null;
  String? get publicKey => _builtInPub ?? vault?.publicKeyB64;

  Future<void> load() async {
    final seed = builtInSeed;
    if (seed != null) {
      if (seed.length != 32) throw const LicenseError('bad_key', 'The built-in signing key is damaged');
      final s = LicenseSigner(await LicenseSigner.fromSeed(seed));
      _builtInPub = await s.publicKeyB64();
      _signer = s;
      return;
    }
    if (vault == null && keyFile.existsSync()) vault = await KeyVault.load(keyFile);
  }

  /// First run: makes the signing key. Refuses to replace an existing key,
  /// because every license already sold depends on it.
  Future<String> createKey(String password, String again) async {
    if (builtIn) throw const LicenseError('key_exists', 'This Generator already has the Zahi Tech key built in');
    if (keyFile.existsSync()) throw const LicenseError('key_exists', 'A signing key already exists on this PC');
    if (password != again) throw const LicenseError('mismatch', 'The two passwords are not the same');
    final v = await KeyVault.create(password, iterations: iterations);
    await v.save(keyFile);
    vault = v;
    _signer = await v.unlock(password);
    return v.publicKeyB64;
  }

  /// Uses a key file copied from the offline backup.
  Future<void> importKey(String json, String password) async {
    if (builtIn) throw const LicenseError('key_exists', 'This Generator already has the Zahi Tech key built in');
    if (keyFile.existsSync()) throw const LicenseError('key_exists', 'A signing key already exists on this PC');
    final v = KeyVault.parse(json);
    final s = await v.unlock(password);
    await v.save(keyFile);
    vault = v;
    _signer = s;
  }

  Future<void> unlock(String password) async {
    await load();
    final v = vault;
    if (v == null) throw const LicenseError('no_key', 'No signing key on this PC yet');
    _signer = await v.unlock(password);
  }

  /// A built-in key has nothing to lock with, so it stays ready.
  void lock() {
    if (!builtIn) _signer = null;
  }

  Future<({License license, String text})> issue({
    required String customerName,
    required String businessName,
    required String phone,
    required String activationCode,
    required String plan,
    required int maxDevices,
    required int days,
    List<String> modules = const [],
    String notes = '',
  }) async {
    final s = _signer;
    if (s == null) throw const LicenseError('locked', 'Unlock the signing key first');
    final code = activationCode.trim() == '*' ? '*' : ActivationCode.normalize(activationCode);
    if (code != '*' && !ActivationCode.looksValid(code)) {
      throw const LicenseError('bad_code', 'The activation code should look like ABCD-EFGH-JKLM-NPQR');
    }
    if (businessName.trim().isEmpty || customerName.trim().isEmpty) {
      throw const LicenseError('missing', 'Enter the customer and business name');
    }
    if (!licensePlans.contains(plan)) throw const LicenseError('bad_plan', 'Unknown plan');
    if (maxDevices < 0 || maxDevices > 500) throw const LicenseError('bad_devices', 'Phones must be between 0 and 500');
    if (days < 0) throw const LicenseError('bad_days', 'Days cannot be negative');
    final bad = modules.where((m) => !licenseModules.contains(m));
    if (bad.isNotEmpty) throw LicenseError('bad_module', 'Unknown module: ${bad.first}');
    final t = now();
    final l = License(
      id: 'L${t.millisecondsSinceEpoch}',
      customerName: customerName.trim(),
      businessName: businessName.trim(),
      phone: phone.trim(),
      plan: plan,
      machine: code,
      maxDevices: maxDevices,
      modules: [...modules]..sort(),
      issuedAt: t,
      expiresAt: days == 0 ? null : t.add(Duration(days: days)),
      notes: notes.trim(),
    );
    final text = await s.sign(l);
    // Check our own signature with the public key before handing it out.
    await LicenseVerifier(publicKey!).verify(text);
    await log.add(l, text);
    return (license: l, text: text);
  }

  Future<List<Map<String, Object?>>> issued() async => (await log.all()).reversed.toList();
}
