import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('unit conversion: selling 1 carton of 12 deducts exactly 12 bottles', () {
    final w = World();
    final c = w.core;
    final p = w.product('Cola 250ml', units: [const UnitDef('Carton', 12)]);
    w.opening(p, 50);
    final carton = c.products.unitByName(p, 'Carton')['id'] as String;
    final cu = w.customer('Shop A');
    c.sales.createInvoice(w.owner, customerId: cu, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: carton, qty: 1)]);
    expect(c.stock.onHand(p, w.warehouse), 38);
    expect(c.products.toBase(p, carton, 3), 36);
  });

  test('no negative stock without authorisation', () {
    final w = World();
    final c = w.core;
    final p = w.product('Chips');
    w.opening(p, 3);
    final cu = w.customer('Shop B');
    final sm = w.role(DefaultRoles.manager);
    expect(() => c.sales.createInvoice(sm, customerId: cu, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 4)]), throwsA(isA<ZdmException>()));
    expect(c.stock.onHand(p, w.warehouse), 3);
  });

  test('duplicate supplier invoice is rejected', () {
    final w = World();
    final c = w.core;
    final p = w.product('Soap');
    final s = c.suppliers.create(w.owner, name: 'Unilever Dist');
    final lines = [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 10, price: w.rs(90))];
    c.purchases.post(w.owner, supplierId: s, supplierInvoiceNo: 'INV-77', warehouseId: w.warehouse, lines: lines);
    expect(() => c.purchases.post(w.owner, supplierId: s, supplierInvoiceNo: 'INV-77', warehouseId: w.warehouse, lines: lines),
        throwsA(isA<ZdmException>()));
    expect(c.stock.onHand(p, w.warehouse), 10);
    expect(c.suppliers.balance(s), w.rs(900));
  });

  test('invoice replay with the same id is idempotent; changed content is a conflict', () {
    final w = World();
    final c = w.core;
    final p = w.product('Biscuit');
    w.opening(p, 20);
    final cu = w.customer('Shop C');
    final l = [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)];
    final a = c.sales.createInvoice(w.owner, id: 'inv-1', customerId: cu, kind: 'counter', locationId: w.warehouse, lines: l);
    final b = c.sales.createInvoice(w.owner, id: 'inv-1', customerId: cu, kind: 'counter', locationId: w.warehouse, lines: l);
    expect(b, a);
    expect(c.stock.onHand(p, w.warehouse), 18);
    expect(() => c.sales.createInvoice(w.owner, id: 'inv-1', customerId: cu, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 3)]), throwsA(isA<ConflictError>()));
  });

  test('posted journal lines cannot be edited or deleted; reversal instead', () {
    final w = World();
    final c = w.core;
    final id = c.ledger.post(date: '2026-12-12', sourceType: 'test', sourceKey: 'test:1',
        lines: [JLine.dr(Acc.cash, 100), JLine.cr(Acc.capital, 100)]);
    expect(() => c.db.exec('UPDATE journal_lines SET debit = 5'), throwsA(anything));
    expect(() => c.db.exec('DELETE FROM journal_lines'), throwsA(anything));
    c.ledger.reverse(id, date: '2026-12-12', reason: 'mistake');
    expect(c.ledger.balance(Acc.cash), 0);
    expect(() => c.ledger.post(date: '2026-12-12', sourceType: 'test', sourceKey: 'test:2',
        lines: [JLine.dr(Acc.cash, 100), JLine.cr(Acc.capital, 99)]), throwsA(isA<ZdmException>()));
  });

  test('salesman sees only assigned customers and cannot approve closings', () {
    final w = World();
    final c = w.core;
    final s1 = c.staff.create(w.owner, name: 'Asif', kind: 'salesman');
    final s2 = c.staff.create(w.owner, name: 'Babar', kind: 'salesman');
    final mine = w.customer('Mine Store', salesmanId: s1);
    final other = w.customer('Other Store', salesmanId: s2);
    final sm = w.role(DefaultRoles.salesman, staffId: s1);
    final visible = c.customers.listFor(sm).map((r) => r['id']).toSet();
    expect(visible.contains(mine), isTrue);
    expect(visible.contains(other), isFalse);
    expect(() => c.sales.recordReceipt(sm, customerId: other, amount: 100, method: 'cash'), throwsA(isA<ZdmException>()));
    final v = c.vehicles.create(w.owner, number: 'S-1');
    final id = c.vehicles.submitClosing(sm, vehicleId: v, date: '2026-12-12', handedCash: 0);
    expect(() => c.vehicles.approveClosing(sm, id), throwsA(isA<PermissionDenied>()));
    expect(() => c.reports.trialBalance(sm), throwsA(isA<PermissionDenied>()));
  });

  test('login: PBKDF2 password, lockout after 10 wrong attempts', () {
    PasswordHasher.iterations = 2000; // faster in tests; production default is 60000
    final w = World();
    final c = w.core;
    c.users.create(w.owner, username: 'owner', displayName: 'Owner', role: DefaultRoles.owner, password: 'secret123', pin: '1234');
    expect(c.users.login('owner', 'secret123').can(Perm.licenseManage), isTrue);
    expect(c.users.login('owner', '1234', pin: true).userId, isNotEmpty);
    for (var i = 0; i < 10; i++) {
      expect(() => c.users.login('owner', 'wrong'), throwsA(isA<LoginFailed>()));
    }
    expect(() => c.users.login('owner', 'secret123'), throwsA(predicate((e) => e is LoginFailed && e.code == 'locked')));
    w.clock.advance(const Duration(minutes: 16));
    expect(c.users.login('owner', 'secret123').roleName, DefaultRoles.owner);
    expect(c.db.scalar<String>("SELECT password_hash FROM users WHERE username = 'owner'")!.contains('secret'), isFalse);
  });

  test('setup wizard applies a business preset and modules can be switched', () {
    PasswordHasher.iterations = 2000;
    final c = ZdmCore.open(ZdmDatabase.memory(), clock: FixedClock(DateTime.utc(2026, 12, 12)));
    final r = c.setup.run(SetupInput(businessName: 'Zahi Water', ownerName: 'Sajjad', phone: '03001234567',
        businessType: 'mineral_water', adminUsername: 'admin', adminPassword: 'pass1234', language: 'ur'));
    expect(c.setup.isSetUp, isTrue);
    expect(c.setup.moduleOn('water'), isTrue);
    expect(c.setup.moduleOn('batches_expiry'), isFalse);
    expect(c.stock.warehouses().single['id'], r.warehouseId);
    final owner = c.users.login('admin', 'pass1234');
    c.setup.setModule(owner, 'batches_expiry', true);
    expect(c.setup.moduleOn('batches_expiry'), isTrue);
    expect(() => c.setup.run(SetupInput(businessName: 'x', ownerName: 'y', phone: '', businessType: 'general',
        adminUsername: 'a2', adminPassword: 'pass1234')), throwsA(isA<ValidationError>()));
  });

  test('commission is net of returns and cancellations', () {
    final w = World();
    final c = w.core;
    final s = c.staff.create(w.owner, name: 'Asif', kind: 'salesman', salesCommissionBp: 200, recoveryCommissionBp: 100);
    final sm = w.role(DefaultRoles.salesman, staffId: s);
    final p = w.product('Tea', priceRs: 100);
    w.opening(p, 100);
    final cu = w.customer('Tea Shop', salesmanId: s, openingRs: 1000);
    final inv1 = c.sales.createInvoice(sm, customerId: cu, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 10)], creditApprover: w.owner);
    final inv2 = c.sales.createInvoice(sm, customerId: cu, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 5)], creditApprover: w.owner);
    c.sales.cancelInvoice(w.owner, inv2, 'Wrong entry');
    final line = c.sales.invoiceLines(inv1).single['id'] as String;
    c.sales.salesReturn(sm, invoiceId: inv1, lines: [(invoiceLineId: line, baseQty: 2, condition: 'good')],
        reason: 'Customer returned', authorizer: w.owner);
    c.sales.recordReceipt(sm, customerId: cu, amount: w.rs(500), method: 'cash');
    final r = c.commissions.compute(s, from: '2026-12-01', to: '2026-12-31');
    expect(r['net_sales'], w.rs(800));
    expect(r['sales_commission'], w.rs(16));
    expect(r['recovery_commission'], w.rs(5));
    c.commissions.accrue(w.owner, s, period: '2026-12', from: '2026-12-01', to: '2026-12-31');
    c.commissions.accrue(w.owner, s, period: '2026-12', from: '2026-12-01', to: '2026-12-31');
    expect(c.commissions.payable(s), w.rs(21));
  });

  test('balance sheet balances and trial balance nets to zero after mixed activity', () {
    final w = World();
    final c = w.core;
    final p = w.product('Ghee', costRs: 400, priceRs: 500);
    final sup = c.suppliers.create(w.owner, name: 'Ghee Mills');
    c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'G-1', warehouseId: w.warehouse,
        lines: [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 20, price: w.rs(400))], paid: w.rs(3000));
    final cu = w.customer('Ghee Buyer');
    c.sales.createInvoice(w.owner, customerId: cu, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 4)], payments: [PaymentInput('jazzcash', w.rs(1000))]);
    c.expenses.create(w.owner, categoryId: c.expenses.categoryId('Rent'), amount: w.rs(700), method: 'bank');
    final bs = c.ledger.balanceSheet(date: '2026-12-12');
    expect(bs.balanced, isTrue);
    final tb = c.ledger.trialBalance();
    expect(tb.fold<int>(0, (s, r) => s + (r['debit'] as int) - (r['credit'] as int)), 0);
    expect(c.ledger.profitLoss(from: '2026-12-01', to: '2026-12-31').netProfit, w.rs(2000 - 1600 - 700));
  });

  test('CSV escapes commas, quotes, formulas and keeps Urdu', () {
    final csv = CsvExport.fromRows([
      {'name': 'علی, "خان"', 'amount': 12345, 'note': '=cmd'}
    ], moneyColumns: {'amount'});
    expect(csv.startsWith('﻿'), isTrue);
    expect(csv, contains('"علی, ""خان"""'));
    expect(csv, contains('123.45'));
    expect(csv, contains("'=cmd"));
  });

  test('WhatsApp: number normalisation and Urdu template, no sending', () {
    expect(WhatsApp.normalize('0300-1234567'), '923001234567');
    expect(WhatsApp.normalize('+92 300 1234567'), '923001234567');
    expect(WhatsApp.normalize('12345'), isNull);
    final t = WhatsApp.render('reminder', 'ur', {'customer': 'علی', 'business': 'زاہی', 'balance': 550000});
    expect(t, contains('5,500'));
    expect(WhatsApp.link('03001234567', t).host, 'wa.me');
  });
}
