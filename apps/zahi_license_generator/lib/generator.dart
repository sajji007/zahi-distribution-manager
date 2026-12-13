import 'dart:io';

import 'package:zdm_license/signing.dart';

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

  Generator(this.keyFile, {this.iterations = KeyVault.defaultIterations, DateTime Function()? now})
      : log = IssuedLicenses(File('${keyFile.parent.path}${Platform.pathSeparator}issued_licenses.jsonl')),
        now = now ?? (() => DateTime.now().toUtc());

  factory Generator.standard() => Generator(File(KeyVault.defaultPath()));

  bool get hasKey => vault != null || keyFile.existsSync();
  bool get unlocked => _signer != null;
  String? get publicKey => vault?.publicKeyB64;

  Future<void> load() async {
    if (vault == null && keyFile.existsSync()) vault = await KeyVault.load(keyFile);
  }

  /// First run: makes the signing key. Refuses to replace an existing key,
  /// because every license already sold depends on it.
  Future<String> createKey(String password, String again) async {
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

  void lock() => _signer = null;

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
