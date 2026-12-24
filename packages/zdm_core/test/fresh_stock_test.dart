import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

/// Fresh start (1.4.18): udhaar, products and the stock with its cost stay;
/// sales, profit, supplier payments, cash and bank are cleared.
void main() {
  late World w;
  late ZdmCore c;
  late String p, shop, sup, unit;
  void later() => w.clock.advance(const Duration(minutes: 1));
  int profit() => c.ledger.profitLoss(from: c.ctx.today(), to: c.ctx.today()).netProfit;
  String sell(int qty) => c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
      lines: [SaleLineInput(productId: p, unitId: unit, qty: qty)]);
  String buy(int qty, int rate, String no) => c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: no, warehouseId: w.warehouse,
      lines: [PurchaseLineInput(productId: p, unitId: unit, qty: qty, price: w.rs(rate))]);

  setUp(() {
    w = World();
    c = w.core;
    p = w.product('Feed', costRs: 100, priceRs: 150);
    unit = w.baseUnit(p);
    shop = w.customer('Ali', openingRs: 1000);
    sup = c.suppliers.create(w.owner, name: 'Mill');
    buy(10, 100, 'A');
    buy(10, 120, 'B'); // average 110
    c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(500), method: 'cash');
  });

  test('stock stays with its cost, the rest is cleared, and the next sale shows its right profit', () {
    sell(10);
    later();
    final udhaar = c.customers.balance(shop);
    final product = c.db.one('SELECT * FROM products WHERE id = ?', [p]);
    final customer = c.db.one('SELECT * FROM customers WHERE id = ?', [shop]);
    c.stock.freshStart(w.owner);
    later();

    expect(c.stock.onHand(p, w.warehouse), 10);
    expect(c.stock.cost(p), (qty: 10, value: w.rs(1100)));
    expect(c.ledger.balance(Acc.inventory), w.rs(1100));
    expect(c.customers.balance(shop), udhaar);
    expect(c.db.one('SELECT * FROM products WHERE id = ?', [p]), product);
    expect(c.db.one('SELECT * FROM customers WHERE id = ?', [shop]), customer);
    expect((c.suppliers.balance(sup), c.ledger.balance(Acc.cash), profit()), (0, 0, 0));
    expect(c.suppliers.payments(), isEmpty);
    expect(c.suppliers.statement(sup), isEmpty);
    final d = c.reports.dashboard(w.owner);
    expect((d['sales_today'], d['sales_month'], d['invoices_today'], d['net_profit_month']), (0, 0, 0, 0));
    expect(c.reports.sales(w.owner, groupBy: 'day', from: c.ctx.today(), to: c.ctx.today()), isEmpty);
    // The old bill is still in the shop's khata.
    expect(c.customers.statement(shop).last['balance'], udhaar);
    expect(c.customers.openInvoices(shop), hasLength(1));

    sell(4);
    expect(profit(), w.rs(4 * (150 - 110)));
    expect(c.reports.dashboard(w.owner)['sales_today'], w.rs(600));
    expect(c.stock.cost(p), (qty: 6, value: w.rs(660)));
    expect(c.ledger.balance(Acc.inventory), w.rs(660));
    expect(c.reports.profitCheck(w.owner, from: c.ctx.today(), to: c.ctx.today()).single['cost_used'], w.rs(110));
  });

  test('a purchase after it can be deleted and the kept stock has the same cost again', () {
    later();
    c.stock.freshStart(w.owner);
    later();
    expect(c.stock.replayCost(p).value, w.rs(2200));
    final id = buy(20, 200, 'C');
    later();
    expect(c.suppliers.statement(sup).last['balance'], w.rs(4000));
    c.purchases.cancelPurchase(w.owner, id, 'mistake');
    expect(c.stock.cost(p), (qty: 20, value: w.rs(2200)));
    expect(c.ledger.balance(Acc.inventory), w.rs(2200));
    expect(c.suppliers.balance(sup), 0);
  });

  test('goods returned on an old bill come back at the cost of the stock on hand', () {
    final inv = sell(10);
    later();
    c.stock.freshStart(w.owner);
    later();
    final line = c.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv])!['id'] as String;
    c.sales.salesReturn(w.owner, invoiceId: inv, reason: 'not sold', 
        lines: [(invoiceLineId: line, baseQty: 5, condition: 'good')]);
    expect(c.stock.cost(p), (qty: 15, value: w.rs(1650)));
    expect(c.ledger.balance(Acc.inventory), w.rs(1650));
    expect(profit(), 0);
  });

  test('only the owner can do it, and a second one works too', () {
    expect(() => c.stock.freshStart(w.role('Manager')), throwsA(isA<PermissionDenied>()));
    c.stock.freshStart(w.owner);
    later();
    sell(5);
    later();
    c.stock.freshStart(w.owner);
    later();
    expect((c.stock.onHand(p, w.warehouse), profit(), c.ledger.balance(Acc.inventory)), (15, 0, w.rs(1650)));
  });

  test('each tick clears only its own part', () {
    sell(10);
    c.sales.recordReceipt(w.owner, customerId: shop, amount: w.rs(300), method: 'cash');
    final emp = c.staff.create(w.owner, name: 'Asad', kind: 'helper', salary: w.rs(20000));
    c.staff.giveMoney(w.owner, staffId: emp, amount: w.rs(100));
    List<int> now() => [
          c.reports.dashboard(w.owner)['sales_today'] as int, profit(), c.suppliers.balance(sup), c.ledger.balance(Acc.cash),
          c.staff.khataBalance(emp), c.stock.onHand(p, w.warehouse), c.stock.inventoryValue(), c.ledger.balance(Acc.inventory),
          c.customers.balance(shop),
        ];
    void check(List<int> zero, void Function() run) {
      later();
      final want = now();
      for (final i in zero) {
        expect(want[i], isNot(0));
        want[i] = 0;
      }
      run();
      later();
      expect(now(), want);
    }

    Map<String, int> only({bool sales = false, bool supplier = false, bool cash = false, bool staff = false, bool stock = false, bool udhaar = false}) =>
        c.stock.freshStart(w.owner, sales: sales, supplier: supplier, cash: cash, staff: staff, stock: stock, udhaar: udhaar);
    expect(only, throwsA(isA<ValidationError>()));
    check([3], () => only(cash: true));
    // Only cash was cleared: deleting an old supplier payment leaves cash alone, the khata goes up again.
    final owed = c.suppliers.balance(sup);
    c.suppliers.cancelPayment(w.owner, c.suppliers.payments().single['id'] as String, 'wrong');
    expect((c.suppliers.balance(sup), c.ledger.balance(Acc.cash)), (owed + w.rs(500), 0));
    check([4], () => only(staff: true));
    check([2], () => only(supplier: true));
    check([0, 1], () => only(sales: true));
    check([5, 6, 7], () => only(stock: true));
    check([8], () => only(udhaar: true));
    expect(c.customers.openInvoices(shop), isEmpty);
    expect(() => c.stock.freshStart(w.owner, customers: true), throwsA(isA<ValidationError>()));
    c.stock.freshStart(w.owner, udhaar: true, customers: true);
    expect(c.customers.listFor(w.owner), isEmpty);
    expect(c.ledger.trialBalance().fold<int>(0, (a, r) => a + (r['debit'] as int) - (r['credit'] as int)), 0);
  });
}
