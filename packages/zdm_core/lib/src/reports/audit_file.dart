import 'dart:convert';

import 'package:archive/archive.dart';

import '../context.dart';
import '../core.dart';
import '../accounting/ledger.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import '../db/database.dart';

/// One page of an Excel file. Columns in [money] hold paisa and are written
/// in rupees.
class ExcelSheet {
  final String name;
  final List<String> columns;
  final List<Row> rows;
  final Set<String> money;
  const ExcelSheet(this.name, this.columns, this.rows, {this.money = const {}});
}

/// Writes a plain .xlsx that opens in Excel, Google Sheets and LibreOffice.
/// Text is always written as text, never as a formula.
class ExcelWriter {
  static const _maxRows = 1000000; // Excel stops at 1,048,576

  static List<int> write(List<ExcelSheet> input) {
    final sheets = [
      for (final s in input)
        for (var i = 0; i == 0 || i * _maxRows < s.rows.length; i++)
          ExcelSheet(i == 0 ? s.name : '${s.name} ${i + 1}', s.columns, s.rows.skip(i * _maxRows).take(_maxRows).toList(), money: s.money),
    ];
    final zip = Archive();
    void add(String path, String xml) {
      final b = utf8.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$xml');
      zip.addFile(ArchiveFile(path, b.length, b));
    }

    const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    const pkg = 'http://schemas.openxmlformats.org/package/2006';
    const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
    add('[Content_Types].xml', '<Types xmlns="$pkg/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/>'
        '${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$type.worksheet+xml"/>'].join()}</Types>');
    add('_rels/.rels', '<Relationships xmlns="$pkg/relationships">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>');
    add('xl/workbook.xml', '<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
        '${[for (var i = 0; i < sheets.length; i++) '<sheet name="${_esc(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
        '</sheets></workbook>');
    add('xl/_rels/workbook.xml.rels', '<Relationships xmlns="$pkg/relationships">'
        '${[for (var i = 1; i <= sheets.length; i++) '<Relationship Id="rId$i" Type="$rel/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${sheets.length + 1}" Type="$rel/styles" Target="styles.xml"/></Relationships>');
    // Styles: 0 plain, 1 heading, 2 money.
    add('xl/styles.xml', '<styleSheet xmlns="$main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs></styleSheet>');
    for (var i = 0; i < sheets.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', _sheet(sheets[i], main));
    }
    return ZipEncoder().encode(zip);
  }

  static String _sheet(ExcelSheet s, String main) {
    final b = StringBuffer('<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>');
    for (var c = 0; c < s.columns.length; c++) {
      var w = s.columns[c].length;
      for (final r in s.rows.take(200)) {
        final n = '${r[s.columns[c]] ?? ''}'.length;
        if (n > w) w = n;
      }
      b.write('<col min="${c + 1}" max="${c + 1}" width="${(w + 3).clamp(9, 50)}" customWidth="1"/>');
    }
    b.write('</cols><sheetData>');
    void text(String v, int style) => b.write('<c t="inlineStr" s="$style"><is><t xml:space="preserve">${_esc(v)}</t></is></c>');
    b.write('<row>');
    for (final c in s.columns) {
      text(c, 1);
    }
    b.write('</row>');
    for (final r in s.rows) {
      b.write('<row>');
      for (final c in s.columns) {
        final v = r[c];
        if (v is num) {
          s.money.contains(c) ? b.write('<c s="2"><v>${v / 100}</v></c>') : b.write('<c><v>$v</v></c>');
        } else if (v == null || v == '') {
          b.write('<c/>');
        } else {
          text('$v', 0);
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }

  static String _esc(String s) => s
      .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]'), '')
      .replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}

/// The audit file (his ask, 1.4.22): all accounts of this business in one
/// Excel file that opens on any PC without ZDM and without a code, so an
/// accountant can check them. Read only: it can not be put back into ZDM, and
/// passwords, codes and phone numbers are left out.
class AuditFile {
  final ZdmCore core;
  AuditFile(this.core);
  ZdmDatabase get _db => core.db;
  Ledger get _ledger => core.ledger;

  static bool allowed(Actor a) => a.can(Perm.setup) && a.can(Perm.totalsView) && a.can(Perm.reportsFinancial) && a.can(Perm.exportData);

  List<int> build(Actor actor) {
    require(allowed(actor), 'not_allowed', 'Only the owner or admin can make the audit file');
    final out = ExcelWriter.write(sheets(actor));
    core.ctx.audit(actor, 'audit_file.make');
    return out;
  }

  /// Name of the customer, supplier or staff of a journal line.
  static const _party = "COALESCE((SELECT c.name FROM customers c WHERE l.party_type = 'customer' AND c.id = l.party_id), "
      "(SELECT s.name FROM suppliers s WHERE l.party_type = 'supplier' AND s.id = l.party_id), "
      "(SELECT t.name FROM staff t WHERE l.party_type = 'staff' AND t.id = l.party_id))";
  static const _by = 'LEFT JOIN users u ON u.id = x.created_by';

  List<ExcelSheet> sheets(Actor actor) {
    final today = core.ctx.today();
    ExcelSheet q(String name, String sql, {Set<String> money = const {}, List<Object?> args = const []}) {
      final st = _db.query(sql, args);
      return ExcelSheet(name, st.isEmpty ? const ['Nothing recorded'] : st.first.keys.toList(), st, money: money);
    }

    return [
      _summary(actor, today),
      _profitLines(),
      ExcelSheet('Trial balance', const ['Code', 'Account', 'Type', 'Debit', 'Credit'], [
        for (final r in _ledger.trialBalance())
          {'Code': r['code'], 'Account': r['name'], 'Type': r['type'], 'Debit': r['debit'], 'Credit': r['credit']},
      ], money: const {'Debit', 'Credit'}),
      q('Journal', 'SELECT e.entry_no AS "Entry", e.date AS "Date", e.source_type AS "Type", e.memo AS "Details", a.code AS "Code", '
          'a.name AS "Account", $_party AS "Party", l.debit AS "Debit", l.credit AS "Credit", '
          "CASE WHEN e.reversed_by IS NOT NULL THEN 'reversed' WHEN e.reversal_of IS NOT NULL THEN 'reversal' END AS \"Status\", "
          'u.display_name AS "By", e.created_at AS "Made at (UTC)" FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id '
          'JOIN accounts a ON a.id = l.account_id LEFT JOIN users u ON u.id = e.created_by ORDER BY e.rowid, l.rowid',
          money: const {'Debit', 'Credit'}),
      ExcelSheet('Customers', const ['Code', 'Customer', 'Route', 'Balance'], [
        for (final c in _db.query('SELECT c.id, c.code, c.name, r.name route FROM customers c LEFT JOIN routes r ON r.id = c.route_id ORDER BY c.code'))
          {'Code': c['code'], 'Customer': c['name'], 'Route': c['route'], 'Balance': _ledger.customerBalance(c['id'] as String)},
      ], money: const {'Balance'}),
      _khata(),
      q('Khata discount', 'SELECT x.note_no AS "No", x.date AS "Date", c.name AS "Customer", x.amount AS "Amount", x.reason AS "Reason", '
          "CASE x.source WHEN 'manual' THEN 'Khata discount' ELSE 'Return of goods' END AS \"Kind\", u.display_name AS \"By\" "
          'FROM credit_notes x JOIN customers c ON c.id = x.customer_id $_by ORDER BY x.rowid', money: const {'Amount'}),
      q('Payments received', 'SELECT x.receipt_no AS "No", x.date AS "Date", c.name AS "Customer", x.amount AS "Amount", x.method AS "Method", '
          'x.kind AS "Kind", x.ref AS "Reference", x.status AS "Status", u.display_name AS "By" '
          'FROM receipts x JOIN customers c ON c.id = x.customer_id $_by ORDER BY x.rowid', money: const {'Amount'}),
      q('Sale bills', 'SELECT x.invoice_no AS "Bill", x.date AS "Date", c.name AS "Customer", x.subtotal AS "Subtotal", x.discount AS "Discount", '
          'x.tax AS "Tax", x.total AS "Total", x.paid_at_sale AS "Paid", '
          '(SELECT SUM(l.cogs + l.free_cost) FROM invoice_lines l WHERE l.invoice_id = x.id) AS "Cost", x.status AS "Status", u.display_name AS "By" '
          'FROM invoices x JOIN customers c ON c.id = x.customer_id $_by ORDER BY x.rowid',
          money: const {'Subtotal', 'Discount', 'Tax', 'Total', 'Paid', 'Cost'}),
      q('Sale items', 'SELECT x.invoice_no AS "Bill", x.date AS "Date", p.name AS "Product", l.qty AS "Qty", l.unit_name AS "Unit", l.base_qty AS "Pieces", '
          'l.free_base_qty AS "Free", l.returned_base_qty AS "Returned", l.price AS "Rate", l.discount AS "Discount", l.line_total AS "Amount", '
          'l.cogs + l.free_cost AS "Cost", l.line_total - l.cogs - l.free_cost AS "Profit", x.status AS "Status" '
          'FROM invoice_lines l JOIN invoices x ON x.id = l.invoice_id JOIN products p ON p.id = l.product_id ORDER BY l.rowid',
          money: const {'Rate', 'Discount', 'Amount', 'Cost', 'Profit'}),
      q('Sale returns', 'SELECT x.return_no AS "No", x.date AS "Date", c.name AS "Customer", i.invoice_no AS "Bill", p.name AS "Product", '
          'l.base_qty AS "Pieces", l.condition AS "Condition", l.amount AS "Amount", l.cost AS "Cost", x.settlement AS "Settled by", x.reason AS "Reason" '
          'FROM sales_return_lines l JOIN sales_returns x ON x.id = l.return_id JOIN customers c ON c.id = x.customer_id '
          'JOIN products p ON p.id = l.product_id LEFT JOIN invoices i ON i.id = x.invoice_id ORDER BY l.rowid', money: const {'Amount', 'Cost'}),
      q('Purchases', 'SELECT x.purchase_no AS "No", x.date AS "Date", s.name AS "Supplier", x.supplier_invoice_no AS "Supplier bill", '
          'x.subtotal AS "Subtotal", x.discount AS "Discount", x.transport AS "Transport", x.other_costs AS "Other", x.tax AS "Tax", x.total AS "Total", '
          'x.paid AS "Paid", x.status AS "Status", u.display_name AS "By" FROM purchases x JOIN suppliers s ON s.id = x.supplier_id $_by ORDER BY x.rowid',
          money: const {'Subtotal', 'Discount', 'Transport', 'Other', 'Tax', 'Total', 'Paid'}),
      q('Purchase items', 'SELECT x.purchase_no AS "No", x.date AS "Date", p.name AS "Product", l.qty AS "Qty", n.name AS "Unit", l.base_qty AS "Pieces", '
          'l.free_base_qty AS "Free", l.returned_base_qty AS "Returned", l.price AS "Rate", l.inventory_value AS "Stock value", x.status AS "Status" '
          'FROM purchase_lines l JOIN purchases x ON x.id = l.purchase_id JOIN products p ON p.id = l.product_id '
          'LEFT JOIN product_units n ON n.id = l.unit_id ORDER BY l.rowid', money: const {'Rate', 'Stock value'}),
      ExcelSheet('Suppliers', const ['Code', 'Supplier', 'We owe'], [
        for (final s in _db.query('SELECT id, code, name FROM suppliers ORDER BY code'))
          {'Code': s['code'], 'Supplier': s['name'], 'We owe': core.suppliers.balance(s['id'] as String)},
      ], money: const {'We owe'}),
      q('Supplier payments', 'SELECT x.payment_no AS "No", x.date AS "Date", s.name AS "Supplier", x.amount AS "Amount", x.method AS "Method", '
          'b.purchase_no AS "With purchase", x.ref AS "Reference", '
          "CASE WHEN e.reversed_by IS NOT NULL THEN 'deleted' ELSE 'posted' END AS \"Status\", u.display_name AS \"By\" "
          'FROM supplier_payments x JOIN suppliers s ON s.id = x.supplier_id LEFT JOIN purchases b ON b.id = x.purchase_id '
          'LEFT JOIN journal_entries e ON e.id = x.journal_id $_by ORDER BY x.rowid', money: const {'Amount'}),
      q('Expenses', 'SELECT x.expense_no AS "No", x.date AS "Date", k.name AS "Category", x.amount AS "Amount", x.method AS "Method", '
          'x.description AS "Details", x.status AS "Status", u.display_name AS "By" '
          'FROM expenses x JOIN expense_categories k ON k.id = x.category_id $_by ORDER BY x.rowid', money: const {'Amount'}),
      q('Cash to office', 'SELECT x.date AS "Date", s.display_name AS "Staff", x.amount AS "Amount", x.status AS "Status", '
          'g.display_name AS "Received by", x.note AS "Note" FROM cash_handovers x LEFT JOIN users s ON s.id = x.user_id '
          'LEFT JOIN users g ON g.id = x.received_by ORDER BY x.rowid', money: const {'Amount'}),
      q('Stock', 'SELECT p.sku AS "Code", p.name AS "Product", '
          '(SELECT COALESCE(SUM(b.qty), 0) FROM stock_balances b WHERE b.product_id = p.id) AS "Pieces", COALESCE(k.value, 0) AS "Stock value", '
          'CASE WHEN k.qty > 0 THEN k.value * 1.0 / k.qty ELSE k.last_unit_cost_milli / 1000.0 END AS "Cost of a piece", '
          'p.purchase_price AS "Purchase rate", p.retail_price AS "Sale rate" '
          'FROM products p LEFT JOIN product_costs k ON k.product_id = p.id ORDER BY p.name',
          money: const {'Stock value', 'Cost of a piece', 'Purchase rate', 'Sale rate'}),
      q('Stock movements', 'SELECT x.date AS "Date", x.txn_type AS "Type", p.name AS "Product", f.name AS "From", t.name AS "To", x.qty AS "Pieces", '
          'x.value AS "Value", x.reason AS "Reason", u.display_name AS "By" FROM stock_movements x JOIN products p ON p.id = x.product_id '
          'LEFT JOIN locations f ON f.id = x.from_location_id LEFT JOIN locations t ON t.id = x.to_location_id $_by ORDER BY x.rowid',
          money: const {'Value'}),
    ];
  }

  /// Every entry that moved profit, newest first, so a jump in profit can be
  /// traced to its entry.
  ExcelSheet _profitLines() => ExcelSheet('Profit lines',
      const ['Date', 'Entry', 'Type', 'Account', 'Details', 'Party', 'Effect on profit', 'By', 'Made at (UTC)'],
      _db.query('SELECT e.date AS "Date", e.entry_no AS "Entry", e.source_type AS "Type", a.name AS "Account", e.memo AS "Details", '
          '(SELECT $_party FROM journal_lines l WHERE l.entry_id = e.id AND l.party_id IS NOT NULL LIMIT 1) AS "Party", '
          'j.credit - j.debit AS "Effect on profit", u.display_name AS "By", e.created_at AS "Made at (UTC)" '
          'FROM journal_lines j JOIN journal_entries e ON e.id = j.entry_id JOIN accounts a ON a.id = j.account_id '
          "LEFT JOIN users u ON u.id = e.created_by WHERE a.type IN ('income','expense') ORDER BY e.rowid DESC, j.rowid"),
      money: const {'Effect on profit'});

  ExcelSheet _khata() {
    final run = <Object?, int>{};
    return ExcelSheet('Customer khata', const ['Code', 'Customer', 'Date', 'Entry', 'Details', 'Debit', 'Credit', 'Balance'], [
      for (final r in _db.query('SELECT c.code, c.name, e.date, e.entry_no, e.memo, l.debit, l.credit, l.party_id FROM journal_lines l '
          'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id JOIN customers c ON c.id = l.party_id '
          "WHERE a.code = ? AND l.party_type = 'customer' ORDER BY c.code, e.date, e.rowid, l.rowid", [Acc.receivable]))
        {
          'Code': r['code'], 'Customer': r['name'], 'Date': r['date'], 'Entry': r['entry_no'], 'Details': r['memo'],
          'Debit': r['debit'], 'Credit': r['credit'],
          'Balance': run[r['party_id']] = (run[r['party_id']] ?? 0) + (r['debit'] as int) - (r['credit'] as int),
        },
    ], money: const {'Debit', 'Credit', 'Balance'});
  }

  ExcelSheet _summary(Actor actor, String today) {
    final pl = _ledger.profitLoss(from: '${today.substring(0, 7)}-01', to: today);
    final tb = _ledger.trialBalance();
    int sum(String k) => tb.fold(0, (a, r) => a + (r[k] as int));
    final khata = _db.query('SELECT id FROM customers').fold<int>(0, (a, c) => a + _ledger.customerBalance(c['id'] as String));
    final receivable = _ledger.balance(Acc.receivable), stockAccount = _ledger.balance(Acc.inventory), stock = core.stock.inventoryValue();
    final noteDiscount = _db.intOf("SELECT COALESCE(SUM(amount),0) FROM credit_notes WHERE source = 'manual' AND date BETWEEN ? AND ?",
        ['${today.substring(0, 7)}-01', today]);
    Row m(String what, int v, [String? note]) => {'Item': what, 'Amount': v, 'Note': note};
    Row t(String what, Object? v) => {'Item': what, 'Note': v};
    Row check(String what, int a, int b) => {'Item': what, 'Amount': a - b, 'Note': a == b ? 'OK' : 'DIFFERENCE, please check'};
    return ExcelSheet('Summary', const ['Item', 'Amount', 'Note'], [
      t('Business', _db.setting('business_name')),
      t('Made on', '$today by ${actor.displayName}'),
      t('Profit counted from', _db.setting('profit_from') ?? 'the start'),
      t('THIS MONTH', null),
      m('Sales', pl.grossSales),
      m('Discount on bills', -pl.discounts),
      m('Returns and khata discount', -pl.returns, 'Khata discount alone: ${Money.format(noteDiscount)}'),
      m('Cost of goods sold', -pl.cogs),
      m('Other income', pl.otherIncome),
      m('Expenses', -pl.expenses),
      m('Net profit', pl.netProfit, 'Each entry is in "Profit lines"'),
      t('TODAY', null),
      m('Cash in hand', _ledger.balanceBySubtype('cash')),
      m('Bank and wallets', _ledger.balance(Acc.bank) + _ledger.balance(Acc.jazzcash) + _ledger.balance(Acc.easypaisa)),
      m('Customers owe us', receivable),
      m('We owe suppliers', -_ledger.balance(Acc.payable)),
      m('Stock value', stock),
      t('CHECKS (0 = right)', null),
      check('Total debit and total credit', sum('debit'), sum('credit')),
      check('Customer khatas and their account', khata, receivable),
      check('Stock value and its account', stock, stockAccount),
    ], money: const {'Amount'});
  }
}
