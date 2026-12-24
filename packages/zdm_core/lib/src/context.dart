import 'dart:convert';

import 'db/database.dart';
import 'security/permissions.dart';
import 'util/common.dart';

/// Shared state handed to every service.
class Ctx {
  final ZdmDatabase db;
  final Clock clock;

  /// This installation's device id (stable UUID stored in settings).
  final String deviceId;

  /// Returns null if writes are allowed, otherwise the reason (expired
  /// license, clock tampering). Expired licenses never delete data; they
  /// only block new writes.
  String? Function() writeBlockReason = () => null;

  /// Most field devices (phones) the license allows to pair with this
  /// office. Null means no limit is set (trial/dev builds use the trial cap).
  int? Function() deviceLimit = () => null;

  /// Modules the license allows. Null means every module.
  Set<String>? Function() licensedModules = () => null;

  Ctx(this.db, this.clock, this.deviceId);

  void guardWrite() {
    final why = writeBlockReason();
    if (why != null) throw ReadOnlyMode(why);
  }

  void audit(Actor actor, String action, {String? entity, String? entityId, Map<String, Object?>? details}) {
    db.insert('audit_log', {
      'id': Ids.newId(),
      'at': clock.nowIso(),
      'user_id': actor.userId,
      'device_id': actor.deviceId ?? deviceId,
      'action': action,
      'entity': entity,
      'entity_id': entityId,
      'details': details == null ? null : jsonEncode(details),
    });
  }

  String now() => clock.nowIso();

  /// SQL condition that leaves out rows of [alias] made before the last fresh
  /// start (1.4.18). Empty when there was none.
  String sinceFreshStart(String alias, [String key = 'sales_from_at']) {
    final at = db.setting(key);
    return at == null ? '' : " AND $alias.created_at >= '${at.replaceAll("'", '')}'";
  }

  String today() => clock.today();

  bool settingBool(String key, {bool def = false}) {
    final v = db.setting(key);
    if (v == null) return def;
    return v == '1' || v == 'true';
  }

  /// Number prefix for this installation, so documents created offline on
  /// different devices never get the same number.
  String get numberPrefix => db.setting('number_prefix') ?? '';

  /// Approved daily closings are locked: no new vehicle transactions for
  /// that vehicle and date. Corrections go through closing adjustments.
  void ensureVehicleDayOpen(String? vehicleId, String date) {
    if (vehicleId == null) return;
    final r = db.one("SELECT 1 FROM vehicle_closings WHERE vehicle_id = ? AND date = ? AND status = 'approved'", [vehicleId, date]);
    if (r != null) {
      throw ValidationError('closing_locked', 'Daily closing for this vehicle on $date is approved and locked');
    }
  }

  String docNo(String seq, String prefix) => db.nextNo(seq, '$numberPrefix$prefix', width: shortNumbers.contains(seq) ? 3 : 6);

  /// 1.4.11 (his ask): bills, customers and purchases numbered from 001
  /// (INV-001, CUS-001, P-001); more digits come by themselves after 999.
  static const shortNumbers = {'invoice', 'customer', 'purchase'};
}
