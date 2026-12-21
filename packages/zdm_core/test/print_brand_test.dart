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
  });
}
