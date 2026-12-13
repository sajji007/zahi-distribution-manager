import 'dart:convert';
import 'dart:typed_data';

import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import '../vehicles/vehicles.dart';

/// One row of a printed table.
class PrintLine {
  final String name;
  final String qty;
  final String rate;
  final String amount;
  const PrintLine(this.name, this.qty, this.rate, this.amount);
}

class PrintKV {
  final String label;
  final String value;
  final bool strong;
  const PrintKV(this.label, this.value, {this.strong = false});
}

/// Paper-independent printed document. The PDF renderer (A4, 80mm, 58mm)
/// and the plain-text thermal renderer both draw from this, so every
/// format shows the same figures.
/// The logo saved in Settings, or null.
Uint8List? companyLogo(ZdmDatabase db) {
  final b = db.setting('company_logo');
  if (b == null || b.isEmpty) return null;
  try {
    return base64Decode(b);
  } catch (_) {
    return null;
  }
}

class PrintDoc {
  final String lang; // en or ur
  final String businessName;
  final List<String> businessLines;
  final String title;
  final List<PrintKV> meta;
  final List<String> columns;
  final List<PrintLine> lines;
  final List<PrintKV> totals;
  final List<String> footer;
  /// Company logo (PNG or JPEG) shown at the top of printed pages.
  final Uint8List? logo;
  const PrintDoc({required this.lang, required this.businessName, required this.businessLines, required this.title,
      required this.meta, this.columns = const [], this.lines = const [], this.totals = const [], this.footer = const [],
      this.logo});
  bool get rtl => lang == 'ur';
}

/// Labels for printed documents, English and Urdu.
class PrintLabels {
  static const _t = <String, List<String>>{
    'invoice': ['Sales Invoice', 'سیلز انوائس'],
    'cash_memo': ['Cash Memo', 'کیش میمو'],
    'receipt': ['Payment Receipt', 'وصولی رسید'],
    'closing': ['Daily Closing', 'روزانہ کلوزنگ'],
    'statement': ['Customer Statement', 'کسٹمر اسٹیٹمنٹ'],
    'no': ['No.', 'نمبر'],
    'date': ['Date', 'تاریخ'],
    'customer': ['Customer', 'کسٹمر'],
    'item': ['Item', 'آئٹم'],
    'qty': ['Qty', 'تعداد'],
    'rate': ['Rate', 'ریٹ'],
    'amount': ['Amount', 'رقم'],
    'subtotal': ['Subtotal', 'ذیلی کل'],
    'discount': ['Discount', 'رعایت'],
    'tax': ['Tax', 'ٹیکس'],
    'total': ['Total', 'کل'],
    'paid': ['Paid', 'ادا شدہ'],
    'due': ['This bill due', 'اس بل کا بقایا'],
    'balance': ['Total balance', 'کل بقایا'],
    'previous': ['Previous balance', 'سابقہ بقایا'],
    'free': ['free', 'مفت'],
    'containers': ['Bottles with you', 'آپ کے پاس بوتلیں'],
    'method': ['Method', 'طریقہ'],
    'received': ['Amount received', 'وصول رقم'],
    'vehicle': ['Vehicle', 'گاڑی'],
    'opening': ['Open', 'ابتدائی'],
    'loaded': ['Load', 'لوڈ'],
    'sold': ['Sold', 'فروخت'],
    'left': ['Left', 'باقی'],
    'cash_sales': ['Cash sales', 'نقد فروخت'],
    'credit_sales': ['Credit sales', 'ادھار فروخت'],
    'recovery': ['Recovery', 'وصولی'],
    'expenses': ['Expenses', 'اخراجات'],
    'expected_cash': ['Expected cash', 'متوقع نقد'],
    'counted_cash': ['Cash handed over', 'جمع کرایا گیا نقد'],
    'difference': ['Difference', 'فرق'],
    'status': ['Status', 'حیثیت'],
    'thanks': ['Thank you for your business', 'آپ کے تعاون کا شکریہ'],
    'software': ['Zahi Distribution Manager by Zahi Tech', 'زاہی ڈسٹری بیوشن مینیجر - زاہی ٹیک'],
    'signature': ['Signature', 'دستخط'],
    'cash': ['Cash', 'نقد'],
    'bank': ['Bank', 'بینک'],
    'jazzcash': ['JazzCash', 'جاز کیش'],
    'easypaisa': ['Easypaisa', 'ایزی پیسہ'],
    'cheque': ['Cheque', 'چیک'],
  };
  static String of(String key, String lang) => (_t[key] ?? [key, key])[lang == 'ur' ? 1 : 0];
}

class PrintService {
  final Ctx ctx;
  final VehicleService vehicles;
  final int Function(String customerId) customerBalance;
  PrintService(this.ctx, this.vehicles, this.customerBalance);
  ZdmDatabase get db => ctx.db;

  String _l(String k, String lang) => PrintLabels.of(k, lang);
  String _m(int paisa) => Money.format(paisa);

  (String, List<String>) _business() {
    String? s(String k) => db.setting(k);
    final lines = <String>[
      ?s('address'),
      if ((s('phone') ?? '').isNotEmpty) 'Ph: ${s('phone')}',
      if ((s('ntn') ?? '').isNotEmpty) 'NTN: ${s('ntn')}',
      if ((s('strn') ?? '').isNotEmpty) 'STRN: ${s('strn')}',
    ];
    return (s('business_name') ?? 'Zahi Distribution Manager', lines);
  }

  String _name(Row r, String lang) => lang == 'ur' && (r['name_ur'] as String? ?? '').isNotEmpty ? r['name_ur'] as String : r['name'] as String;

  List<String> _footer(String key, String lang) => [
        if ((db.setting(key) ?? '').isNotEmpty) db.setting(key)!,
        _l('thanks', lang),
        _l('software', lang),
      ];

  /// Containers the customer holds now (per type), for the bottom of a bill.
  List<PrintKV> _containers(String customerId, String lang) => [
        for (final r in db.query(
            "SELECT t.name, t.name_ur, b.qty FROM container_balances b JOIN container_types t ON t.id = b.container_type_id "
            "WHERE b.holder_type = 'customer' AND b.holder_id = ? AND b.qty <> 0 ORDER BY t.name",
            [customerId]))
          PrintKV('${_l('containers', lang)} (${_name(r, lang)})', '${r['qty']}'),
      ];

  PrintDoc invoice(Actor actor, String invoiceId, {String lang = 'en'}) {
    actor.require(Perm.salesCreate);
    final inv = db.one('SELECT i.*, c.name cname, c.code ccode, c.mobile cmobile FROM invoices i JOIN customers c ON c.id = i.customer_id WHERE i.id = ?', [invoiceId]);
    if (inv == null) throw ValidationError('not_found', 'Invoice not found');
    final (bn, bl) = _business();
    final lines = <PrintLine>[];
    for (final l in db.query(
        'SELECT l.*, p.name, p.name_ur, p.base_unit FROM invoice_lines l JOIN products p ON p.id = l.product_id WHERE l.invoice_id = ? ORDER BY l.rowid',
        [invoiceId])) {
      final free = l['free_base_qty'] as int;
      lines.add(PrintLine(
          _name(l, lang) + (free > 0 ? ' (+$free ${l['base_unit']} ${_l('free', lang)})' : ''),
          '${l['qty']} ${l['unit_name']}',
          Money.format(l['price'] as int, symbol: false),
          Money.format(l['line_total'] as int, symbol: false)));
    }
    final total = inv['total'] as int;
    final paid = inv['paid_at_sale'] as int;
    final bal = customerBalance(inv['customer_id'] as String);
    final cash = (inv['kind'] as String) == 'cash' && paid >= total;
    return PrintDoc(
      lang: lang,
      businessName: bn,
      businessLines: bl,
      logo: companyLogo(db),
      title: _l(cash ? 'cash_memo' : 'invoice', lang),
      meta: [
        PrintKV(_l('no', lang), inv['invoice_no'] as String),
        PrintKV(_l('date', lang), inv['date'] as String),
        PrintKV(_l('customer', lang), '${inv['cname']} (${inv['ccode']})'),
        if (inv['status'] != 'posted') PrintKV(_l('status', lang), '${inv['status']}'.toUpperCase(), strong: true),
      ],
      columns: [_l('item', lang), _l('qty', lang), _l('rate', lang), _l('amount', lang)],
      lines: lines,
      totals: [
        PrintKV(_l('subtotal', lang), _m(inv['subtotal'] as int)),
        if ((inv['discount'] as int) != 0) PrintKV(_l('discount', lang), _m(inv['discount'] as int)),
        if ((inv['tax'] as int) != 0) PrintKV(_l('tax', lang), _m(inv['tax'] as int)),
        PrintKV(_l('total', lang), _m(total), strong: true),
        PrintKV(_l('paid', lang), _m(paid)),
        PrintKV(_l('due', lang), _m(total - paid)),
        PrintKV(_l('balance', lang), _m(bal), strong: true),
        ..._containers(inv['customer_id'] as String, lang),
      ],
      footer: _footer('invoice_footer', lang),
    );
  }

  PrintDoc receipt(Actor actor, String receiptId, {String lang = 'en'}) {
    actor.require(Perm.recoveryCreate);
    final r = db.one('SELECT r.*, c.name cname, c.code ccode FROM receipts r JOIN customers c ON c.id = r.customer_id WHERE r.id = ?', [receiptId]);
    if (r == null) throw ValidationError('not_found', 'Receipt not found');
    final (bn, bl) = _business();
    final bal = customerBalance(r['customer_id'] as String);
    final amt = r['amount'] as int;
    return PrintDoc(
      lang: lang,
      businessName: bn,
      businessLines: bl,
      logo: companyLogo(db),
      title: _l('receipt', lang),
      meta: [
        PrintKV(_l('no', lang), r['receipt_no'] as String),
        PrintKV(_l('date', lang), r['date'] as String),
        PrintKV(_l('customer', lang), '${r['cname']} (${r['ccode']})'),
        PrintKV(_l('method', lang), _l(r['method'] as String, lang)),
        if ((r['ref'] as String? ?? '').isNotEmpty) PrintKV('Ref', r['ref'] as String),
        if (r['status'] != 'posted') PrintKV(_l('status', lang), '${r['status']}'.toUpperCase(), strong: true),
      ],
      totals: [
        PrintKV(_l('previous', lang), _m(bal + (r['status'] == 'posted' ? amt : 0))),
        PrintKV(_l('received', lang), _m(amt), strong: true),
        PrintKV(_l('balance', lang), _m(bal), strong: true),
        ..._containers(r['customer_id'] as String, lang),
      ],
      footer: _footer('receipt_footer', lang),
    );
  }

  /// Daily closing sheet for a vehicle (from the saved closing when it
  /// exists, otherwise computed live).
  PrintDoc closing(Actor actor, String vehicleId, String date, {String lang = 'en'}) {
    actor.require(Perm.closingSubmit);
    final saved = vehicles.closing(vehicleId, date);
    final c = saved == null
        ? vehicles.computeClosing(vehicleId, date)
        : (jsonDecode(saved['data'] as String) as Map).cast<String, Object?>();
    final (bn, bl) = _business();
    final stock = (c['stock'] as List).cast<Map<String, Object?>>();
    int n(Map<String, Object?> m, String k) => (m[k] as int?) ?? 0;
    final counted = saved?['handed_cash'] as int?;
    return PrintDoc(
      lang: lang,
      businessName: bn,
      businessLines: bl,
      logo: companyLogo(db),
      title: _l('closing', lang),
      meta: [
        PrintKV(_l('vehicle', lang), '${c['vehicle_no']}'),
        PrintKV(_l('date', lang), date),
        PrintKV(_l('status', lang), '${saved?['status'] ?? 'open'}'.toUpperCase(), strong: true),
      ],
      columns: [_l('item', lang), '${_l('opening', lang)}+${_l('loaded', lang)}', _l('sold', lang), _l('left', lang)],
      lines: [
        for (final s in stock)
          PrintLine(
              lang == 'ur' && (s['name_ur'] as String? ?? '').isNotEmpty ? s['name_ur'] as String : s['name'] as String,
              '${n(s, 'opening') + n(s, 'loaded')}',
              '${n(s, 'delivered')}',
              '${n(s, 'expected_closing')}'),
      ],
      totals: [
        PrintKV(_l('cash_sales', lang), _m(c['cash_sales'] as int)),
        PrintKV(_l('credit_sales', lang), _m(c['credit_sales'] as int)),
        PrintKV(_l('recovery', lang), _m(c['recovery'] as int)),
        PrintKV(_l('expenses', lang), _m(c['expenses'] as int)),
        PrintKV(_l('expected_cash', lang), _m(c['expected_cash'] as int), strong: true),
        if (counted != null) PrintKV(_l('counted_cash', lang), _m(counted), strong: true),
        if (counted != null) PrintKV(_l('difference', lang), _m(saved!['difference'] as int)),
      ],
      footer: ['${_l('signature', lang)}: ____________', _l('software', lang)],
    );
  }
}

/// Plain-text layout for ESC/POS thermal printers in English (32 columns
/// on 58mm paper, 48 on 80mm). Urdu needs the PDF/image route because
/// thermal printer fonts have no Urdu letters.
class TextReceipt {
  static String render(PrintDoc d, {int width = 32}) {
    final b = StringBuffer();
    String center(String s) {
      if (s.length >= width) return s.substring(0, width);
      final pad = (width - s.length) ~/ 2;
      return '${' ' * pad}$s';
    }

    String lr(String l, String r) {
      final space = width - r.length;
      if (space <= 1) return '${l.length > width ? l.substring(0, width) : l}\n${r.padLeft(width)}';
      final left = l.length > space - 1 ? l.substring(0, space - 1) : l;
      return '${left.padRight(space)}$r';
    }

    final rule = '-' * width;
    b.writeln(center(d.businessName));
    for (final l in d.businessLines) {
      b.writeln(center(l));
    }
    b.writeln(rule);
    b.writeln(center(d.title));
    for (final m in d.meta) {
      b.writeln(lr('${m.label}:', m.value));
    }
    if (d.lines.isNotEmpty) {
      b.writeln(rule);
      for (final l in d.lines) {
        b.writeln(l.name.length > width ? l.name.substring(0, width) : l.name);
        b.writeln(lr('  ${l.qty} x ${l.rate}', l.amount));
      }
    }
    b.writeln(rule);
    for (final t in d.totals) {
      b.writeln(lr(t.label, t.value));
    }
    b.writeln(rule);
    for (final f in d.footer) {
      b.writeln(center(f));
    }
    return b.toString();
  }
}
