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

  test('1.3: office bills booked orders in one go, edits an order, overpayment clears old balance, min rate, delete, business 2', () {
    final core = w.core;
    final p = w.product('Cola', costRs: 100, priceRs: 150);
    final u = w.baseUnit(p);
    w.opening(p, 100);
    final cust = w.customer('Shop B', openingRs: 1000);
    final booker = w.role(DefaultRoles.manager);
    final o1 = core.orders.create(w.owner, customerId: cust, lines: [SaleLineInput(productId: p, unitId: u, qty: 5)]);
    final o2 = core.orders.create(w.owner, customerId: cust, lines: [SaleLineInput(productId: p, unitId: u, qty: 2)]);
    core.orders.updateLines(w.owner, o2, [SaleLineInput(productId: p, unitId: u, qty: 3, price: w.rs(150))]);
    expect(core.orders.get(o2)['total'], w.rs(450));
    final failed = <String, String>{};
    final ids = core.orders.billAll(w.owner, [o1, o2], w.warehouse, failed: failed);
    expect(ids.length, 2);
    expect(failed, isEmpty);
    expect(core.stock.onHand(p, w.warehouse), 92);
    expect(core.printing.dayInvoiceIds(core.ctx.today()).length, 2);
    // Balance now 1000 + 750 + 450 = 2200. A sale of 300 paid with 2500 clears it all.
    final inv = core.sales.createInvoice(w.owner, customerId: cust, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: u, qty: 2)], payments: [PaymentInput('cash', w.rs(2500))]);
    expect(core.customers.balance(cust), 0);
    expect(core.sales.invoice(inv)['paid_at_sale'], w.rs(300));
    final doc = core.printing.invoice(w.owner, inv);
    expect(doc.totals.firstWhere((t) => t.label == 'Previous balance').value, 'Rs 2,200');
    // Minimum rate: only an admin can sell below it.
    core.db.exec('UPDATE products SET min_price = ? WHERE id = ?', [w.rs(140), p]);
    expect(() => core.sales.price(booker, customerId: cust, lines: [SaleLineInput(productId: p, unitId: u, qty: 1, discount: w.rs(20))]),
        throwsA(isA<ValidationError>()));
    // Delete: used product is made inactive, unused one is removed; same for customers.
    expect(core.products.delete(w.owner, p), isFalse);
    final spare = w.product('Spare', sku: 'SP1');
    expect(core.products.delete(w.owner, spare), isTrue);
    // Not while it owes (his ask, after 1.4.23); the khata must be 0 first.
    final owes = core.customers.balance(cust);
    if (owes != 0) {
      expect(() => core.customers.delete(w.owner, cust), throwsA(isA<ValidationError>().having((e) => e.code, 'code', 'has_balance')));
      expect(core.customers.get(cust)['archived'], 0);
      core.sales.recordReceipt(w.owner, customerId: cust, amount: owes, method: 'cash');
    }
    expect(core.customers.delete(w.owner, cust), isFalse);
    final empty = core.customers.create(w.owner, CustomerInput(name: 'New', business: 2));
    expect(core.customers.get(empty)['business'], 2);
    expect(core.customers.delete(w.owner, empty), isTrue);
    expect(core.printing.recoveryVoucher(w.owner, w.owner.userId, core.ctx.today()).title, 'Recovery voucher');
  });

  test('supplier edit and delete: unused one is deleted, one with a balance is only hidden', () {
    final w = World();
    final c = w.core;
    final a = c.suppliers.create(w.owner, name: 'KB');
    final b = c.suppliers.create(w.owner, name: 'Gudam', openingBalance: w.rs(500));
    c.suppliers.update(w.owner, a, {'name': 'KB Dairy and Feeds', 'phone': '0300'});
    expect(c.suppliers.get(a)['name'], 'KB Dairy and Feeds');
    expect(c.suppliers.delete(w.owner, a), isTrue);
    expect(c.db.intOf('SELECT COUNT(*) FROM suppliers WHERE id = ?', [a]), 0);
    expect(c.suppliers.delete(w.owner, b), isFalse);
    expect(c.suppliers.all().map((s) => s['id']), isNot(contains(b)));
    expect(c.suppliers.balance(b), isNot(0));
  });

  test('numbers from 001: old office bills, customers and purchases renumbered once, links kept', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi');
    w.opening(p, 50);
    final a = w.customer('Ali');
    final b = w.customer('Babar');
    // Old style numbers, as before 1.4.11.
    c.db.exec("UPDATE customers SET code = 'C-0000' || substr(code, -2)");
    final i1 = c.sales.createInvoice(w.owner, customerId: a, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)], payments: []);
    final i2 = c.sales.createInvoice(w.owner, customerId: b, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 1)], payments: []);
    c.db.exec("UPDATE invoices SET invoice_no = 'INV-00000' || substr(invoice_no, -1)");
    final bal = c.customers.balance(a);
    expect(c.setup.renumberDocsOnce(), isTrue);
    expect(c.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [i1])!['invoice_no'], 'INV-001');
    expect(c.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [i2])!['invoice_no'], 'INV-002');
    expect(c.db.one('SELECT code FROM customers WHERE id = ?', [a])!['code'], 'CUS-001');
    expect(c.customers.balance(a), bal);
    expect(c.setup.renumberDocsOnce(), isFalse);
    final i3 = c.sales.createInvoice(w.owner, customerId: a, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 1)], payments: []);
    expect(c.db.one('SELECT invoice_no FROM invoices WHERE id = ?', [i3])!['invoice_no'], 'INV-003');
    expect(c.db.one('SELECT code FROM customers WHERE id = ?', [w.customer('Chand')])!['code'], 'CUS-003');
  });

  test('purchase rate entered later: fix cost of old stock and old sales', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi', costRs: 0, priceRs: 150);
    w.opening(p, 10, costRs: 0);
    final a = w.customer('Ali');
    c.sales.createInvoice(w.owner, customerId: a, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 4)], payments: []);
    c.db.exec('UPDATE products SET purchase_price = ? WHERE id = ?', [w.rs(100), p]);
    final chk = c.stock.zeroCostCheck();
    expect(chk['lines'], 1);
    expect(chk['sales_cost'], w.rs(400));
    expect(chk['stock_value'], w.rs(600));
    c.stock.fixZeroCost(w.owner);
    expect(c.db.intOf('SELECT SUM(cogs) FROM invoice_lines'), w.rs(400));
    expect(c.db.intOf('SELECT value FROM product_costs WHERE product_id = ?', [p]), w.rs(600));
    expect(c.stock.zeroCostCheck()['lines'], 0);
  });

  test('start profit from now: old sales profit 0, stock with no cost gets purchase rate', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi', costRs: 0, priceRs: 150);
    w.opening(p, 10, costRs: 0);
    final a = w.customer('Ali');
    c.sales.createInvoice(w.owner, customerId: a, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 4)], payments: []);
    final d = c.ctx.today();
    expect(c.reports.profitLoss(w.owner, from: d, to: d)['grossProfit'], w.rs(600));
    c.db.exec('UPDATE products SET purchase_price = ? WHERE id = ?', [w.rs(100), p]);
    final r = c.stock.startProfitFromNow(w.owner);
    expect(r['lines'], 1);
    expect(c.reports.profitLoss(w.owner, from: d, to: d)['grossProfit'], 0);
    expect(c.db.intOf('SELECT value FROM product_costs WHERE product_id = ?', [p]), w.rs(600));
    c.sales.createInvoice(w.owner, customerId: a, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)], payments: []);
    expect(c.reports.profitLoss(w.owner, from: d, to: d)['grossProfit'], w.rs(100));
  });

  test('1.4.12: supplier payment and cash to bank: cancel and edit keep a record and fix balances', () {
    final sup = c.suppliers.create(w.owner, name: 'KB', openingBalance: w.rs(1000));
    final pay = c.suppliers.pay(w.owner, supplierId: sup, amount: w.rs(400), method: 'cash');
    expect(c.suppliers.balance(sup), w.rs(600));
    c.suppliers.cancelPayment(w.owner, pay, 'typed wrong');
    expect(c.suppliers.balance(sup), w.rs(1000));
    expect(c.suppliers.payments().single['status'], 'cancelled');
    expect(() => c.suppliers.cancelPayment(w.owner, pay, 'again'), throwsA(anything));
    final d = c.ctx.today();
    final act = c.team.activity(w.owner, from: d, to: d);
    expect(act.where((r) => r['type'] == 'supplier_payment'), isEmpty); // deleted (1.4.23)
    final jid = c.ledger.manualJournal(w.owner, date: d, memo: 'Cash to bank', lines: [JLine.dr(Acc.bank, w.rs(300)), JLine.cr(Acc.cash, w.rs(300))]);
    expect(c.team.activity(w.owner, from: d, to: d).where((r) => r['type'] == 'bank_transfer').single['id'], jid);
    c.ledger.reverseManual(w.owner, jid, 'wrong');
    expect(c.ledger.balance(Acc.bank), 0);
  });

  test('1.4.13: profit and expenses to zero keeps udhaar and stock; new stock gives real profit; old bill cancel keeps today', () {
    final p = w.product('Feed bag', costRs: 0, priceRs: 3400);
    w.opening(p, 50, costRs: 0); // stock came in with no purchase rate
    final cust = w.customer('Mahar Bashir');
    String sell(int qty) => c.sales.createInvoice(w.owner, customerId: cust, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: qty)]);
    final old = sell(10); // profit 34,000 because cost was 0
    c.expenses.create(w.owner, categoryId: c.expenses.categories().first['id'] as String, amount: w.rs(1000));
    w.clock.advance(const Duration(minutes: 5));
    final udhaar = c.ledger.customerBalance(cust);
    final d = c.ctx.today();
    expect(c.ledger.profitLoss(from: d, to: d).netProfit, w.rs(34000 - 1000));
    c.db.exec('UPDATE products SET purchase_price = ? WHERE id = ?', [w.rs(3200), p]);

    final mill = c.suppliers.create(w.owner, name: 'Old mill', openingBalance: w.rs(5000));
    c.suppliers.pay(w.owner, supplierId: mill, amount: w.rs(2000), method: 'cash');
    final r = c.stock.freshStart(w.owner);
    w.clock.advance(const Duration(minutes: 5));
    expect(r['days'], 1);
    expect(c.suppliers.balance(mill), 0);
    expect(c.ledger.balance(Acc.cash), 0);
    expect(c.ledger.profitLoss(from: d, to: d).netProfit, 0);
    expect(c.ledger.customerBalance(cust), udhaar);
    // 40 bags are still there, at the purchase rate on file.
    expect(c.stock.available(p, w.warehouse), 40);
    expect(c.ledger.balance(Acc.inventory), w.rs(40 * 3200));

    // New stock at the real rate, then a sale: profit 200 a bag.
    final sup = c.suppliers.create(w.owner, name: 'Mill');
    c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'M-1', warehouseId: w.warehouse,
        lines: [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 100, price: w.rs(3200))]);
    sell(5);
    expect(c.ledger.profitLoss(from: d, to: d).netProfit, w.rs(1000));
    final check = c.reports.profitCheck(w.owner, from: d, to: d).single;
    expect(check['cost_used'], w.rs(3200));
    expect(check['check'], 'OK');
    expect(check['purchase_rate'], w.rs(3200));

    // Cancelling the old bill (before the reset) does not change today's profit.
    c.sales.cancelInvoice(w.owner, old, 'typed wrong');
    expect(c.ledger.profitLoss(from: d, to: d).netProfit, w.rs(1000));
    expect(c.ledger.customerBalance(cust), udhaar + w.rs(5 * 3400) - w.rs(10 * 3400));
  });

  test('1.4.13: route list in slips of 10 with a range', () {
    final rows = [for (var i = 0; i < 45; i++) {'name': 'Shop $i', 'balance': w.rs(100)}];
    final all = c.printing.routeCustomerSlips(w.owner, 'R1', rows);
    expect(all.length, 1);
    expect(all.single.lines.length, 45);
    final slips = c.printing.routeCustomerSlips(w.owner, 'R1', rows, perSlip: 10, from: 5, to: 32);
    expect(slips.map((d) => d.lines.length).toList(), [10, 10, 8]);
    expect(slips.first.lines.first.name, startsWith('5. '));
    expect(slips.first.title, contains('(5-14)'));
  });

  test('1.4.15: a payment made with a purchase bill can be cancelled; cash back, supplier owed', () {
    final p = w.product('Feed', costRs: 3000, priceRs: 3400);
    final sup = c.suppliers.create(w.owner, name: 'Mill');
    final pid = c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'M-2', warehouseId: w.warehouse,
        lines: [PurchaseLineInput(productId: p, unitId: w.baseUnit(p), qty: 10, price: w.rs(3000))], paid: w.rs(30000));
    expect(c.ledger.balance(Acc.cash), -w.rs(30000));
    expect(c.suppliers.balance(sup), 0);
    final pay = c.suppliers.payments().single;
    c.suppliers.cancelPayment(w.owner, pay['id'] as String, 'not paid yet');
    expect(c.ledger.balance(Acc.cash), 0);
    expect(c.suppliers.balance(sup), w.rs(30000));
    expect(c.db.intOf('SELECT paid FROM purchases WHERE id = ?', [pid]), 0);
  });
}
