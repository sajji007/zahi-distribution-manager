import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  late World w;
  late ZdmCore c;
  setUp(() {
    w = World();
    c = w.core;
  });
  int profit() => c.ledger.profitLoss(from: '2026-01-01', to: '2026-12-31').netProfit;
  void balanced() {
    final t = c.ledger.trialBalance();
    int sum(String k) => t.fold(0, (a, r) => a + (r[k] as int));
    expect(sum('debit'), sum('credit'));
  }

  Matcher refused(String code) => throwsA(isA<ValidationError>().having((e) => e.code, 'code', code));

  group('real cash and bank', () {
    test('the app shows the typed amounts and profit stays', () {
      final n = c.settle.setRealMoney(w.owner, {'cash': w.rs(30000), 'bank': w.rs(100000), 'jazzcash': 0});
      expect(n, 2);
      final d = c.reports.dashboard(w.owner);
      expect((d['cash_in_hand'], d['bank_and_wallets']), (w.rs(30000), w.rs(100000)));
      expect(profit(), 0);
      // Again with less cash: only the difference moves.
      expect(c.settle.setRealMoney(w.owner, {'cash': w.rs(29500), 'bank': w.rs(100000)}), 1);
      expect((c.settle.money('cash'), profit()), (w.rs(29500), 0));
      balanced();
    });

    test('money short or extra counts in profit, and a wrong entry can be deleted', () {
      c.settle.setRealMoney(w.owner, {'cash': w.rs(1000)});
      c.settle.setRealMoney(w.owner, {'cash': w.rs(900)}, inProfit: true, note: 'lost');
      expect(profit(), -w.rs(100));
      final e = c.settle.entries().first;
      expect((e['type'], e['amount']), ('money_set', -w.rs(100)));
      c.settle.delete(w.owner, e['id'] as String, 'wrong');
      expect((c.settle.money('cash'), profit(), c.settle.entries().length), (w.rs(1000), 0, 1));
      expect(() => c.settle.delete(w.owner, e['id'] as String, 'wrong'), refused('not_found'));
      balanced();
    });

    test('a bank payment to a supplier comes out of the bank only', () {
      c.settle.setRealMoney(w.owner, {'cash': w.rs(30000), 'bank': w.rs(100000)});
      final s = c.suppliers.create(w.owner, name: 'S', openingBalance: w.rs(50000));
      c.suppliers.pay(w.owner, supplierId: s, amount: w.rs(40000), method: 'bank');
      c.suppliers.pay(w.owner, supplierId: s, amount: w.rs(10000), method: 'cash');
      expect((c.settle.money('cash'), c.settle.money('bank'), c.suppliers.balance(s)), (w.rs(20000), w.rs(60000), 0));
    });

    test('minus amounts and other roles are refused', () {
      expect(() => c.settle.setRealMoney(w.owner, {'cash': -1}), refused('negative'));
      for (final r in ['Manager', 'Accountant', 'Salesman']) {
        expect(() => c.settle.setRealMoney(w.role(r), {'cash': 5}), throwsA(anything), reason: r);
        expect(() => c.settle.countCash(w.role(r), 5), throwsA(anything), reason: r);
      }
      expect(c.settle.money('cash'), 0);
    });
  });

  group('supplier old balance', () {
    test('is set on an old supplier, changed and taken away; cash and profit stay', () {
      final s = c.suppliers.create(w.owner, name: 'S');
      c.suppliers.setOpening(w.owner, s, w.rs(50000));
      expect((c.suppliers.balance(s), c.suppliers.opening(s)!['amount']), (w.rs(50000), w.rs(50000)));
      c.suppliers.pay(w.owner, supplierId: s, amount: w.rs(5000), method: 'cash');
      c.suppliers.setOpening(w.owner, s, w.rs(40000));
      expect(c.suppliers.balance(s), w.rs(35000));
      expect(c.suppliers.statement(s).last['balance'], w.rs(35000));
      expect(c.suppliers.statement(s).where((r) => r['source_type'] == 'opening_supplier').length, 1);
      c.suppliers.setOpening(w.owner, s, 0);
      expect((c.suppliers.balance(s), c.suppliers.opening(s)), (-w.rs(5000), null));
      expect((c.ledger.balance(Acc.cash), profit()), (-w.rs(5000), 0));
      balanced();
    });

    test('after a fresh start the same old balance can be entered again', () {
      final s = c.suppliers.create(w.owner, name: 'S', openingBalance: w.rs(700));
      w.clock.advance(const Duration(minutes: 1));
      c.stock.freshStart(w.owner, sales: true, supplier: true, cash: true, staff: true);
      expect((c.suppliers.balance(s), c.suppliers.opening(s)), (0, null));
      w.clock.advance(const Duration(minutes: 1));
      c.suppliers.setOpening(w.owner, s, w.rs(700));
      expect((c.suppliers.balance(s), c.suppliers.statement(s).last['balance']), (w.rs(700), w.rs(700)));
      balanced();
    });
  });

  group('khata settlement', () {
    test('customer down and up, with the difference in profit', () {
      final id = w.customer('Ali', openingRs: 10300);
      final down = c.settle.settleCustomer(w.owner, id, w.rs(10000), 'agreed');
      expect((c.customers.balance(id), profit()), (w.rs(10000), -w.rs(300)));
      c.settle.settleCustomer(w.owner, id, w.rs(10500), 'his book');
      expect((c.customers.balance(id), profit()), (w.rs(10500), w.rs(200)));
      expect(c.customers.statement(id).last['balance'], w.rs(10500));
      c.settle.delete(w.owner, down, 'wrong');
      expect((c.customers.balance(id), profit()), (w.rs(10800), w.rs(500)));
      expect(c.customers.statement(id).last['balance'], w.rs(10800));
      expect(() => c.settle.settleCustomer(w.owner, id, w.rs(10800), 'same'), refused('no_change'));
      expect(() => c.settle.settleCustomer(w.owner, id, 0, ''), refused('reason_required'));
      expect(c.settle.entries(type: 'settlement').single['party'], 'Ali');
      final act = c.team.activity(w.owner, from: '2026-12-12', to: '2026-12-12').where((r) => r['type'] == 'settlement');
      expect(act.length, 1);
      balanced();
    });

    test('staff both ways, across zero, and deleted again', () {
      final s = c.staff.create(w.owner, name: 'Bilal', kind: 'salesman', salary: w.rs(20000));
      c.staff.giveMoney(w.owner, staffId: s, amount: w.rs(1000));
      final up = c.settle.settleStaff(w.owner, s, w.rs(200), 'agreed');
      expect((c.staff.khataBalance(s), c.staff.advanceBalance(s), c.staff.payable(s)), (w.rs(200), 0, w.rs(200)));
      expect(profit(), -w.rs(1200));
      final row = c.staff.statement(s).last;
      expect((row['balance'], row['given'], row['earned'], row['can_delete']), (w.rs(200), 0, w.rs(1200), true));
      c.settle.settleStaff(w.owner, s, -w.rs(500), 'agreed');
      expect((c.staff.khataBalance(s), c.staff.advanceBalance(s), c.staff.payable(s)), (-w.rs(500), w.rs(500), 0));
      expect(() => c.settle.delete(w.owner, up, 'wrong'), refused('used_later'));
      expect(c.staff.khataBalance(s), -w.rs(500));
      c.settle.delete(w.owner, c.settle.entries().first['id'] as String, 'wrong');
      c.settle.delete(w.owner, up, 'wrong');
      expect((c.staff.khataBalance(s), profit()), (-w.rs(1000), 0));
      balanced();
    });

    test('deleting one from before a fresh start changes nothing today', () {
      final id = w.customer('Ali', openingRs: 1000);
      final e = c.settle.settleCustomer(w.owner, id, w.rs(900), 'agreed');
      w.clock.advance(const Duration(minutes: 1));
      c.stock.freshStart(w.owner, sales: true, udhaar: true);
      w.clock.advance(const Duration(minutes: 1));
      c.settle.delete(w.owner, e, 'wrong');
      expect((c.customers.balance(id), profit()), (0, 0));
      balanced();
    });
  });

  test('night count: kept with its difference, the app changes only when asked', () {
    c.settle.setRealMoney(w.owner, {'cash': w.rs(25000)});
    expect(c.settle.countCash(w.owner, w.rs(24500)), -w.rs(500));
    expect((c.settle.money('cash'), profit()), (w.rs(25000), 0));
    expect(c.settle.countCash(w.owner, w.rs(24500), fix: true), -w.rs(500));
    expect((c.settle.money('cash'), profit()), (w.rs(24500), -w.rs(500)));
    expect(c.settle.countCash(w.owner, w.rs(24500), fix: true), 0);
    final all = c.settle.cashCounts();
    expect([for (final r in all) r['fixed']], [false, true, false]);
    expect((all.last['app'], all.last['counted']), (w.rs(25000), w.rs(24500)));
    balanced();
  });

  test('late shops: days from the last payment, or from when the udhaar began', () {
    final ali = w.customer('Ali', openingRs: 1000), noor = w.customer('Noor', openingRs: 500), clear = w.customer('Clear', openingRs: 100);
    c.sales.recordReceipt(w.owner, customerId: clear, amount: w.rs(100), method: 'cash');
    w.clock.advance(const Duration(days: 10));
    final r = c.sales.recordReceipt(w.owner, customerId: noor, amount: w.rs(100), method: 'cash');
    // Paid everything long ago and took goods again today: not late.
    c.settle.settleCustomer(w.owner, clear, w.rs(50), 'new udhaar');
    w.clock.advance(const Duration(days: 6));
    expect(c.reports.lateDays, 15);
    final late = c.reports.latePayers(w.owner);
    expect([for (final x in late) (x['customer'], x['days'], x['last_paid'])], [('Ali', 16, null)]);
    expect([for (final x in c.reports.latePayers(w.owner, days: 5)) x['customer']], ['Ali', 'Noor', 'Clear']);
    // A deleted payment does not count.
    c.sales.cancelReceipt(w.owner, r, 'wrong');
    expect([for (final x in c.reports.latePayers(w.owner)) x['id']], [ali, noor]);
    expect(() => c.reports.latePayers(w.role('Salesman')), throwsA(anything));
  });

  test('every new part has its own switch', () {
    for (final f in ['bank_card', 'real_money', 'supplier_old_balance', 'khata_settlement', 'cash_count', 'late_payers']) {
      expect(c.setup.featureOn(f), isTrue, reason: f);
      c.setup.setFeature(w.owner, f, false);
      expect(c.setup.featureOn(f), isFalse, reason: f);
    }
  });
}
