import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  late World w;
  late StaffService staff;
  late String id;
  int bal(String a) => w.core.ledger.balance(a);
  setUp(() {
    w = World();
    staff = w.core.staff;
    id = staff.create(w.owner, name: 'Asif', kind: 'helper', salary: w.rs(30000));
  });
  void give(int r) => staff.giveMoney(w.owner, staffId: id, amount: w.rs(r));
  void pay(String month, int salary, int paid) =>
      staff.paySalary(w.owner, staffId: id, period: month, salary: w.rs(salary), paid: w.rs(paid));

  test('money given in the month is cut from the salary by itself', () {
    give(5000);
    give(3000);
    expect(staff.khataBalance(id), -w.rs(8000));
    expect(bal(Acc.salaries), 0); // an advance is not an expense yet
    expect(() => pay('2026-12', 30000, 30000), throwsA(isA<ValidationError>()));
    pay('2026-12', 30000, 22000);
    expect(staff.khataBalance(id), 0);
    expect(staff.advanceBalance(id), 0);
    expect(bal(Acc.salaries), w.rs(30000));
    expect(bal(Acc.cash), -w.rs(30000));
    expect(staff.salaryRecorded(id, '2026-12'), w.rs(30000));
    final st = staff.statement(id);
    expect([for (final r in st) (r['earned'], r['given'], r['balance'])], [
      (0, w.rs(5000), -w.rs(5000)), (0, w.rs(3000), -w.rs(8000)), (w.rs(30000), w.rs(22000), 0),
    ]);
  });

  test('taking more than the salary, or paying part of it, carries on', () {
    give(35000);
    pay('2026-11', 30000, 0);
    expect(staff.khataBalance(id), -w.rs(5000));
    pay('2026-12', 30000, 20000);
    expect(staff.khataBalance(id), w.rs(5000));
    give(6000); // clears the 5,000 we owe, 1,000 is a new advance
    expect((staff.payable(id), staff.advanceBalance(id)), (0, w.rs(1000)));
    expect(bal(Acc.cash), -w.rs(61000));
  });

  test('wrong entries are deleted newest first; staff without the right cannot', () {
    give(5000);
    pay('2026-12', 30000, 25000);
    final st = staff.statement(id);
    expect(() => staff.cancelEntry(w.owner, st[0]['id'] as String, 'mistake'), throwsA(isA<ValidationError>()));
    expect(() => staff.cancelEntry(w.role('Salesman'), st[1]['id'] as String, 'mistake'), throwsA(isA<PermissionDenied>()));
    expect(staff.khataBalance(id), 0);
    staff.cancelEntry(w.owner, st[1]['id'] as String, 'mistake');
    expect(staff.khataBalance(id), -w.rs(5000));
    expect(staff.salaryRecorded(id, '2026-12'), 0);
    staff.cancelEntry(w.owner, st[0]['id'] as String, 'mistake');
    expect((staff.khataBalance(id), bal(Acc.cash), bal(Acc.salaries)), (0, 0, 0));
    expect(staff.statement(id).last['balance'], 0);
    expect(staff.statement(id).where((r) => r['can_delete'] == true), isEmpty);
  });

  test('fresh start clears staff khata and keeps customers udhaar; work goes on after it', () {
    final c = w.core;
    final shop = w.customer('Ali', openingRs: 700);
    final sup = c.suppliers.create(w.owner, name: 'Pepsi Co', openingBalance: w.rs(900));
    give(4000);
    c.stock.resetStockAndProfit(w.owner);
    w.clock.advance(const Duration(minutes: 1));
    expect((staff.khataBalance(id), c.suppliers.balance(sup), bal(Acc.cash)), (0, 0, 0));
    expect(c.customers.balance(shop), w.rs(700));
    expect(staff.statement(id).last['balance'], 0);
    expect(() => staff.cancelEntry(w.owner, staff.statement(id).first['id'] as String, 'mistake'), throwsA(isA<ValidationError>()));
    final p = w.product('Pepsi');
    c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'N-1', warehouseId: w.warehouse,
        lines: [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 5, price: w.rs(100))]);
    c.purchases.cancelPurchase(w.owner, c.purchases.purchases().first['id'] as String, 'mistake');
    expect((c.suppliers.balance(sup), c.stock.inventoryValue(), bal(Acc.inventory)), (0, 0, 0));
    give(1000);
    pay('2026-12', 30000, 29000);
    expect(staff.khataBalance(id), 0);
  });

  test('salary and advance from the older version are counted', () {
    staff.transaction(w.owner, staffId: id, kind: 'advance', amount: w.rs(2000));
    staff.transaction(w.owner, staffId: id, kind: 'salary', amount: w.rs(10000), period: '2026-12');
    expect(staff.salaryRecorded(id, '2026-12'), w.rs(10000));
    expect(staff.khataBalance(id), -w.rs(2000));
    pay('2026-12', 20000, 18000);
    expect(staff.khataBalance(id), 0);
    expect(staff.statement(id)[1]['given'], w.rs(10000));
  });
}
