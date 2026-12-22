import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../context.dart';
import '../db/database.dart';
import '../inventory/products.dart';
import '../parties/parties.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Reads the first sheet of an Excel file (.xlsx) or a CSV file as text cells.
List<List<String>> readSheet(Uint8List bytes) {
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) return _xlsx(bytes);
  if (bytes.length > 4 && bytes[0] == 0xD0 && bytes[1] == 0xCF) {
    throw ValidationError('old_excel', 'This is an old Excel file (.xls). Open it in Excel and save it as .xlsx');
  }
  return _csv(utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', ''));
}

List<List<String>> _csv(String s) {
  final firstLine = s.split('\n').first;
  final sep = ','.allMatches(firstLine).isEmpty && ';'.allMatches(firstLine).isNotEmpty ? ';' : ',';
  final rows = <List<String>>[];
  var row = <String>[], cell = StringBuffer(), quoted = false;
  void endRow() {
    row.add(cell.toString().trim());
    cell = StringBuffer();
    rows.add(row);
    row = [];
  }

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < s.length && s[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == sep) {
      row.add(cell.toString().trim());
      cell = StringBuffer();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

List<List<String>> _xlsx(Uint8List bytes) {
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    XmlDocument? part(String name) {
      final f = zip.files.where((f) => f.name == name).firstOrNull;
      return f == null ? null : XmlDocument.parse(utf8.decode(f.content as List<int>));
    }

    Iterable<XmlElement> all(XmlNode n, String tag) => n.descendants.whereType<XmlElement>().where((e) => e.name.local == tag);
    // Phonetic hints (rPh) are not part of the text.
    String text(XmlElement e) =>
        all(e, 't').where((t) => !t.ancestors.whereType<XmlElement>().any((a) => a.name.local == 'rPh')).map((t) => t.innerText).join();

    final strings = part('xl/sharedStrings.xml');
    final shared = strings == null ? const <String>[] : [for (final si in all(strings, 'si')) text(si)];
    // The first sheet in the workbook's own order.
    var path = 'xl/worksheets/sheet1.xml';
    final wb = part('xl/workbook.xml'), rels = part('xl/_rels/workbook.xml.rels');
    if (wb != null && rels != null) {
      final rid = all(wb, 'sheet').firstOrNull?.attributes.where((a) => a.name.local == 'id' && a.name.prefix != null).firstOrNull?.value;
      final target = all(rels, 'Relationship').where((r) => r.getAttribute('Id') == rid).firstOrNull?.getAttribute('Target');
      if (target != null) path = target.startsWith('/') ? target.substring(1) : 'xl/$target';
    }
    final sheet = part(path);
    if (sheet == null) throw const FormatException('no sheet');
    final out = <List<String>>[];
    for (final r in all(sheet, 'row')) {
      final row = <String>[];
      for (final c in all(r, 'c')) {
        final ref = RegExp(r'^[A-Z]+').stringMatch(c.getAttribute('r') ?? '');
        final col = ref == null ? row.length : ref.codeUnits.fold(0, (a, u) => a * 26 + u - 64) - 1;
        if (col > 200) continue;
        while (row.length <= col) {
          row.add('');
        }
        final v = all(c, 'v').firstOrNull?.innerText ?? '';
        row[col] = switch (c.getAttribute('t')) {
          's' => shared[int.parse(v)],
          'inlineStr' => text(c),
          'str' || 'b' || 'e' => v,
          _ => _number(v),
        }.trim();
      }
      out.add(row);
    }
    return out;
  } on ValidationError {
    rethrow;
  } catch (_) {
    throw ValidationError('bad_excel', 'This Excel file could not be read. Save it again as .xlsx or CSV');
  }
}

/// Excel keeps 3001234567 as 3.001234567E9 and 12.1 as 12.0999999999.
String _number(String v) {
  final d = double.tryParse(v);
  if (d == null || !d.isFinite || d.abs() > 9e15) return v;
  final r = (d * 100).round() / 100;
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(2);
}

/// One row of the file: what it will add, or why it is left out.
class ImportRow {
  final int line;
  final String name, details;
  final String? problem;
  final Object? _data;
  ImportRow(this.line, this.name, this.details, this.problem, this._data);
  bool get ok => problem == null;
}

typedef _Cust = ({CustomerInput input, int balance, String route});

/// Adds customers or products from an Excel/CSV list. [customers] and
/// [products] only read and check; nothing is saved until [save].
class SheetImport {
  final Ctx ctx;
  final CustomerService customerService;
  final RouteService routes;
  final ProductService productService;
  SheetImport(this.ctx, this.customerService, this.routes, this.productService);
  ZdmDatabase get db => ctx.db;

  static const customerColumns = ['Name', 'Shop', 'Mobile', 'Address', 'Route', 'Balance', 'Credit limit'];
  static const productColumns = ['Name', 'Code', 'Unit', 'Purchase rate', 'Sale rate', 'Category', 'Minimum stock', 'Pieces in carton'];

  /// Empty list to fill in Excel (CSV opens in Excel by a double click).
  static List<int> template(List<String> columns) => utf8.encode('\uFEFF${columns.join(',')}\r\n');

  static const _names = <String, List<String>>{
    'Name': ['name', 'customer', 'customername', 'product', 'productname', 'item', 'itemname'],
    'Shop': ['shop', 'shopname'],
    'Mobile': ['mobile', 'phone', 'mobileno', 'phoneno', 'contact', 'whatsapp'],
    'Address': ['address'],
    'Route': ['route', 'routename'],
    'Balance': ['balance', 'udhaar', 'udhar', 'previousbalance', 'openingbalance', 'credit'],
    'Credit limit': ['creditlimit', 'limit'],
    'Code': ['code', 'sku', 'itemcode', 'productcode'],
    'Unit': ['unit', 'baseunit'],
    'Purchase rate': ['purchaserate', 'purchaseprice', 'cost', 'costprice'],
    'Sale rate': ['salerate', 'saleprice', 'rate', 'price', 'retailprice', 'retailrate'],
    'Category': ['category', 'company', 'brand'],
    'Minimum stock': ['minimumstock', 'minstock'],
    'Pieces in carton': ['piecesincarton', 'cartonsize', 'pcsincarton', 'packing'],
  };

  List<(int, String Function(String))> _rows(List<List<String>> sheet, List<String> columns) {
    final h = sheet.indexWhere((r) => r.any((c) => c.isNotEmpty));
    require(h >= 0, 'empty_file', 'The file is empty');
    String key(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    final head = sheet[h].map(key).toList();
    final at = {for (final c in columns) c: head.indexWhere((x) => _names[c]!.contains(x))};
    require(at['Name']! >= 0, 'no_name_column', 'The first row must have the headings: ${columns.join(', ')}');
    require(sheet.length - h <= 5001, 'too_long', 'Up to 5000 rows at a time, please');
    return [
      for (var i = h + 1; i < sheet.length; i++)
        if (sheet[i].any((c) => c.isNotEmpty)) (i + 1, (String c) => at[c]! < 0 || at[c]! >= sheet[i].length ? '' : sheet[i][at[c]!]),
    ];
  }

  static int _money(String s, String what) {
    final t = s.replaceFirst(RegExp(r'^\s*Rs\.?\s*', caseSensitive: false), '');
    if (t.isEmpty || t == '-') return 0;
    return Money.parse(t) ?? (throw ValidationError('bad_amount', '$what "$s" is not an amount'));
  }

  static int _int(String s, String what) {
    if (s.isEmpty) return 0;
    return int.tryParse(s.replaceAll(',', '')) ?? (throw ValidationError('bad_number', '$what "$s" is not a whole number'));
  }

  /// Excel drops the first 0 of a mobile number.
  static String? _mobile(String s) {
    final d = s.replaceAll(RegExp('[^0-9]'), '');
    if (d.isEmpty) return null;
    return d.length == 10 && d.startsWith('3') ? '0$d' : s;
  }

  static String? _opt(String s) => s.isEmpty ? null : s;

  List<ImportRow> customers(List<List<String>> sheet) {
    final names = <String>{}, mobiles = <String>{};
    return [
      for (final (line, cell) in _rows(sheet, customerColumns))
        _row(line, cell('Name'), () {
          final name = cell('Name'), mobile = _mobile(cell('Mobile'));
          require(name.isNotEmpty, 'name_required', 'No name');
          require(mobile == null || mobile.replaceAll(RegExp('[^0-9]'), '').length >= 10, 'bad_mobile', 'Mobile number looks incomplete');
          final limit = _money(cell('Credit limit'), 'Credit limit'), bal = _money(cell('Balance'), 'Balance');
          require(limit >= 0, 'negative', 'Credit limit cannot be negative');
          final input = CustomerInput(name: name, shopName: _opt(cell('Shop')), mobile: mobile, address: _opt(cell('Address')), creditLimit: limit);
          final dup = customerService.findDuplicates(input).firstOrNull;
          require(dup == null, 'exists', 'Already here: ${dup?['name']} (${dup?['code']})');
          final m = mobile?.replaceAll(RegExp('[^0-9]'), '');
          require(!names.contains(name.toLowerCase()) && (m == null || !mobiles.contains(m)), 'twice', 'Same name or mobile twice in this file');
          names.add(name.toLowerCase());
          if (m != null) mobiles.add(m);
          final route = cell('Route');
          return (
            [?mobile, if (route.isNotEmpty) 'Route $route', if (bal != 0) 'Balance ${Money.format(bal)}'].join(' • '),
            (input: input, balance: bal, route: route),
          );
        }),
    ];
  }

  List<ImportRow> products(List<List<String>> sheet) {
    final names = <String>{for (final p in db.query('SELECT name FROM products')) '${p['name']}'.trim().toLowerCase()};
    final codes = <String>{for (final p in db.query('SELECT sku FROM products')) '${p['sku']}'.trim().toLowerCase()};
    var next = 1;
    return [
      for (final (line, cell) in _rows(sheet, productColumns))
        _row(line, cell('Name'), () {
          final name = cell('Name');
          require(name.isNotEmpty, 'name_required', 'No name');
          require(!names.contains(name.toLowerCase()), 'exists', 'A product with this name is already here (or twice in the file)');
          final buy = _money(cell('Purchase rate'), 'Purchase rate'), sale = _money(cell('Sale rate'), 'Sale rate');
          final min = _int(cell('Minimum stock'), 'Minimum stock'), carton = _int(cell('Pieces in carton'), 'Pieces in carton');
          require(buy >= 0 && sale >= 0 && min >= 0 && carton >= 0, 'negative', 'Rates and quantities cannot be negative');
          var code = cell('Code');
          require(!codes.contains(code.toLowerCase()), 'exists', 'Code $code is already used');
          final unit = _opt(cell('Unit')) ?? 'Piece';
          require(carton <= 1 || unit.toLowerCase() != 'carton', 'bad_unit', 'Unit is Carton: leave "Pieces in carton" empty');
          while (code.isEmpty || codes.contains(code.toLowerCase())) {
            code = 'ITEM-${'${next++}'.padLeft(3, '0')}';
          }
          names.add(name.toLowerCase());
          codes.add(code.toLowerCase());
          return (
            '$code • $unit • buy ${Money.format(buy)} • sale ${Money.format(sale)}${carton > 1 ? ' • carton of $carton' : ''}',
            ProductInput(name: name, sku: code, baseUnit: unit, purchasePrice: buy, retailPrice: sale, wholesalePrice: sale,
                distributorPrice: sale, category: _opt(cell('Category')), minStock: min, units: [if (carton > 1) UnitDef('Carton', carton)]),
          );
        }),
    ];
  }

  ImportRow _row(int line, String name, (String, Object) Function() check) {
    try {
      final (details, data) = check();
      return ImportRow(line, name, details, null, data);
    } on ValidationError catch (e) {
      return ImportRow(line, name, '', e.message, null);
    }
  }

  /// Saves the good rows, all together or not at all. Returns how many.
  int save(Actor actor, List<ImportRow> rows) => db.tx(() {
        final routeIds = {for (final r in routes.routes()) '${r['name']}'.trim().toLowerCase(): r['id'] as String};
        var n = 0;
        for (final r in rows.where((r) => r.ok)) {
          final d = r._data;
          if (d is ProductInput) {
            productService.create(actor, d);
          } else {
            final c = d as _Cust;
            if (c.route.isNotEmpty) {
              c.input.routeId = routeIds[c.route.toLowerCase()] ??= routes.createRoute(actor, name: c.route);
            }
            customerService.create(actor, c.input, openingBalance: c.balance);
          }
          n++;
        }
        ctx.audit(actor, 'import.sheet', details: {'rows': n});
        return n;
      });
}
