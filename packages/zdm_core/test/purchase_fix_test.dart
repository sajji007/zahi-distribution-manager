import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

import 'helpers.dart';

void main() {
  late World w;
  late ZdmCore c;
  late String p, unit, sup, shop;
  setUp(() {
    w = World();
    c = w.core;
    p = w.product('Pepsi');
    unit = w.baseUnit(p);
    sup = c.suppliers.create(w.owner, name: 'Pepsi Co');
    shop = w.customer('Ali');
  });
  void later() => w.clock.advance(const Duration(minutes: 1));
  String buy(int qty, num rate, {String no = 'B-1', num paid = 0}) {
    later();
    final id = c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: no, warehouseId: w.warehouse, paid: w.rs(paid),
        lines: [PurchaseLineInput(productId: p, unitId: unit, qty: qty, price: w.rs(rate))]);
    later();
    return id;
  }

  String edit(String id, int qty, num rate, {num paid = 0}) => c.purchases.editPurchase(w.owner, id, reason: 'wrong rate',
      supplierId: sup, supplierInvoiceNo: 'B-1', warehouseId: w.warehouse, paid: w.rs(paid),
      lines: [PurchaseLineInput(productId: p, unitId: unit, qty: qty, price: w.rs(rate))]);
  void sell(int qty) {
    c.sales.createInvoice(w.owner, customerId: shop, kind: 'counter', locationId: w.warehouse,
        lines: [SaleLineInput(productId: p, unitId: unit, qty: qty)], payments: []);
    later();
  }

  // Stock value in the ledger always equals the cost pool, and quantity the shelves.
  void booksAgree() {
    expect(c.ledger.balance(Acc.inventory), c.stock.inventoryValue());
    expect(c.stock.cost(p).qty, c.stock.totalOnHand(p));
    final tb = c.ledger.trialBalance();
    expect(tb.fold<int>(0, (a, r) => a + (r['debit'] as int)), tb.fold<int>(0, (a, r) => a + (r['credit'] as int)));
  }

  test('deleting a purchase bill puts stock, khata and cash back and frees its bill number', () {
    buy(10, 100, no: 'A-1');
    final cash = c.ledger.balance(Acc.cash), khata = c.suppliers.balance(sup);
    final id = buy(5, 400, paid: 700);
    c.purchases.cancelPurchase(w.owner, id, 'entered twice');
    expect(c.stock.totalOnHand(p), 10);
    expect(c.stock.cost(p).value, w.rs(1000));
    expect(c.suppliers.balance(sup), khata);
    expect(c.ledger.balance(Acc.cash), cash);
    expect(c.purchases.purchases(), hasLength(1));
    expect(c.purchases.purchases(withCancelled: true), hasLength(2));
    booksAgree();
    expect(() => c.purchases.cancelPurchase(w.owner, id, 'again'), throwsA(isA<ValidationError>()));
    buy(5, 40);
    booksAgree();
  });

  test('a bill whose goods are sold is not deleted, and nothing changes', () {
    final id = buy(10, 100);
    sell(4);
    expect(() => c.purchases.cancelPurchase(w.owner, id, 'mistake'), throwsA(isA<ValidationError>()));
    expect(c.purchases.purchase(id)['status'], 'posted');
    expect(c.stock.totalOnHand(p), 6);
    expect(() => edit(id, 3, 100), throwsA(isA<ValidationError>()));
    booksAgree();
  });

  test('editing the rate after some goods are sold gives the same result as entering it right', () {
    // Right from the start.
    buy(10, 100, no: 'A-1');
    buy(10, 120);
    sell(15);
    final right = (c.stock.cost(p), c.ledger.balance(Acc.cogs), c.suppliers.balance(sup));
    // Entered wrong, then edited twice.
    setUpAgain() {
      w = World();
      c = w.core;
      p = w.product('Pepsi');
      unit = w.baseUnit(p);
      sup = c.suppliers.create(w.owner, name: 'Pepsi Co');
      shop = w.customer('Ali');
    }

    setUpAgain();
    buy(10, 100, no: 'A-1');
    final id = buy(10, 1200, paid: 500);
    final no = c.purchases.purchase(id)['purchase_no'];
    sell(15);
    final id2 = edit(id, 12, 90, paid: 200);
    booksAgree();
    final id3 = edit(id2, 10, 120);
    booksAgree();
    expect(c.purchases.purchase(id3)['purchase_no'], no);
    expect((c.stock.cost(p), c.ledger.balance(Acc.cogs), c.suppliers.balance(sup)), right);
    expect(c.ledger.balance(Acc.cash), 0);
    expect(c.purchases.purchases(), hasLength(2));
  });

  test('a returned bill or one from before the fresh start is not changed; staff cannot change one', () {
    final a = buy(10, 100);
    final line = c.purchases.lines(a).single;
    c.purchases.returnToSupplier(w.owner, supplierId: sup, locationId: w.warehouse, purchaseId: a, reason: 'damaged',
        lines: [(productId: p, baseQty: 2, amount: w.rs(200), purchaseLineId: line['id'] as String, batchId: null)]);
    expect(c.suppliers.balance(sup), w.rs(800));
    expect(() => c.purchases.cancelPurchase(w.owner, a, 'mistake'), throwsA(isA<ValidationError>()));
    final b = buy(5, 100, no: 'B-2');
    expect(() => c.purchases.cancelPurchase(w.role('Warehouse Keeper'), b, 'mistake'), throwsA(isA<PermissionDenied>()));
    c.stock.resetStockAndProfit(w.owner);
    later();
    expect(() => c.purchases.cancelPurchase(w.owner, b, 'mistake'), throwsA(isA<ValidationError>()));
  });

  test('a bill received against a purchase order opens the order again when deleted', () {
    final po = c.purchases.createPO(w.owner, supplierId: sup, lines: [PurchaseLineInput(productId: p, unitId: unit, qty: 10, price: w.rs(100))]);
    final pl = c.db.one('SELECT id FROM purchase_order_lines')!['id'] as String;
    final id = c.purchases.post(w.owner, supplierId: sup, supplierInvoiceNo: 'X', warehouseId: w.warehouse, poId: po,
        lines: [PurchaseLineInput(productId: p, unitId: unit, qty: 10, price: w.rs(100), poLineId: pl)]);
    String status() => c.db.one('SELECT status FROM purchase_orders')!['status'] as String;
    expect(status(), 'received');
    final id2 = edit(id, 6, 100);
    expect(status(), 'partial');
    c.purchases.cancelPurchase(w.owner, id2, 'mistake');
    expect(status(), 'open');
  });

  test('purchase orders stay hidden until used or switched on', () {
    expect(c.setup.featureOn('reorder_low_stock'), isFalse);
    c.setup.setFeature(w.owner, 'reorder_low_stock', true);
    expect(c.setup.featureOn('reorder_low_stock'), isTrue);
    c.setup.setFeature(w.owner, 'reorder_low_stock', false);
    expect(c.setup.featureOn('reorder_low_stock'), isFalse);
  });

  test('customers and products come in from CSV and Excel; bad and repeated rows are left out', () {
    final rows = c.sheetImport.customers(readSheet(utf8.encode('\uFEFFName,Mobile,Route,Balance,Credit limit\r\n'
        '"Bilal, Store",3001234567,Monday,"1,250.50",5000\r\nALI,,,,\r\nCity Mart,12,,,\r\n\r\nNoor,,monday,-300,\r\nnoor,,,,\r\nZed,,,abc,\r\n')));
    expect([for (final r in rows) r.ok], [true, false, false, true, false, false]);
    expect(c.sheetImport.save(w.owner, rows), 2);
    final b = c.db.one("SELECT * FROM customers WHERE name = 'Bilal, Store'")!;
    expect(b['mobile'], '03001234567');
    expect(b['credit_limit'], w.rs(5000));
    expect(c.customers.balance(b['id'] as String), 125050);
    expect(c.routes.routes().single['name'], 'Monday');

    final zip = Archive();
    void add(String n, String s) => zip.addFile(ArchiveFile.bytes(n, utf8.encode(s)));
    add('xl/sharedStrings.xml', '<sst><si><t>Product name</t></si><si><r><t>Lays </t></r><r><t>50g</t></r></si></sst>');
    add('xl/workbook.xml', '<workbook xmlns:r="x"><sheets><sheet name="A" r:id="rId3"/></sheets></workbook>');
    add('xl/_rels/workbook.xml.rels', '<Relationships><Relationship Id="rId3" Target="worksheets/sheet7.xml"/></Relationships>');
    add('xl/worksheets/sheet7.xml', '<worksheet><sheetData>'
        '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t>Sale Rate</t></is></c><c r="D1" t="str"><v>Pieces in carton</v></c></row>'
        '<row r="2"><c r="A2" t="s"><v>1</v></c><c r="C2"><v>45.299999999999997</v></c><c r="D2"><v>24</v></c></row></sheetData></worksheet>');
    final prods = c.sheetImport.products(readSheet(Uint8List.fromList(ZipEncoder().encode(zip))));
    expect(prods.single.problem, isNull);
    c.sheetImport.save(w.owner, prods);
    final l = c.db.one("SELECT * FROM products WHERE name = 'Lays 50g'")!;
    expect((l['retail_price'], l['sku']), (4530, 'ITEM-001'));
    expect(c.products.units(l['id'] as String).map((u) => u['factor']), containsAll([1, 24]));
    expect(() => c.sheetImport.products(readSheet(utf8.encode('a,b\n1,2'))), throwsA(isA<ValidationError>()));
  });
}
