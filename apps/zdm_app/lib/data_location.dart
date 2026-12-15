import 'dart:io';

/// Where ZDM keeps company data on Windows.
///
/// When ZDM runs from a drive other than C: (for example installed on D: or
/// E:), the data and local backups live on that same drive in
/// `X:\ZDM Data`, so a Windows reinstall on C: does not take them away.
/// When it runs from C: the data stays in the user's AppData as before.
class DataLocation {
  /// The folder for [exePath] on Windows, or null to use [appData].
  static String? driveFolder(String exePath) {
    final m = RegExp(r'^([A-Za-z]):[\\/]').firstMatch(exePath);
    if (m == null) return null;
    final drive = m.group(1)!.toUpperCase();
    if (drive == 'C') return null;
    return '$drive:\\ZDM Data';
  }

  /// Picks the data folder, moving nothing: when the drive folder is new and
  /// the old AppData folder has a company, that company is copied over once
  /// (the AppData copy is left in place as a spare).
  static Future<String> resolve({required String appData, String? exePath}) async {
    if (!Platform.isWindows) return appData;
    final target = driveFolder(exePath ?? Platform.resolvedExecutable);
    if (target == null) return appData;
    try {
      final dir = Directory(target);
      await dir.create(recursive: true);
      final probe = File('$target\\.write_test');
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      await copyCompanyIfNew(from: appData, to: target);
      return target;
    } catch (_) {
      return appData; // drive not writable: keep the old place
    }
  }

  /// Copies the company files from [from] to [to] when [to] has no company yet.
  static Future<bool> copyCompanyIfNew({required String from, required String to}) async {
    final sep = Platform.pathSeparator;
    final oldDb = File('$from${sep}zdm_company.db');
    if (File('$to${sep}zdm_company.db').existsSync() || !oldDb.existsSync()) return false;
    for (final e in Directory(from).listSync()) {
      if (e is File) await e.copy('$to$sep${e.uri.pathSegments.last}');
    }
    return true;
  }
}
