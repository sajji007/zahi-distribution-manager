import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';
import 'package:zdm_core/src/db/schema.dart';

/// A company file from 1.2.0 (schema version 4) opens in this version with
/// its data kept, and the new columns get safe defaults.
void main() {
  test('1.2.0 data file upgrades in place, data kept', () {
    final dir = Directory.systemTemp.createTempSync('zdm-up');
    final path = '${dir.path}/zdm_company.db';
    final old = sqlite3.open(path);
    for (var v = 0; v < 4; v++) {
      old.execute('BEGIN');
      old.execute(zdmMigrations[v]);
      old.execute('PRAGMA user_version = ${v + 1}');
      old.execute('COMMIT');
    }
    old.execute("INSERT INTO customers (id, code, name, created_at) VALUES ('c1', 'C-1', 'Old Shop', '2026-12-15T00:00:00Z')");
    old.dispose();

    final db = ZdmDatabase.open(path);
    expect(db.schemaVersion, ZdmDatabase.latestVersion);
    final c = db.one("SELECT * FROM customers WHERE id = 'c1'")!;
    expect(c['name'], 'Old Shop');
    expect(c['business'], 1);
    expect(db.intOf('SELECT COUNT(*) FROM cash_handovers'), 0);
    db.raw.dispose();
    dir.deleteSync(recursive: true);
  });
}
