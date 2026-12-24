import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  late World w;
  late ZdmCore c;
  late String p, shop;
  String sell(int n) => c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
      lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: n)], payments: []);
  void back(String inv, int n, {String how = 'credit_note'}) => c.sales.salesReturn(w.owner, invoiceId: inv, reason: 'Extra goods', settlement: how,
      lines: [(invoiceLineId: c.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv])!['id'] as String, baseQty: n, condition: 'good')]);
  String? total(PrintDoc d, String label) => d.totals.where((t) => t.label == label).firstOrNull?.value;

  setUp(() {
    w = World();
    c = w.core;
    p = w.product('Milk');
    w.opening(p, 100);
    shop = w.customer('Ali');
  });

  test('5 of 10 returned: khata halves, stock comes back, the bill shows it', () {
    final inv = sell(10);
    final bill = c.customers.balance(shop);
    expect(total(c.printing.invoice(w.owner, inv), 'Goods returned'), isNull);
    back(inv, 5);
    expect(c.customers.balance(shop), bill ~/ 2);
    expect(c.stock.onHand(p, w.warehouse), 95);
    final d = c.printing.invoice(w.owner, inv);
    expect(d.lines.single.name, contains('(5 '));
    expect(d.lines.single.name, contains('returned)'));
    expect(total(d, 'Total'), Money.format(bill));
    expect(total(d, 'Bill after return'), Money.format(bill ~/ 2));
    expect(total(d, 'Total balance'), Money.format(bill ~/ 2));
  });

  test('money refunded: khata is unchanged and the printed balance agrees', () {
    final inv = sell(10);
    final bill = c.customers.balance(shop);
    c.sales.recordReceipt(w.owner, customerId: shop, amount: bill, method: 'cash');
    back(inv, 5, how: 'cash_refund');
    expect(c.customers.balance(shop), 0);
    final d = c.printing.invoice(w.owner, inv);
    expect(total(d, 'Money refunded'), Money.format(bill ~/ 2));
    expect(total(d, 'Bill after return'), Money.format(bill ~/ 2));
  });

  test("a return on a bill from before the fresh start does not change today's profit", () {
    final inv = sell(10);
    final bill = c.customers.balance(shop);
    w.clock.advance(const Duration(minutes: 1));
    c.stock.freshStart(w.owner);
    w.clock.advance(const Duration(minutes: 1));
    int profit() => c.ledger.profitLoss(from: c.ctx.today(), to: c.ctx.today()).netProfit;
    final before = profit(), stock = c.stock.onHand(p, w.warehouse);
    back(inv, 5);
    expect(profit(), before);
    expect(c.customers.balance(shop), bill ~/ 2);
    expect(c.stock.onHand(p, w.warehouse), stock + 5);
  });
}
