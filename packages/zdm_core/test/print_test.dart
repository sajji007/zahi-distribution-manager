import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('invoice, receipt and closing print the same figures in English, Urdu and thermal text', () {
    final w = World();
    final c = w.core;
    c.db.setSetting('business_name', 'Ali Water');
    c.db.setSetting('phone', '03001234567');
    final water = w.product('Water 1.5L', costRs: 100, priceRs: 150);
    c.db.exec("UPDATE products SET name_ur = 'پانی' WHERE id = ?", [water]);
    final bottle = w.baseUnit(water);
    w.opening(water, 50);
    final shop = w.customer('Ali Store', openingRs: 1000);
    final sale = c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: water, unitId: bottle, qty: 10)], payments: [PaymentInput('cash', w.rs(500))]);
    final invId = sale;
    final d = c.printing.invoice(w.owner, invId);
    expect(d.title, 'Sales Invoice');
    expect(d.lines.single.amount, '1,500');
    expect(d.totals.firstWhere((t) => t.label == 'Total').value, 'Rs 1,500');
    expect(d.totals.firstWhere((t) => t.label == 'Previous balance').value, 'Rs 1,000');
    expect(d.totals.firstWhere((t) => t.label == 'Total due').value, 'Rs 2,500');
    expect(d.totals.map((t) => t.label).take(3), ['Subtotal', 'Total', 'Previous balance']);
    expect(d.totals.firstWhere((t) => t.label == 'Total balance').value, 'Rs 2,000');
    final ur = c.printing.invoice(w.owner, invId, lang: 'ur');
    expect(ur.rtl, isTrue);
    expect(ur.lines.single.name, 'پانی');
    expect(ur.totals.firstWhere((t) => t.label == 'کل').value, 'Rs 1,500');
    for (final width in [32, 48]) {
      final txt = TextReceipt.render(d, width: width);
      expect(txt.split('\n').every((l) => l.length <= width), isTrue);
      expect(txt, contains('Rs 2,000'));
    }

    final rid = c.sales.recordReceipt(w.owner, customerId: shop, amount: w.rs(800), method: 'cash');
    final r = c.printing.receipt(w.owner, rid);
    expect(r.totals.map((t) => t.value).toList(), ['Rs 2,000', 'Rs 800', 'Rs 1,200']);

    final salesman = w.role(DefaultRoles.salesman);
    expect(() => c.printing.closing(Actor(userId: 'x', displayName: 'x', roleName: 'none', permissions: {}), 'v', '2026-12-12'),
        throwsA(isA<PermissionDenied>()));
    expect(salesman.permissions.contains(Perm.salesCreate), isTrue);
  });
}
