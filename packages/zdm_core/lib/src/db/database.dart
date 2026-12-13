import 'package:sqlite3/sqlite3.dart';

import '../util/common.dart';
import 'schema.dart';

typedef Row = Map<String, Object?>;

/// Same as [Row]; for Flutter code where Row is also a widget.
typedef DbRow = Map<String, Object?>;

/// Thin wrapper over SQLite with nested transactions (savepoints),
/// migrations and small query helpers.
class ZdmDatabase {
  final Database raw;
  final String? path;
  int _depth = 0;
  int _sp = 0;

  ZdmDatabase._(this.raw, this.path);

  factory ZdmDatabase.open(String path) {
    final db = sqlite3.open(path);
    return ZdmDatabase._(db, path).._init();
  }

  factory ZdmDatabase.memory() => ZdmDatabase._(sqlite3.openInMemory(), null).._init();

  void _init() {
    raw.execute('PRAGMA foreign_keys = ON');
    if (path != null) {
      raw.execute('PRAGMA journal_mode = WAL');
      raw.execute('PRAGMA synchronous = FULL');
    }
    raw.execute('PRAGMA busy_timeout = 5000');
    migrate();
  }

  int get schemaVersion => raw.select('PRAGMA user_version').first.values.first as int;

  static int get latestVersion => zdmMigrations.length;

  /// Applies pending migrations, each in its own transaction.
  void migrate() {
    var v = schemaVersion;
    if (v > latestVersion) {
      throw ZdmException('db_too_new',
          'This database was created by a newer version of Zahi Distribution Manager (schema $v).');
    }
    while (v < latestVersion) {
      final sql = zdmMigrations[v];
      raw.execute('BEGIN IMMEDIATE');
      try {
        raw.execute(sql);
        raw.execute('PRAGMA user_version = ${v + 1}');
        raw.execute('COMMIT');
      } catch (e) {
        raw.execute('ROLLBACK');
        rethrow;
      }
      v++;
    }
  }

  /// Runs [body] atomically. Nested calls use savepoints, so an inner
  /// failure rolls back only the inner part while the outer can still decide.
  T tx<T>(T Function() body) {
    if (_depth == 0) {
      raw.execute('BEGIN IMMEDIATE');
      _depth++;
      try {
        final r = body();
        raw.execute('COMMIT');
        return r;
      } catch (e) {
        raw.execute('ROLLBACK');
        rethrow;
      } finally {
        _depth--;
      }
    }
    final name = 'sp${_sp++}';
    raw.execute('SAVEPOINT $name');
    _depth++;
    try {
      final r = body();
      raw.execute('RELEASE $name');
      return r;
    } catch (e) {
      raw.execute('ROLLBACK TO $name');
      raw.execute('RELEASE $name');
      rethrow;
    } finally {
      _depth--;
    }
  }

  bool get inTransaction => _depth > 0;

  List<Row> query(String sql, [List<Object?> args = const []]) =>
      raw.select(sql, args).map((r) => Map<String, Object?>.from(r)).toList();

  Row? one(String sql, [List<Object?> args = const []]) {
    final r = raw.select(sql, args);
    return r.isEmpty ? null : Map<String, Object?>.from(r.first);
  }

  T? scalar<T>(String sql, [List<Object?> args = const []]) {
    final r = raw.select(sql, args);
    if (r.isEmpty) return null;
    return r.first.values.first as T?;
  }

  int intOf(String sql, [List<Object?> args = const []]) {
    final v = scalar<Object>(sql, args);
    if (v == null) return 0;
    return (v as num).toInt();
  }

  void exec(String sql, [List<Object?> args = const []]) => raw.execute(sql, args);

  int get changes => raw.updatedRows;

  void insert(String table, Row values) {
    final cols = values.keys.toList();
    final ph = List.filled(cols.length, '?').join(',');
    raw.execute('INSERT INTO $table (${cols.join(',')}) VALUES ($ph)', values.values.toList());
  }

  void update(String table, Row values, String where, [List<Object?> args = const []]) {
    final set = values.keys.map((k) => '$k = ?').join(', ');
    raw.execute('UPDATE $table SET $set WHERE $where', [...values.values, ...args]);
  }

  /// Next number in a named sequence, e.g. INV-000001. Must run in a tx.
  String nextNo(String name, String prefix, {int width = 6}) {
    final cur = intOf('SELECT next FROM sequences WHERE name = ?', [name]);
    final n = cur == 0 ? 1 : cur;
    raw.execute('INSERT INTO sequences(name, next) VALUES (?, ?) '
        'ON CONFLICT(name) DO UPDATE SET next = excluded.next', [name, n + 1]);
    return '$prefix${n.toString().padLeft(width, '0')}';
  }

  String? setting(String key) => scalar<String>('SELECT value FROM settings WHERE key = ?', [key]);

  void setSetting(String key, String? value) {
    raw.execute('INSERT INTO settings(key, value) VALUES (?, ?) '
        'ON CONFLICT(key) DO UPDATE SET value = excluded.value', [key, value]);
  }

  /// Writes a consistent snapshot of the database to [destPath].
  void snapshotTo(String destPath) {
    raw.execute('VACUUM INTO ?', [destPath]);
  }

  void close() => raw.close();
}
