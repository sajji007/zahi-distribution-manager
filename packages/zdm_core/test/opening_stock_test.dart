import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

/// Old godown stock (his ask, after 1.4.23): cash, supplier khata and profit
/// stay as they are, and a wrong figure can be put right.
void main() {
  late World w;
  late ZdmCore c;
  late String milk, soap;
  int profit() => c.ledger.profitLoss(from: c.ctx.today(), to: c.ctx.today()).netProfit;
  (int, int, int, int) rest() => (c.ledger.balance(Acc.cash), c.ledger.balance(Acc.bank), c.ledger.balance(Acc.payable), profit());
  int set(String p, int qty, {num rate = 0, int per = 1}) => c.stock.setOpeningStock(w.owner,
      locationId: w.warehouse, lines: [(productId: p, realQty: qty, rate: w.rs(rate), per: per)]);
  void booksRight() => expect(c.stock.inventoryValue(), c.ledger.balance(Acc.inventory));

  setUp(() {
    w = World();
    c = w.core;
    milk = w.product('Milk', costRs: 200, priceRs: 230);
    soap = w.product('Soap', costRs: 30, priceRs: 40);
  });

  test('stock goes to the real figure, up and down, and nothing else moves', () {
    final before = rest();
    expect(set(milk, 100, rate: 200), 1);
    expect((c.stock.onHand(milk, w.warehouse), c.stock.inventoryValue(), rest()), (100, w.rs(20000), before));
    expect(set(milk, 100, rate: 200), 0); // same figure again: nothing is added twice
    expect(set(milk, 80), 1); // typed too much before; no rate needed to take off
    expect((c.stock.onHand(milk, w.warehouse), c.stock.inventoryValue(), rest()), (80, w.rs(16000), before));
    set(milk, 0);
    expect((c.stock.onHand(milk, w.warehouse), c.stock.inventoryValue(), rest()), (0, 0, before));
    booksRight();
  });

  test('carton rate keeps the exact value; the sale then shows the true profit', () {
    set(soap, 7 * 12 + 5, rate: 350, per: 12);
    expect(c.stock.inventoryValue(), Money.mulDiv(w.rs(350), 89, 12));
    final shop = w.customer('Ali');
    c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: soap, unitId: w.baseUnit(soap), qty: 12)]);
    expect((profit() - w.rs(480 - 350)).abs(), lessThan(100));
    booksRight();
  });

  test('after a fresh start, with sales in between', () {
    w.opening(milk, 50, costRs: 200);
    w.clock.advance(const Duration(minutes: 1));
    c.stock.freshStart(w.owner, stock: true);
    w.clock.advance(const Duration(minutes: 1));
    expect(c.stock.onHand(milk, w.warehouse), 0);
    set(milk, 60, rate: 200);
    c.sales.createInvoice(w.owner, customerId: w.customer('Ali'), kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: milk, unitId: w.baseUnit(milk), qty: 10)]);
    final p = profit();
    set(milk, 45, rate: 200);
    expect((c.stock.onHand(milk, w.warehouse), profit(), p), (45, w.rs(300), w.rs(300)));
    booksRight();
  });

  test('needs a rate, all or nothing, and only Owner/Admin', () {
    expect(() => c.stock.setOpeningStock(w.owner, locationId: w.warehouse, lines: [
          (productId: milk, realQty: 10, rate: w.rs(200), per: 1),
          (productId: soap, realQty: 10, rate: 0, per: 1),
        ]), throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'rate_required')));
    expect(c.stock.onHand(milk, w.warehouse), 0);
    expect(() => set(milk, -1), throwsA(isA<ValidationError>()));
    for (final r in [DefaultRoles.manager, DefaultRoles.salesman]) {
      expect(() => c.stock.setOpeningStock(w.role(r), locationId: w.warehouse, lines: const []), throwsA(isA<ZdmException>()));
    }
  });

  test('bank on the dashboard: Owner/Admin only', () {
    c.ledger.manualJournal(w.owner, date: c.ctx.today(), memo: 'x', lines: [JLine.dr(Acc.bank, 500), JLine.dr(Acc.jazzcash, 70), JLine.cr(Acc.cash, 570)]);
    final d = c.reports.dashboard(w.owner);
    expect((d['bank_balance'], d['wallets_balance'], d['bank_and_wallets'], d['cash_in_hand']), (500, 70, 570, -570));
    expect(c.reports.dashboard(w.role(DefaultRoles.manager)).containsKey('bank_and_wallets'), isFalse);
  });
}
