import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('every bill carries Zahi Tech branding; header and thank-you lines can be changed', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi 1.5L');
    w.opening(p, 20);
    final shop = w.customer('Ali Store');
    final inv = c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)], payments: []);
    var d = c.printing.invoice(w.owner, inv);
    expect(d.footer.last, contains('03018820444'));
    expect(d.footer, contains('Thank you for your business'));
    c.setup.setSetting(w.owner, 'print_header', 'Wholesale only');
    c.setup.setSetting(w.owner, 'print_thanks', 'Shukriya, phir aaiye');
    c.setup.setSetting(w.owner, 'print_font_scale', '1.15');
    d = c.printing.invoice(w.owner, inv);
    expect(d.businessLines.last, 'Wholesale only');
    expect(d.footer, contains('Shukriya, phir aaiye'));
    expect(d.footer.last, contains('Zahi Tech'));
  });

  test('printer settings choose what prints; branding always stays', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi 1.5L');
    w.opening(p, 20);
    final shop = w.customer('Ali Store', mobile: '03001112223');
    c.setup.setSetting(w.owner, 'phone', '0300-1234567');
    final inv = c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)], payments: []);
    var d = c.printing.invoice(w.owner, inv);
    expect(d.totals.map((k) => k.label), containsAll(['Previous balance', 'Total due']));
    expect(d.meta.map((k) => k.label), isNot(contains('Mobile')));
    for (final k in ['previous', 'phone', 'thanks', 'customer_code']) {
      c.setup.setSetting(w.owner, 'print_show_$k', '0');
    }
    c.setup.setSetting(w.owner, 'print_show_customer_mobile', '1');
    c.setup.setSetting(w.owner, 'print_style_roll', 'modern');
    d = c.printing.invoice(w.owner, inv);
    expect(d.totals.map((k) => k.label), isNot(contains('Previous balance')));
    expect(d.businessLines.any((l) => l.contains('0300-1234567')), isFalse);
    expect(d.footer, isNot(contains('Thank you for your business')));
    expect(d.footer.last, contains('03018820444'));
    expect(d.meta.firstWhere((k) => k.label == 'Customer').value, 'Ali Store');
    expect(d.meta.firstWhere((k) => k.label == 'Mobile').value, '03001112223');
    expect(() => c.setup.setSetting(w.owner, 'sync_key', 'x'), throwsA(anything));
    // Payment QR: uploaded in Printer settings, printed when ticked.
    expect(d.qr, isNull);
    final png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
    c.setup.setPrintQr(w.owner, png);
    c.setup.setSetting(w.owner, 'print_qr_label', 'JazzCash 0300-1234567');
    d = c.printing.invoice(w.owner, inv);
    expect(d.qr, isNotNull);
    expect(d.qrLabel, 'JazzCash 0300-1234567');
    c.setup.setSetting(w.owner, 'print_show_qr', '0');
    expect(c.printing.invoice(w.owner, inv).qr, isNull);
    expect(() => c.setup.setPrintQr(w.owner, [1, 2, 3]), throwsA(anything));
  });

  test('bill copies: 1 = shop copy only, 2 = shop copy + office copy', () {
    final w = World();
    final c = w.core;
    final p = w.product('Pepsi 1.5L');
    w.opening(p, 20);
    final shop = w.customer('Ali Store');
    final inv = c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)], payments: []);
    final d = c.printing.invoice(w.owner, inv);
    expect(d.bill, isTrue);
    expect(PrintDoc.withCopies([d], 1), [d]);
    c.setup.setSetting(w.owner, 'print_copies', '2');
    final two = PrintDoc.withCopies([d], 2);
    expect(two.length, 2);
    expect(two[0].meta.first.value, 'Shop copy');
    expect(two[1].meta.first.value, 'Office copy');
    expect(two[1].totals.last.value, d.totals.last.value);
  });

  test('deposit slips: bank deposit, salesman cash slip, day recovery summary (tick off by default)', () {
    final w = World();
    final core = w.core;
    expect(core.printing.depositSlips, isFalse);
    core.setup.setSetting(w.owner, 'print_show_deposit_slips', '1');
    expect(core.printing.depositSlips, isTrue);
    final staff = core.staff.create(w.owner, name: 'Bilal', kind: 'salesman');
    final uid = core.users.create(w.owner, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.manager, pin: '1234', staffId: staff);
    final bilal = core.users.actorFor(uid);
    final cust = w.customer('Shop A', openingRs: 5000);
    core.sales.recordReceipt(bilal, customerId: cust, amount: w.rs(3000), method: 'cash');
    final h = core.team.receiveCash(w.owner, userId: uid, amount: w.rs(2000));
    final slip = core.printing.cashHandoverSlip(w.owner, h);
    expect(slip.meta.map((m) => m.value), containsAll(['Bilal']));
    expect(slip.totals.last.value, Money.format(w.rs(2000)));
    final e = core.ledger.manualJournal(w.owner, date: core.ctx.today(), memo: 'Cash to bank: HBL 1234',
        lines: [JLine.dr(Acc.bank, w.rs(1500)), JLine.cr(Acc.cash, w.rs(1500))]);
    final bank = core.printing.bankDepositSlip(w.owner, e);
    expect(bank.meta.map((m) => m.value), contains('HBL 1234'));
    expect(bank.totals.single.value, Money.format(w.rs(1500)));
    final sum = core.printing.recoverySummary(w.owner, core.ctx.today());
    final v = {for (final t in sum.totals) t.label: t.value};
    expect(v['Total recovery'], Money.format(w.rs(3000)));
    expect(v['Cash from salesmen'], Money.format(w.rs(2000)));
    expect(v['Cash deposited in bank'], Money.format(w.rs(1500)));
    expect(() => core.printing.recoverySummary(bilal, core.ctx.today()), throwsA(anything));
  });

  test('route customer list prints each shop with its own balance; total only for owner/admin', () {
    final w = World();
    final core = w.core;
    final rows = [
      {'name': 'Ali Store', 'mobile': '0300', 'visit_seq': 1, 'balance': w.rs(500)},
      {'name': 'Babar Store', 'mobile': '', 'visit_seq': 2, 'balance': 0},
    ];
    final d = core.printing.routeCustomerList(w.owner, 'Route 1', rows);
    expect(d.title, contains('Route 1'));
    expect(d.lines.length, 2);
    expect(d.lines.first.name, '1. Ali Store');
    expect(d.totals.single.value, Money.format(w.rs(500)));
    final staff = core.staff.create(w.owner, name: 'Bilal', kind: 'salesman');
    final uid = core.users.create(w.owner, username: 'bilal', displayName: 'Bilal', role: DefaultRoles.salesman, pin: '1234', staffId: staff);
    expect(core.printing.routeCustomerList(core.users.actorFor(uid), 'Route 1', rows).totals, isEmpty);
  });
}
