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

/// Version of this app (the same as in pubspec.yaml; a test checks it).
const appVersion = '1.4.24';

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
  /// Last Wi-Fi sync result on a phone: null = not tried yet.
  bool? lanOnline;
  DateTime? lanLastOk;
  OfficeCloud? _cloud;
  DeviceCloud? _deviceCloud;
  bool _cloudBusy = false;
  int _cloudTicks = 0;

  /// Office PC: the businesses not open on the screen, kept ready so their
  /// phones sync too. Phone: see [_sendOthers].
  final Map<String, OfficeSync> _others = {};
  Set<String>? _unsent;
  int _lanTicks = 0;

  /// Port of the office Wi-Fi sync (tests use another one).
  static int officePort = 47321;

  AppState(this.core, {required this.dataDir, required this.dbPath}) {
    DeviceSync.appVersion = appVersion;
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    _cloudTimer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(cloudTick()));
    _lanTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(lanTick()));
  }

  /// Phone: the "Sync now" button. Sends this phone's work and brings the
  /// office changes at once (and the office copy on an owner/admin phone).
  /// Returns a short line for the person.
  Future<String> syncNow() async {
    final host = db.setting('sync_office_host') ?? '';
    if (host.isEmpty) {
      if (deviceCloud.ready) {
        await deviceCloud.syncNow();
        refreshAccess();
        changed();
        return 'Synced over the internet';
      }
      throw ValidationError('no_office', 'Office address unknown: pair this phone again on the office Wi-Fi.');
    }
    final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
    final d = device;
    final msg = await d.buildMessage();
    final reply = await SyncClient(host, port, timeout: const Duration(seconds: 15)).post('/zdm/sync', msg);
    await d.handleReply(reply);
    if (await clearIfRemoved(d)) return removedText;
    refreshAccess();
    lanOnline = true;
    lanLastOk = DateTime.now();
    var office = false;
    try {
      office = await refreshOfficeView(force: true);
    } catch (_) {}
    changed();
    return office ? 'Synced. Office data is fresh too.' : 'Synced with the office';
  }

  /// Live Wi-Fi/LAN sync for a paired phone, by itself every 5 seconds (his
  /// ask): sends new work and fetches office changes. With no Wi-Fi the call
  /// fails quietly and the phone keeps working offline; the next tick on
  /// Wi-Fi catches up.
  Future<void> lanTick({bool force = false}) async {
    if (_lanBusy || dbPath == ':memory:' && !force || !isFieldDevice) return;
    final host = db.setting('sync_office_host');
    if (host == null || host.isEmpty || db.setting('lan_auto_sync') == 'off') return;
    _lanBusy = true;
    try {
      final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
      final d = device; // another business may be opened while waiting
      final msg = await d.buildMessage();
      final reply = await SyncClient(host, port, timeout: const Duration(seconds: 8)).post('/zdm/sync', msg);
      if (!identical(d, _device)) return;
      await d.handleReply(reply);
      refusedByOffice = false;
      if (await clearIfRemoved(d)) return;
      refreshAccess();
      if (_lanTicks++ % 3 == 0) await _sendOthers();
      if (_officeCopyOld) unawaited(refreshOfficeView().catchError((_) => false));
      lanOnline = true;
      lanLastOk = DateTime.now();
      notifyListeners();
    } catch (e) {
      if (_isRefusal(e) != refusedByOffice && e is ZdmException) {
        refusedByOffice = _isRefusal(e);
        notifyListeners();
      }
      if (lanOnline != false) {
        lanOnline = false;
        notifyListeners();
      }
    } finally {
      _lanBusy = false;
    }
  }

  /// Permissions changed on the PC work on the phone right after a sync,
  /// without logging out (his report, after 1.4.21: "Customers: all" was
  /// ticked but the salesman still saw only his own shops).
  void refreshAccess() {
    final a = actor;
    if (a == null || !isFieldDevice) return;
    try {
      actor = core.users.actorFor(a.userId, deviceId: a.deviceId);
    } on ZdmException {
      // Not in the office's list (yet): stays as logged in.
    }
  }

  static const removedText = 'This phone was deleted on the office computer, so its old data was cleared. '
      'Scan a new QR code to start again.';

  /// The office refuses this phone (blocked, or deleted before 1.4.19): a
  /// fresh QR code of the same business puts it right.
  bool refusedByOffice = false;
  static bool _isRefusal(Object e) => e is ZdmException && const {'device_revoked', 'unknown_device'}.contains(e.code);

  /// Set after this phone's data was cleared, until it is paired again.
  bool clearedByOffice = false;

  /// Goes up when the data is cleared, so no page of the old data stays open.
  int clearedCount = 0;

  /// Deleted on the PC (his ask, 1.4.19): the phone first sends everything it
  /// still has, then its data of this business is cleared. Another business on
  /// the phone is not touched. False: not deleted, or not all sent yet (the
  /// next sync goes on).
  Future<bool> clearIfRemoved(DeviceSync d) async {
    if (!d.removedByOffice || dbPath == ':memory:' || !identical(d, _device)) return false;
    // Nothing new is written from here on, so nothing can be lost.
    final before = d.core.ctx.writeBlockReason;
    d.core.ctx.writeBlockReason = () => removedText;
    if (d.hasUnsent) {
      d.core.ctx.writeBlockReason = before;
      return false;
    }
    try {
      final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
      await SyncClient(db.setting('sync_office_host') ?? '', port, timeout: const Duration(seconds: 8)).post('/zdm/sync', await d.buildMessage(cleared: true));
    } catch (_) {
      // Only tells the office it is done; everything was sent already.
    }
    if (!identical(d, _device)) return false;
    final b = businesses, old = b.current;
    final next = b.list.where((x) => x['id'] != old).firstOrNull?['id'] as String? ?? _emptyBusiness();
    clearedByOffice = true;
    clearedCount++;
    await _openBusiness(next);
    _forgetBusiness(old);
    notifyListeners();
    return true;
  }

  /// A new, empty file that keeps this phone's look and printer.
  String _emptyBusiness() {
    final id = businesses.add('');
    final fresh = ZdmDatabase.open(_fileOf(id));
    _copyLook(fresh);
    fresh.close();
    return id;
  }

  void _copyLook(ZdmDatabase to) {
    for (final k in const ['ui_lang', 'ui_theme', 'ui_palette', 'ui_text_scale', 'local_printer_name', 'local_printer_url', 'default_paper']) {
      final v = db.setting(k);
      if (v != null) to.setSetting(k, v);
    }
  }

  /// Phone: takes a business that is not open off this phone, with its files.
  void _forgetBusiness(String id) {
    final view = _viewPathOf(id);
    for (final p in [for (final x in ['', '-wal', '-shm', '-journal']) '${_fileOf(id)}$x', view, '$view.part']) {
      final f = File(p);
      if (f.existsSync()) f.deleteSync();
    }
    businesses.remove(id);
  }

  /// Phone with more than one business: work left in a business that is not
  /// open now still goes to the PC. Each one is looked at once after the
  /// app starts or the business changes, and again until all of it is sent.
  Future<void> _sendOthers() async {
    if (dbPath == ':memory:' || officeView) return;
    final b = businesses;
    final todo = _unsent ??= {for (final x in b.list) x['id'] as String};
    for (final id in todo.toList()) {
      if (id == businesses.current) {
        todo.remove(id);
        continue;
      }
      final path = _fileOf(id);
      if (!File(path).existsSync()) {
        todo.remove(id);
        continue;
      }
      final c = ZdmCore.open(ZdmDatabase.open(path), licensePublicKey: licensePublicKey);
      try {
        final d = DeviceSync(c);
        final host = c.db.setting('sync_office_host') ?? '';
        if (!d.paired || host.isEmpty || !d.pendingEvents().any((e) => e['status'] == 'pending' || e['status'] == 'sent')) {
          todo.remove(id);
          continue;
        }
        if (c.db.setting('lan_auto_sync') == 'off') continue;
        final port = int.tryParse(c.db.setting('sync_office_port') ?? '') ?? 47321;
        await d.handleReply(await SyncClient(host, port, timeout: const Duration(seconds: 8)).post('/zdm/sync', await d.buildMessage()));
      } catch (_) {
        // Tried again a little later.
      } finally {
        c.db.close();
      }
    }
  }

  String _fileOf(String id) => '$dataDir${Platform.pathSeparator}${businesses.fileOf(id)}';

  /// Phone: joins one more business of the office. [pair] does the pairing
  /// on the new, empty file. The businesses already on this phone are not
  /// touched; if pairing fails, nothing is left behind.
  Future<void> pairAnotherBusiness(Future<void> Function(ZdmCore core, DeviceSync device) pair) async {
    final b = businesses;
    final path = '$dataDir${Platform.pathSeparator}zdm_company_new.db';
    void clean() {
      for (final x in ['', '-wal', '-shm']) {
        final f = File('$path$x');
        if (f.existsSync()) f.deleteSync();
      }
    }

    clean();
    final c = ZdmCore.open(ZdmDatabase.open(path), licensePublicKey: licensePublicKey);
    final String name;
    String? replaced;
    try {
      await pair(c, DeviceSync(c));
      replaced = _businessOf(c.db.setting('sync_office_id'));
      if (replaced != null) {
        if (replaced != _mayReplace) throw ValidationError('already_here', _alreadyHere);
        // Paired again after the office deleted it: unsent work comes along.
        final open = replaced == b.current;
        final old = open ? core : ZdmCore.open(ZdmDatabase.open(_fileOf(replaced)), licensePublicKey: licensePublicKey);
        try {
          DeviceSync(c).takeOver(DeviceSync(old));
        } finally {
          if (!open) old.db.close();
        }
      }
      // The look and the printer of this phone stay the same.
      _copyLook(c.db);
      name = c.db.setting('business_name') ?? c.db.setting('office_business_name') ?? '';
      c.db.close();
    } catch (_) {
      try {
        c.db.close();
      } catch (_) {}
      clean();
      rethrow;
    }
    final id = b.add(name);
    File(path).renameSync(_fileOf(id));
    await _openBusiness(id);
    if (replaced != null) _forgetBusiness(replaced);
    _mayReplace = null;
    notifyListeners();
  }

  static const _alreadyHere = 'This business is already on this phone. On the PC open the other business first, then make its code there.';

  /// Stops early, before the code is used up, when the code is for a
  /// business this phone already has. When the office no longer accepts this
  /// phone there (deleted or blocked), the code replaces that old pairing.
  Future<void> checkNewOffice(Object? officeId) async {
    _mayReplace = null;
    final id = officeId == null ? null : _businessOf(officeId);
    if (id == null) return;
    if (!await _goneAtOffice(id)) throw ValidationError('already_here', _alreadyHere);
    _mayReplace = id;
  }

  String? _mayReplace;
  String? _businessOf(Object? officeId) =>
      businesses.list.where((x) => _settingOf(x['id'] as String, 'sync_office_id') == officeId).firstOrNull?['id'] as String?;

  /// Asks the office whether it still accepts this phone (a normal sync).
  Future<bool> _goneAtOffice(String id) async {
    final open = id == businesses.current;
    final c = open ? core : ZdmCore.open(ZdmDatabase.open(_fileOf(id)), licensePublicKey: licensePublicKey);
    try {
      final d = open ? device : DeviceSync(c);
      final port = int.tryParse(c.db.setting('sync_office_port') ?? '') ?? 47321;
      await d.handleReply(await SyncClient(c.db.setting('sync_office_host') ?? '', port, timeout: const Duration(seconds: 8)).post('/zdm/sync', await d.buildMessage()));
      return d.removedByOffice;
    } catch (e) {
      return _isRefusal(e);
    } finally {
      if (!open) c.db.close();
    }
  }

  String? _settingOf(String id, String key) {
    if (id == businesses.current) return db.setting(key);
    final path = _fileOf(id);
    if (!File(path).existsSync()) return null;
    final other = ZdmDatabase.open(path);
    try {
      return other.setting(key);
    } finally {
      other.close();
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
    if (isFieldDevice || dbPath == ':memory:' || server != null) return;
    // One switch for the whole PC: on in any business is on.
    if (!businesses.list.any((x) => _settingOf(x['id'] as String, 'office_sync_on') == '1')) return;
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
        refreshAccess();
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
  /// Name of the open business; on a phone it comes from the office.
  String get businessName => db.setting('business_name') ?? db.setting('office_business_name') ?? '';
  /// Bill design setting; a phone uses the office's unless it has its own.
  String? billSetting(String key) => db.setting(key) ?? db.setting('office_$key');
  bool get isSetUp => core.setup.isSetUp || isFieldDevice;

  String get lang => db.setting('ui_lang') ?? db.setting('language') ?? 'en';
  bool get rtl => lang == 'ur';
  ThemeMode get themeMode => switch (db.setting('ui_theme')) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        // The PC starts in the light look, also when Windows is set to dark.
        _ => Z.desktop ? ThemeMode.light : ThemeMode.system,
      };

  void setLang(String l) {
    db.setSetting('ui_lang', l);
    notifyListeners();
  }

  /// Colour set (PC: Navy Blue, phone: Royal Indigo by default); see Z.choices.
  String get palette => Z.keyFor(db.setting('ui_palette'));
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
  /// May the logged-in user see what a customer owes (user permission, 1.4.19)?
  /// A phone follows what the office sends for its user.
  bool get seesBalance => isFieldDevice ? !device.hidesBalance : can(Perm.balanceView);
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

  /// Each business on the phone has its own copy.
  String get officeViewPath => _viewPathOf(businesses.current);
  String _viewPathOf(String id) {
    return '$dataDir${Platform.pathSeparator}office_view${id == 'b1' ? '' : '_$id'}.zdb';
  }

  DateTime? _officeViewTried;
  bool _officeFetching = false;

  /// On the office copy: the phone's own state, which does the syncing.
  AppState? officeParent;

  /// The office copy open on this phone now, kept live by [refreshOfficeView].
  AppState? _openView;

  /// The office data changed since the copy on this phone.
  bool get _officeCopyOld {
    final seen = device.officeBaseSeen, v = _openView;
    if (seen == null || v != null && v.officeBroken) return true;
    return seen != (v != null ? v.officeBase : db.setting('office_view_base'));
  }

  /// Owner/admin phone: brings a fresh copy of the office data over Wi-Fi
  /// (at most every 30 seconds, or 5 while the copy is open, unless
  /// [force]). An open copy gets the new data in place: the person stays on
  /// the same page. Staff phones never get it.
  Future<bool> refreshOfficeView({bool force = false}) async {
    if (!isFieldDevice || !can(Perm.totalsView) || dbPath == ':memory:') return false;
    final host = db.setting('sync_office_host');
    if (host == null || host.isEmpty) return false;
    final now = DateTime.now();
    if (!force && _officeViewTried != null && now.difference(_officeViewTried!).inSeconds < (_openView == null ? 30 : 4)) return false;
    final view = _openView;
    // Work made on the copy is on its way to the PC: wait for it first.
    if (_officeFetching || view != null && view._officePending > 0) return false;
    _officeViewTried = now;
    _officeFetching = true;
    final writes = view?.db.writeSeq;
    try {
    final port = int.tryParse(db.setting('sync_office_port') ?? '') ?? 47321;
    final d = device, path = officeViewPath;
    final bytes = await d.fetchMirror(SyncClient(host, port, timeout: const Duration(seconds: 60)));
    final tmp = File('$path.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(path);
    if (!identical(d, _device)) return false; // another business was opened meanwhile
    // Not when something was changed on the copy meanwhile: the next sync
    // brings data that has it.
    if (view != null && identical(view, _openView) && view._officePending == 0 && view.db.writeSeq == writes &&
        await view.db.replaceWith(path)) {
      view._freshData(db.setting('office_view_base'));
    }
    notifyListeners();
    return true;
    } finally {
      _officeFetching = false;
    }
  }

  /// Office copy: new office data is in; every screen shows it.
  void _freshData(String? base) {
    officeBase = base;
    core.ledger.clearCache();
    if (officeBroken) {
      officeBroken = false;
      core.ctx.writeBlockReason = _officeBlock!;
      officeStatus.value = 'again';
    }
    notifyListeners();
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
  /// Changes made on the copy that the office PC has not answered yet.
  int _officePending = 0;
  String? Function()? _officeBlock;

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
      ..actor = c.users.actorFor(actor!.userId)
      ..officeBase = db.setting('office_view_base')
      .._officeBlock = c.ctx.writeBlockReason;
    _openView = s;
    s.officeParent = this;
    if (!edit) {
      c.ctx.writeBlockReason = () => 'View only: this is a copy of the office data. Make changes on the office PC.';
      return s;
    }
    c.db
      ..journaling = true
      ..onJournal = (batch) {
        final send = officeSendable(batch);
        if (send.isEmpty) return;
        s._officePending++;
        s._officeChain = s._officeChain.then((_) => _sendOffice(s, send)).whenComplete(() => s._officePending--);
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
    if (identical(view, _openView)) _openView = null;
    if (view.officeChanged || view.officeBroken) {
      db.setSetting('office_view_base', '');
      _officeViewTried = null;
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
    if (DateTime.now().minute == 0) {
      unawaited(refreshLicense());
      for (final o in _others.values) {
        unawaited(o.core.refreshLicense());
      }
    }
    // An office PC is often left open for days: check the daily backup
    // every hour too, not only at login.
    if (DateTime.now().minute == 30) {
      unawaited(autoBackupIfDue());
      unawaited(backupOthersIfDue());
    }
  }

  Future<int>? _starting;

  /// Two calls at the same moment (by itself and from the screen) start it once.
  Future<int> startServer() => _starting ??= _startServer().whenComplete(() => _starting = null);

  Future<int> _startServer() async {
    if (serverPort != null) return serverPort!;
    // Phones sync every few seconds: the screens are redrawn only when
    // something new came (an order, a recovery), and then at once.
    var seen = office.officeBase;
    server ??= SyncServer(office, onSynced: () {
      if (office.officeBase == seen) return;
      seen = office.officeBase;
      notifyListeners();
    }, others: () => _others.values.toList());
    serverPort = await server!.start(port: officePort);
    if (!isFieldDevice) db.setSetting('office_sync_on', '1');
    await _openOthers();
    notifyListeners();
    return serverPort!;
  }

  /// Office PC: opens the businesses that are not on the screen but have
  /// phones, so those phones keep syncing.
  Future<void> _openOthers() async {
    if (isFieldDevice || dbPath == ':memory:') return;
    _closeOthers();
    final b = businesses, cur = b.current;
    for (final x in b.list) {
      final id = x['id'] as String;
      if (id == cur || !File(_fileOf(id)).existsSync()) continue;
      ZdmCore? c;
      try {
        c = ZdmCore.open(ZdmDatabase.open(_fileOf(id)), licensePublicKey: licensePublicKey);
        if (!c.setup.isSetUp || c.db.intOf("SELECT COUNT(*) FROM devices WHERE status = 'active'") == 0) {
          c.db.close();
          continue;
        }
        await c.refreshLicense();
        if (businesses.current != cur || server == null) {
          c.db.close(); // switched or stopped while opening
          return;
        }
        _others[id] = OfficeSync(c);
      } catch (_) {
        c?.db.close(); // that business is skipped; the open one goes on
      }
    }
  }

  void _closeOthers() {
    for (final o in _others.values) {
      o.db.close();
    }
    _others.clear();
  }

  /// [remember] false when stopping only for a restore or reopen.
  Future<void> stopServer({bool remember = true}) async {
    if (remember && !isFieldDevice) {
      db.setSetting('office_sync_on', '0');
      if (dbPath != ':memory:') {
        for (final x in businesses.list) {
          final path = _fileOf(x['id'] as String);
          if (x['id'] == businesses.current || !File(path).existsSync()) continue;
          final other = ZdmDatabase.open(path);
          other.setSetting('office_sync_on', '0');
          other.close();
        }
      }
    }
    await server?.stop();
    _closeOthers();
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
    final name = businessName;
    if (name.isNotEmpty) b.rename(b.current, name);
    b.setCurrent(id);
    lanOnline = null;
    lanLastOk = null;
    refusedByOffice = false;
    _officeViewTried = null;
    _unsent = null;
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
    for (final o in _others.values) {
      unawaited(o.core.refreshLicense());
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
      // The folder can hold backups of every business: keep that many of each.
      await BackupService.prune(dir, keep: (int.tryParse(db.setting('backup_keep') ?? '') ?? 30) * businesses.list.length);
      await copyBackupOut(r.path);
      return r;
    } catch (_) {
      return null; // recorded in backup history by the core; shown on the Backup screen
    }
  }

  /// Phones can now work in a business that is not open on the PC, so its
  /// daily backup is made too (same folder, its own recovery code).
  Future<void> backupOthersIfDue() async {
    for (final o in _others.values.toList()) {
      try {
        if (o.db.setting('backup_auto') == 'off' || !o.core.backups.autoDue()) continue;
        final custom = o.db.setting('backup_dir');
        final r = await o.core.backups.create(Actor.system(), custom != null && custom.isNotEmpty ? custom : await backupDir(), kind: 'auto');
        await copyBackupOut(r.path);
      } catch (_) {
        // Recorded in that business's own backup history.
      }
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
      await BackupService.prune(d.path, keep: 30 * businesses.list.length);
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
    _closeOthers();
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

  /// Takes [id] off the list (never the open one).
  void remove(String id) {
    if (id == current) return;
    _write({..._read(), 'list': [for (final e in list) if (e['id'] != id) e]});
  }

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
