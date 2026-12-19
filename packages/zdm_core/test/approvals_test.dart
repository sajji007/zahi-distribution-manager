import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  PasswordHasher.iterations = 1000;

  test('discount limit per role, manager approval by PIN, bill cancel and stock loss need approval', () {
    final w = World();
    final c = w.core;
    final p = w.product('Cola', costRs: 100, priceRs: 150);
    final u = w.baseUnit(p);
    w.opening(p, 100);
    final shop = w.customer('Shop');
    final st = c.staff.create(w.owner, name: 'Asif', kind: 'salesman');
    final sid = c.users.create(w.owner, username: 'asif', displayName: 'Asif', role: DefaultRoles.manager, pin: '1111', staffId: st);
    final keeper = c.users.create(w.owner, username: 'keeper', displayName: 'Keeper', role: DefaultRoles.warehouse, pin: '2222');
    c.users.create(w.owner, username: 'boss', displayName: 'Boss', role: DefaultRoles.owner, pin: '9999');
    final asif = c.users.actorFor(sid);
    c.db.setSetting('discount_max:${DefaultRoles.manager}', '5');
    // 10 x 150 = 1500; 75 = 5% is fine, 150 = 10% is not.
    c.sales.createInvoice(asif, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: u, qty: 10)], invoiceDiscount: w.rs(75));
    expect(() => c.sales.createInvoice(asif, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: u, qty: 10)], invoiceDiscount: w.rs(150)),
        throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'discount_limit')));
    expect(() => c.users.approve('boss', '0000', perm: Perm.setup), throwsA(isA<LoginFailed>()));
    final boss = c.users.approve('boss', '9999', perm: Perm.setup);
    final inv = c.sales.createInvoice(asif, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: u, qty: 10)], invoiceDiscount: w.rs(150), creditApprover: boss);
    // Manager cannot cancel a bill alone; with the owner's approval it works.
    expect(() => c.sales.cancelInvoice(asif, inv, 'wrong rate'), throwsA(isA<ZdmException>()));
    c.sales.cancelInvoice(asif, inv, 'wrong rate', approver: boss);
    expect(c.sales.invoice(inv)['status'], 'cancelled');
    // Warehouse keeper: damaged stock needs approval.
    final wk = c.users.actorFor(keeper);
    final lines = [(productId: p, baseQty: 2, batchId: null)];
    expect(() => c.stock.adjust(wk, locationId: w.warehouse, kind: 'damaged', reason: 'broken', lines: lines),
        throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'needs_approval')));
    c.stock.adjust(wk, locationId: w.warehouse, kind: 'damaged', reason: 'broken', lines: lines, approver: boss);
    // Below-cost sale shows in the report.
    c.sales.createInvoice(boss, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: u, qty: 1, price: w.rs(80))]);
    expect(c.reports.belowCost(w.owner, from: '2000-01-01', to: '2100-01-01').single['loss'], w.rs(20));
    expect(c.reports.recoveryList(w.owner).single['customer'], 'Shop');
  });
}
