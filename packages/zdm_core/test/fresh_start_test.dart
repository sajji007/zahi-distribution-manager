import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('fresh start keeps customers with route and credit limit, everything else goes to zero', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi 1.5L');
    w.opening(p, 50);
    final rid = c.routes.createRoute(w.owner, name: 'Monday');
    final shop = w.customer('Ali Store', openingRs: 2000);
    c.db.exec('UPDATE customers SET credit_limit = 500000 WHERE id = ?', [shop]);
    c.routes.setVisitSequence(w.owner, rid, [shop]);
    c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 5)], payments: []);
    expect(c.ledger.customerBalance(shop), greaterThan(0));

    c.setup.freshStartKeepCustomers(w.owner);

    expect(c.db.intOf('SELECT COUNT(*) FROM products'), 0);
    expect(c.db.intOf('SELECT COUNT(*) FROM invoices'), 0);
    expect(c.db.intOf('SELECT COUNT(*) FROM stock_balances'), 0);
    expect(c.ledger.customerBalance(shop), 0);
    final row = c.db.one('SELECT * FROM customers WHERE id = ?', [shop])!;
    expect(row['route_id'], rid);
    expect(row['credit_limit'], 500000);
    // Selling starts again from bill 1.
    final p2 = w.product('Lays 50g', sku: 'L50');
    w.opening(p2, 10);
    final inv = c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p2, unitId: w.baseUnit(p2), qty: 1)], payments: []);
    expect(c.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [inv])!['invoice_no'], endsWith('000001'));
  });
}
