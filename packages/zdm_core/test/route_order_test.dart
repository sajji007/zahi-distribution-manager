import 'package:test/test.dart';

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
}
