import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

class SchemeResult {
  final String? schemeId;
  final int discount; // money off the line
  final int freeBaseQty; // free units of the line product (or freeProductId)
  final String? freeProductId;
  final bool supplierFunded;
  final String? supplierId;
  const SchemeResult({this.schemeId, this.discount = 0, this.freeBaseQty = 0, this.freeProductId,
      this.supplierFunded = false, this.supplierId});
  static const none = SchemeResult();
}

/// Promotional schemes. Discount value, free quantity, revenue and cost are
/// kept apart: discounts reduce revenue (Sales Discounts), free goods move
/// stock at cost into Promotional Free Goods expense (or a supplier claim
/// when supplier-funded).
class SchemeService {
  final Ctx ctx;
  SchemeService(this.ctx);
  ZdmDatabase get db => ctx.db;

  /// Types:
  /// * percent: [value] basis points off line value (1000 = 10%)
  /// * fixed: [value] paisa off per qualifying line
  /// * qty_discount: [value] paisa off per base unit when qty ≥ min
  /// * buy_x_get_y: every [buyBaseQty] base units bought gives
  ///   [freeBaseQty] free (carton scheme: buy = 12 × N)
  String create(Actor actor, {required String name, required String type, String? productId, String? category,
      String? customerCategory, int minBaseQty = 0, int buyBaseQty = 0, int freeBaseQty = 0, String? freeProductId,
      int value = 0, required String startDate, required String endDate, bool supplierFunded = false,
      String? supplierId, String? id}) {
    actor.require(Perm.schemesManage);
    ctx.guardWrite();
    require(['percent', 'fixed', 'qty_discount', 'buy_x_get_y'].contains(type), 'bad_type', 'Invalid scheme type');
    require(productId != null || category != null, 'scope_required', 'Choose a product or a category');
    require(startDate.compareTo(endDate) <= 0, 'bad_dates', 'Start date is after end date');
    if (type == 'percent') require(value > 0 && value <= 10000, 'bad_value', 'Percent must be 0.01 to 100');
    if (type == 'buy_x_get_y') require(buyBaseQty > 0 && freeBaseQty > 0, 'bad_value', 'Buy and free quantities required');
    if (type == 'fixed' || type == 'qty_discount') require(value > 0, 'bad_value', 'Discount amount required');
    if (supplierFunded) require(supplierId != null, 'supplier_required', 'Supplier required for supplier-funded scheme');
    // Conflict prevention: no two active schemes for the same scope and
    // customer category with overlapping dates.
    final clash = db.one(
        'SELECT name FROM schemes WHERE active = 1 AND COALESCE(product_id,\'\') = COALESCE(?,\'\') '
        'AND COALESCE(category,\'\') = COALESCE(?,\'\') AND COALESCE(customer_category,\'\') = COALESCE(?,\'\') '
        'AND NOT (end_date < ? OR start_date > ?)',
        [productId, category, customerCategory, startDate, endDate]);
    if (clash != null) {
      throw ValidationError('scheme_conflict', 'Overlaps with active scheme "${clash['name']}"');
    }
    final sid = id ?? Ids.newId();
    db.insert('schemes', {
      'id': sid, 'name': name, 'type': type, 'product_id': productId, 'category': category,
      'customer_category': customerCategory, 'min_base_qty': minBaseQty, 'buy_base_qty': buyBaseQty,
      'free_base_qty': freeBaseQty, 'free_product_id': freeProductId, 'value': value, 'start_date': startDate,
      'end_date': endDate, 'supplier_funded': supplierFunded ? 1 : 0, 'supplier_id': supplierId,
      'created_at': ctx.now(),
    });
    ctx.audit(actor, 'scheme.create', entity: 'scheme', entityId: sid);
    return sid;
  }

  void deactivate(Actor actor, String id) {
    actor.require(Perm.schemesManage);
    db.exec('UPDATE schemes SET active = 0, rev = rev + 1 WHERE id = ?', [id]);
    ctx.audit(actor, 'scheme.deactivate', entity: 'scheme', entityId: id);
  }

  /// Best applicable scheme for one line. Product-specific schemes take
  /// priority over category schemes; customer-category-specific over general.
  SchemeResult apply({required String productId, required int baseQty, required int lineValue,
      String? customerCategory, required String date}) {
    final category = db.scalar<String>('SELECT category FROM products WHERE id = ?', [productId]);
    final candidates = db.query(
        'SELECT * FROM schemes WHERE active = 1 AND start_date <= ? AND end_date >= ? '
        'AND (product_id = ? OR (product_id IS NULL AND category = ?)) '
        'AND (customer_category IS NULL OR customer_category = ?) '
        'ORDER BY CASE WHEN product_id IS NULL THEN 1 ELSE 0 END, CASE WHEN customer_category IS NULL THEN 1 ELSE 0 END',
        [date, date, productId, category, customerCategory]);
    for (final s in candidates) {
      if (baseQty < (s['min_base_qty'] as int)) continue;
      final r = _compute(s, baseQty, lineValue);
      if (r != null) return r;
    }
    return SchemeResult.none;
  }

  SchemeResult? _compute(Row s, int baseQty, int lineValue) {
    final funded = s['supplier_funded'] == 1;
    final sup = s['supplier_id'] as String?;
    switch (s['type']) {
      case 'percent':
        return SchemeResult(schemeId: s['id'] as String, discount: Money.mulDiv(lineValue, s['value'] as int, 10000),
            supplierFunded: funded, supplierId: sup);
      case 'fixed':
        final d = s['value'] as int;
        return SchemeResult(schemeId: s['id'] as String, discount: d > lineValue ? lineValue : d,
            supplierFunded: funded, supplierId: sup);
      case 'qty_discount':
        final d = (s['value'] as int) * baseQty;
        return SchemeResult(schemeId: s['id'] as String, discount: d > lineValue ? lineValue : d,
            supplierFunded: funded, supplierId: sup);
      case 'buy_x_get_y':
        final buy = s['buy_base_qty'] as int;
        final sets = baseQty ~/ buy;
        if (sets == 0) return null;
        return SchemeResult(schemeId: s['id'] as String, freeBaseQty: sets * (s['free_base_qty'] as int),
            freeProductId: s['free_product_id'] as String?, supplierFunded: funded, supplierId: sup);
    }
    return null;
  }

  List<Row> active(String date) =>
      db.query('SELECT * FROM schemes WHERE active = 1 AND start_date <= ? AND end_date >= ? ORDER BY name', [date, date]);

  List<Row> all() => db.query('SELECT * FROM schemes ORDER BY created_at DESC');
}
