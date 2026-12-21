import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;
import 'license_key.dart';
import 'ui/zui.dart';

/// Public key of the Zahi Tech license signer, set at build time with
/// --dart-define=ZDM_LICENSE_PUBLIC_KEY=... . Without it the build can only
/// run the free trial. The private key is never part of the app.
const _publicKeyOverride = String.fromEnvironment('ZDM_LICENSE_PUBLIC_KEY');
const licensePublicKey = _publicKeyOverride == '' ? zahiTechLicensePublicKey : _publicKeyOverride;

/// Everything the screens share: the business core, who is logged in,
/// language, theme and license state.
class AppState extends ChangeNotifier {
  ZdmCore core;
  final String dataDir;
  String dbPath;
  DeviceSync? _device;
  OfficeSync? _office;
  SyncServer? server;
  int? serverPort;
  Actor? actor;
  DateTime _lastActivity = DateTime.now();
  Timer? _timer;
  Timer? _cloudTimer;
  Timer? _lanTimer;
  bool _lanBusy = false;
  int _lanTicks = 0;
  /// Last Wi-Fi sync result on a phone: null = not tried yet.
  bool? lanOnline;
  DateTime? lanLastOk;
  OfficeCloud? _cloud;
  DeviceCloud? _deviceCloud;
  bool _cloudBusy = false;
  int _cloudTicks = 0;

  AppState(this.core, {required this.dataDir, required this.dbPath}) {
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    _cloudTimer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(cloudTick()));
    _lanTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(lanTick()));
  }

  /// Live Wi-Fi/LAN sync for a paired phone. Every 10 seconds it sends any
  /// new work; with nothing to send it still fetches office changes every
  /// 30 seconds. With no Wi-Fi the call fails quietly and the phone keeps
  /// working offline; the next tick on Wi-Fi catches up.
  /// Phone: the "Sync now" button. Sends this phone's work and brings the
  /// office changes at once (and the office copy on an owner/admin phone).
  /// Returns a short line for the person.
  Future<String> syncNow() async {
    final host = db.setting('sync_office_host') ?? '';
    if (host.isEmpty) {
      if (deviceCloud.ready) {
        await deviceCloud.syncNow();
        changed();
        return 'Synced over the internet';
      }
      throw ValidationError('no_office', 'Office address unknown: pair this phone again on the office Wi-Fi.');
    }
    final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
    final msg = await device.buildMessage();
    final reply = await SyncClient(host, port, timeout: const Duration(seconds: 15)).post('/zdm/sync', msg);
    await device.handleReply(reply);
    lanOnline = true;
    lanLastOk = DateTime.now();
    var office = false;
    try {
      office = await refreshOfficeView(force: true);
    } catch (_) {}
    changed();
    return office ? 'Synced. Office data is fresh too.' : 'Synced with the office';
  }

  Future<void> lanTick({bool force = false}) async {
    if (_lanBusy || dbPath == ':memory:' && !force || !isFieldDevice) return;
    final host = db.setting('sync_office_host');
    if (host == null || host.isEmpty || db.setting('lan_auto_sync') == 'off') return;
    _lanTicks++;
    final hasWork = db.intOf("SELECT COUNT(*) FROM outbox WHERE status IN ('pending','sent')") > 0;
    // 1.4.12: every 5 seconds (his ask); with nothing to send, every 10 seconds.
    if (!force && !hasWork && _lanTicks % 2 != 0) return;
    _lanBusy = true;
    try {
      final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
      final msg = await device.buildMessage();
      final reply = await SyncClient(host, port, timeout: const Duration(seconds: 8)).post('/zdm/sync', msg);
      await device.handleReply(reply);
      unawaited(refreshOfficeView().catchError((_) => false));
      lanOnline = true;
      lanLastOk = DateTime.now();
      notifyListeners();
    } catch (_) {
      if (lanOnline != false) {
        lanOnline = false;
        notifyListeners();
      }
    } finally {
      _lanBusy = false;
    }
  }

  /// 1.4.11: bills, customers and purchases from 001 (INV-001, CUS-001,
  /// P-001). Once per business file on the office PC, after a backup.
  Future<void> renumberOnce() async {
    if (isFieldDevice || dbPath == ':memory:' || db.setting('numbering_1411') != null) return;
    final any = db.intOf("SELECT (SELECT COUNT(*) FROM invoices) + (SELECT COUNT(*) FROM customers) + (SELECT COUNT(*) FROM purchases)") > 0;
    try {
      if (any) await core.backups.create(Actor.system(), await backupDir(), kind: 'auto');
      core.setup.renumberDocsOnce();
    } catch (_) {
      // No backup, no renumbering: it is tried again at the next start.
    }
  }

  /// The office PC turns Wi-Fi sync back on by itself if it was on before.
  Future<void> resumeOfficeServer() async {
    if (isFieldDevice || dbPath == ':memory:' || db.setting('office_sync_on') != '1' || server != null) return;
    try {
      await startServer();
    } catch (_) {
      // Port busy (another copy open): the Sync screen shows it is off.
    }
  }

  static Future<AppState> open(String dataDir, {Clock? clock}) async {
    await Directory(dataDir).create(recursive: true);
    final path = '$dataDir${Platform.pathSeparator}${Businesses(dataDir).currentFile}';
    final core = ZdmCore.open(ZdmDatabase.open(path), clock: clock, licensePublicKey: licensePublicKey);
    final s = AppState(core, dataDir: dataDir, dbPath: path);
    Z.apply(core.db.setting('ui_palette'));
    await s.renumberOnce();
    await s.refreshLicense();
    unawaited(s.resumeOfficeServer());
    return s;
  }

  /// For tests: an in-memory company.
  static Future<AppState> memory({Clock? clock, String? publicKey}) async {
    final core = ZdmCore.open(ZdmDatabase.memory(), clock: clock, licensePublicKey: publicKey ?? licensePublicKey);
    final s = AppState(core, dataDir: Directory.systemTemp.path, dbPath: ':memory:');
    await s.refreshLicense();
    return s;
  }

  ZdmDatabase get db => core.db;
  DeviceSync get device => _device ??= DeviceSync(core);
  OfficeSync get office => _office ??= OfficeSync(core);
  OfficeCloud get cloud => _cloud ??= OfficeCloud(core, office);
  DeviceCloud get deviceCloud => _deviceCloud ??= DeviceCloud(core, device);

  /// ZDM Cloud in the background. The office PC answers phones and online
  /// orders every half minute and keeps a daily backup in the cloud; a
  /// phone with internet sync sends its work every five minutes.
  Future<void> cloudTick({bool force = false}) async {
    if (_cloudBusy || dbPath == ':memory:' && !force) return;
    _cloudBusy = true;
    _cloudTicks++;
    try {
      if (!isFieldDevice) {
        if (!core.setup.isSetUp || !cloud.linked || !cloud.autoSync && !force) return;
        final r = await cloud.poll();
        if ((r['handled'] as int? ?? 0) > 0 || (r['web_orders'] as int? ?? 0) > 0) notifyListeners();
        if (db.setting('cloud_backup_auto') != 'off' && cloud.backupDue) {
          final tmp = await Directory.systemTemp.createTemp('zdm-cloud');
          try {
            await cloud.backupNow(Actor.system(), tempDir: tmp.path);
          } finally {
            await tmp.delete(recursive: true);
          }
        }
      } else if (deviceCloud.ready && db.setting('cloud_phone_auto') != 'off' && (force || _cloudTicks % 10 == 0)) {
        final r = await deviceCloud.syncNow();
        if (r['waiting'] != true) notifyListeners();
      }
    } catch (_) {
      // Shown on the ZDM Cloud / Sync screens from the saved last error.
    } finally {
      _cloudBusy = false;
    }
  }

  /// Text size: the user's choice times a small automatic fit for very
  /// small phones and very large screens.
  double get textScale => double.tryParse(db.setting('ui_text_scale') ?? '') ?? 1.0;
  void setTextScale(double v) {
    db.setSetting('ui_text_scale', '$v');
    notifyListeners();
  }

  /// A phone paired with an office works through the sync outbox.
  bool get isFieldDevice => device.paired;
  bool get isSetUp => core.setup.isSetUp || isFieldDevice;

  String get lang => db.setting('ui_lang') ?? db.setting('language') ?? 'en';
  bool get rtl => lang == 'ur';
  ThemeMode get themeMode => switch (db.setting('ui_theme')) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };

  void setLang(String l) {
    db.setSetting('ui_lang', l);
    notifyListeners();
  }

  /// Colour set (Royal Indigo by default); see Z.palettes.
  String get palette => db.setting('ui_palette') ?? 'indigo';
  void setPalette(String name) {
    db.setSetting('ui_palette', name);
    Z.apply(name);
    notifyListeners();
  }

  void setTheme(ThemeMode m) {
    db.setSetting('ui_theme', m.name);
    notifyListeners();
  }

  /// The office copy on the owner phone works under the phone's own license
  /// (the office PC's license, sent at every sync), not a fresh trial.
  AppState? licenseFrom;
  LicenseState get license => licenseFrom?.license ?? core.license.state;

  Future<void> refreshLicense() async {
    await core.refreshLicense();
    notifyListeners();
  }

  bool can(String perm) => actor?.can(perm) ?? false;
  bool moduleOn(String m) => isFieldDevice || core.setup.moduleOn(m);
  bool featureOn(String key) => core.setup.featureOn(key);

  /// Switch a feature (owner/admin). A phone sends it to the office.
  void setFeature(String key, bool on) {
    if (isFieldDevice) {
      device.setFeature(actor!, key, on);
    } else {
      core.setup.setFeature(actor!, key, on);
    }
    notifyListeners();
  }

  Actor login(String username, String secret, {bool pin = false}) {
    final a = core.users.login(username, secret, pin: pin, deviceId: isFieldDevice ? device.deviceId : core.ctx.deviceId);
    // Staff login hours (Settings > Limits and safety); owner/admin always.
    final hours = db.setting('login_hours') ?? db.setting('office_login_hours');
    if (hours != null && !a.can(Perm.setup) && !inLoginHours(hours, DateTime.now())) {
      throw ZdmException('login_hours', 'Staff can log in only between ${hours.replaceAll('-', ' and ')}');
    }
    actor = a;
    _lastActivity = DateTime.now();
    if (!pin) {
      try {
        shareOwnerLogin();
      } catch (_) {}
    }
    unawaited(refreshLicense());
    unawaited(autoBackupIfDue());
    notifyListeners();
    return actor!;
  }

  void logout() {
    if (onLogout != null) return onLogout!();
    actor = null;
    notifyListeners();
  }

  // ---------------- office copy on the owner's phone ----------------

  /// True for the view-only copy of the office data (owner phone).
  bool viewOnly = false;

  /// True for the office copy on the owner phone (view only or editable).
  bool officeView = false;

  /// Set on the office copy: "logout" there just closes the copy.
  VoidCallback? onLogout;

  String get officeViewPath => '$dataDir${Platform.pathSeparator}office_view.zdb';
  DateTime? _officeViewTried;

  /// Owner/admin phone: brings a fresh copy of the office data over Wi-Fi
  /// (at most every 30 seconds unless [force]). Staff phones never get it.
  Future<bool> refreshOfficeView({bool force = false}) async {
    if (!isFieldDevice || !can(Perm.totalsView) || dbPath == ':memory:') return false;
    final host = db.setting('sync_office_host');
    if (host == null || host.isEmpty) return false;
    final now = DateTime.now();
    if (!force && _officeViewTried != null && now.difference(_officeViewTried!).inSeconds < 30) return false;
    _officeViewTried = now;
    final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
    final bytes = await device.fetchMirror(SyncClient(host, port, timeout: const Duration(seconds: 60)));
    final tmp = File('$officeViewPath.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(officeViewPath);
    notifyListeners();
    return true;
  }

  bool get hasOfficeView => dbPath != ':memory:' && File(officeViewPath).existsSync();

  /// Owner/admin phone (1.4.8): work done on the office copy goes to the
  /// office PC at once over Wi-Fi. [officeBase] marks the office data the
  /// copy matches; the PC refuses a change made on an older copy.
  String? officeBase;
  final officeStatus = ValueNotifier<String?>(null);
  bool officeBroken = false;
  bool officeChanged = false;
  Future<void> _officeChain = Future.value();

  bool get officeCanEdit =>
      isFieldDevice && can(Perm.setup) && db.setting('office_view_edit') == '1' && (db.setting('office_view_base') ?? '').isNotEmpty;

  /// Opens the office copy as its own app state, signed in as this phone's
  /// owner/admin. With [officeCanEdit] every change is sent to the office
  /// PC as it is made; otherwise it is view only.
  Future<AppState> openOfficeView({String? path}) async {
    final src = path ?? officeViewPath;
    final dir = await Directory.systemTemp.createTemp('zdm_view');
    final copy = '${dir.path}${Platform.pathSeparator}office.zdb';
    await File(src).copy(copy);
    final c = ZdmCore.open(ZdmDatabase.open(copy), licensePublicKey: licensePublicKey);
    final edit = officeCanEdit;
    final s = AppState(c, dataDir: dir.path, dbPath: copy)
      ..viewOnly = !edit
      ..officeView = true
      ..licenseFrom = this
      ..actor = c.users.actorFor(actor!.userId);
    if (!edit) {
      c.ctx.writeBlockReason = () => 'View only: this is a copy of the office data. Make changes on the office PC.';
      return s;
    }
    s.officeBase = db.setting('office_view_base');
    c.db
      ..journaling = true
      ..onJournal = (batch) {
        final send = officeSendable(batch);
        if (send.isEmpty) return;
        s._officeChain = s._officeChain.then((_) => _sendOffice(s, send));
      };
    return s;
  }

  Future<void> _sendOffice(AppState view, List<List<Object?>> statements) async {
    if (view.officeBroken) return;
    view.officeChanged = true;
    view.officeStatus.value = 'sending';
    String? problem;
    try {
      final host = db.setting('sync_office_host') ?? '';
      final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
      final r = await device.sendOfficeChanges(SyncClient(host, port, timeout: const Duration(seconds: 20)), view.officeBase!, statements);
      if (r['status'] == 'ok') {
        view.officeBase = r['base'] as String;
        view.officeStatus.value = 'saved';
        return;
      }
      problem = r['status'] == 'stale'
          ? 'Someone changed the office data on the PC just now, so this was not saved. Bring fresh office data and do it again.'
          : '${r['message'] ?? 'The office PC did not save this.'} Bring fresh office data and do it again.';
    } catch (_) {
      problem = 'Could not reach the office PC (same Wi-Fi?). This may not be saved. Bring fresh office data and check.';
    }
    view.officeBroken = true;
    view.core.ctx.writeBlockReason = () => problem!;
    view.officeStatus.value = problem;
  }

  /// After the office copy closes: a copy that was changed is out of date,
  /// so it is not used for changes again until fresh data comes.
  void officeViewClosed(AppState view) {
    if (view.officeChanged || view.officeBroken) {
      db.setSetting('office_view_base', '');
      unawaited(refreshOfficeView(force: true).catchError((_) => false));
    }
  }

  /// Screens call this on any tap so the app locks itself only when idle.
  void touch() => _lastActivity = DateTime.now();

  int get autoLockMinutes => int.tryParse(db.setting('auto_lock_minutes') ?? '') ?? 15;

  void _tick() {
    if (actor != null && autoLockMinutes > 0 && DateTime.now().difference(_lastActivity).inMinutes >= autoLockMinutes) {
      logout();
    }
    // License is re-checked every hour (trial end, expiry, clock changes).
    if (DateTime.now().minute == 0) unawaited(refreshLicense());
    // An office PC is often left open for days: check the daily backup
    // every hour too, not only at login.
    if (DateTime.now().minute == 30) unawaited(autoBackupIfDue());
  }

  Future<int> startServer() async {
    server ??= SyncServer(office, onSynced: notifyListeners);
    serverPort = await server!.start();
    if (!isFieldDevice) db.setSetting('office_sync_on', '1');
    notifyListeners();
    return serverPort!;
  }

  /// [remember] false when stopping only for a restore or reopen.
  Future<void> stopServer({bool remember = true}) async {
    if (remember && !isFieldDevice) db.setSetting('office_sync_on', '0');
    await server?.stop();
    serverPort = null;
    notifyListeners();
  }

  /// The businesses on this PC. Each one is its own company file with its
  /// own customers, products, stock, accounts and users.
  Businesses get businesses => Businesses(dataDir);

  bool get _ownerLogin => actor != null && (actor!.roleName == DefaultRoles.owner || actor!.roleName == DefaultRoles.admin);

  /// Same login in more than one business on this PC (1.4.11).
  /// Owner and Administrator: their username, password and PIN go to every
  /// business. Anyone else (e.g. a salesman) only to the businesses the
  /// owner ticked for that user (Users > edit > "Also works in", off by
  /// default). Routes, recovery and cash stay separate in each business.
  void shareOwnerLogin() {
    if (isFieldDevice || dbPath == ':memory:' || actor == null) return;
    final b = businesses;
    if (b.list.length < 2) return;
    final targets = _ownerLogin ? [for (final x in b.list) x['id'] as String] : sharedBusinessesOf(actor!.userId).toList();
    for (final id in targets) {
      if (id == b.current) continue;
      try {
        _copyUserTo(actor!.userId, id);
      } catch (_) {
        // A business file that cannot be opened now is skipped; next login tries again.
      }
    }
  }

  Map<String, List<String>> _sharedMap(ZdmDatabase d) {
    try {
      return (jsonDecode(d.setting('shared_users') ?? '{}') as Map).map((k, v) => MapEntry(k as String, (v as List).cast<String>()));
    } catch (_) {
      return {};
    }
  }

  /// Other businesses where this user also works (owner's tick).
  Set<String> sharedBusinessesOf(String userId) => {...?_sharedMap(db)[userId]};

  /// Owner/Admin ticks or unticks "Also works in [businessId]" for a user.
  void setUserInBusiness(String userId, String businessId, bool on) {
    if (!_ownerLogin) throw ValidationError('not_allowed', 'Only the Owner or Administrator can do this');
    final b = businesses;
    final m = _sharedMap(db);
    final list = {...?m[userId]};
    on ? list.add(businessId) : list.remove(businessId);
    m[userId] = list.toList();
    db.setSetting('shared_users', jsonEncode(m));
    if (on) {
      _copyUserTo(userId, businessId);
    } else {
      final other = ZdmDatabase.open('$dataDir${Platform.pathSeparator}${b.fileOf(businessId)}');
      try {
        other.exec('UPDATE users SET active = 0, rev = rev + 1 WHERE id = ?', [userId]);
        final om = _sharedMap(other);
        om[userId] = [...?om[userId]]..remove(b.current);
        other.setSetting('shared_users', jsonEncode(om));
      } finally {
        other.raw.dispose();
      }
    }
  }

  /// Copies one login (and its staff record) into another business file.
  void _copyUserTo(String userId, String businessId) {
    final b = businesses;
    final path = '$dataDir${Platform.pathSeparator}${b.fileOf(businessId)}';
    if (path == dbPath || !File(path).existsSync()) return;
    final u = db.one('SELECT u.*, r.name role_name FROM users u JOIN roles r ON r.id = u.role_id WHERE u.id = ?', [userId]);
    if (u == null) return;
    final staff = u['staff_id'] == null ? null : db.one('SELECT * FROM staff WHERE id = ?', [u['staff_id']]);
    final other = ZdmDatabase.open(path);
    try {
      final role = other.one('SELECT id FROM roles WHERE name = ?', [u['role_name']]);
      if (role == null) return; // that business is not set up yet
      final byName = other.one('SELECT id FROM users WHERE username = ?', [u['username']]);
      final owner = u['role_name'] == DefaultRoles.owner || u['role_name'] == DefaultRoles.admin;
      if (byName != null && byName['id'] != userId && !owner) {
        throw ValidationError('username_taken', 'Username ${u['username']} is already used by someone else in ${b.nameOf(b.list.firstWhere((x) => x['id'] == businessId))}');
      }
      if (staff != null && other.one('SELECT id FROM staff WHERE id = ?', [staff['id']]) == null) {
        other.insert('staff', {...staff});
      }
      final id = byName?['id'] ?? userId;
      if (other.one('SELECT id FROM users WHERE id = ?', [id]) != null) {
        other.exec('UPDATE users SET password_hash = ?, pin_hash = ?, display_name = ?, role_id = ?, active = 1, rev = rev + 1 WHERE id = ?',
            [u['password_hash'], u['pin_hash'], u['display_name'], role['id'], id]);
      } else {
        other.insert('users', {
          'id': userId, 'username': u['username'], 'display_name': u['display_name'], 'role_id': role['id'],
          'staff_id': staff?['id'], 'password_hash': u['password_hash'], 'pin_hash': u['pin_hash'],
          'extra_permissions': u['extra_permissions'], 'denied_permissions': u['denied_permissions'], 'created_at': u['created_at'],
        });
      }
      if (!owner) {
        // The other business knows the tick too, so a login there sends changes back.
        final om = _sharedMap(other);
        om[userId] = {...?om[userId], b.current}.toList();
        other.setSetting('shared_users', jsonEncode(om));
      }
    } finally {
      other.raw.dispose();
    }
  }

  /// Opens another business; its login always follows (Sajjad, 21 Dec:
  /// no switch without logging in). The Owner/Administrator uses the same
  /// username and password there.
  Future<void> switchBusiness(String id) async {
    shareOwnerLogin();
    await _openBusiness(id);
  }

  Future<void> _openBusiness(String id) async {
    final b = businesses;
    final file = b.fileOf(id);
    final name = db.setting('business_name');
    if (name != null && name.isNotEmpty) b.rename(b.current, name);
    b.setCurrent(id);
    dbPath = '$dataDir${Platform.pathSeparator}$file';
    await reopen();
    unawaited(resumeOfficeServer());
    notifyListeners();
  }

  /// Adds a new, empty business and opens it (the setup wizard follows).
  /// It is licensed by this PC's license, like the first business.
  Future<void> addBusiness(String name) async {
    final b = businesses;
    final id = b.add(name);
    final path = '$dataDir${Platform.pathSeparator}${b.fileOf(id)}';
    final fresh = ZdmDatabase.open(path);
    // Same PC: same activation code and the same license.
    for (final k in ['device_id', 'license_text']) {
      final v = db.setting(k);
      if (v != null) fresh.setSetting(k, v);
    }
    fresh.raw.dispose();
    await switchBusiness(id);
  }

  /// One license covers every business on this PC: copies this business's
  /// license to the other business files.
  void shareLicense() {
    final lic = db.setting('license_text');
    if (lic == null || lic.isEmpty || dbPath == ':memory:') return;
    final b = businesses;
    for (final x in b.list) {
      final path = '$dataDir${Platform.pathSeparator}${b.fileOf(x['id'] as String)}';
      if (path == dbPath || !File(path).existsSync()) continue;
      final other = ZdmDatabase.open(path);
      try {
        other.setSetting('license_text', lic);
        final dev = db.setting('device_id');
        if (dev != null && other.setting('device_id') == null) other.setSetting('device_id', dev);
      } finally {
        other.raw.dispose();
      }
    }
  }

  /// After a restore the database file was replaced; open it again.
  Future<void> reopen() async {
    await stopServer(remember: false);
    server = null;
    _device = null;
    _office = null;
    _cloud = null;
    _deviceCloud = null;
    core.db.raw.dispose();
    core = ZdmCore.open(ZdmDatabase.open(dbPath), licensePublicKey: licensePublicKey);
    actor = null;
    Z.apply(core.db.setting('ui_palette'));
    await renumberOnce();
    await refreshLicense();
  }

  void changed() => notifyListeners();

  /// Where backups go: on Windows the E: drive if there is one (then D:,
  /// then Documents); on a phone, the app's own folder (shared from there to
  /// the customer's own Google Drive or Files).
  Future<String> backupDir() async {
    final custom = db.setting('backup_dir');
    if (custom != null && custom.isNotEmpty) return custom;
    // Data kept on the install drive (e.g. D:\ZDM Data): backups go next to it.
    if (Platform.isWindows && RegExp(r'^[A-Za-z]:\\ZDM Data$').hasMatch(dataDir)) return '$dataDir\\Backups';
    final docs = Platform.isWindows
        ? (Platform.environment['USERPROFILE'] == null ? dataDir : '${Platform.environment['USERPROFILE']}\\Documents')
        : dataDir;
    return BackupService.preferredDir(windows: Platform.isWindows, dirExists: (p) => Directory(p).existsSync(), documents: docs);
  }

  /// Daily automatic backup, encrypted with the recovery code. Runs after
  /// login when the last good backup is more than a day old.
  Future<BackupResult?> autoBackupIfDue() async {
    if (actor == null || isFieldDevice || dbPath == ':memory:' || db.setting('backup_auto') == 'off') return null;
    if (!core.setup.isSetUp || !core.backups.autoDue()) return null;
    try {
      final dir = await backupDir();
      final r = await core.backups.create(actor!, dir, kind: 'auto');
      await BackupService.prune(dir, keep: int.tryParse(db.setting('backup_keep') ?? '') ?? 30);
      await copyBackupOut(r.path);
      return r;
    } catch (_) {
      return null; // recorded in backup history by the core; shown on the Backup screen
    }
  }

  /// Copies a backup file to the extra folder chosen on the Backup screen
  /// (for example the Google Drive folder on this PC, which Google Drive
  /// then puts online). Keeps the newest 30 there. Errors are ignored.
  Future<void> copyBackupOut(String path) async {
    final out = db.setting('backup_copy_dir');
    if (out == null || out.isEmpty || isFieldDevice) return;
    try {
      final d = Directory(out);
      await d.create(recursive: true);
      await File(path).copy('${d.path}${Platform.pathSeparator}${path.split(Platform.pathSeparator).last}');
      await BackupService.prune(d.path, keep: 30);
      db.setSetting('backup_copy_last', core.ctx.now());
    } catch (_) {
      db.setSetting('backup_copy_error', core.ctx.now());
    }
  }

  /// Google Drive folder on this PC, if Google Drive for desktop is there.
  static String? googleDriveFolder() {
    if (!Platform.isWindows) return null;
    for (final p in ['G:\\My Drive', '${Platform.environment['USERPROFILE'] ?? ''}\\Google Drive', '${Platform.environment['USERPROFILE'] ?? ''}\\My Drive']) {
      if (Directory(p).existsSync()) return '$p\\ZDM Backups';
    }
    return null;
  }

  /// Fresh start for the open business: a backup is saved first, then only
  /// customers (and staff, users, routes, settings) stay.
  Future<String> freshStart() async {
    final dir = await backupDir();
    final b = await core.backups.create(actor!, dir, kind: 'manual');
    core.setup.freshStartKeepCustomers(actor!);
    notifyListeners();
    return b.path;
  }

  /// Replaces the company data with a backup. A safety copy of the current
  /// data is made first, so a wrong restore can be undone.
  Future<String?> restoreFrom(String backupPath, String secret) async {
    await stopServer(remember: false);
    server = null;
    _device = null;
    _office = null;
    _cloud = null;
    _deviceCloud = null;
    core.db.raw.dispose();
    String? safety;
    Object? error;
    try {
      safety = await BackupService.restore(backupPath: backupPath, secret: secret, dbPath: dbPath,
          safetyDir: '$dataDir${Platform.pathSeparator}restore-safety');
    } catch (e) {
      error = e;
    }
    core = ZdmCore.open(ZdmDatabase.open(dbPath), licensePublicKey: licensePublicKey);
    actor = null;
    await refreshLicense();
    if (error != null) throw error;
    return safety;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cloudTimer?.cancel();
    _lanTimer?.cancel();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}


/// List of businesses kept next to the company files (businesses.json).
/// Business 1 is the original zdm_company.db.
class Businesses {
  final String dir;
  Businesses(this.dir);
  File get _file => File('$dir${Platform.pathSeparator}businesses.json');

  Map<String, Object?> _read() {
    try {
      if (_file.existsSync()) return (jsonDecode(_file.readAsStringSync()) as Map).cast<String, Object?>();
    } catch (_) {}
    return {'current': 'b1', 'list': [{'id': 'b1', 'name': '', 'file': 'zdm_company.db'}]};
  }

  void _write(Map<String, Object?> m) => _file.writeAsStringSync(jsonEncode(m));

  List<Map<String, Object?>> get list => [for (final e in (_read()['list'] as List)) (e as Map).cast<String, Object?>()];
  String get current => _read()['current'] as String? ?? 'b1';
  String nameOf(Map<String, Object?> e) =>
      (e['name'] as String? ?? '').isNotEmpty ? e['name'] as String : 'Business ${list.indexWhere((x) => x['id'] == e['id']) + 1}';
  String fileOf(String id) => list.firstWhere((e) => e['id'] == id, orElse: () => list.first)['file'] as String;
  String get currentFile => fileOf(current);

  void setCurrent(String id) => _write({..._read(), 'current': id});

  void rename(String id, String name) {
    final m = _read();
    _write({...m, 'list': [for (final e in list) e['id'] == id ? {...e, 'name': name} : e]});
  }

  String add(String name) {
    final m = _read();
    final n = list.length + 1;
    var id = 'b$n';
    while (list.any((e) => e['id'] == id)) {
      id = '${id}x';
    }
    _write({...m, 'list': [...list, {'id': id, 'name': name, 'file': 'zdm_company_$id.db'}]});
    return id;
  }
}


/// True when [now] (local time) is inside "HH:MM-HH:MM" (may pass midnight).
bool inLoginHours(String hours, DateTime now) {
  final m = RegExp(r'^(\d\d):(\d\d)-(\d\d):(\d\d)$').firstMatch(hours);
  if (m == null) return true;
  final from = int.parse(m[1]!) * 60 + int.parse(m[2]!), to = int.parse(m[3]!) * 60 + int.parse(m[4]!);
  final t = now.hour * 60 + now.minute;
  return from <= to ? t >= from && t <= to : t >= from || t <= to;
}
