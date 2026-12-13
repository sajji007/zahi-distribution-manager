import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('spec 37: vehicle day — load 200, sell 170, return 28, 2 damaged; expected cash Rs 26,500', () {
    final w = World();
    final c = w.core;
    final water = w.product('Water 1.5L', costRs: 100, priceRs: 150);
    final bottle = w.baseUnit(water);
    w.opening(water, 500);
    final vehicle = c.vehicles.create(w.owner, number: 'LES-1234');
    final vloc = c.vehicles.locationOf(vehicle);

    // Loading is a transfer, not revenue.
    final ld = c.vehicles.createLoading(w.owner, vehicleId: vehicle, warehouseId: w.warehouse,
        lines: [LoadLine(water, bottle, 200)]);
    c.vehicles.confirmLoading(w.owner, ld);
    expect(c.stock.onHand(water, vloc), 200);
    expect(c.stock.onHand(water, w.warehouse), 300);
    expect(c.ledger.profitLoss(from: '2026-01-01', to: '2026-12-31').netSales, 0);

    final a = w.customer('Ali Store', mobile: '03001111111');
    final b = w.customer('Bilal Mart', mobile: '03002222222');
    final old = w.customer('Old Khata', mobile: '03003333333', openingRs: 10000);

    // 100 bottles cash, 70 bottles part-cash: cash 20,000 + credit 5,500.
    c.sales.createInvoice(w.owner, customerId: a, kind: 'van', locationId: vloc, vehicleId: vehicle,
        lines: [SaleLineInput(productId: water, unitId: bottle, qty: 100)], payments: [PaymentInput('cash', w.rs(15000))]);
    c.sales.createInvoice(w.owner, customerId: b, kind: 'van', locationId: vloc, vehicleId: vehicle,
        lines: [SaleLineInput(productId: water, unitId: bottle, qty: 70)], payments: [PaymentInput('cash', w.rs(5000))]);
    // Recovery of old balance: cash in, not revenue.
    c.sales.recordReceipt(w.owner, customerId: old, amount: w.rs(8000), method: 'cash', vehicleId: vehicle);
    // Fuel paid from vehicle cash.
    c.expenses.create(w.owner, categoryId: c.expenses.categoryId('Fuel'), amount: w.rs(1500), vehicleId: vehicle,
        description: 'Diesel');
    // 2 damaged on the vehicle, 28 returned to warehouse.
    c.vehicles.vehicleDamage(w.owner, vehicleId: vehicle, productId: water, baseQty: 2, reason: 'Broken in van');
    c.vehicles.unload(w.owner, vehicleId: vehicle, warehouseId: w.warehouse, lines: [(productId: water, baseQty: 28)]);

    final cl = c.vehicles.computeClosing(vehicle, '2026-12-12');
    expect(cl['cash_sales'], w.rs(20000));
    expect(cl['credit_sales'], w.rs(5500));
    expect(cl['recovery'], w.rs(8000));
    expect(cl['expenses'], w.rs(1500));
    expect(cl['expected_cash'], w.rs(26500));
    expect(cl['ledger_cash'], w.rs(26500));
    final row = (cl['stock'] as List).cast<Map>().single;
    expect(row['loaded'], 200);
    expect(row['delivered'], 170);
    expect(row['damaged'], 2);
    expect(row['returned_to_warehouse'], 28);
    expect(row['expected_closing'], 0);
    expect(c.stock.onHand(water, vloc), 0);

    // Revenue is sales only (25,500); recovery is not revenue.
    final pl = c.ledger.profitLoss(from: '2026-01-01', to: '2026-12-31');
    expect(pl.netSales, w.rs(25500));
    expect(c.customers.balance(b), w.rs(5500));
    expect(c.customers.balance(old), w.rs(2000));

    // Submit with exact cash and approve; day locks.
    final id = c.vehicles.submitClosing(w.owner, vehicleId: vehicle, date: '2026-12-12', handedCash: w.rs(26500));
    c.vehicles.approveClosing(w.owner, id);
    expect(c.ledger.balance(c.vehicles.get(vehicle)['cash_account_id'] as String), 0);
    expect(c.ledger.balance(Acc.cash), w.rs(26500));
    expect(
        () => c.sales.createInvoice(w.owner, customerId: a, kind: 'van', locationId: vloc, vehicleId: vehicle,
            lines: [SaleLineInput(productId: water, unitId: bottle, qty: 1)]),
        throwsA(isA<ZdmException>()));
    expect(c.ledger.trialBalance().fold<int>(0, (s, r) => s + (r['debit'] as int) - (r['credit'] as int)), 0);
    // The printed closing sheet shows the approved figures.
    final sheet = c.printing.closing(w.owner, vehicle, '2026-12-12');
    expect(sheet.meta.last.value, 'APPROVED');
    expect(sheet.totals.firstWhere((t) => t.label == 'Expected cash').value, 'Rs 26,500');
    expect(sheet.totals.firstWhere((t) => t.label == 'Cash handed over').value, 'Rs 26,500');
    expect(sheet.lines.single.amount, '0');
  });

  test('cash shortage needs explanation and posts to Cash Shortage', () {
    final w = World();
    final c = w.core;
    final p = w.product('Juice', costRs: 50, priceRs: 80);
    w.opening(p, 10);
    final v = c.vehicles.create(w.owner, number: 'V-2');
    final ld = c.vehicles.createLoading(w.owner, vehicleId: v, warehouseId: w.warehouse, lines: [LoadLine(p, w.baseUnit(p), 10)]);
    c.vehicles.confirmLoading(w.owner, ld);
    final cu = w.customer('Shop');
    c.sales.createInvoice(w.owner, customerId: cu, kind: 'van', locationId: c.vehicles.locationOf(v), vehicleId: v,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 10)], payments: [PaymentInput('cash', w.rs(800))]);
    expect(() => c.vehicles.submitClosing(w.owner, vehicleId: v, date: '2026-12-12', handedCash: w.rs(750)),
        throwsA(isA<ValidationError>()));
    final id = c.vehicles.submitClosing(w.owner, vehicleId: v, date: '2026-12-12', handedCash: w.rs(750),
        explanation: 'Gave change wrongly');
    c.vehicles.approveClosing(w.owner, id);
    expect(c.ledger.balance(Acc.cashShortage), w.rs(50));
    expect(c.ledger.balance(Acc.cash), w.rs(750));
    // Correction after lock is an adjusting entry, not an edit.
    c.vehicles.adjustClosing(w.owner, id, amount: w.rs(50), reason: 'Found cash in van drawer');
    expect(c.ledger.balance(Acc.cashShortage), 0);
  });

  test('loading cannot exceed warehouse stock and is not revenue', () {
    final w = World();
    final c = w.core;
    final p = w.product('Cola', costRs: 40, priceRs: 60);
    w.opening(p, 5);
    final v = c.vehicles.create(w.owner, number: 'V-3');
    final ld = c.vehicles.createLoading(w.owner, vehicleId: v, warehouseId: w.warehouse, lines: [LoadLine(p, w.baseUnit(p), 6)]);
    expect(() => c.vehicles.confirmLoading(w.owner, ld), throwsA(isA<ZdmException>()));
    expect(c.stock.onHand(p, w.warehouse), 5);
  });
}
