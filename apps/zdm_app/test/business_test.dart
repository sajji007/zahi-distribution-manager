import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_core/zdm_core.dart';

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

  test('owner has the same login in both businesses, asked again on switch; staff stay separate', () async {
    final dir = Directory.systemTemp.createTempSync('zdm-biz2');
    final app = await AppState.open(dir.path);
    final sys = Actor.system();
    app.core.users.create(sys, username: 'sajjad', displayName: 'Sajjad', role: DefaultRoles.owner, password: 'pass1234');
    final s1 = app.core.staff.create(sys, name: 'Bilal', kind: 'salesman');
    await app.addBusiness('Shop Two');
    app.core.users.create(sys, username: 'boss2', displayName: 'Boss two', role: DefaultRoles.owner, password: 'other123');
    await app.switchBusiness('b1');
    app.login('sajjad', 'pass1234');
    await app.switchBusiness('b2');
    expect(app.dbPath, endsWith('zdm_company_b2.db'));
    expect(app.actor, isNull); // login asked again in the other business
    expect(app.db.intOf("SELECT COUNT(*) FROM staff WHERE id = ?", [s1]), 0); // salesman not copied
    expect(app.login('sajjad', 'pass1234').roleName, DefaultRoles.owner); // same username and password
    app.db.raw.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a salesman works in the other business only when the owner ticks it', () async {
    final dir = Directory.systemTemp.createTempSync('zdm-biz3');
    final app = await AppState.open(dir.path);
    final sys = Actor.system();
    app.core.users.create(sys, username: 'sajjad', displayName: 'Sajjad', role: DefaultRoles.owner, password: 'pass1234');
    final st = app.core.staff.create(sys, name: 'Bilal', kind: 'salesman');
    final bilal = app.core.users.create(sys, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.salesman, password: 'bilal123', staffId: st);
    await app.addBusiness('Shop Two');
    app.core.users.create(sys, username: 'boss2', displayName: 'Boss two', role: DefaultRoles.owner, password: 'other123');
    await app.switchBusiness('b1');
    app.login('sajjad', 'pass1234');
    await app.switchBusiness('b2');
    expect(app.db.intOf("SELECT COUNT(*) FROM users WHERE username = 'bilal'"), 0); // not ticked: not there
    await app.switchBusiness('b1');
    app.login('sajjad', 'pass1234');
    app.setUserInBusiness(bilal, 'b2', true);
    await app.switchBusiness('b2');
    expect(app.login('bilal', 'bilal123').displayName, 'Bilal');
    expect(app.db.intOf('SELECT COUNT(*) FROM staff WHERE id = ?', [st]), 1);
    app.logout();
    await app.switchBusiness('b1');
    app.login('sajjad', 'pass1234');
    app.setUserInBusiness(bilal, 'b2', false);
    await app.switchBusiness('b2');
    expect(() => app.login('bilal', 'bilal123'), throwsA(anything));
    app.db.raw.dispose();
    dir.deleteSync(recursive: true);
  });
}
