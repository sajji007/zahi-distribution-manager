import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  PasswordHasher.iterations = 1000;
  late World w;
  late ZdmCore c;
  setUp(() {
    w = World();
    c = w.core;
  });

  int invTotal() => c.ledger.balance(Acc.inventory);

  test('purchase with transport: landed cost goes into stock value (weighted average)', () {
    final p = w.product('Cola 1.5L', costRs: 100, priceRs: 150);
    w.opening(p, 10, costRs: 100); // Rs 1,000
    final sup = c.suppliers.create(w.owner, name: 'Pak Beverages');
    c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'PB-1', warehouseId: w.warehouse,
        lines: [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 10, price: w.rs(120))], transport: w.rs(200));
    // 10 × 120 + 200 transport = 1,400 landed; pool 20 units worth 2,400.
    expect(c.stock.cost(p), (qty: 20, value: w.rs(2400)));
    expect(c.stock.costOf(p, 5), w.rs(600)); // average Rs 120 each
    expect(invTotal(), c.stock.inventoryValue());
    expect(c.ledger.balance(Acc.payable, partyType: 'supplier', partyId: sup), -w.rs(1400));
  });

  test('partial delivery: two deliveries finish the order, a third is refused', () {
    final p = w.product('Water 1.5L', costRs: 50, priceRs: 80);
    w.opening(p, 100, costRs: 50);
    final cust = w.customer('Hamza Store');
    final o = c.orders.create(w.owner, customerId: cust, lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 10)]);
    c.orders.approve(w.owner, o, w.warehouse);
    final line = c.orders.lines(o).single['id'] as String;
    c.orders.deliver(w.owner, o, locationId: w.warehouse, delivered: {line: 6});
    expect(c.orders.get(o)['status'], OrderStatus.partiallyDelivered);
    expect(c.stock.onHand(p, w.warehouse), 94);
    // The 4 still owed stay reserved for this customer.
    expect(c.stock.available(p, w.warehouse), 90);
    c.orders.deliver(w.owner, o, locationId: w.warehouse);
    expect(c.stock.available(p, w.warehouse), 90);
    expect(c.orders.get(o)['status'], OrderStatus.delivered);
    expect(c.stock.onHand(p, w.warehouse), 90);
    expect(c.customers.balance(cust), w.rs(800));
    expect(() => c.orders.deliver(w.owner, o, locationId: w.warehouse), throwsA(isA<ZdmException>()));
  });

  test('credit limit blocks a salesman; an owner override is recorded', () {
    final p = w.product('Juice', costRs: 40, priceRs: 100);
    w.opening(p, 100, costRs: 40);
    final cust = w.customer('Tight Credit', creditLimitRs: 1000, openingRs: 800);
    final staff = c.staff.create(w.owner, name: 'Asif', kind: 'salesman');
    c.customers.update(w.owner, cust, CustomerInput(name: 'Tight Credit', salesmanId: staff, creditLimit: w.rs(1000)));
    final salesman = w.role(DefaultRoles.salesman, staffId: staff);
    final lines = [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 3)];
    expect(() => c.sales.createInvoice(salesman, customerId: cust, kind: 'counter', locationId: w.warehouse, lines: lines),
        throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'credit_limit')));
    final id = c.sales.createInvoice(salesman, customerId: cust, kind: 'counter', locationId: w.warehouse, lines: lines,
        creditApprover: w.owner);
    expect(c.db.one('SELECT credit_override_by FROM invoices WHERE id = ?', [id])!['credit_override_by'], w.owner.userId);
    // Paying enough in cash keeps it within the limit without an override.
    c.sales.createInvoice(salesman, customerId: cust, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 1)], payments: [PaymentInput('cash', w.rs(100))]);
  });

  test('sales return: good stock back to shelf, damaged to damaged stock, credit note and cash refund', () {
    final p = w.product('Biscuit', costRs: 20, priceRs: 50);
    w.opening(p, 50, costRs: 20);
    final cust = w.customer('Return Shop');
    final inv = c.sales.createInvoice(w.owner, customerId: cust, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 10)]);
    expect(c.customers.balance(cust), w.rs(500));
    final line = c.db.one('SELECT id FROM invoice_lines WHERE invoice_id = ?', [inv])!['id'] as String;
    c.sales.salesReturn(w.owner, invoiceId: inv, reason: 'Wrong flavour',
        lines: [(invoiceLineId: line, baseQty: 3, condition: 'good'), (invoiceLineId: line, baseQty: 1, condition: 'damaged')]);
    expect(c.stock.onHand(p, w.warehouse), 43);
    expect(c.stock.onHand(p, c.stock.systemLocation('damaged')), 1);
    expect(c.customers.balance(cust), w.rs(300));
    expect(() => c.sales.salesReturn(w.owner, invoiceId: inv, reason: 'Too many', lines: [(invoiceLineId: line, baseQty: 7, condition: 'good')]),
        throwsA(isA<ZdmException>()));
    final cashBefore = c.ledger.balance(Acc.cash);
    c.sales.salesReturn(w.owner, invoiceId: inv, reason: 'Customer wants money back', settlement: 'cash_refund',
        lines: [(invoiceLineId: line, baseQty: 2, condition: 'good')]);
    expect(c.ledger.balance(Acc.cash), cashBefore - w.rs(100));
    expect(c.customers.balance(cust), w.rs(300));
    expect(invTotal(), c.stock.inventoryValue());
  });

  test('buy 10 get 1 free: free stock leaves inventory at cost, not as revenue', () {
    final p = w.product('Soap', costRs: 30, priceRs: 60);
    w.opening(p, 100, costRs: 30);
    c.schemes.create(w.owner, name: '10+1', type: 'buy_x_get_y', productId: p, buyBaseQty: 10, freeBaseQty: 1,
        startDate: '2026-12-01', endDate: '2026-12-31');
    expect(() => c.schemes.create(w.owner, name: 'clash', type: 'buy_x_get_y', productId: p, buyBaseQty: 5, freeBaseQty: 1,
        startDate: '2026-12-10', endDate: '2026-12-20'), throwsA(isA<ZdmException>()));
    final cust = w.customer('Scheme Shop');
    final salesBefore = c.ledger.balance(Acc.sales);
    final inv = c.sales.createInvoice(w.owner, customerId: cust, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 20)]);
    final l = c.db.one('SELECT * FROM invoice_lines WHERE invoice_id = ?', [inv])!;
    expect(l['free_base_qty'], 2);
    expect(c.stock.onHand(p, w.warehouse), 78);
    expect(-(c.ledger.balance(Acc.sales) - salesBefore), w.rs(1200)); // 20 × 60, free bottles not revenue
    expect(c.ledger.balance(Acc.promoCost), w.rs(60)); // 2 × Rs 30 cost
    expect(c.customers.balance(cust), w.rs(1200));
  });

  test('lost bottle with customer is charged once and leaves the customer balance', () {
    final t = c.containers.createType(w.owner, name: '19L Bottle', kind: 'bottle_19l', deposit: w.rs(500), lostCharge: w.rs(700));
    final cust = w.customer('Home Customer');
    c.containers.openingWithCustomer(w.owner, typeId: t, customerId: cust, qty: 3);
    c.containers.customerLost(w.owner, typeId: t, customerId: cust, qty: 1);
    expect(c.containers.customerBalance(cust, t), 2);
    expect(c.customers.balance(cust), w.rs(700));
    expect(() => c.containers.customerLost(w.owner, typeId: t, customerId: cust, qty: 3), throwsA(isA<ZdmException>()));
  });

  test('migrations: a saved company reopens at the latest schema; a newer file is refused', () {
    final dir = Directory.systemTemp.createTempSync('zdm-mig');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/company.db';
    final db1 = ZdmDatabase.open(path);
    expect(db1.schemaVersion, ZdmDatabase.latestVersion);
    db1.setSetting('business_name', 'Persisted');
    db1.close();
    final db2 = ZdmDatabase.open(path);
    expect(db2.setting('business_name'), 'Persisted');
    db2.raw.execute('PRAGMA user_version = ${ZdmDatabase.latestVersion + 1}');
    db2.close();
    expect(() => ZdmDatabase.open(path), throwsA(isA<ZdmException>()));
    expect(jsonEncode(ZdmDatabase.latestVersion), isNotEmpty);
  });

  test('product picture: set, replace, remove; too big refused; not sent to phones', () {
    final p = w.product('Milk Pack 1L', costRs: 250, priceRs: 270);
    final png = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
    c.attachments.setProductPhoto(w.owner, p, 'image/png', png);
    expect(c.attachments.productPhoto(p), png);
    final jpg = Uint8List.fromList([255, 216, 255, 9]);
    c.attachments.setProductPhoto(w.owner, p, 'image/jpeg', jpg);
    expect(c.attachments.productPhoto(p), jpg);
    expect(c.attachments.productsWithPhoto(), {p});
    expect(() => c.attachments.setProductPhoto(w.owner, p, 'image/png', Uint8List(500 * 1024)), throwsA(isA<ValidationError>()));
    expect(() => c.attachments.setProductPhoto(w.owner, 'nope', 'image/png', png), throwsA(isA<ZdmException>()));
    c.attachments.removeProductPhoto(w.owner, p);
    expect(c.attachments.productPhoto(p), isNull);
  });

  test('an admin edits a user: role, single permissions, password and PIN; not their own role', () {
    final core = w.core;
    final uid = core.users.create(w.owner, username: 'ayan', displayName: 'Ayan', role: DefaultRoles.salesman, pin: '1234');
    core.users.setRole(w.owner, uid, DefaultRoles.manager, extra: [Perm.stockAdjust], denied: [Perm.ordersApprove]);
    final a = core.users.actorFor(uid);
    expect(a.roleName, DefaultRoles.manager);
    expect(a.can(Perm.stockAdjust), isTrue);
    expect(a.can(Perm.ordersApprove), isFalse);
    expect(core.users.access(uid).extra, [Perm.stockAdjust]);
    core.users.changePassword(w.owner, uid, newPassword: 'secret99');
    core.users.setPin(w.owner, uid, '9999');
    expect(core.users.login('ayan', 'secret99').userId, uid);
    expect(core.users.login('ayan', '9999', pin: true).userId, uid);
    expect(() => core.users.setRole(w.owner, w.owner.userId, DefaultRoles.manager), throwsA(isA<ValidationError>()));
  });

  test('staff cash in hand, handover to office, activity list and cancelling a recovery and an expense', () {
    final core = w.core;
    final staff = core.staff.create(w.owner, name: 'Bilal', kind: 'salesman');
    final uid = core.users.create(w.owner, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.manager, pin: '1234', staffId: staff);
    final bilal = core.users.actorFor(uid);
    final cust = w.customer('Shop A', openingRs: 5000);
    final r = core.sales.recordReceipt(bilal, customerId: cust, amount: w.rs(3000), method: 'cash');
    core.expenses.create(bilal, categoryId: core.expenses.categories().first['id'] as String, amount: w.rs(200), description: 'fuel');
    var cash = core.team.staffCash(w.owner).singleWhere((c) => c['user_id'] == uid);
    expect(cash['in_hand'], w.rs(2800));
    core.team.receiveCash(w.owner, userId: uid, amount: w.rs(2000));
    cash = core.team.staffCash(w.owner).singleWhere((c) => c['user_id'] == uid);
    expect(cash['in_hand'], w.rs(800));
    final d = core.ctx.today();
    final act = core.team.activity(w.owner, from: d, to: d);
    expect(act.map((a) => a['type']).toSet(), containsAll(['recovery', 'expense', 'cash_handover']));
    expect(act.firstWhere((a) => a['type'] == 'recovery')['by_name'], 'Bilal');
    core.sales.cancelReceipt(w.owner, r, 'wrong amount');
    expect(core.customers.balance(cust), w.rs(5000));
    final exp = act.firstWhere((a) => a['type'] == 'expense')['id'] as String;
    core.expenses.cancel(w.owner, exp, 'entered twice');
    cash = core.team.staffCash(w.owner).singleWhere((c) => c['user_id'] == uid);
    expect(cash['in_hand'], -w.rs(2000));
    expect(core.team.changes(w.owner).map((c) => c['action']), containsAll(['receipt.cancel', 'expense.cancel', 'cash.handover']));
  });
}
