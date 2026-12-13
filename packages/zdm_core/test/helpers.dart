import 'package:zdm_core/zdm_core.dart';

/// Fresh in-memory company with a fixed clock (2026-12-12 10:00 PKT).
class World {
  final ZdmCore core;
  final FixedClock clock;
  final Actor owner = Actor.system();
  late final String warehouse;
  World._(this.core, this.clock) {
    warehouse = core.stock.createWarehouse(owner, 'Main Warehouse');
  }
  factory World({String? licensePublicKey}) {
    final clock = FixedClock(DateTime.utc(2026, 12, 12, 5));
    return World._(ZdmCore.open(ZdmDatabase.memory(), clock: clock, deviceId: 'office', licensePublicKey: licensePublicKey), clock);
  }

  int rs(num r) => Money.fromRupees(r);

  String product(String name, {String sku = '', int costRs = 100, int priceRs = 150, String base = 'Bottle',
      List<UnitDef> units = const [], String? containerTypeId}) {
    return core.products.create(
        owner,
        ProductInput(
            name: name, sku: sku.isEmpty ? name.toUpperCase().replaceAll(' ', '-') : sku, baseUnit: base,
            purchasePrice: rs(costRs), retailPrice: rs(priceRs), wholesalePrice: rs(priceRs),
            distributorPrice: rs(priceRs), units: units, containerTypeId: containerTypeId));
  }

  String baseUnit(String productId) => core.products.baseUnit(productId)['id'] as String;

  void opening(String productId, int qty, {int costRs = 100, String? location}) => core.stock.openingStock(owner,
      productId: productId, locationId: location ?? warehouse, baseQty: qty, unitCost: rs(costRs));

  String customer(String name, {int openingRs = 0, String? mobile, String? salesmanId, String? routeId, int creditLimitRs = 0}) =>
      core.customers.create(
          owner, CustomerInput(name: name, mobile: mobile, salesmanId: salesmanId, routeId: routeId, creditLimit: rs(creditLimitRs)),
          openingBalance: rs(openingRs));

  Actor role(String roleName, {String? staffId, String userId = 'u1'}) => Actor(
      userId: userId, displayName: roleName, roleName: roleName,
      permissions: DefaultRoles.definitions[roleName]!.toSet(), staffId: staffId);
}
