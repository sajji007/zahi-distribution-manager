import 'license.dart';

/// Where the guard keeps its few values. In the app this is the company
/// database's settings table plus the audit log, which is written on every
/// business action and so shows the latest real time the app was used.
abstract class LicenseStore {
  String? get(String key);
  void set(String key, String value);

  /// Time of the first and last recorded business activity, if any.
  DateTime? earliestActivity();
  DateTime? latestActivity();
}

enum LicenseStatus {
  /// Free trial running.
  trial,

  /// Valid license.
  active,

  /// Trial over and no license: read-only.
  trialEnded,

  /// License past its expiry: read-only.
  expired,

  /// The PC clock is earlier than time already recorded: read-only until fixed.
  clockTampered,

  /// The license was issued for another PC: read-only.
  wrongMachine,

  /// Stored license text failed verification: read-only.
  invalid,
}

class LicenseState {
  final LicenseStatus status;
  final License? license;

  /// Whole days left on the trial or license; null for lifetime.
  final int? daysLeft;
  final DateTime? endsAt;
  final String activationCode;

  const LicenseState(this.status, {this.license, this.daysLeft, this.endsAt, required this.activationCode});

  bool get readOnly => status != LicenseStatus.trial && status != LicenseStatus.active;

  /// Show a renewal reminder in the last week.
  bool get expiringSoon => !readOnly && daysLeft != null && daysLeft! <= 7;

  String get message => switch (status) {
        LicenseStatus.trial => 'Free trial: $daysLeft days left',
        LicenseStatus.active => daysLeft == null ? 'Licensed (lifetime)' : 'Licensed: $daysLeft days left',
        LicenseStatus.trialEnded => 'Free trial has ended. Your data is safe and can be viewed and exported. Activate a license to continue working.',
        LicenseStatus.expired => 'License has expired. Your data is safe and can be viewed and exported. Renew the license to continue working.',
        LicenseStatus.clockTampered => 'The computer date and time look wrong (earlier than your last use). Please correct the date and time.',
        LicenseStatus.wrongMachine => 'This license belongs to another computer. Ask Zahi Tech for a license for this computer.',
        LicenseStatus.invalid => 'The saved license is not valid. Please activate again.',
      };
}

/// Decides whether the app may write, offline, from the signed license,
/// the trial start and the latest time the app was used.
class LicenseGuard {
  static const trialDays = 14;

  /// A clock may drift or be corrected slightly; only a bigger step back
  /// counts as tampering.
  static const clockTolerance = Duration(hours: 2);

  /// Field devices allowed during the trial.
  static const trialDeviceLimit = 1;

  final LicenseStore store;
  final LicenseVerifier verifier;
  final String deviceId;
  final DateTime Function() nowUtc;
  LicenseState? _state;

  LicenseGuard({required this.store, required this.verifier, required this.deviceId, DateTime Function()? now})
      : nowUtc = now ?? (() => DateTime.now().toUtc());

  String get activationCode => ActivationCode.forDevice(deviceId);

  LicenseState get state => _state ?? LicenseState(LicenseStatus.trial, daysLeft: trialDays, activationCode: activationCode);

  /// Null when writing is allowed, otherwise the reason shown to the user.
  String? writeBlockReason() => state.readOnly ? state.message : null;

  int deviceLimit() => state.status == LicenseStatus.active ? state.license!.maxDevices : trialDeviceLimit;

  /// Null means every module is allowed.
  Set<String>? licensedModules() {
    final l = state.license;
    if (state.status != LicenseStatus.active || l == null || l.modules.isEmpty) return null;
    return l.modules.toSet();
  }

  DateTime? _parse(String? s) => s == null ? null : DateTime.tryParse(s)?.toUtc();
  DateTime? _max(DateTime? a, DateTime? b) => a == null ? b : (b == null || a.isAfter(b) ? a : b);
  DateTime? _min(DateTime? a, DateTime? b) => a == null ? b : (b == null || a.isBefore(b) ? a : b);

  Future<LicenseState> refresh() async {
    final now = nowUtc().toUtc();
    final latest = _max(_parse(store.get('lic_last_seen')), store.latestActivity()?.toUtc());
    if (latest != null && now.isBefore(latest.subtract(clockTolerance))) {
      return _state = LicenseState(LicenseStatus.clockTampered, activationCode: activationCode);
    }
    if (latest == null || now.isAfter(latest)) store.set('lic_last_seen', now.toIso8601String());
    // Never let a clock set back a little extend a trial or license.
    final eff = _max(now, latest)!;

    // A paired phone works under its office's license, which the office
    // sends with every sync. It is bound to the office PC, not the phone.
    final ownText = store.get('license_text');
    final officeText = store.get('office_license_text');
    final fromOffice = (ownText == null || ownText.isEmpty) && officeText != null && officeText.isNotEmpty;
    final text = fromOffice ? officeText : ownText;
    if (text != null && text.isNotEmpty) {
      License lic;
      try {
        lic = await verifier.verify(text);
      } on LicenseError {
        return _state = LicenseState(LicenseStatus.invalid, activationCode: activationCode);
      }
      if (!fromOffice && lic.machine != '*' && ActivationCode.normalize(lic.machine) != activationCode) {
        return _state = LicenseState(LicenseStatus.wrongMachine, license: lic, activationCode: activationCode);
      }
      final exp = lic.expiresAt;
      if (exp != null && !eff.isBefore(exp)) {
        return _state = LicenseState(LicenseStatus.expired, license: lic, endsAt: exp, daysLeft: 0, activationCode: activationCode);
      }
      return _state = LicenseState(LicenseStatus.active,
          license: lic, endsAt: exp, daysLeft: exp == null ? null : _daysLeft(eff, exp), activationCode: activationCode);
    }

    // Trial: starts at first use. If the stored start is removed, the
    // earliest business activity still shows when the app was first used.
    final start = _min(_min(_parse(store.get('lic_trial_start')), store.earliestActivity()?.toUtc()), now)!;
    if (store.get('lic_trial_start') != start.toIso8601String()) store.set('lic_trial_start', start.toIso8601String());
    final end = start.add(const Duration(days: trialDays));
    if (!eff.isBefore(end)) {
      return _state = LicenseState(LicenseStatus.trialEnded, endsAt: end, daysLeft: 0, activationCode: activationCode);
    }
    return _state = LicenseState(LicenseStatus.trial, endsAt: end, daysLeft: _daysLeft(eff, end), activationCode: activationCode);
  }

  int _daysLeft(DateTime now, DateTime end) {
    final ms = end.difference(now).inMilliseconds;
    return (ms + Duration.millisecondsPerDay - 1) ~/ Duration.millisecondsPerDay;
  }

  /// Checks and saves a license pasted by the user. Throws [LicenseError]
  /// with a plain reason when it cannot be used on this PC.
  Future<License> activate(String text) async {
    final lic = await verifier.verify(text);
    if (lic.machine != '*' && ActivationCode.normalize(lic.machine) != activationCode) {
      throw LicenseError('wrong_machine', 'This license is for activation code ${lic.machine}, but this computer is $activationCode');
    }
    final now = nowUtc().toUtc();
    if (lic.expiresAt != null && !now.isBefore(lic.expiresAt!)) {
      throw const LicenseError('expired', 'This license has already expired');
    }
    store.set('license_text', text.trim().replaceAll(RegExp(r'\s+'), ''));
    store.set('license_activated_at', now.toIso8601String());
    await refresh();
    return lic;
  }
}
