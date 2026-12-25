import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Standard unit names. Custom names are allowed.
const standardUnits = ['Piece', 'Bottle', 'Pack', 'Box', 'Carton', 'Crate', 'Kilogram', 'Litre'];

class UnitDef {
  final String name;
  final int factor; // base units contained in one of this unit
  final int? salePrice; // optional explicit price for this unit
  final int? purchasePrice;
  final String? barcode;
  const UnitDef(this.name, this.factor, {this.salePrice, this.purchasePrice, this.barcode});
}

class ProductInput {
  String name;
  String? nameUr, barcode, imagePath, category, brand, manufacturer, supplierId, containerTypeId;
  String sku;
  String baseUnit;
  int purchasePrice, retailPrice, wholesalePrice, distributorPrice; // per base unit
  int minStock, maxStock, taxRateBp;
  int minPrice; // lowest sale rate per base unit; 0 = no limit
  bool taxInclusive, trackBatch, trackExpiry, active;
  List<UnitDef> units; // additional units (base unit added automatically)
  ProductInput({
    required this.name,
    required this.sku,
    required this.baseUnit,
    this.nameUr,
    this.barcode,
    this.imagePath,
    this.category,
    this.brand,
    this.manufacturer,
    this.supplierId,
    this.containerTypeId,
    this.purchasePrice = 0,
    this.retailPrice = 0,
    this.wholesalePrice = 0,
    this.distributorPrice = 0,
    this.minStock = 0,
    this.minPrice = 0,
    this.maxStock = 0,
    this.taxRateBp = 0,
    this.taxInclusive = true,
    this.trackBatch = false,
    this.trackExpiry = false,
    this.active = true,
    this.units = const [],
  });
}

class ProductService {
  final Ctx ctx;
  ProductService(this.ctx);
  ZdmDatabase get db => ctx.db;

  String create(Actor actor, ProductInput p, {String? id}) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    _validate(p);
    require(db.one('SELECT 1 FROM products WHERE sku = ?', [p.sku]) == null, 'dup_sku', 'SKU already exists');
    if (p.barcode != null && p.barcode!.isNotEmpty) {
      require(db.one('SELECT 1 FROM products WHERE barcode = ?', [p.barcode]) == null &&
              db.one('SELECT 1 FROM product_units WHERE barcode = ?', [p.barcode]) == null,
          'dup_barcode', 'Barcode already used');
    }
    final pid = id ?? Ids.newId();
    return db.tx(() {
      db.insert('products', {
        'id': pid, ..._row(p), 'created_at': ctx.now(),
      });
      db.insert('product_units', {
        'id': Ids.newId(), 'product_id': pid, 'name': p.baseUnit, 'factor': 1, 'is_base': 1,
        'barcode': p.barcode,
      });
      for (final u in p.units) {
        _addUnit(pid, u);
      }
      db.insert('product_costs', {'product_id': pid, 'qty': 0, 'value': 0,
        'last_unit_cost_milli': p.purchasePrice * 1000});
      ctx.audit(actor, 'product.create', entity: 'product', entityId: pid, details: {'sku': p.sku});
      return pid;
    });
  }

  void update(Actor actor, String productId, ProductInput p) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    _validate(p);
    final dup = db.one('SELECT id FROM products WHERE sku = ? AND id <> ?', [p.sku, productId]);
    require(dup == null, 'dup_sku', 'SKU already exists');
    final old = get(productId);
    db.tx(() {
      final row = _row(p);
      db.update('products', {...row, 'rev': (old['rev'] as int) + 1}, 'id = ?', [productId]);
      db.exec('UPDATE product_units SET name = ?, barcode = ? WHERE product_id = ? AND is_base = 1',
          [p.baseUnit, p.barcode, productId]);
      ctx.audit(actor, 'product.update', entity: 'product', entityId: productId, details: {
        'old_prices': [old['purchase_price'], old['retail_price'], old['wholesale_price'], old['distributor_price']],
        'new_prices': [p.purchasePrice, p.retailPrice, p.wholesalePrice, p.distributorPrice],
      });
    });
  }

  /// Deletes a product with no stock or sales history; a used one is made
  /// inactive instead. Returns true when the record was really deleted.
  bool delete(Actor actor, String productId) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    get(productId);
    final used = db.one('SELECT 1 FROM stock_movements WHERE product_id = ? UNION ALL SELECT 1 FROM invoice_lines WHERE product_id = ? '
        'UNION ALL SELECT 1 FROM order_lines WHERE product_id = ? LIMIT 1', [productId, productId, productId]);
    if (used != null) {
      db.exec('UPDATE products SET active = 0, rev = rev + 1 WHERE id = ?', [productId]);
      ctx.audit(actor, 'product.deactivate', entity: 'product', entityId: productId);
      return false;
    }
    db.tx(() {
      for (final t in ['customer_prices', 'supplier_prices', 'product_costs', 'product_units', 'batches']) {
        try {
          db.exec('DELETE FROM $t WHERE product_id = ?', [productId]);
        } catch (_) {}
      }
      db.exec('DELETE FROM products WHERE id = ?', [productId]);
      ctx.audit(actor, 'product.delete', entity: 'product', entityId: productId);
    });
    return true;
  }

  /// Adds a unit. Factors of units with stock history cannot be changed,
  /// which prevents wrong stock deductions after conversions change.
  String addUnit(Actor actor, String productId, UnitDef u) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    return db.tx(() => _addUnit(productId, u));
  }

  String _addUnit(String productId, UnitDef u) {
    require(u.factor > 0, 'bad_factor', 'Unit factor must be at least 1');
    require(u.name.trim().isNotEmpty, 'unit_name', 'Unit name required');
    require(db.one('SELECT 1 FROM product_units WHERE product_id = ? AND name = ?', [productId, u.name]) == null,
        'dup_unit', 'Unit ${u.name} already exists');
    final id = Ids.newId();
    db.insert('product_units', {
      'id': id, 'product_id': productId, 'name': u.name, 'factor': u.factor, 'is_base': 0,
      'sale_price': u.salePrice, 'purchase_price': u.purchasePrice, 'barcode': u.barcode,
    });
    return id;
  }

  void _validate(ProductInput p) {
    require(p.name.trim().isNotEmpty, 'name_required', 'Product name required');
    require(p.sku.trim().isNotEmpty, 'sku_required', 'SKU required');
    require(p.baseUnit.trim().isNotEmpty, 'unit_required', 'Base unit required');
    for (final v in [p.purchasePrice, p.retailPrice, p.wholesalePrice, p.distributorPrice, p.minStock, p.maxStock]) {
      require(v >= 0, 'negative', 'Prices and stock levels cannot be negative');
    }
    require(p.maxStock == 0 || p.maxStock >= p.minStock, 'min_max', 'Maximum stock must be above minimum');
    require(p.taxRateBp >= 0 && p.taxRateBp <= 10000, 'tax', 'Tax rate must be 0 to 100%');
    if (p.trackExpiry) p.trackBatch = true;
  }

  Row _row(ProductInput p) => {
        'name': p.name.trim(), 'name_ur': p.nameUr, 'sku': p.sku.trim(), 'barcode': p.barcode,
        'image_path': p.imagePath, 'category': p.category, 'brand': p.brand, 'manufacturer': p.manufacturer,
        'supplier_id': p.supplierId, 'base_unit': p.baseUnit, 'purchase_price': p.purchasePrice,
        'retail_price': p.retailPrice, 'wholesale_price': p.wholesalePrice,
        'distributor_price': p.distributorPrice, 'min_stock': p.minStock, 'max_stock': p.maxStock,
        'tax_rate_bp': p.taxRateBp, 'tax_inclusive': p.taxInclusive ? 1 : 0,
        'track_batch': p.trackBatch ? 1 : 0, 'track_expiry': p.trackExpiry ? 1 : 0,
        'container_type_id': p.containerTypeId, 'active': p.active ? 1 : 0,
        'min_price': p.minPrice,
      };

  Row get(String id) {
    final r = db.one('SELECT * FROM products WHERE id = ?', [id]);
    if (r == null) throw ValidationError('product_missing', 'Product not found');
    return r;
  }

  List<Row> units(String productId) =>
      db.query('SELECT * FROM product_units WHERE product_id = ? ORDER BY factor', [productId]);

  /// Carton and piece (1.4.21) switched on in Settings > Features.
  bool get packsOn => !['features_off', 'office_features_off'].any((k) => (db.setting(k) ?? '').contains('"carton_piece"'));

  /// The units to choose from: the piece, and the carton when the product has
  /// one. A carton whose count was changed stays in old bills only (it has
  /// allow_purchase = 0). [keep] is a unit already used on the line.
  List<Row> pickUnits(String productId, {String? keep}) {
    final on = packsOn;
    return units(productId).where((u) => u['is_base'] == 1 || u['id'] == keep || (on && u['allow_purchase'] == 1)).toList();
  }

  /// The product's carton (its biggest pack), or null.
  Row? carton(String productId) => packsOn ? _carton(productId) : null;

  Row? _carton(String productId) => db.one(
      "SELECT * FROM product_units WHERE product_id = ? AND is_base = 0 AND allow_purchase = 1 AND factor > 1 "
      "ORDER BY name = 'Carton' DESC, factor DESC LIMIT 1", [productId]);

  /// Products that are bought and sold in carton and piece.
  Set<String> cartonProducts() => !packsOn ? const {} : {
        for (final r in db.query('SELECT DISTINCT product_id FROM product_units WHERE is_base = 0 AND allow_purchase = 1 AND factor > 1'))
          r['product_id'] as String
      };

  static bool isCartonName(String unit) => RegExp('carton|corton|cartan|ctn', caseSensitive: false).hasMatch(unit);

  /// Sets "1 carton = [pieces] pieces" with the carton's own rates (null =
  /// piece rate x count). Fewer than 2 pieces means no carton. When the count
  /// changes the old carton is kept for old bills and unsent phone sales, so
  /// their quantity never changes.
  void setCarton(Actor actor, String productId, {required int pieces, int? salePrice, int? purchasePrice}) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    final p = get(productId);
    final cur = _carton(productId);
    if (pieces < 2 && cur == null) return;
    db.tx(() {
      if (pieces < 2) {
        _retire(cur!);
      } else {
        require(!isCartonName(p['base_unit'] as String), 'base_is_carton',
            'This product is counted in cartons already. Add it as a new product with the unit Piece, then set the pieces in a carton');
        require((salePrice ?? 0) >= 0 && (purchasePrice ?? 0) >= 0, 'negative', 'Prices cannot be negative');
        final low = (p['min_price'] as int? ?? 0) * pieces;
        require(salePrice == null || salePrice >= low, 'below_min_rate',
            'Carton rate is below the lowest sale rate (${Money.format(low)} for $pieces)');
        final rates = {'sale_price': salePrice, 'purchase_price': purchasePrice};
        if (cur != null && cur['factor'] == pieces) {
          db.update('product_units', rates, 'id = ?', [cur['id']]);
        } else {
          final name = cur?['name'] as String? ?? 'Carton';
          if (cur != null) _retire(cur);
          final before = db.one('SELECT id FROM product_units WHERE product_id = ? AND is_base = 0 AND allow_purchase = 0 AND factor = ?',
              [productId, pieces]);
          if (before != null) {
            db.update('product_units', {...rates, 'name': name, 'barcode': cur?['barcode'], 'allow_purchase': 1}, 'id = ?', [before['id']]);
          } else {
            _addUnit(productId, UnitDef(name, pieces, salePrice: salePrice, purchasePrice: purchasePrice, barcode: cur?['barcode'] as String?));
          }
        }
      }
      ctx.audit(actor, 'product.carton', entity: 'product', entityId: productId,
          details: {'pieces': pieces, 'before': cur?['factor'], 'sale': salePrice, 'purchase': purchasePrice});
    });
  }

  void _retire(Row u) {
    var name = '${u['name']} (${u['factor']})';
    while (db.one('SELECT 1 FROM product_units WHERE product_id = ? AND name = ?', [u['product_id'], name]) != null) {
      name = '$name*';
    }
    db.update('product_units', {'name': name, 'barcode': null, 'allow_purchase': 0}, 'id = ?', [u['id']]);
  }

  /// "No full carton, only 20 pieces" when [baseQty] is less than a carton.
  String? noFullCarton(String productId, int baseQty) {
    final c = carton(productId);
    if (c == null || baseQty <= 0 || baseQty >= (c['factor'] as int)) return null;
    final base = (baseUnit(productId)['name'] as String).toLowerCase();
    return 'No full ${(c['name'] as String).toLowerCase()}, only $baseQty $base${baseQty == 1 || base.endsWith('s') ? '' : 's'}';
  }

  /// A quantity for lists and reports: "2 ctn 5 pc" for a product with a
  /// carton, the plain number for the others.
  String qtyText(Object? productId, int baseQty) =>
      productId is String && carton(productId) != null ? describeQty(productId, baseQty) : '$baseQty';

  Row unit(String unitId) {
    final r = db.one('SELECT * FROM product_units WHERE id = ?', [unitId]);
    if (r == null) throw ValidationError('unit_missing', 'Unit not found');
    return r;
  }

  Row baseUnit(String productId) =>
      db.one('SELECT * FROM product_units WHERE product_id = ? AND is_base = 1', [productId])!;

  Row unitByName(String productId, String name) {
    final r = db.one('SELECT * FROM product_units WHERE product_id = ? AND name = ?', [productId, name]);
    if (r == null) throw ValidationError('unit_missing', 'Unit $name not found');
    return r;
  }

  /// Converts a quantity in [unitId] to base units, checking the unit
  /// belongs to the product. This is the only place conversions happen.
  int toBase(String productId, String unitId, int qty) {
    final u = unit(unitId);
    require(u['product_id'] == productId, 'unit_mismatch', 'Unit does not belong to product');
    require(qty >= 0, 'neg_qty', 'Quantity cannot be negative');
    return qty * (u['factor'] as int);
  }

  /// Formats base quantity as e.g. "2 ctn 5 pc" or "2 Crate + 3 Bottle".
  String describeQty(String productId, int baseQty) {
    final us = pickUnits(productId).reversed.toList();
    final short = us.length > 1 && us.every((u) => _short.containsKey((u['name'] as String).toLowerCase()));
    String n(Row u) => short ? _short[(u['name'] as String).toLowerCase()]! : u['name'] as String;
    if (baseQty == 0) return '0 ${n(us.last)}';
    var rem = baseQty.abs();
    final parts = <String>[];
    for (final u in us) {
      final f = u['factor'] as int;
      if (rem >= f) {
        parts.add('${rem ~/ f} ${n(u)}');
        rem %= f;
      }
    }
    return '${baseQty < 0 ? '-' : ''}${parts.join(short ? ' ' : ' + ')}';
  }

  static const _short = {'carton': 'ctn', 'piece': 'pc', 'pieces': 'pc', 'pcs': 'pc', 'pc': 'pc'};

  /// Price of one [unitId] for [customerId]. Order: customer-specific price,
  /// the unit's own price (not when the customer's tier has its own rate), tier price per base unit × factor.
  int priceFor(String productId, String unitId, {String? customerId, bool special = true}) {
    final u = unit(unitId);
    if (customerId != null && special) {
      final cp = db.one('SELECT price FROM customer_prices WHERE customer_id = ? AND product_id = ? AND unit_id = ?',
          [customerId, productId, unitId]);
      if (cp != null) return cp['price'] as int;
    }
    final p = get(productId);
    var tier = 'retail';
    if (customerId != null) {
      tier = db.scalar<String>('SELECT price_tier FROM customers WHERE id = ?', [customerId]) ?? 'retail';
    }
    final perBase = switch (tier) {
      'wholesale' => p['wholesale_price'] as int,
      'distributor' => p['distributor_price'] as int,
      _ => p['retail_price'] as int,
    };
    // The carton's own rate, unless this customer has a wholesale rate of their own.
    if (u['sale_price'] != null && (perBase == 0 || perBase == p['retail_price'])) return u['sale_price'] as int;
    final fallback = perBase == 0 ? p['retail_price'] as int : perBase;
    return fallback * (u['factor'] as int);
  }

  void setCustomerPrice(Actor actor, String customerId, String productId, String unitId, int price) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    require(price >= 0, 'negative', 'Price cannot be negative');
    db.exec('INSERT INTO customer_prices(customer_id, product_id, unit_id, price) VALUES (?,?,?,?) '
        'ON CONFLICT(customer_id, product_id, unit_id) DO UPDATE SET price = excluded.price',
        [customerId, productId, unitId, price]);
    ctx.audit(actor, 'price.customer', entity: 'customer', entityId: customerId,
        details: {'product': productId, 'unit': unitId, 'price': price});
  }

  /// Customer-specific prices with product and unit names, for the price list screen.
  List<Row> customerPrices(String customerId) => db.query(
      'SELECT cp.*, p.name AS product, u.name AS unit FROM customer_prices cp JOIN products p ON p.id = cp.product_id '
      'JOIN product_units u ON u.id = cp.unit_id WHERE cp.customer_id = ? ORDER BY p.name, u.factor', [customerId]);

  void removeCustomerPrice(Actor actor, String customerId, String productId, String unitId) {
    actor.require(Perm.productsManage);
    ctx.guardWrite();
    db.exec('DELETE FROM customer_prices WHERE customer_id = ? AND product_id = ? AND unit_id = ?', [customerId, productId, unitId]);
    ctx.audit(actor, 'price.customer_removed', entity: 'customer', entityId: customerId,
        details: {'product': productId, 'unit': unitId});
  }

  void setSupplierPrice(Actor actor, String supplierId, String productId, String unitId, int price) {
    actor.require(Perm.purchasesManage);
    ctx.guardWrite();
    db.exec('INSERT INTO supplier_prices(supplier_id, product_id, unit_id, price) VALUES (?,?,?,?) '
        'ON CONFLICT(supplier_id, product_id, unit_id) DO UPDATE SET price = excluded.price',
        [supplierId, productId, unitId, price]);
  }

  String batch(String productId, String batchNo, {String? mfgDate, String? expiryDate}) {
    final r = db.one('SELECT id, expiry_date FROM batches WHERE product_id = ? AND batch_no = ?', [productId, batchNo]);
    if (r != null) {
      if (expiryDate != null && r['expiry_date'] != null) {
        require(r['expiry_date'] == expiryDate, 'batch_expiry_mismatch',
            'Batch $batchNo already exists with a different expiry date');
      }
      return r['id'] as String;
    }
    final id = Ids.newId();
    db.insert('batches', {
      'id': id, 'product_id': productId, 'batch_no': batchNo, 'mfg_date': mfgDate,
      'expiry_date': expiryDate, 'created_at': ctx.now(),
    });
    return id;
  }

  /// Search by name, Urdu name, SKU or barcode (product or unit barcode).
  List<Row> search(String q, {bool activeOnly = true, int limit = 50}) {
    final like = '%${q.trim()}%';
    return db.query(
        'SELECT DISTINCT p.* FROM products p LEFT JOIN product_units u ON u.product_id = p.id '
        'WHERE (p.name LIKE ? OR p.name_ur LIKE ? OR p.sku LIKE ? OR p.barcode = ? OR u.barcode = ?) '
        '${activeOnly ? 'AND p.active = 1' : ''} ORDER BY p.name LIMIT ?',
        [like, like, like, q.trim(), q.trim(), limit]);
  }

  /// Finds a product and unit by scanned barcode.
  ({Row product, Row unit})? byBarcode(String code) {
    final u = db.one('SELECT * FROM product_units WHERE barcode = ?', [code]);
    if (u != null) return (product: get(u['product_id'] as String), unit: u);
    final p = db.one('SELECT * FROM products WHERE barcode = ?', [code]);
    if (p != null) return (product: p, unit: baseUnit(p['id'] as String));
    return null;
  }

  List<Row> all({bool activeOnly = false}) =>
      db.query('SELECT * FROM products ${activeOnly ? 'WHERE active = 1' : ''} ORDER BY name');
}
