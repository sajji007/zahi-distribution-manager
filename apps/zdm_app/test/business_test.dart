import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/state.dart';

void main() {
  test('a second business is its own company file, licensed by the same PC, and switching keeps both apart', () async {
    final dir = Directory.systemTemp.createTempSync('zdm-biz');
    final app = await AppState.open(dir.path);
    final dev = app.db.setting('device_id');
    app.db.setSetting('business_name', 'Shop One');
    app.db.exec("INSERT INTO customers (id, code, name, created_at) VALUES ('c1', 'C-1', 'Only in one', '2026-12-19T00:00:00Z')");
    await app.addBusiness('Shop Two');
    expect(app.businesses.list.length, 2);
    expect(app.dbPath, endsWith('zdm_company_b2.db'));
    expect(app.db.setting('device_id'), dev);
    expect(app.db.intOf("SELECT COUNT(*) FROM customers WHERE id = 'c1'"), 0);
    await app.switchBusiness('b1');
    expect(app.db.intOf("SELECT COUNT(*) FROM customers WHERE id = 'c1'"), 1);
    expect(app.businesses.nameOf(app.businesses.list.first), 'Shop One');
    // Reopening the app opens the business used last.
    await app.switchBusiness('b2');
    final again = await AppState.open(dir.path);
    expect(again.dbPath, endsWith('zdm_company_b2.db'));
    again.db.raw.dispose();
    app.db.raw.dispose();
    dir.deleteSync(recursive: true);
  });
}
