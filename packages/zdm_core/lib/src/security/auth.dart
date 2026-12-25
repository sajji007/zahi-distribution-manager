import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;

import '../context.dart';
import '../db/database.dart';
import '../util/common.dart';
import 'permissions.dart';

/// PBKDF2-HMAC-SHA256 (RFC 8018), synchronous so it can run inside
/// database transactions. Output: 32 bytes.
Uint8List pbkdf2(List<int> password, List<int> salt, int iterations, {int length = 32}) {
  final hmac = c.Hmac(c.sha256, password);
  final out = BytesBuilder();
  var block = 1;
  while (out.length < length) {
    final s = Uint8List(salt.length + 4)
      ..setAll(0, salt)
      ..buffer.asByteData().setUint32(salt.length, block);
    var u = hmac.convert(s).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.add(t);
    block++;
  }
  return Uint8List.fromList(out.toBytes().sublist(0, length));
}

class PasswordHasher {
  static int iterations = 60000;
  static final _rnd = Random.secure();

  static String hash(String secret) {
    final salt = List<int>.generate(16, (_) => _rnd.nextInt(256));
    final h = pbkdf2(utf8.encode(secret), salt, iterations);
    return 'pbkdf2-sha256\$$iterations\$${base64Encode(salt)}\$${base64Encode(h)}';
  }

  static bool verify(String secret, String? stored) {
    if (stored == null) return false;
    final p = stored.split('\$');
    if (p.length != 4 || p[0] != 'pbkdf2-sha256') return false;
    final h = pbkdf2(utf8.encode(secret), base64Decode(p[2]), int.parse(p[1]));
    final expected = base64Decode(p[3]);
    if (h.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < h.length; i++) {
      diff |= h[i] ^ expected[i];
    }
    return diff == 0;
  }
}

class LoginFailed extends ZdmException {
  LoginFailed(super.code, super.message);
}

/// Users, roles and sign-in. Permissions are enforced in services via
/// [Actor]; the UI only hides what the actor can't do.
class UserService {
  final Ctx ctx;
  UserService(this.ctx);
  ZdmDatabase get db => ctx.db;

  static const maxAttempts = 10;
  static const lockMinutes = 15;

  void seedRoles() {
    for (final e in DefaultRoles.definitions.entries) {
      final have = db.one('SELECT id, permissions, is_system FROM roles WHERE name = ?', [e.key]);
      if (have != null) {
        // Built-in roles of a company made with an older version get the
        // permissions added since (never removes anything).
        final add = Perm.added12[e.key];
        if (add != null && have['is_system'] == 1) {
          final cur = (jsonDecode(have['permissions'] as String) as List).cast<String>();
          final missing = add.where((p) => !cur.contains(p)).toList();
          if (missing.isNotEmpty && db.setting('roles_v12') == null) {
            db.exec('UPDATE roles SET permissions = ? WHERE id = ?', [jsonEncode([...cur, ...missing]), have['id']]);
          }
        }
        // 1.4.5: totals permission for the built-in office roles, once.
        final add145 = Perm.added145[e.key];
        if (add145 != null && have['is_system'] == 1 && db.setting('roles_v145') == null) {
          final cur = (jsonDecode(db.one('SELECT permissions FROM roles WHERE id = ?', [have['id']])!['permissions'] as String) as List).cast<String>();
          final missing = add145.where((p) => !cur.contains(p)).toList();
          if (missing.isNotEmpty) db.exec('UPDATE roles SET permissions = ? WHERE id = ?', [jsonEncode([...cur, ...missing]), have['id']]);
        }
        // 1.4.6: stock loss approval for owner, administrator and manager, once.
        final add146 = Perm.added146[e.key];
        if (add146 != null && have['is_system'] == 1 && db.setting('roles_v146') == null) {
          final cur = (jsonDecode(db.one('SELECT permissions FROM roles WHERE id = ?', [have['id']])!['permissions'] as String) as List).cast<String>();
          final missing = add146.where((p) => !cur.contains(p)).toList();
          if (missing.isNotEmpty) db.exec('UPDATE roles SET permissions = ? WHERE id = ?', [jsonEncode([...cur, ...missing]), have['id']]);
        }
        // 1.4.8: company totals off for built-in Manager and Accountant, once.
        final rm148 = Perm.removed148[e.key];
        if (rm148 != null && have['is_system'] == 1 && db.setting('roles_v148') == null) {
          final cur = (jsonDecode(db.one('SELECT permissions FROM roles WHERE id = ?', [have['id']])!['permissions'] as String) as List).cast<String>();
          if (cur.any(rm148.contains)) {
            db.exec('UPDATE roles SET permissions = ? WHERE id = ?', [jsonEncode(cur.where((p) => !rm148.contains(p)).toList()), have['id']]);
          }
        }
        continue;
      }
      db.insert('roles', {
        'id': Ids.newId(), 'name': e.key, 'permissions': jsonEncode(e.value), 'is_system': 1, 'created_at': ctx.now(),
      });
    }
    _balancePermission();
  }

  /// 1.4.19: seeing a customer's balance got its own permission. Everyone who
  /// sees customers keeps it (also own roles and single users), once.
  void _balancePermission() {
    if (db.setting('roles_v1419') != null) return;
    for (final (table, col) in [('roles', 'permissions'), ('users', 'extra_permissions')]) {
      for (final r in db.query('SELECT id, $col perms FROM $table')) {
        final cur = (jsonDecode(r['perms'] as String) as List).cast<String>();
        if (cur.contains(Perm.customersView) && !cur.contains(Perm.balanceView)) {
          db.exec('UPDATE $table SET $col = ? WHERE id = ?', [jsonEncode([...cur, Perm.balanceView]), r['id']]);
        }
      }
    }
  }

  /// Marks the 1.2 role upgrade done so an owner who later removes one of
  /// these permissions on purpose does not get it back.
  void markRolesUpgraded() {
    if (db.setting('roles_v12') == null) db.setSetting('roles_v12', '1');
    if (db.setting('roles_v145') == null) db.setSetting('roles_v145', '1');
    if (db.setting('roles_v146') == null) db.setSetting('roles_v146', '1');
    if (db.setting('roles_v148') == null) db.setSetting('roles_v148', '1');
    if (db.setting('roles_v1419') == null) db.setSetting('roles_v1419', '1');
  }

  String roleId(String name) =>
      db.scalar<String>('SELECT id FROM roles WHERE name = ?', [name]) ??
      (throw ValidationError('role_missing', 'Role $name not found'));

  List<Row> roles() => db.query('SELECT * FROM roles ORDER BY is_system DESC, name');

  String createRole(Actor actor, String name, List<String> permissions) {
    actor.require(Perm.usersManage);
    require(permissions.every(Perm.all.contains), 'bad_permission', 'Unknown permission');
    // Nobody can grant a permission they don't hold.
    require(permissions.every(actor.can), 'cannot_grant', 'You cannot grant permissions you do not have');
    final id = Ids.newId();
    db.insert('roles', {'id': id, 'name': name, 'permissions': jsonEncode(permissions), 'created_at': ctx.now()});
    ctx.audit(actor, 'role.create', entity: 'role', entityId: id, details: {'name': name});
    return id;
  }

  static void _checkPassword(String p) {
    require(p.length >= 6, 'weak_password', 'Password must have at least 6 characters');
  }

  static void _checkPin(String p) {
    require(RegExp(r'^\d{4,6}$').hasMatch(p), 'bad_pin', 'PIN must be 4 to 6 digits');
  }

  String create(Actor actor, {required String username, required String displayName, required String role,
      String? password, String? pin, String? staffId, String? id}) {
    if (actor.userId != 'system') actor.require(Perm.usersManage);
    ctx.guardWrite();
    require(RegExp(r'^[A-Za-z0-9_.-]{3,32}$').hasMatch(username), 'bad_username',
        'Username: 3-32 letters, digits, dot, dash or underscore');
    require(password != null || pin != null, 'secret_required', 'Set a password or PIN');
    if (password != null) _checkPassword(password);
    if (pin != null) _checkPin(pin);
    require(db.one('SELECT 1 FROM users WHERE username = ?', [username]) == null, 'dup_user', 'Username already exists');
    final rid = roleId(role);
    final rolePerms = _rolePerms(rid);
    if (actor.userId != 'system') {
      require(rolePerms.every(actor.can), 'cannot_grant', 'You cannot create a user with more rights than yours');
    }
    final uid = id ?? Ids.newId();
    db.insert('users', {
      'id': uid, 'username': username, 'display_name': displayName, 'role_id': rid, 'staff_id': staffId,
      'password_hash': password == null ? null : PasswordHasher.hash(password),
      'pin_hash': pin == null ? null : PasswordHasher.hash(pin), 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'user.create', entity: 'user', entityId: uid, details: {'username': username, 'role': role});
    return uid;
  }

  Set<String> _rolePerms(String roleId) =>
      (jsonDecode(db.scalar<String>('SELECT permissions FROM roles WHERE id = ?', [roleId])!) as List).cast<String>().toSet();

  Actor actorFor(String userId, {String? deviceId}) {
    final u = db.one('SELECT u.*, r.name role_name FROM users u JOIN roles r ON r.id = u.role_id WHERE u.id = ?', [userId]);
    if (u == null || u['active'] != 1) throw LoginFailed('user_inactive', 'User not found or inactive');
    final perms = {
      ..._rolePerms(u['role_id'] as String),
      ...(jsonDecode(u['extra_permissions'] as String) as List).cast<String>(),
    }..removeAll((jsonDecode(u['denied_permissions'] as String) as List).cast<String>());
    return Actor(userId: userId, displayName: u['display_name'] as String, roleName: u['role_name'] as String,
        permissions: perms, staffId: u['staff_id'] as String?, deviceId: deviceId ?? ctx.deviceId);
  }

  /// Signs in with a password or (on field devices) a PIN. Locks the
  /// account for [lockMinutes] after [maxAttempts] failures.
  Actor login(String username, String secret, {bool pin = false, String? deviceId}) {
    final u = db.one('SELECT * FROM users WHERE username = ?', [username]);
    if (u == null || u['active'] != 1) {
      throw LoginFailed('bad_credentials', 'Wrong username or password');
    }
    final locked = u['locked_until'] as String?;
    if (locked != null && locked.compareTo(ctx.now()) > 0) {
      throw LoginFailed('locked', 'Too many wrong attempts. Try again after $lockMinutes minutes.');
    }
    final ok = PasswordHasher.verify(secret, (pin ? u['pin_hash'] : u['password_hash']) as String?);
    if (!ok) {
      final n = (u['failed_attempts'] as int) + 1;
      final lock = n >= maxAttempts
          ? ctx.clock.nowUtc().add(const Duration(minutes: lockMinutes)).toIso8601String()
          : null;
      db.exec('UPDATE users SET failed_attempts = ?, locked_until = ? WHERE id = ?', [lock == null ? n : 0, lock, u['id']]);
      ctx.db.insert('audit_log', {
        'id': Ids.newId(), 'at': ctx.now(), 'user_id': u['id'], 'device_id': deviceId ?? ctx.deviceId,
        'action': 'login.failed', 'entity': 'user', 'entity_id': u['id'], 'details': null,
      });
      throw LoginFailed(lock == null ? 'bad_credentials' : 'locked',
          lock == null ? 'Wrong username or password' : 'Too many wrong attempts. Try again after $lockMinutes minutes.');
    }
    db.exec('UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE id = ?', [u['id']]);
    final a = actorFor(u['id'] as String, deviceId: deviceId);
    ctx.audit(a, 'login', entity: 'user', entityId: a.userId);
    return a;
  }

  /// Owner/manager approval on the spot: checks their PIN or password
  /// (wrong tries count toward the lock like a login) and that they hold
  /// [perm]. Returns them as the approver; nobody is logged in or out.
  Actor approve(String username, String secret, {required String perm, String? forWhat}) {
    final u = db.one('SELECT * FROM users WHERE username = ?', [username.trim()]);
    if (u == null || u['active'] != 1) throw LoginFailed('bad_credentials', 'Wrong username or PIN');
    final locked = u['locked_until'] as String?;
    if (locked != null && locked.compareTo(ctx.now()) > 0) {
      throw LoginFailed('locked', 'Too many wrong attempts. Try again after $lockMinutes minutes.');
    }
    final ok = PasswordHasher.verify(secret, u['pin_hash'] as String?) || PasswordHasher.verify(secret, u['password_hash'] as String?);
    if (!ok) {
      final n = (u['failed_attempts'] as int) + 1;
      final lock = n >= maxAttempts ? ctx.clock.nowUtc().add(const Duration(minutes: lockMinutes)).toIso8601String() : null;
      db.exec('UPDATE users SET failed_attempts = ?, locked_until = ? WHERE id = ?', [lock == null ? n : 0, lock, u['id']]);
      throw LoginFailed('bad_credentials', 'Wrong username or PIN');
    }
    db.exec('UPDATE users SET failed_attempts = 0, locked_until = NULL WHERE id = ?', [u['id']]);
    final a = actorFor(u['id'] as String);
    if (!a.can(perm)) throw ValidationError('not_allowed', '${a.displayName} cannot approve this');
    ctx.audit(a, 'approval', entity: 'user', entityId: a.userId, details: {'perm': perm, 'for': ?forWhat});
    return a;
  }

  void changePassword(Actor actor, String userId, {required String newPassword, String? oldPassword}) {
    _checkPassword(newPassword);
    final self = actor.userId == userId;
    if (self) {
      final u = db.one('SELECT password_hash FROM users WHERE id = ?', [userId])!;
      require(PasswordHasher.verify(oldPassword ?? '', u['password_hash'] as String?), 'bad_old_password',
          'Old password is wrong');
    } else {
      actor.require(Perm.usersManage);
    }
    db.exec('UPDATE users SET password_hash = ?, rev = rev + 1 WHERE id = ?', [PasswordHasher.hash(newPassword), userId]);
    ctx.audit(actor, 'user.password', entity: 'user', entityId: userId);
  }

  void setPin(Actor actor, String userId, String pin) {
    _checkPin(pin);
    if (actor.userId != userId) actor.require(Perm.usersManage);
    db.exec('UPDATE users SET pin_hash = ?, rev = rev + 1 WHERE id = ?', [PasswordHasher.hash(pin), userId]);
    ctx.audit(actor, 'user.pin', entity: 'user', entityId: userId);
  }

  void setRole(Actor actor, String userId, String role, {List<String> extra = const [], List<String> denied = const []}) {
    actor.require(Perm.usersManage);
    ctx.guardWrite();
    require(actor.userId != userId, 'self', 'You cannot change your own role or permissions');
    require([...extra, ...denied].every(Perm.all.contains), 'bad_permission', 'Unknown permission');
    final rid = roleId(role);
    require({..._rolePerms(rid), ...extra}.every(actor.can), 'cannot_grant', 'You cannot grant permissions you do not have');
    db.exec('UPDATE users SET role_id = ?, extra_permissions = ?, denied_permissions = ?, rev = rev + 1 WHERE id = ?',
        [rid, jsonEncode(extra), jsonEncode(denied), userId]);
    ctx.audit(actor, 'user.role', entity: 'user', entityId: userId, details: {'role': role, 'extra': extra, 'denied': denied});
  }

  void setActive(Actor actor, String userId, bool active) {
    actor.require(Perm.usersManage);
    require(actor.userId != userId, 'self', 'You cannot deactivate yourself');
    db.exec('UPDATE users SET active = ? WHERE id = ?', [active ? 1 : 0, userId]);
    ctx.audit(actor, active ? 'user.activate' : 'user.deactivate', entity: 'user', entityId: userId);
  }

  /// Deletes a user with no work recorded; one who made sales, payments or
  /// orders is blocked instead, so the history keeps their name. Returns
  /// true when really deleted.
  bool delete(Actor actor, String userId) {
    actor.require(Perm.usersManage);
    ctx.guardWrite();
    require(actor.userId != userId, 'self', 'You cannot delete yourself');
    final u = db.one('SELECT u.*, r.name role FROM users u JOIN roles r ON r.id = u.role_id WHERE u.id = ?', [userId]);
    require(u != null, 'not_found', 'User not found');
    if (u!['role'] == DefaultRoles.owner) {
      require(db.intOf("SELECT COUNT(*) FROM users u JOIN roles r ON r.id = u.role_id WHERE r.name = ? AND u.active = 1", [DefaultRoles.owner]) > 1,
          'last_owner', 'The last owner cannot be deleted');
    }
    final used = db.one('SELECT 1 FROM invoices WHERE created_by = ? UNION ALL SELECT 1 FROM receipts WHERE created_by = ? '
        'UNION ALL SELECT 1 FROM orders WHERE created_by = ? UNION ALL SELECT 1 FROM expenses WHERE created_by = ? '
        'UNION ALL SELECT 1 FROM devices WHERE user_id = ? LIMIT 1', [userId, userId, userId, userId, userId]);
    if (used != null) {
      setActive(actor, userId, false);
      return false;
    }
    db.exec('DELETE FROM users WHERE id = ?', [userId]);
    ctx.audit(actor, 'user.delete', entity: 'user', entityId: userId, details: {'username': u['username']});
    return true;
  }

  /// Permissions a role gives, by role name.
  Set<String> rolePermissions(String role) => _rolePerms(roleId(role));

  /// One user's role and their extra / removed permissions, for editing.
  ({String role, List<String> extra, List<String> denied}) access(String userId) {
    final u = db.one('SELECT r.name role, u.extra_permissions, u.denied_permissions FROM users u JOIN roles r ON r.id = u.role_id WHERE u.id = ?',
        [userId])!;
    return (
      role: u['role'] as String,
      extra: (jsonDecode(u['extra_permissions'] as String) as List).cast<String>(),
      denied: (jsonDecode(u['denied_permissions'] as String) as List).cast<String>(),
    );
  }

  List<Row> users() => db.query(
      'SELECT u.id, u.username, u.display_name, u.active, u.staff_id, r.name role FROM users u JOIN roles r ON r.id = u.role_id ORDER BY u.username');

  bool get hasUsers => db.intOf('SELECT COUNT(*) FROM users') > 0;
}
