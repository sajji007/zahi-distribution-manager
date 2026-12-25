import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

/// Carton and piece in one product (1.4.21).
void main() {
  late World w;
  late ProductService ps;
  late String p, ctn, pc;
  void ids() {
    ctn = ps.carton(p)!['id'] as String;
    pc = w.baseUnit(p);
  }

  setUp(() {
    w = World();
    ps = w.core.products;
    p = w.product('Soap', costRs: 40, priceRs: 50, base: 'Piece');
    ps.setCarton(w.owner, p, pieces: 24, salePrice: w.rs(1100), purchasePrice: w.rs(1000));
    ids();
  });

  test('buying 2 cartons and 5 pieces adds 53 pieces and keeps the exact cost', () {
    final s = w.core.suppliers.create(w.owner, name: 'Maker');
    w.core.purchases.post(w.owner, supplierId: s, supplierInvoiceNo: '1', warehouseId: w.warehouse, lines: [
      PurchaseLineInput(productId: p, unitId: ctn, qty: 2, price: w.rs(1000)),
      PurchaseLineInput(productId: p, unitId: pc, qty: 5, price: 4167),
    ]);
    expect(w.core.stock.onHand(p, w.warehouse), 53);
    expect(ps.describeQty(p, 53), '2 ctn 5 pc');
    expect(w.core.stock.inventoryValue(), w.rs(2000) + 5 * 4167);
  });

  test('a bill with a carton and pieces uses both rates and takes the pieces', () {
    w.opening(p, 53, costRs: 40);
    final c = w.customer('Shop');
    final id = w.core.sales.createInvoice(w.owner, customerId: c, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: ctn, qty: 1), SaleLineInput(productId: p, unitId: pc, qty: 3)]);
    final inv = w.core.db.one('SELECT total FROM invoices WHERE id = ?', [id])!;
    expect(inv['total'], w.rs(1100 + 150));
    expect(w.core.stock.onHand(p, w.warehouse), 26);
    expect(w.core.db.one('SELECT SUM(cogs) c FROM invoice_lines WHERE invoice_id = ?', [id])!['c'], w.rs(27 * 40));
    final r = w.core.reports.sales(w.owner, groupBy: 'product', from: '2026-12-01', to: '2026-12-31').single;
    expect(ps.qtyText(r['product_id'], r['qty'] as int), '1 ctn 3 pc');
    expect(() => w.core.sales.createInvoice(w.owner, customerId: c, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: ctn, qty: 1), SaleLineInput(productId: p, unitId: pc, qty: 3)]), throwsA(isA<ValidationError>()));
  });

  test('empty carton rate is piece rate x count; a wholesale customer pays the carton rate too', () {
    final c = w.customer('Shop');
    w.core.db.exec("UPDATE customers SET price_tier = 'wholesale' WHERE id = ?", [c]);
    expect(ps.priceFor(p, ctn, customerId: c), w.rs(1100));
    w.core.db.exec('UPDATE products SET wholesale_price = ? WHERE id = ?', [w.rs(45), p]);
    expect(ps.priceFor(p, ctn, customerId: c), w.rs(45 * 24));
    ps.setCarton(w.owner, p, pieces: 24);
    expect(ps.priceFor(p, ctn), w.rs(1200));
  });

  test('changing the count leaves old bills and unsent phone sales as they were', () {
    w.opening(p, 100, costRs: 40);
    final c = w.customer('Shop');
    String sell(String u) => w.core.sales.createInvoice(w.owner, customerId: c, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: u, qty: 1)]);
    sell(ctn);
    ps.setCarton(w.owner, p, pieces: 30);
    final old = ctn;
    ids();
    expect(ctn, isNot(old));
    expect(ps.pickUnits(p).map((u) => u['factor']), [1, 30]);
    sell(old); // from a phone that has not synced yet: still 24
    expect(w.core.stock.onHand(p, w.warehouse), 52);
    expect(ps.describeQty(p, 52), '1 ctn 22 pc');
    ps.setCarton(w.owner, p, pieces: 24);
    expect(ps.carton(p)!['id'], old);
    expect(ps.carton(p)!['name'], 'Carton');
    ps.setCarton(w.owner, p, pieces: 0);
    expect(ps.carton(p), isNull);
    expect(ps.describeQty(p, 52), '52 Piece');
  });

  test('less than a carton left says so; the feature can be switched off', () {
    expect(ps.noFullCarton(p, 20), 'No full carton, only 20 pieces');
    expect(ps.noFullCarton(p, 24), isNull);
    w.core.setup.setFeature(w.owner, 'carton_piece', false);
    expect(ps.describeQty(p, 53), '53 Piece');
    expect(ps.pickUnits(p), hasLength(1));
    expect(ps.cartonProducts(), isEmpty);
    w.core.setup.setFeature(w.owner, 'carton_piece', true);
    expect(ps.cartonProducts(), {p});
  });

  test('a product counted in cartons cannot get a carton inside it', () {
    final x = w.product('Old', base: 'CORTON');
    expect(() => ps.setCarton(w.owner, x, pieces: 24), throwsA(isA<ValidationError>()));
    ps.setCarton(w.owner, x, pieces: 0); // saving the old product still works
  });
}
