import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  late World w;
  late ZdmCore c;
  late String bottleType, water19, unit, vehicle, vloc, cust;

  setUp(() {
    w = World();
    c = w.core;
    bottleType = c.containers.createType(w.owner, name: '19L Bottle', kind: 'bottle_19l', deposit: w.rs(1000),
        lostCharge: w.rs(800));
    water19 = w.product('Water 19L', sku: 'W19', costRs: 60, priceRs: 120, containerTypeId: bottleType);
    unit = w.baseUnit(water19);
    w.opening(water19, 100, costRs: 60);
    vehicle = c.vehicles.create(w.owner, number: 'WTR-1');
    vloc = c.vehicles.locationOf(vehicle);
    final ld = c.vehicles.createLoading(w.owner, vehicleId: vehicle, warehouseId: w.warehouse,
        lines: [LoadLine(water19, unit, 30)]);
    c.vehicles.confirmLoading(w.owner, ld);
    cust = w.customer('Home Khan', mobile: '03004444444');
  });

  test('full bottles follow stock: opening and loading mirrored as full containers', () {
    expect(c.containers.qty(bottleType, Holder.location(w.warehouse, 'full')), 70);
    expect(c.containers.qty(bottleType, Holder.location(vloc, 'full')), 30);
  });

  test('spec 37: deliver 10, collect 8 empties → customer holds 2 bottles', () {
    c.sales.createInvoice(w.owner, customerId: cust, kind: 'van', locationId: vloc, vehicleId: vehicle,
        lines: [SaleLineInput(productId: water19, unitId: unit, qty: 10)], emptiesCollected: {bottleType: 8});
    expect(c.containers.customerBalance(cust, bottleType), 2);
    expect(c.containers.qty(bottleType, Holder.location(vloc, 'full')), 20);
    expect(c.containers.qty(bottleType, Holder.location(vloc, 'empty')), 8);
    expect(c.stock.onHand(water19, vloc), 20);
  });

  test('security deposit is a liability, not revenue; refund reduces it', () {
    c.containers.receiveDeposit(w.owner, customerId: cust, amount: w.rs(2000), typeId: bottleType, qty: 2);
    expect(c.ledger.customerDeposit(cust), w.rs(2000));
    expect(c.ledger.profitLoss(from: '2026-01-01', to: '2026-12-31').netSales, 0);
    c.containers.refundDeposit(w.owner, customerId: cust, amount: w.rs(1000));
    expect(c.ledger.customerDeposit(cust), w.rs(1000));
  });

  test('prepaid package: unearned until delivered, exact rounding over deliveries', () {
    // 7 bottles for Rs 1,000 → 142.857… per bottle; total recognised must be exactly 1,000.
    final pk = c.water.sellPackage(w.owner, customerId: cust, productId: water19, name: '7 bottles',
        totalBaseQty: 7, amount: w.rs(1000));
    expect(c.water.unearnedFor(cust), w.rs(1000));
    expect(c.ledger.profitLoss(from: '2026-01-01', to: '2026-12-31').netSales, 0);
    c.water.deliverFromPackage(w.owner, packageId: pk, baseQty: 3, locationId: vloc, vehicleId: vehicle,
        emptiesCollected: {bottleType: 3}, id: 'pk-d1');
    c.water.deliverFromPackage(w.owner, packageId: pk, baseQty: 4, locationId: vloc, vehicleId: vehicle,
        emptiesCollected: {bottleType: 4}, id: 'pk-d2');
    expect(c.water.unearnedFor(cust), 0);
    expect(c.ledger.profitLoss(from: '2026-01-01', to: '2026-12-31').netSales, w.rs(1000));
    expect(c.customers.balance(cust), 0);
    expect(c.water.package(pk)['status'], 'used');
    expect(() => c.water.deliverFromPackage(w.owner, packageId: pk, baseQty: 1, locationId: vloc),
        throwsA(isA<ValidationError>()));
    // Package cash came in at the office; vehicle cash is untouched by package deliveries.
    final cl = c.vehicles.computeClosing(vehicle, '2026-12-12');
    expect(cl['expected_cash'], 0);
    expect(cl['digital_sales'], 0);
  });

  test('monthly bill: rent posted once, repeated billing is idempotent', () {
    c.water.rentDispenser(w.owner, customerId: cust, serial: 'D-001', monthlyRent: w.rs(500), startDate: '2026-12-01');
    c.sales.createInvoice(w.owner, customerId: cust, kind: 'van', locationId: vloc, vehicleId: vehicle,
        lines: [SaleLineInput(productId: water19, unitId: unit, qty: 4)], emptiesCollected: {bottleType: 4});
    final b1 = c.water.monthlyBill(w.owner, cust, '2026-12');
    final b2 = c.water.monthlyBill(w.owner, cust, '2026-12');
    expect(b2, b1);
    expect(c.ledger.balance(Acc.rentalIncome), -w.rs(500));
    expect(c.customers.balance(cust), w.rs(480 + 500));
    expect(c.water.bill(b1)['closing_balance'], w.rs(980));
  });

  test('weekly subscription is due on its weekdays and books one order per day', () {
    // 2026-12-12 is a Saturday (6).
    c.water.subscribe(w.owner, customerId: cust, productId: water19, unitId: unit, qty: 2, frequency: 'weekly',
        days: '3,6', startDate: '2026-12-01');
    expect(c.water.dueOn('2026-12-12').length, 1);
    expect(c.water.dueOn('2026-12-11').length, 0);
    final o1 = c.water.generateOrders(w.owner, '2026-12-12');
    final o2 = c.water.generateOrders(w.owner, '2026-12-12');
    expect(o2, o1);
    expect(c.db.intOf('SELECT COUNT(*) FROM orders'), 1);
  });

  test('filling turns empties into full stock', () {
    c.sales.createInvoice(w.owner, customerId: cust, kind: 'van', locationId: vloc, vehicleId: vehicle,
        lines: [SaleLineInput(productId: water19, unitId: unit, qty: 5)], emptiesCollected: {bottleType: 5});
    c.vehicles.unload(w.owner, vehicleId: vehicle, warehouseId: w.warehouse, lines: [], empties: {bottleType: 5});
    expect(c.containers.qty(bottleType, Holder.location(w.warehouse, 'empty')), 5);
    c.water.fill(w.owner, productId: water19, locationId: w.warehouse, qty: 5, unitCost: w.rs(20));
    expect(c.containers.qty(bottleType, Holder.location(w.warehouse, 'empty')), 0);
    expect(c.containers.qty(bottleType, Holder.location(w.warehouse, 'full')), 75);
    expect(c.stock.onHand(water19, w.warehouse), 75);
    expect(() => c.water.fill(w.owner, productId: water19, locationId: w.warehouse, qty: 1), throwsA(isA<ZdmException>()));
  });
}
