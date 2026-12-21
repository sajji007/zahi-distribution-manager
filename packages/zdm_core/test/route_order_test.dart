import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  test('route shops keep the order 1, 2, 3 and a shop taken off leaves the route', () {
    final w = World();
    final c = w.core;
    final rid = c.routes.createRoute(w.owner, name: 'Monday Main Bazar');
    final a = w.customer('Ali Store'), b = w.customer('Bilal Store'), d = w.customer('Danish Mart');
    c.routes.setVisitSequence(w.owner, rid, [b, a, d]);
    expect(c.routes.routeCustomers(rid).map((r) => r['name']), ['Bilal Store', 'Ali Store', 'Danish Mart']);
    c.routes.setVisitSequence(w.owner, rid, [d, b]);
    expect(c.routes.routeCustomers(rid).map((r) => r['name']), ['Danish Mart', 'Bilal Store']);
    expect(c.db.one('SELECT route_id FROM customers WHERE id = ?', [a])!['route_id'], isNull);
  });

  test('route sheet, route visits and shops with no bill', () {
    final w = World();
    final c = w.core;
    final rid = c.routes.createRoute(w.owner, name: 'Main Bazar');
    final a = w.customer('Ali Store', openingRs: 500), b = w.customer('Bilal Store');
    c.routes.setVisitSequence(w.owner, rid, [a, b]);
    final p = w.product('Cola');
    w.opening(p, 50);
    final wh = c.db.query("SELECT id FROM locations WHERE type = 'warehouse'").first['id'] as String;
    c.sales.createInvoice(w.owner, customerId: b, kind: 'counter', locationId: wh,
        lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 2)], payments: [PaymentInput('cash', w.rs(300))]);
    final sheet = c.reports.routeSheet(w.owner, rid);
    expect(sheet.map((r) => r['shop']), ['Ali Store', 'Bilal Store']);
    expect(sheet.first['balance'], w.rs(500));
    expect(sheet.last['last_bill'], c.ctx.today());
    final visits = c.reports.routeVisits(w.owner, date: c.ctx.today());
    expect({for (final v in visits) v['shop']: v['result']}, {'Ali Store': 'missed', 'Bilal Store': 'sale'});
    final dormant = c.reports.dormantShops(w.owner, days: 15);
    expect(dormant.map((r) => r['shop']), ['Ali Store']);
    expect(dormant.single['last_bill'], 'never');
  });

  test('orders waiting two days or more show on the dashboard', () {
    final w = World();
    final c = w.core;
    final p = w.product('Cola');
    final shop = w.customer('Shop');
    c.orders.create(w.owner, customerId: shop, lines: [SaleLineInput(productId: p, unitId: w.baseUnit(p), qty: 3)]);
    expect(c.reports.dashboard(w.owner)['orders_late'], 0);
    final later = DateTime.parse(c.ctx.today()).add(const Duration(days: 3)).toIso8601String().substring(0, 10);
    expect(c.reports.dashboard(w.owner, date: later)['orders_late'], 1);
  });

  test('owner alerts: shops above credit limit; salesman targets this month', () {
    final w = World();
    final c = w.core;
    w.customer('Over Shop', openingRs: 6000, creditLimitRs: 5000);
    w.customer('Fine Shop', openingRs: 1000, creditLimitRs: 5000);
    w.customer('No Limit', openingRs: 9000);
    expect(c.reports.dashboard(w.owner)['over_limit_shops'], 1);
    final s1 = c.staff.create(w.owner, name: 'Asif', kind: 'salesman', monthlySalesTarget: w.rs(100000), monthlyRecoveryTarget: w.rs(50000));
    c.staff.create(w.owner, name: 'No Target', kind: 'salesman');
    final t = c.reports.salesmanTargets(w.owner);
    expect(t.length, 1);
    expect(t.single['salesman'], 'Asif');
    expect(t.single['sales_target'], w.rs(100000));
    expect(s1, isNotEmpty);
  });
}
