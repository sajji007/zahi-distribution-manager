import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  late World w;
  late ZdmCore c;
  late String sup;
  int cash() => c.ledger.balance(Acc.cash);
  int owed() => c.suppliers.balance(sup);
  void tick() => w.clock.advance(const Duration(minutes: 1));

  setUp(() {
    w = World();
    c = w.core;
    sup = c.suppliers.create(w.owner, name: 'KB', openingBalance: w.rs(5000));
  });

  test('deleting or editing a supplier payment from before the fresh start brings nothing back', () {
    final a = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(3000), method: 'cash');
    final b = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(1000), method: 'cash');
    tick();
    c.stock.freshStart(w.owner);
    tick();
    expect((owed(), cash()), (0, 0));
    c.suppliers.cancelPayment(w.owner, a, 'wrong');
    expect((owed(), cash()), (0, 0));
    expect(c.suppliers.statement(sup), isEmpty);

    final j = c.db.one('SELECT journal_id FROM supplier_payments WHERE id = ?', [b])!['journal_id'] as String;
    late String n;
    c.suppliers.cancelPayment(w.owner, b, 'wrong');
    c.ledger.remake(j, () => n = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(1500), method: 'cash'));
    expect((owed(), cash()), (0, 0));
    c.suppliers.cancelPayment(w.owner, n, 'wrong');
    expect((owed(), cash()), (0, 0));
    expect(c.suppliers.statement(sup), isEmpty);
  });

  test('a payment made after the fresh start still goes back to the khata when deleted', () {
    tick();
    c.stock.freshStart(w.owner);
    tick();
    final a = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(300), method: 'cash');
    expect((owed(), cash()), (-w.rs(300), -w.rs(300)));
    c.suppliers.cancelPayment(w.owner, a, 'wrong');
    expect((owed(), cash()), (0, 0));
    expect(c.db.one("SELECT 1 FROM journal_entries WHERE source_type LIKE 'old_money%'"), isNull);
  });

  test("an old recovery that is deleted changes the shop's udhaar, not today's cash", () {
    final shop = w.customer('Ali', openingRs: 1000);
    final r = c.sales.recordReceipt(w.owner, customerId: shop, amount: w.rs(400), method: 'cash');
    tick();
    c.stock.freshStart(w.owner);
    tick();
    expect((c.customers.balance(shop), cash()), (w.rs(600), 0));
    c.sales.cancelReceipt(w.owner, r, 'wrong');
    expect((c.customers.balance(shop), cash()), (w.rs(1000), 0));
  });

  test('the update puts right payments deleted in 1.4.17, once only', () {
    final a = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(3000), method: 'cash');
    tick();
    c.stock.freshStart(w.owner);
    tick();
    // A fresh start as 1.4.17 wrote it.
    c.db.exec("UPDATE journal_entries SET source_id = NULL WHERE source_type = 'balances_reset'");
    c.db.exec("DELETE FROM settings WHERE key = 'fresh_resets'");
    // As 1.4.17 did it: a plain reversal, nothing else.
    final j = c.db.one('SELECT journal_id FROM supplier_payments WHERE id = ?', [a])!['journal_id'] as String;
    final r = c.ledger.post(date: c.ctx.today(), sourceType: 'reversal', sourceId: j, sourceKey: 'reversal:$j', reversalOf: j, lines: [
      JLine.dr(Acc.cash, w.rs(3000)),
      JLine.cr(Acc.payable, w.rs(3000), partyType: 'supplier', partyId: sup),
    ]);
    c.db.exec('UPDATE journal_entries SET reversed_by = ? WHERE id = ?', [r, j]);
    tick();
    c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(50), method: 'cash');
    expect((owed(), cash()), (w.rs(2950), w.rs(2950)));
    expect(c.ledger.repairOldMoney(), 1);
    expect((owed(), cash()), (-w.rs(50), -w.rs(50)));
    expect(c.ledger.repairOldMoney(), 0);
    ZdmCore.open(c.db, clock: w.clock);
    expect((owed(), cash()), (-w.rs(50), -w.rs(50)));
  });

  test('no repair when a second fresh start already cleared it', () {
    final a = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(3000), method: 'cash');
    tick();
    c.stock.freshStart(w.owner);
    tick();
    c.suppliers.cancelPayment(w.owner, a, 'wrong');
    tick();
    c.stock.freshStart(w.owner);
    tick();
    expect(c.ledger.repairOldMoney(), 0);
    expect((owed(), cash()), (0, 0));
  });
}
