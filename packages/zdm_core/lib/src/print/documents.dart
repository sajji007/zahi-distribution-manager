import 'dart:convert';
import 'dart:typed_data';

import '../accounting/ledger.dart';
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
  final b = db.setting('company_logo') ?? db.setting('office_company_logo');
  if (b == null || b.isEmpty) return null;
  try {
    return base64Decode(b);
  } catch (_) {
    return null;
  }
}

/// The payment QR picture saved in Printer settings, or null.
Uint8List? printQr(ZdmDatabase db) {
  final b = db.setting('print_qr') ?? db.setting('office_print_qr');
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
  /// Payment QR picture (JazzCash / Easypaisa / bank) printed near the
  /// totals, with a short line under it (1.4.9, Printer settings).
  final Uint8List? qr;
  final String? qrLabel;
  /// A sale bill (invoice or cash memo): printed twice when Printer settings
  /// say 2 copies (shop copy + office copy).
  final bool bill;
  const PrintDoc({required this.lang, required this.businessName, required this.businessLines, required this.title,
      required this.meta, this.columns = const [], this.lines = const [], this.totals = const [], this.footer = const [],
      this.logo, this.qr, this.qrLabel, this.bill = false});
  bool get rtl => lang == 'ur';

  /// Same document with a "Copy: Shop copy / Office copy" line on top.
  PrintDoc withCopy(String key) => PrintDoc(
      lang: lang, businessName: businessName, businessLines: businessLines, title: title,
      meta: [PrintKV(PrintLabels.of('copy', lang), PrintLabels.of(key, lang)), ...meta],
      columns: columns, lines: lines, totals: totals, footer: footer, logo: logo, qr: qr, qrLabel: qrLabel, bill: bill);

  /// Printer settings "Bill copies": 1 = shop copy only, 2 = shop copy +
  /// office copy. Other documents (load sheet, khata ...) print once.
  static List<PrintDoc> withCopies(List<PrintDoc> docs, int copies) => copies < 2
      ? docs
      : [for (final d in docs) ...(d.bill ? [d.withCopy('shop_copy'), d.withCopy('office_copy')] : [d])];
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
    'returned': ['Goods returned', 'مال واپس'],
    'returned_short': ['returned', 'واپس'],
    'after_return': ['Bill after return', 'واپسی کے بعد بل'],
    'refunded': ['Money refunded', 'رقم واپس'],
    'paid': ['Paid', 'ادا شدہ'],
    'due': ['This bill due', 'اس بل کا بقایا'],
    'balance': ['Total balance', 'کل بقایا'],
    'previous': ['Previous balance', 'سابقہ بقایا'],
    'total_due': ['Total due', 'کل واجب الادا'],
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
    'software': ['Software by Zahi Tech: 03018820444', 'سافٹ ویئر: زاہی ٹیک 03018820444'],
    'signature': ['Signature', 'دستخط'],
    'salesman': ['Salesman', 'سیلز مین'],
    'mobile': ['Mobile', 'موبائل'],
    'copy': ['Copy', 'کاپی'],
    'route_list': ['Route customer list', 'روٹ کسٹمر لسٹ'],
    'shops': ['Shops', 'دکانیں'],
    'shop_balance': ['Balance', 'بقایا'],
    'address': ['Address', 'پتہ'],
    'total_udhaar': ['Total udhaar', 'کل ادھار'],
    'bank_deposit_slip': ['Bank deposit slip', 'بینک جمع سلپ'],
    'bank_note': ['Bank / slip no.', 'بینک / سلپ نمبر'],
    'deposited_by': ['Deposited by', 'جمع کرانے والا'],
    'bank_stamp': ['Bank stamp', 'بینک مہر'],
    'cash_deposited': ['Cash deposited in bank', 'بینک میں جمع نقد'],
    'cash_slip': ['Salesman cash slip', 'سیلزمین کیش سلپ'],
    'received_by': ['Received by', 'وصول کرنے والا'],
    'note': ['Note', 'نوٹ'],
    'cancelled': ['Cancelled', 'منسوخ'],
    'cash_recovery_today': ['Cash recovery that day', 'اس دن نقد وصولی'],
    'cash_received': ['Cash received', 'وصول نقد'],
    'recovery_summary': ['Recovery and deposit summary', 'وصولی اور جمع خلاصہ'],
    'bank_other': ['Bank / other', 'بینک / دیگر'],
    'total_recovery': ['Total recovery', 'کل وصولی'],
    'cash_from_staff': ['Cash from salesmen', 'سیلزمین سے نقد'],
    'checked_by': ['Checked by', 'چیک کرنے والا'],
    'shop_copy': ['Shop copy', 'دکاندار کاپی'],
    'office_copy': ['Office copy', 'دفتری کاپی'],
    'scan_to_pay': ['Scan to pay\nFor online payment', 'اسکین کریں\nآن لائن ادائیگی کے لیے'],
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

  /// Printer settings: what prints on bills (1.4.9). Everything is on
  /// unless switched off, except the customer's mobile.
  bool show(String what) =>
      what == 'customer_mobile' ? _set('print_show_customer_mobile') == '1' : _set('print_show_$what') != '0';

  /// A bill setting. A phone has the office's own, brought by the sync.
  String? _set(String k) => db.setting(k) ?? db.setting('office_$k');

  String _qrLabel(String lang) => (_set('print_qr_label') ?? '').isNotEmpty ? _set('print_qr_label')! : _l('scan_to_pay', lang);

  (String, List<String>) _business() {
    String? s(String k) => _set(k);
    final lines = <String>[
      if (show('address')) ?s('address'),
      if (show('phone') && (s('phone') ?? '').isNotEmpty) 'Ph: ${s('phone')}',
      if ((s('ntn') ?? '').isNotEmpty) 'NTN: ${s('ntn')}',
      if ((s('strn') ?? '').isNotEmpty) 'STRN: ${s('strn')}',
      if ((s('print_header') ?? '').isNotEmpty) s('print_header')!,
    ];
    return (s('business_name') ?? 'Zahi Distribution Manager', lines);
  }

  String _name(Row r, String lang) => lang == 'ur' && (r['name_ur'] as String? ?? '').isNotEmpty ? r['name_ur'] as String : r['name'] as String;

  List<String> _footer(String key, String lang) => [
        if ((_set(key) ?? '').isNotEmpty) _set(key)!,
        if (show('thanks')) (_set('print_thanks') ?? '').isNotEmpty ? _set('print_thanks')! : _l('thanks', lang),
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

  /// A posted bill in short, for the phones ([phoneBill] prints it there).
  Map<String, Object?> billFor(String invoiceId) {
    final i = db.one('SELECT i.*, s.name sname FROM invoices i LEFT JOIN staff s ON s.id = i.salesman_id WHERE i.id = ?', [invoiceId])!;
    int back(String how) => db.intOf('SELECT COALESCE(SUM(total),0) FROM sales_returns WHERE invoice_id = ? AND settlement = ?', [invoiceId, how]);
    final credited = back('credit_note');
    return {
      'c': i['customer_id'], 'no': i['invoice_no'], 'd': i['date'], 's': i['subtotal'], 'dis': i['discount'], 'x': i['tax'],
      't': i['total'], 'p': i['paid_at_sale'], 'cr': credited, 'rf': back('cash_refund'), 'm': i['sname'],
      'b': _before(i) + (i['total'] as int) - credited - (i['paid_at_sale'] as int),
      'l': [for (final l in _billLines(invoiceId, 'en')) [l.name, l.qty, l.rate, l.amount]],
    };
  }

  /// Old bill on a phone, from the office's [billFor].
  PrintDoc phoneBill(Map<String, Object?> b, {required String customer, String lang = 'en'}) => phoneInvoice(
      no: b['no'] as String, customer: customer, date: b['d'] as String, salesman: b['m'] as String?, lang: lang,
      lines: [for (final l in (b['l'] as List)) PrintLine('${(l as List)[0]}', '${l[1]}', '${l[2]}', '${l[3]}')],
      subtotal: b['s'] as int, discount: b['dis'] as int, tax: b['x'] as int, total: b['t'] as int, paid: b['p'] as int,
      credited: b['cr'] as int, refunded: b['rf'] as int, balance: b['hide'] == 1 ? null : b['b'] as int);

  List<PrintLine> _billLines(String invoiceId, String lang) {
    final lines = <PrintLine>[];
    for (final l in db.query(
        'SELECT l.*, p.name, p.name_ur, p.base_unit FROM invoice_lines l JOIN products p ON p.id = l.product_id WHERE l.invoice_id = ? ORDER BY l.rowid',
        [invoiceId])) {
      final free = l['free_base_qty'] as int;
      // Goods that came back on this bill (not the ones replaced).
      final back = db.intOf(
          'SELECT COALESCE(SUM(x.base_qty),0) FROM sales_return_lines x JOIN sales_returns r ON r.id = x.return_id '
          "WHERE x.invoice_line_id = ? AND r.settlement <> 'replacement'", [l['id']]);
      final f = l['factor'] as int;
      final backText = back % f == 0 ? '${back ~/ f} ${l['unit_name']}' : '$back ${l['base_unit']}';
      lines.add(PrintLine(
          _name(l, lang) + (free > 0 ? ' (+$free ${l['base_unit']} ${_l('free', lang)})' : '') + (back > 0 ? ' ($backText ${_l('returned_short', lang)})' : ''),
          '${l['qty']} ${l['unit_name']}',
          Money.format(l['price'] as int, symbol: false),
          Money.format(l['line_total'] as int, symbol: false)));
    }
    return lines;
  }

  /// Customer's balance before this bill (also right on a reprint months later).
  int _before(Row inv) => db.intOf(
      'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id '
      "JOIN accounts a ON a.id = l.account_id WHERE a.code = ? AND l.party_type = 'customer' AND l.party_id = ? "
      'AND e.rowid < (SELECT rowid FROM journal_entries WHERE id = ?)',
      [Acc.receivable, inv['customer_id'], inv['journal_id']]);

  PrintDoc invoice(Actor actor, String invoiceId, {String lang = 'en'}) {
    actor.require(Perm.salesCreate);
    final inv = db.one('SELECT i.*, c.name cname, c.code ccode, c.mobile cmobile, c.business, s.name sname FROM invoices i '
        'JOIN customers c ON c.id = i.customer_id LEFT JOIN staff s ON s.id = i.salesman_id WHERE i.id = ?', [invoiceId]);
    if (inv == null) throw ValidationError('not_found', 'Invoice not found');
    var (bn, bl) = _business();
    if (inv['business'] == 2 && (db.setting('business2_name') ?? '').isNotEmpty) bn = db.setting('business2_name')!;
    // The old balance only for users who may see it (his ask, 1.4.19).
    final prev = show('previous') && actor.can(Perm.balanceView);
    final lines = _billLines(invoiceId, lang);
    final total = inv['total'] as int;
    final paid = inv['paid_at_sale'] as int;
    final previous = _before(inv);
    int returned(String how) => db.intOf('SELECT COALESCE(SUM(total),0) FROM sales_returns WHERE invoice_id = ? AND settlement = ?', [invoiceId, how]);
    final credited = returned('credit_note'), refunded = returned('cash_refund');
    final bal = previous + total - credited - paid;
    final cash = (inv['kind'] as String) == 'cash' && paid >= total;
    return PrintDoc(
      lang: lang,
      businessName: bn,
      businessLines: bl,
      logo: show('logo') ? companyLogo(db) : null,
      qr: show('qr') ? printQr(db) : null,
      qrLabel: _qrLabel(lang),
      title: _l(cash ? 'cash_memo' : 'invoice', lang),
      bill: true,
      meta: [
        PrintKV(_l('no', lang), inv['invoice_no'] as String),
        PrintKV(_l('date', lang), inv['date'] as String),
        PrintKV(_l('customer', lang), show('customer_code') ? '${inv['cname']} (${inv['ccode']})' : '${inv['cname']}'),
        if (show('customer_mobile') && (inv['cmobile'] as String? ?? '').isNotEmpty) PrintKV(_l('mobile', lang), inv['cmobile'] as String),
        if (show('salesman') && inv['sname'] != null) PrintKV(_l('salesman', lang), inv['sname'] as String),
        if (inv['status'] != 'posted') PrintKV(_l('status', lang), '${inv['status']}'.toUpperCase(), strong: true),
      ],
      columns: [_l('item', lang), _l('qty', lang), _l('rate', lang), _l('amount', lang)],
      lines: lines,
      totals: [
        PrintKV(_l('subtotal', lang), _m(inv['subtotal'] as int)),
        if ((inv['discount'] as int) != 0) PrintKV(_l('discount', lang), _m(inv['discount'] as int)),
        if ((inv['tax'] as int) != 0) PrintKV(_l('tax', lang), _m(inv['tax'] as int)),
        PrintKV(_l('total', lang), _m(total), strong: true),
        if (credited + refunded > 0) PrintKV(_l('returned', lang), _m(-credited - refunded)),
        if (credited + refunded > 0) PrintKV(_l('after_return', lang), _m(total - credited - refunded), strong: true),
        if (prev) PrintKV(_l('previous', lang), _m(previous)),
        if (prev) PrintKV(_l('total_due', lang), _m(previous + total - credited - refunded), strong: true),
        if (show('paid')) PrintKV(_l('paid', lang), _m(paid)),
        if (refunded > 0) PrintKV(_l('refunded', lang), _m(refunded)),
        if (show('paid') && prev) PrintKV(_l('balance', lang), _m(bal), strong: true),
        if (show('containers')) ..._containers(inv['customer_id'] as String, lang),
      ],
      footer: _footer('invoice_footer', lang),
    );
  }

  /// A sample bill for the Printer settings preview and "Print a test bill":
  /// the newest real bill when there is one, otherwise made-up lines; both
  /// follow every Printer setting.
  PrintDoc sampleBill(Actor actor, {String lang = 'en'}) {
    final last = db.one("SELECT id FROM invoices WHERE status = 'posted' ORDER BY created_at DESC LIMIT 1");
    if (last != null) return invoice(actor, last['id'] as String, lang: lang);
    final (bn, bl) = _business();
    final qrLabel = _qrLabel(lang);
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl,
      logo: show('logo') ? companyLogo(db) : null,
      qr: show('qr') ? printQr(db) : null, qrLabel: qrLabel,
      title: _l('invoice', lang), bill: true,
      meta: [
        PrintKV(_l('no', lang), 'INV-000001'),
        PrintKV(_l('date', lang), ctx.today()),
        PrintKV(_l('customer', lang), show('customer_code') ? 'Sample Store (C-000001)' : 'Sample Store'),
        if (show('customer_mobile')) PrintKV(_l('mobile', lang), '0300-0000000'),
        if (show('salesman')) PrintKV(_l('salesman', lang), 'Salesman'),
      ],
      columns: [_l('item', lang), _l('qty', lang), _l('rate', lang), _l('amount', lang)],
      lines: const [PrintLine('Item one', '2', '500', '1,000'), PrintLine('Item two', '1', '750', '750')],
      totals: [
        PrintKV(_l('subtotal', lang), _m(175000)),
        PrintKV(_l('total', lang), _m(175000), strong: true),
        if (show('previous')) PrintKV(_l('previous', lang), _m(50000)),
        if (show('previous')) PrintKV(_l('total_due', lang), _m(225000), strong: true),
        if (show('paid')) PrintKV(_l('paid', lang), _m(100000)),
        if (show('paid') && show('previous')) PrintKV(_l('balance', lang), _m(125000), strong: true),
      ],
      footer: _footer('invoice_footer', lang),
    );
  }

  /// Bills of one day (optionally one route), in the route's shop order,
  /// for printing all at once.
  List<String> dayInvoiceIds(String date, {String? routeId}) => [
        for (final r in db.query(
            "SELECT i.id FROM invoices i JOIN customers c ON c.id = i.customer_id WHERE i.date = ? AND i.status = 'posted' "
            "${routeId == null ? '' : 'AND (i.route_id = ? OR c.route_id = ?) '}ORDER BY c.route_id, c.visit_seq, c.name, i.invoice_no",
            [date, if (routeId != null) routeId, if (routeId != null) routeId]))
          r['id'] as String
      ];

  /// Warehouse load sheet: what to take out for the picked orders.
  PrintDoc loadSheet({required List<(String, String)> items, required List<PrintKV> meta, String lang = 'en'}) {
    final (bn, bl) = _business();
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db), title: lang == 'ur' ? 'لوڈ شیٹ' : 'Load sheet',
      meta: meta, columns: [_l('item', lang), _l('qty', lang), '', ''],
      lines: [for (final i in items) PrintLine(i.$1, i.$2, '', '')],
      footer: [_l('software', lang)],
    );
  }

  /// One staff member's recovery voucher: what they collected and handed over.
  PrintDoc recoveryVoucher(Actor actor, String userId, String date, {String lang = 'en'}) {
    actor.require(Perm.teamView);
    final (bn, bl) = _business();
    final u = db.one('SELECT display_name FROM users WHERE id = ?', [userId]);
    final rows = db.query(
        "SELECT r.receipt_no, r.amount, r.method, c.name FROM receipts r JOIN customers c ON c.id = r.customer_id "
        "WHERE r.created_by = ? AND r.date = ? AND r.status = 'posted' ORDER BY r.created_at", [userId, date]);
    final cash = rows.where((r) => r['method'] == 'cash').fold<int>(0, (a, r) => a + (r['amount'] as int));
    final other = rows.fold<int>(0, (a, r) => a + (r['amount'] as int)) - cash;
    final handed = db.intOf("SELECT COALESCE(SUM(amount),0) FROM cash_handovers WHERE user_id = ? AND date = ? AND status = 'posted'",
        [userId, date]);
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: lang == 'ur' ? 'وصولی واؤچر' : 'Recovery voucher',
      meta: [PrintKV(_l('date', lang), date), PrintKV(lang == 'ur' ? 'نام' : 'Name', '${u?['display_name'] ?? '-'}')],
      columns: [_l('customer', lang), _l('no', lang), _l('method', lang), _l('amount', lang)],
      lines: [
        for (final r in rows)
          PrintLine('${r['name']}', '${r['receipt_no']}', _l(r['method'] as String, lang), Money.format(r['amount'] as int, symbol: false)),
      ],
      totals: [
        PrintKV(lang == 'ur' ? 'نقد' : 'Cash', _m(cash), strong: true),
        if (other > 0) PrintKV(lang == 'ur' ? 'دیگر' : 'Bank / other', _m(other)),
        PrintKV(lang == 'ur' ? 'دفتر کو دیا' : 'Given to office', _m(handed)),
      ],
      footer: [_l('software', lang)],
    );
  }

  /// Printer settings "Deposit slips" tick (off until switched on): shows
  /// the bank deposit slip, salesman cash slip and day recovery summary.
  bool get depositSlips => db.setting('print_show_deposit_slips') == '1';

  List<String> _signs(List<String> who, String lang) => [
        for (final w in who) '${PrintLabels.of(w, lang)}: ____________________',
        _l('software', lang),
      ];

  /// Bank deposit slip for one "Cash to bank" entry (Cash and bank screen).
  PrintDoc bankDepositSlip(Actor actor, String entryId, {String lang = 'en'}) {
    actor.require(Perm.accountingPost);
    final e = db.one(
        "SELECT e.entry_no, e.date, e.memo, u.display_name FROM journal_entries e LEFT JOIN users u ON u.id = e.created_by WHERE e.id = ?",
        [entryId]);
    if (e == null) throw ZdmException('not_found', 'Entry not found');
    final amount = db.intOf(
        "SELECT COALESCE(SUM(l.debit),0) FROM journal_lines l JOIN accounts a ON a.id = l.account_id WHERE l.entry_id = ? AND a.code = '1100'",
        [entryId]);
    final memo = '${e['memo'] ?? ''}';
    final note = memo.contains(':') ? memo.substring(memo.indexOf(':') + 1).trim() : '';
    final (bn, bl) = _business();
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: _l('bank_deposit_slip', lang),
      meta: [
        PrintKV(_l('no', lang), '${e['entry_no']}'),
        PrintKV(_l('date', lang), '${e['date']}'),
        if (note.isNotEmpty) PrintKV(_l('bank_note', lang), note),
        PrintKV(_l('deposited_by', lang), '${e['display_name'] ?? '-'}'),
      ],
      totals: [PrintKV(_l('cash_deposited', lang), _m(amount), strong: true)],
      footer: _signs(['deposited_by', 'bank_stamp'], lang),
    );
  }

  /// Slip for cash a salesman hands to the office (Field team > Receive cash).
  PrintDoc cashHandoverSlip(Actor actor, String handoverId, {String lang = 'en'}) {
    actor.require(Perm.teamView);
    final h = db.one(
        "SELECT h.*, su.display_name staff, ru.display_name receiver FROM cash_handovers h "
        "LEFT JOIN users su ON su.id = h.user_id LEFT JOIN users ru ON ru.id = h.received_by WHERE h.id = ?",
        [handoverId]);
    if (h == null) throw ZdmException('not_found', 'Cash handover not found');
    final collected = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM receipts WHERE created_by = ? AND date = ? AND method = 'cash' AND status = 'posted'",
        [h['user_id'], h['date']]);
    final (bn, bl) = _business();
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: _l('cash_slip', lang),
      meta: [
        PrintKV(_l('date', lang), '${h['date']}'),
        PrintKV(_l('salesman', lang), '${h['staff'] ?? '-'}'),
        PrintKV(_l('received_by', lang), '${h['receiver'] ?? '-'}'),
        if ((h['note'] as String? ?? '').isNotEmpty) PrintKV(_l('note', lang), '${h['note']}'),
        if (h['status'] != 'posted') PrintKV(_l('status', lang), _l('cancelled', lang)),
      ],
      totals: [
        PrintKV(_l('cash_recovery_today', lang), _m(collected)),
        PrintKV(_l('cash_received', lang), _m(h['amount'] as int), strong: true),
      ],
      footer: _signs(['salesman', 'received_by'], lang),
    );
  }

  /// One day's recovery and deposit summary (Recovery list > print).
  /// Company totals: Owner/Admin only.
  PrintDoc recoverySummary(Actor actor, String date, {String lang = 'en'}) {
    actor.require(Perm.totalsView);
    int q(String sql) => db.intOf(sql, [date]);
    final cash = q("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND kind = 'recovery' AND method = 'cash' AND status = 'posted'");
    final all = q("SELECT COALESCE(SUM(amount),0) FROM receipts WHERE date = ? AND kind = 'recovery' AND status = 'posted'");
    final handed = q("SELECT COALESCE(SUM(amount),0) FROM cash_handovers WHERE date = ? AND status = 'posted'");
    final banked = q("SELECT COALESCE(SUM(l.debit),0) FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id "
        "JOIN accounts a ON a.id = l.account_id WHERE e.date = ? AND e.source_type = 'manual' AND e.memo LIKE 'Cash to bank%' "
        "AND e.reversed_by IS NULL AND a.code = '1100'");
    final credit = q("SELECT COALESCE(SUM(total - paid_at_sale),0) FROM invoices WHERE date = ? AND status = 'posted'${ctx.sinceFreshStart('invoices')}");
    final (bn, bl) = _business();
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: _l('recovery_summary', lang),
      meta: [PrintKV(_l('date', lang), date)],
      totals: [
        PrintKV('${_l('recovery', lang)} (${_l('cash', lang)})', _m(cash)),
        PrintKV('${_l('recovery', lang)} (${_l('bank_other', lang)})', _m(all - cash)),
        PrintKV(_l('total_recovery', lang), _m(all), strong: true),
        PrintKV(_l('cash_from_staff', lang), _m(handed)),
        PrintKV(_l('cash_deposited', lang), _m(banked)),
        PrintKV(_l('credit_sales', lang), _m(credit), strong: true),
      ],
      footer: _signs(['checked_by'], lang),
    );
  }

  /// Customer list of one route in shop order, to print (Customers > route,
  /// Routes > route sheet). Each shop's own balance; the route total only for
  /// Owner/Admin. [rows]: name, mobile, address, visit_seq, balance.
  PrintDoc routeCustomerList(Actor actor, String routeName, List<Map<String, Object?>> rows, {String lang = 'en'}) {
    actor.require(Perm.customersView);
    final (bn, bl) = _business();
    final total = rows.fold<int>(0, (a, r) => a + ((r['balance'] as int?) ?? 0));
    final sees = actor.can(Perm.balanceView);
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: '${_l('route_list', lang)}: $routeName',
      meta: [PrintKV(_l('date', lang), ctx.today()), PrintKV(_l('shops', lang), '${rows.length}')],
      columns: [_l('customer', lang), _l('mobile', lang), _l('address', lang), sees ? _l('shop_balance', lang) : ''],
      lines: [
        for (var i = 0; i < rows.length; i++)
          PrintLine(
            '${((rows[i]['visit_seq'] as int?) ?? 0) > 0 ? rows[i]['visit_seq'] : i + 1}. ${rows[i]['name']}',
            '${rows[i]['mobile'] ?? ''}',
            '${rows[i]['address'] ?? ''}',
            sees ? Money.format((rows[i]['balance'] as int?) ?? 0, symbol: false) : '',
          ),
      ],
      totals: [if (sees && actor.can(Perm.totalsView)) PrintKV(_l('total_udhaar', lang), _m(total), strong: true)],
      footer: [_l('software', lang)],
    );
  }

  /// Route list in slips (1.4.13): shops [from]..[to] (1-based, inclusive),
  /// [perSlip] shops on each slip (0 = all on one), each slip its own page so
  /// a roll printer cuts after it. Numbers keep the shop's place on the route.
  List<PrintDoc> routeCustomerSlips(Actor actor, String routeName, List<Map<String, Object?>> rows,
      {int perSlip = 0, int from = 1, int? to, String lang = 'en'}) {
    final numbered = [
      for (var i = 0; i < rows.length; i++)
        {...rows[i], 'visit_seq': ((rows[i]['visit_seq'] as int?) ?? 0) > 0 ? rows[i]['visit_seq'] : i + 1},
    ];
    final a = (from < 1 ? 1 : from) - 1;
    final b = (to == null || to > numbered.length) ? numbered.length : to;
    final pick = a >= b ? <Map<String, Object?>>[] : numbered.sublist(a, b);
    if (pick.isEmpty) throw ValidationError('no_shops', 'No shops in that range');
    final size = perSlip <= 0 ? pick.length : perSlip;
    final out = <PrintDoc>[];
    for (var i = 0; i < pick.length; i += size) {
      final part = pick.sublist(i, i + size > pick.length ? pick.length : i + size);
      final first = part.first['visit_seq'], last = part.last['visit_seq'];
      out.add(routeCustomerList(actor, pick.length == part.length && a == 0 && b == numbered.length ? routeName : '$routeName ($first-$last)',
          part, lang: lang));
    }
    return out;
  }

  /// Customer account statement (khata) for a period; [rows] come from
  /// CustomerService.statement (opening line first, running balance).
  PrintDoc statement(Actor actor, String customerId, List<Row> rows, {required String from, required String to, String lang = 'en'}) {
    actor.require(Perm.customersView);
    actor.require(Perm.balanceView);
    final c = db.one('SELECT name, code, mobile FROM customers WHERE id = ?', [customerId]) ??
        (throw ValidationError('not_found', 'Customer not found'));
    final (bn, bl) = _business();
    final ur = lang == 'ur';
    final debit = rows.fold<int>(0, (a, r) => a + (r['debit'] as int? ?? 0));
    final credit = rows.fold<int>(0, (a, r) => a + (r['credit'] as int? ?? 0));
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: ur ? 'کھاتہ' : 'Account statement',
      meta: [
        PrintKV(_l('customer', lang), '${c['name']} (${c['code']})'),
        PrintKV(_l('date', lang), '$from - $to'),
      ],
      columns: [ur ? 'تاریخ / تفصیل' : 'Date / details', ur ? 'بل' : 'Bill', ur ? 'وصول' : 'Paid', _l('balance', lang)],
      lines: [
        for (final r in rows)
          PrintLine('${r['date']} ${r['memo'] ?? ''}'.trim(),
              (r['debit'] as int? ?? 0) == 0 ? '' : Money.format(r['debit'] as int, symbol: false),
              (r['credit'] as int? ?? 0) == 0 ? '' : Money.format(r['credit'] as int, symbol: false),
              Money.format(r['balance'] as int, symbol: false)),
      ],
      totals: [
        PrintKV(ur ? 'کل بل' : 'Total bills', _m(debit)),
        PrintKV(ur ? 'کل وصولی' : 'Total paid', _m(credit)),
        PrintKV(_l('balance', lang), _m(rows.isEmpty ? 0 : rows.last['balance'] as int), strong: true),
      ],
      footer: [_l('software', lang)],
    );
  }

  /// Bill made on a phone just now, before the office posts it. Same look
  /// as the office bill: the business on top, the Zahi Tech line at the end.
  PrintDoc phoneInvoice({required String no, required String customer, required List<PrintLine> lines, required int subtotal,
      int discount = 0, int tax = 0, required int total, required int paid, required int? balance, String? salesman, String? date,
      int credited = 0, int refunded = 0, String lang = 'en'}) {
    final (bn, bl) = _business();
    final prev = show('previous') && balance != null; // null: this user may not see it
    final previous = (balance ?? 0) - total + credited + paid, back = credited + refunded;
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl,
      logo: show('logo') ? companyLogo(db) : null, qr: show('qr') ? printQr(db) : null, qrLabel: _qrLabel(lang),
      title: _l(paid >= total ? 'cash_memo' : 'invoice', lang),
      bill: true,
      meta: [
        PrintKV(_l('no', lang), no),
        PrintKV(_l('date', lang), date ?? ctx.today()),
        PrintKV(_l('customer', lang), customer),
        if (show('salesman') && salesman != null) PrintKV(_l('salesman', lang), salesman),
      ],
      columns: [_l('item', lang), _l('qty', lang), _l('rate', lang), _l('amount', lang)],
      lines: lines,
      totals: [
        PrintKV(_l('subtotal', lang), _m(subtotal)),
        if (discount != 0) PrintKV(_l('discount', lang), _m(discount)),
        if (tax != 0) PrintKV(_l('tax', lang), _m(tax)),
        PrintKV(_l('total', lang), _m(total), strong: true),
        if (back > 0) PrintKV(_l('returned', lang), _m(-back)),
        if (back > 0) PrintKV(_l('after_return', lang), _m(total - back), strong: true),
        if (prev) PrintKV(_l('previous', lang), _m(previous)),
        if (prev) PrintKV(_l('total_due', lang), _m(previous + total - back), strong: true),
        if (show('paid')) PrintKV(_l('paid', lang), _m(paid)),
        if (refunded > 0) PrintKV(_l('refunded', lang), _m(refunded)),
        if (show('paid') && prev) PrintKV(_l('balance', lang), _m(balance), strong: true),
      ],
      footer: _footer('invoice_footer', lang),
    );
  }

  /// Payment receipt made on a phone just now.
  PrintDoc phoneReceipt({required String customer, required int amount, required String method, String? ref, required int? balance, String lang = 'en'}) {
    final (bn, bl) = _business();
    return PrintDoc(
      lang: lang, businessName: bn, businessLines: bl, logo: companyLogo(db),
      title: _l('receipt', lang),
      meta: [
        PrintKV(_l('date', lang), ctx.today()),
        PrintKV(_l('customer', lang), customer),
        PrintKV(_l('method', lang), _l(method, lang)),
        if ((ref ?? '').isNotEmpty) PrintKV('Ref', ref!),
      ],
      totals: [
        if (balance != null) PrintKV(_l('previous', lang), _m(balance + amount)),
        PrintKV(_l('received', lang), _m(amount), strong: true),
        if (balance != null) PrintKV(_l('balance', lang), _m(balance), strong: true),
      ],
      footer: _footer('receipt_footer', lang),
    );
  }

  PrintDoc receipt(Actor actor, String receiptId, {String lang = 'en'}) {
    actor.require(Perm.recoveryCreate);
    final r = db.one('SELECT r.*, c.name cname, c.code ccode FROM receipts r JOIN customers c ON c.id = r.customer_id WHERE r.id = ?', [receiptId]);
    if (r == null) throw ValidationError('not_found', 'Receipt not found');
    final (bn, bl) = _business();
    final bal = customerBalance(r['customer_id'] as String);
    final amt = r['amount'] as int, sees = actor.can(Perm.balanceView);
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
        if (sees) PrintKV(_l('previous', lang), _m(bal + (r['status'] == 'posted' ? amt : 0))),
        PrintKV(_l('received', lang), _m(amt), strong: true),
        if (sees) PrintKV(_l('balance', lang), _m(bal), strong: true),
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
