// Command-line License Generator for Zahi Tech (same engine as the
// Windows License Generator app). Usage:
//   dart run bin/zdm_license_tool.dart init-key
//   dart run bin/zdm_license_tool.dart public-key
//   dart run bin/zdm_license_tool.dart issue --code K7QM-2XHD-9PLA-TT4C --customer "Ali" \
//       --business "Ali Traders" --phone 03001234567 --plan standard --devices 3 --days 365
//   dart run bin/zdm_license_tool.dart verify --public-key <key> --text ZDM1....
//   dart run bin/zdm_license_tool.dart list
// Option --key <path> picks another key file (default: AppData).
import 'dart:io';

import 'package:zdm_license/signing.dart';

String? _opt(List<String> a, String name) {
  final i = a.indexOf('--$name');
  return i >= 0 && i + 1 < a.length ? a[i + 1] : null;
}

String _password(String prompt) {
  final env = Platform.environment['ZDM_KEY_PASSWORD'];
  if (env != null && env.isNotEmpty) return env;
  stdout.write(prompt);
  if (stdin.hasTerminal) stdin.echoMode = false;
  final p = stdin.readLineSync() ?? '';
  if (stdin.hasTerminal) {
    stdin.echoMode = true;
    stdout.writeln();
  }
  return p;
}

Future<void> main(List<String> args) async {
  exitCode = await _run(args);
}

Future<int> _run(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('Commands: init-key, public-key, issue, verify, list');
    return 64;
  }
  final keyPath = _opt(args, 'key') ?? KeyVault.defaultPath();
  final keyFile = File(keyPath);
  final log = IssuedLicenses(File('${keyFile.parent.path}${Platform.pathSeparator}issued_licenses.jsonl'));
  try {
    switch (args.first) {
      case 'init-key':
        if (await keyFile.exists()) {
          stderr.writeln('A key already exists at $keyPath. A new key would make every app built with the old key reject new licenses.');
          return 1;
        }
        final p1 = _password('New key password (10+ characters): ');
        final p2 = _password('Repeat password: ');
        if (p1 != p2) {
          stderr.writeln('Passwords do not match');
          return 1;
        }
        final v = await KeyVault.create(p1);
        await v.save(keyFile);
        stdout.writeln('Signing key saved to: $keyPath');
        stdout.writeln('Keep a backup copy of this file and the password offline (USB in a safe place).');
        stdout.writeln('Public key (put this in the app build as ZDM_LICENSE_PUBLIC_KEY):');
        stdout.writeln(v.publicKeyB64);
        return 0;
      case 'public-key':
        stdout.writeln((await KeyVault.load(keyFile)).publicKeyB64);
        return 0;
      case 'issue':
        final code = ActivationCode.normalize(_opt(args, 'code') ?? '');
        if (code != '*' && !ActivationCode.looksValid(code)) {
          stderr.writeln('Activation code looks wrong: $code');
          return 1;
        }
        final days = int.tryParse(_opt(args, 'days') ?? '365');
        final now = DateTime.now().toUtc();
        final lic = License(
          id: 'L${now.millisecondsSinceEpoch}',
          customerName: _opt(args, 'customer') ?? '',
          businessName: _opt(args, 'business') ?? '',
          phone: _opt(args, 'phone') ?? '',
          plan: _opt(args, 'plan') ?? 'standard',
          machine: code,
          maxDevices: int.tryParse(_opt(args, 'devices') ?? '3') ?? 3,
          modules: (_opt(args, 'modules') ?? '').split(',').where((m) => m.trim().isNotEmpty).map((m) => m.trim()).toList(),
          issuedAt: now,
          expiresAt: days == null || days <= 0 ? null : now.add(Duration(days: days)),
          notes: _opt(args, 'notes') ?? '',
        );
        final signer = await (await KeyVault.load(keyFile)).unlock(_password('Key password: '));
        final text = await signer.sign(lic);
        await log.add(lic, text);
        stdout.writeln(text);
        return 0;
      case 'verify':
        final pub = _opt(args, 'public-key') ?? (await KeyVault.load(keyFile)).publicKeyB64;
        final l = await LicenseVerifier(pub).verify(_opt(args, 'text') ?? stdin.readLineSync() ?? '');
        stdout.writeln('Valid. ${l.businessName} (${l.customerName}), plan ${l.plan}, devices ${l.maxDevices}, '
            'machine ${l.machine}, expires ${l.expiresAt?.toIso8601String() ?? 'never'}');
        return 0;
      case 'list':
        stdout.write(await log.csv());
        return 0;
    }
    stderr.writeln('Unknown command ${args.first}');
    return 64;
  } on LicenseError catch (e) {
    stderr.writeln(e.message);
    return 1;
  }
}
