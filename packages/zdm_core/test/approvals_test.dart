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

  test('low stock makes purchase orders per supplier; supplier dues show the due date', () {
    final w = World();
    final c = w.core;
    final sup = c.suppliers.create(w.owner, name: 'Pepsi Co', paymentTermsDays: 15);
    final p = c.products.create(w.owner, ProductInput(name: 'Pepsi', sku: 'PEP', baseUnit: 'Bottle', purchasePrice: w.rs(100),
        retailPrice: w.rs(150), wholesalePrice: w.rs(150), distributorPrice: w.rs(150), supplierId: sup, minStock: 10, maxStock: 50));
    w.opening(p, 4);
    final r = c.purchases.reorderLowStock(w.owner);
    expect(r.orders, hasLength(1));
    expect(c.db.intOf('SELECT qty FROM purchase_order_lines WHERE po_id = ?', [r.orders.single]), 46);
    // Running it again does not order the same item twice.
    expect(c.purchases.reorderLowStock(w.owner).orders, isEmpty);
    c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'S-1', warehouseId: w.warehouse,
        lines: [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 10, price: w.rs(100))]);
    final due = c.purchases.supplierDues(w.owner).single;
    expect(due['balance'], w.rs(1000));
    expect(due['days_left'], 15);
  });

  test('company totals: only owner and administrator; older companies lose it on manager and accountant once', () {
    final w = World();
    final c = w.core;
    for (final r in [DefaultRoles.manager, DefaultRoles.accountant]) {
      expect(c.users.rolePermissions(r), isNot(contains(Perm.totalsView)));
    }
    expect(c.users.rolePermissions(DefaultRoles.owner), contains(Perm.totalsView));
    expect(c.users.rolePermissions(DefaultRoles.admin), contains(Perm.totalsView));
    // A company from 1.4.7: its manager role still has totals.
    final rid = c.users.roleId(DefaultRoles.manager);
    c.db.exec('UPDATE roles SET permissions = ? WHERE id = ?', ['["${Perm.totalsView}","${Perm.reportsView}"]', rid]);
    c.db.setSetting('roles_v148', null);
    c.db.exec("DELETE FROM settings WHERE key = 'roles_v148'");
    c.users.seedRoles();
    expect(c.users.rolePermissions(DefaultRoles.manager), [Perm.reportsView]);
  });
}
