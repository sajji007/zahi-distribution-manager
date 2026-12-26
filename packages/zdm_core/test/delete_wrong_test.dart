import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

/// 1.4.23: the Owner/Admin deletes a wrong khata discount, sale return,
/// return advance or opening balance; everything is as if it was never made.
void main() {
  late World w;
  late ZdmCore c;
  late String p, shop;
  int khata() => c.customers.balance(shop);
  int cash() => c.ledger.balance(Acc.cash);
  int profit() => c.ledger.profitLoss(from: c.ctx.today(), to: c.ctx.today()).netProfit;
  void tick([Duration d = const Duration(minutes: 1)]) => w.clock.advance(d);
  String note(num rs) => c.sales.creditNote(w.owner, customerId: shop, amount: w.rs(rs), reason: 'old balance');
  String sell(int n) => c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
      lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: n)], payments: []);
  String back(String inv, int n, {String how = 'credit_note', String condition = 'good'}) =>
      c.sales.salesReturn(w.owner, invoiceId: inv, reason: 'Extra goods', settlement: how,
          lines: [(invoiceLineId: c.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv])!['id'] as String, baseQty: n, condition: condition)]);
  List<Object?> types() => [for (final r in c.team.activity(w.owner, from: '2026-01-01', to: '2027-12-31')) r['type']];
  void booksRight() {
    expect(c.stock.inventoryValue(), c.ledger.balance(Acc.inventory));
    final rows = c.customers.statement(shop);
    expect(rows.last['balance'], khata());
  }

  setUp(() {
    w = World();
    c = w.core;
    p = w.product('Milk');
    w.opening(p, 100);
    shop = w.customer('Ali', openingRs: 50000);
  });

  test('khata discount: deleted, the khata and the profit of its own day are back', () {
    final day = c.ctx.today(), before = profit();
    final id = note(5000);
    expect((khata(), profit()), (w.rs(45000), before - w.rs(5000)));
    expect(types(), contains('credit_note'));
    tick(const Duration(days: 2));
    c.sales.deleteCreditNote(w.owner, id, 'wrong entry');
    expect(khata(), w.rs(50000));
    expect((c.ledger.profitLoss(from: day, to: day).netProfit, profit()), (before, 0));
    expect(types(), isNot(contains('credit_note')));
    expect(c.customers.statement(shop).length, 2); // opening row + opening balance
    booksRight();
    final log = c.team.changes(w.owner).firstWhere((r) => r['action'] == 'khata_discount.delete');
    expect(log['details'], allOf(contains('Ali'), contains('${w.rs(5000)}'), contains('wrong entry')));
    expect(() => c.sales.deleteCreditNote(w.owner, id, 'again'), throwsA(isA<ValidationError>()));
  });

  test('khata discount from before a fresh start: khata right again, today\'s profit and cash not touched', () {
    final id = note(5000), edited = note(700);
    tick();
    c.stock.freshStart(w.owner);
    tick();
    expect((khata(), profit(), cash()), (w.rs(44300), 0, 0));
    c.sales.deleteCreditNote(w.owner, id, 'wrong entry');
    expect((khata(), profit(), cash()), (w.rs(49300), 0, 0));
    c.sales.deleteCreditNote(w.owner, edited, 'wrong amount', newAmount: w.rs(200));
    expect((khata(), profit(), cash()), (w.rs(49800), 0, 0));
    // The corrected one can be deleted too.
    c.sales.deleteCreditNote(w.owner, c.db.one('SELECT id FROM credit_notes')!['id'] as String, 'not needed');
    expect((khata(), profit(), cash()), (w.rs(50000), 0, 0));
    booksRight();
  });

  test('a khata set to 0 by a fresh start stays 0', () {
    final id = note(5000);
    tick();
    c.stock.freshStart(w.owner, udhaar: true);
    tick();
    expect(khata(), 0);
    c.sales.deleteCreditNote(w.owner, id, 'wrong entry');
    c.customers.cancelOpening(w.owner, shop, 'wrong entry', newAmount: w.rs(10));
    expect((khata(), profit()), (0, 0));
    booksRight();
  });

  test('sale return: bill, khata, stock and profit as before it', () {
    final inv = sell(10);
    final was = (khata(), profit(), c.stock.onHand(p, w.warehouse), c.stock.inventoryValue());
    for (final how in ['credit_note', 'cash_refund', 'replacement']) {
      for (final cond in ['good', 'damaged']) {
        final money = cash();
        final r = back(inv, 4, how: how, condition: cond);
        tick();
        c.sales.deleteReturn(w.owner, r, 'wrong return');
        expect((khata(), profit(), c.stock.onHand(p, w.warehouse), c.stock.inventoryValue()), was, reason: '$how $cond');
        expect(cash(), money);
        booksRight();
      }
    }
    expect(c.db.one('SELECT returned_base_qty n FROM invoice_lines')!['n'], 0);
    for (final t in ['sales_returns', 'sales_return_lines', 'credit_notes', 'customer_refunds']) {
      expect(c.db.one('SELECT 1 FROM $t'), isNull, reason: t);
    }
    // The bill itself can be deleted again.
    c.sales.cancelInvoice(w.owner, inv, 'wrong bill');
    expect(khata(), w.rs(50000));
    expect(types(), isNot(contains('invoice')));
  });

  test('sale return: goods sold again cannot be taken out; a changed cost keeps the books right', () {
    final inv = sell(100);
    final r = back(inv, 5);
    sell(3);
    expect(() => c.sales.deleteReturn(w.owner, r, 'wrong return'),
        throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'goods_gone')));
    expect(khata(), greaterThan(0));
    w.opening(p, 10, costRs: 300);
    c.sales.deleteReturn(w.owner, r, 'wrong return');
    expect(c.stock.onHand(p, w.warehouse), 7);
    booksRight();
  });

  test('sale return and fresh start: today\'s profit stays', () {
    final inv = sell(10), early = back(inv, 2);
    tick();
    c.stock.freshStart(w.owner);
    tick();
    final late_ = back(inv, 3);
    expect(profit(), 0);
    w.opening(p, 20, costRs: 170); // the average cost changes
    final onHand = c.stock.onHand(p, w.warehouse), bal = khata();
    c.sales.deleteReturn(w.owner, late_, 'wrong return');
    c.sales.deleteReturn(w.owner, early, 'wrong return');
    expect((profit(), c.stock.onHand(p, w.warehouse)), (0, onHand - 5));
    expect(khata(), bal + 5 * w.rs(150));
    booksRight();
  });

  test('return from before a fresh start that set stock to 0 does not take new goods out', () {
    final inv = sell(10), r = back(inv, 4);
    tick();
    c.stock.freshStart(w.owner, stock: true);
    tick();
    w.opening(p, 50);
    c.sales.deleteReturn(w.owner, r, 'wrong return');
    expect((c.stock.onHand(p, w.warehouse), profit()), (50, 0));
    booksRight();
  });

  test('return advance and opening balance: delete and edit', () {
    c.customers.cancelOpening(w.owner, shop, 'wrong amount', newAmount: w.rs(5000));
    expect(khata(), w.rs(5000));
    c.customers.cancelOpening(w.owner, shop, 'wrong entry');
    expect((khata(), c.customers.opening(shop)), (0, null));
    c.sales.recordReceipt(w.owner, customerId: shop, amount: w.rs(900), method: 'cash');
    final r = c.sales.refundAdvance(w.owner, customerId: shop, amount: w.rs(400), reason: 'asked back');
    expect((khata(), cash()), (-w.rs(500), w.rs(500)));
    c.sales.deleteRefund(w.owner, r, 'wrong amount', newAmount: w.rs(300));
    expect((khata(), cash()), (-w.rs(600), w.rs(600)));
    c.sales.deleteRefund(w.owner, c.db.one('SELECT id FROM customer_refunds')!['id'] as String, 'wrong entry');
    expect((khata(), cash()), (-w.rs(900), w.rs(900)));
    booksRight();
  });

  test('only the Owner/Admin', () {
    final id = note(100);
    for (final role in ['Manager', 'Accountant', 'Salesman']) {
      final a = w.role(role);
      expect(() => c.sales.deleteCreditNote(a, id, 'wrong entry'), throwsA(isA<PermissionDenied>()), reason: role);
      expect(() => c.customers.cancelOpening(a, shop, 'wrong entry'), throwsA(isA<PermissionDenied>()), reason: role);
    }
  });

  test('a deleted recovery is not in the khata, also for a chosen range', () {
    final r = c.sales.recordReceipt(w.owner, customerId: shop, amount: w.rs(400), method: 'cash');
    tick(const Duration(days: 3));
    c.sales.cancelReceipt(w.owner, r, 'wrong entry');
    final part = c.customers.statement(shop, from: c.ctx.today());
    expect((part.length, part.single['balance']), (1, w.rs(50000)));
    booksRight();
  });

  test('deleting an old supplier payment when only cash was set to 0', () {
    final sup = c.suppliers.create(w.owner, name: 'KB', openingBalance: w.rs(5000));
    final a = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(1000), method: 'cash');
    tick();
    c.stock.freshStart(w.owner, supplier: false);
    tick();
    c.suppliers.cancelPayment(w.owner, a, 'wrong entry');
    expect((c.suppliers.balance(sup), cash()), (w.rs(5000), 0));
    expect(c.suppliers.statement(sup).last['balance'], w.rs(5000));
  });
}
