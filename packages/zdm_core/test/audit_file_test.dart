import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('audit file: opens without a code, traces profit, holds no secrets', () {
    final w = World();
    final c = w.core;
    final uid = c.users.create(w.owner, username: 'owner', displayName: 'Boss', role: DefaultRoles.owner, password: 'secret123');
    final boss = c.users.actorFor(uid);
    final p = w.product('Milk & <Tea>', costRs: 100, priceRs: 150);
    w.opening(p, 100);
    final shop = w.customer('=Ali Store', openingRs: 5000, mobile: '03001234567');
    c.sales.createInvoice(boss, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 10)]);
    c.sales.creditNote(boss, customerId: shop, amount: w.rs(2000), reason: 'settled');
    final sheets = {for (final s in AuditFile(c).sheets(boss)) s.name: s};

    // Profit: 500 on the bill, 2,000 off by the khata discount, and its line shows who and why.
    Row item(String n) => sheets['Summary']!.rows.firstWhere((r) => r['Item'] == n);
    expect(item('Net profit')['Amount'], w.rs(-1500));
    expect(item('Returns and khata discount')['Note'], contains('2,000'));
    final line = sheets['Profit lines']!.rows.first;
    expect((line['Effect on profit'], line['Party'], line['By']), (w.rs(-2000), '=Ali Store', 'Boss'));
    expect(sheets['Profit lines']!.rows.fold<int>(0, (a, r) => a + (r['Effect on profit'] as int)), w.rs(-1500));
    for (final k in ['Total debit and total credit', 'Customer khatas and their account', 'Stock value and its account']) {
      expect(item(k)['Note'], 'OK', reason: k);
    }
    expect(sheets['Customer khata']!.rows.last['Balance'], w.rs(4500));
    expect(sheets['Khata discount']!.rows.single['Reason'], 'settled');

    // A normal Excel file; text stays text and nothing private is inside.
    final bytes = AuditFile(c).build(boss);
    final zip = ZipDecoder().decodeBytes(bytes);
    final all = [for (final f in zip) utf8.decode(f.content as List<int>)].join();
    expect(all, contains('Milk &amp; &lt;Tea&gt;'));
    expect(all, contains('=Ali Store'));
    expect(all, isNot(contains('<f>')));
    for (final x in ['03001234567', 'password', c.db.scalar<String>('SELECT password_hash FROM users WHERE id = ?', [uid])!]) {
      expect(all.contains(x), isFalse, reason: x);
    }
    expect(readSheet(Uint8List.fromList(bytes)).first.first, 'Item');
    if (Platform.environment['OUT'] case final out?) File('$out/audit.xlsx').writeAsBytesSync(bytes);

    expect(() => AuditFile(c).build(w.role(DefaultRoles.manager)), throwsA(isA<ZdmException>()));
    expect(() => AuditFile(c).build(w.role(DefaultRoles.accountant)), throwsA(isA<ZdmException>()));
  });

  test('audit file of an empty business', () {
    final w = World();
    expect(AuditFile(w.core).build(w.owner), isNotEmpty);
  });
}
