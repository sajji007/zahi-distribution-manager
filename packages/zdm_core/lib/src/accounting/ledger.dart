import 'dart:convert';

import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// System account codes. Codes are stable; names can be edited.
abstract class Acc {
  static const cash = '1000';
  static const bank = '1100';
  static const jazzcash = '1150';
  static const easypaisa = '1160';
  static const receivable = '1200';
  static const supplierAdvance = '1250';
  static const inventory = '1300';
  static const staffAdvances = '1400';
  static const containersAsset = '1500';
  static const payable = '2000';
  static const unearned = '2150'; // prepaid water packages
  static const deposits = '2200'; // refundable security deposits
  static const loans = '2300';
  static const taxPayable = '2400';
  static const staffPayable = '2500'; // salaries / commission payable
  static const capital = '3000';
  static const drawings = '3100';
  static const openingEquity = '3200';
  static const sales = '4000';
  static const salesDiscounts = '4100';
  static const salesReturns = '4150';
  static const containerIncome = '4200';
  static const rentalIncome = '4300';
  static const otherIncome = '4400';
  static const cashExcess = '4500';
  static const purchaseVariance = '4600';
  static const cogs = '5000';
  static const productionAbsorbed = '5050'; // filling cost moved into inventory
  static const promoCost = '5100';
  static const inventoryLoss = '5200';
  static const cashShortage = '5300';
  static const containerLoss = '5400';
  static const commission = '6100';
  static const salaries = '6200';

  static const defaults = <List<String>>[
    // code, name, urdu, type, subtype
    [cash, 'Cash in Hand', 'نقد رقم', 'asset', 'cash'],
    [bank, 'Bank Account', 'بینک اکاؤنٹ', 'asset', 'bank'],
    [jazzcash, 'JazzCash Wallet', 'جیز کیش', 'asset', 'wallet'],
    [easypaisa, 'Easypaisa Wallet', 'ایزی پیسہ', 'asset', 'wallet'],
    [receivable, 'Customer Receivables', 'گاہکوں سے وصولی', 'asset', 'receivable'],
    [supplierAdvance, 'Supplier Advances & Claims', 'سپلائر ایڈوانس', 'asset', 'receivable'],
    [inventory, 'Inventory', 'اسٹاک', 'asset', 'inventory'],
    [staffAdvances, 'Staff Advances', 'عملہ ایڈوانس', 'asset', 'receivable'],
    [containersAsset, 'Returnable Containers', 'واپسی والے برتن', 'asset', 'fixed'],
    [payable, 'Supplier Payables', 'سپلائر کو ادائیگی', 'liability', 'payable'],
    [unearned, 'Prepaid Packages (Unearned)', 'پیشگی پیکج', 'liability', 'unearned'],
    [deposits, 'Customer Security Deposits', 'سیکیورٹی ڈپازٹ', 'liability', 'deposit'],
    [loans, 'Loans Payable', 'قرض', 'liability', 'loan'],
    [taxPayable, 'Sales Tax Payable', 'ٹیکس', 'liability', 'tax'],
    [staffPayable, 'Salaries & Commission Payable', 'تنخواہ واجب', 'liability', 'payable'],
    [capital, 'Owner Capital', 'مالک سرمایہ', 'equity', 'capital'],
    [drawings, 'Owner Withdrawals', 'مالک نکاسی', 'equity', 'drawings'],
    [openingEquity, 'Opening Balance Equity', 'ابتدائی بیلنس', 'equity', 'opening'],
    [sales, 'Sales Revenue', 'فروخت', 'income', 'sales'],
    [salesDiscounts, 'Sales Discounts', 'رعایت', 'income', 'contra'],
    [salesReturns, 'Sales Returns', 'واپسی', 'income', 'contra'],
    [containerIncome, 'Container Charges', 'برتن چارجز', 'income', 'other'],
    [rentalIncome, 'Dispenser Rental Income', 'ڈسپنسر کرایہ', 'income', 'other'],
    [otherIncome, 'Other Income', 'دیگر آمدنی', 'income', 'other'],
    [cashExcess, 'Cash Excess', 'نقد زائد', 'income', 'other'],
    [purchaseVariance, 'Purchase Price Variance', 'خرید فرق', 'income', 'other'],
    [cogs, 'Cost of Goods Sold', 'فروخت شدہ مال کی لاگت', 'expense', 'cogs'],
    [productionAbsorbed, 'Production Cost Absorbed', 'پیداواری لاگت منتقل', 'expense', 'cogs'],
    [promoCost, 'Promotional Free Goods', 'مفت مال', 'expense', 'cogs'],
    [inventoryLoss, 'Stock Damage & Loss', 'اسٹاک نقصان', 'expense', 'loss'],
    [cashShortage, 'Cash Shortage', 'نقد کمی', 'expense', 'loss'],
    [containerLoss, 'Container Write-off', 'برتن نقصان', 'expense', 'loss'],
    [commission, 'Sales Commission', 'کمیشن', 'expense', 'operating'],
    [salaries, 'Salaries', 'تنخواہیں', 'expense', 'operating'],
    ['6300', 'Fuel', 'پیٹرول', 'expense', 'operating'],
    ['6310', 'Vehicle Maintenance', 'گاڑی مرمت', 'expense', 'operating'],
    ['6320', 'Loading Labour', 'لوڈنگ مزدوری', 'expense', 'operating'],
    ['6330', 'Electricity', 'بجلی', 'expense', 'operating'],
    ['6340', 'Rent', 'کرایہ', 'expense', 'operating'],
    ['6350', 'Transport', 'ٹرانسپورٹ', 'expense', 'operating'],
    ['6360', 'Office Expenses', 'دفتری اخراجات', 'expense', 'operating'],
    ['6370', 'Marketing', 'مارکیٹنگ', 'expense', 'operating'],
    ['6380', 'Repairs', 'مرمت', 'expense', 'operating'],
    ['6390', 'Other Expenses', 'دیگر اخراجات', 'expense', 'operating'],
  ];
}

class JLine {
  final String account; // account id or code
  final int debit;
  final int credit;
  final String? partyType;
  final String? partyId;
  final String? vehicleId;
  final String? routeId;
  final String? staffId;
  final String? locationId;
  final String? memo;
  const JLine(this.account, {this.debit = 0, this.credit = 0, this.partyType, this.partyId,
      this.vehicleId, this.routeId, this.staffId, this.locationId, this.memo});
  factory JLine.dr(String account, int amount, {String? partyType, String? partyId, String? vehicleId,
          String? routeId, String? staffId, String? memo}) =>
      JLine(account, debit: amount, partyType: partyType, partyId: partyId, vehicleId: vehicleId,
          routeId: routeId, staffId: staffId, memo: memo);
  factory JLine.cr(String account, int amount, {String? partyType, String? partyId, String? vehicleId,
          String? routeId, String? staffId, String? memo}) =>
      JLine(account, credit: amount, partyType: partyType, partyId: partyId, vehicleId: vehicleId,
          routeId: routeId, staffId: staffId, memo: memo);
}

/// Double-entry general ledger. Entries are immutable once posted
/// (enforced by database triggers); corrections are reversal entries.
class Ledger {
  final Ctx ctx;
  Ledger(this.ctx);
  ZdmDatabase get db => ctx.db;

  void seedDefaults() {
    for (final a in Acc.defaults) {
      if (db.one('SELECT id FROM accounts WHERE code = ?', [a[0]]) != null) continue;
      db.insert('accounts', {
        'id': Ids.newId(), 'code': a[0], 'name': a[1], 'name_ur': a[2], 'type': a[3],
        'subtype': a[4], 'is_system': 1, 'created_at': ctx.now(),
      });
    }
  }

  final _idCache = <String, String>{};

  /// Resolves an account code (e.g. '1000') or id into an id.
  String id(String codeOrId) {
    final c = _idCache[codeOrId];
    if (c != null) return c;
    final r = db.one('SELECT id FROM accounts WHERE code = ? OR id = ?', [codeOrId, codeOrId]);
    if (r == null) throw ValidationError('account_missing', 'Account $codeOrId not found');
    return _idCache[codeOrId] = r['id'] as String;
  }

  /// Called after account rows are replaced (device snapshot, restore).
  void clearCache() => _idCache.clear();

  Row account(String codeOrId) => db.one('SELECT * FROM accounts WHERE id = ?', [id(codeOrId)])!;

  String createAccount(Actor actor, {required String code, required String name, String? nameUr,
      required String type, String? subtype, String? parentId}) {
    actor.require(Perm.accountingPost);
    ctx.guardWrite();
    require(['asset', 'liability', 'equity', 'income', 'expense'].contains(type), 'bad_type', 'Invalid account type');
    require(db.one('SELECT 1 FROM accounts WHERE code = ?', [code]) == null, 'dup_code', 'Account code exists');
    final aid = Ids.newId();
    db.insert('accounts', {
      'id': aid, 'code': code, 'name': name, 'name_ur': nameUr, 'type': type, 'subtype': subtype,
      'parent_id': parentId, 'is_system': 0, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'account.create', entity: 'account', entityId: aid, details: {'code': code});
    return aid;
  }

  /// Posts a balanced entry. [sourceKey] makes posting idempotent: posting
  /// the same key twice returns the first entry and adds nothing.
  String post({
    required String date,
    required String sourceType,
    String? sourceId,
    required String sourceKey,
    required List<JLine> lines,
    String? memo,
    String? createdBy,
    String? reversalOf,
  }) {
    final existing = db.one('SELECT id FROM journal_entries WHERE source_key = ?', [sourceKey]);
    if (existing != null) return existing['id'] as String;
    final ls = lines.where((l) => l.debit != 0 || l.credit != 0).toList();
    var dr = 0, cr = 0;
    for (final l in ls) {
      require(l.debit >= 0 && l.credit >= 0, 'neg_line', 'Journal amounts must be positive');
      require(!(l.debit > 0 && l.credit > 0), 'two_sided', 'A line is either debit or credit');
      dr += l.debit;
      cr += l.credit;
    }
    require(dr == cr, 'unbalanced', 'Journal entry not balanced: Dr $dr, Cr $cr');
    require(ls.isNotEmpty, 'empty_entry', 'Journal entry has no amounts');
    return db.tx(() {
      final eid = Ids.newId();
      db.insert('journal_entries', {
        'id': eid, 'entry_no': db.nextNo('journal', '${ctx.numberPrefix}JV-'), 'date': date,
        'source_type': sourceType, 'source_id': sourceId, 'source_key': sourceKey, 'memo': memo,
        'reversal_of': reversalOf, 'created_by': createdBy, 'created_at': ctx.now(),
      });
      for (final l in ls) {
        db.insert('journal_lines', {
          'id': Ids.newId(), 'entry_id': eid, 'account_id': id(l.account), 'debit': l.debit,
          'credit': l.credit, 'party_type': l.partyType, 'party_id': l.partyId, 'vehicle_id': l.vehicleId,
          'route_id': l.routeId, 'staff_id': l.staffId, 'location_id': l.locationId, 'memo': l.memo,
        });
      }
      return eid;
    });
  }

  /// Creates a mirror entry that cancels [entryId]. The original stays.
  String reverse(String entryId, {required String date, required String reason, String? createdBy}) {
    final e = db.one('SELECT * FROM journal_entries WHERE id = ?', [entryId]);
    require(e != null, 'not_found', 'Entry not found');
    require(e!['reversed_by'] == null, 'already_reversed', 'Entry already reversed');
    require(e['reversal_of'] == null, 'is_reversal', 'Cannot reverse a reversal');
    final lines = db.query('SELECT * FROM journal_lines WHERE entry_id = ?', [entryId]);
    return db.tx(() {
      final rid = post(
        date: date,
        sourceType: 'reversal',
        sourceId: entryId,
        sourceKey: 'reversal:$entryId',
        memo: 'Reversal of ${e['entry_no']}: $reason',
        createdBy: createdBy,
        reversalOf: entryId,
        lines: [
          for (final l in lines)
            JLine(l['account_id'] as String, debit: l['credit'] as int, credit: l['debit'] as int,
                partyType: l['party_type'] as String?, partyId: l['party_id'] as String?,
                vehicleId: l['vehicle_id'] as String?, routeId: l['route_id'] as String?,
                staffId: l['staff_id'] as String?, locationId: l['location_id'] as String?),
        ],
      );
      db.exec('UPDATE journal_entries SET reversed_by = ? WHERE id = ?', [rid, entryId]);
      final cleared = _clearedSince(entryId);
      if (cleared.isNotEmpty) _keepMoney(entryId, 'old_money_kept', date, cleared, createdBy: createdBy);
      return rid;
    });
  }

  /// Khata rows without the entries that were deleted (1.4.23): the wrong
  /// entry and its reversal are both left out, so the balance stays right.
  /// An entry from before a fresh start that cleared this khata stays; only
  /// its later corrections, which cancel out, are left out.
  /// Rows need id, source_type, source_id and reversed_by.
  static List<Row> withoutDeleted(List<Row> rows) {
    Set<Object?> of(String type) => {for (final r in rows) if (r['source_type'] == type) r['source_id']};
    final kept = of('old_money_kept'), made = of('old_money_new');
    return [
      for (final r in rows)
        if (!const {'reversal', 'old_money_kept', 'old_money_new'}.contains(r['source_type']) &&
            !made.contains(r['id']) && (r['reversed_by'] == null || kept.contains(r['id'])))
          r,
    ];
  }

  /// What a fresh start can set to 0, by account.
  static String moneyGroup(String code) => switch (code) {
        Acc.receivable => 'udhaar',
        Acc.payable || Acc.supplierAdvance => 'supplier',
        Acc.staffPayable || Acc.staffAdvances => 'staff',
        _ => 'cash',
      };

  /// Which of cash, supplier, staff and udhaar a fresh start set to 0 after
  /// this entry was made: that money is already out of today's figures.
  Set<String> _clearedSince(String entryId) {
    final made = db.scalar<String>('SELECT created_at FROM journal_entries WHERE id = ?', [entryId]) ?? '';
    return {
      // Up to 1.4.17 a fresh start cleared everything but udhaar.
      if (db.one("SELECT 1 FROM journal_entries WHERE source_type = 'balances_reset' AND source_id IS NULL AND created_at > ?", [made]) != null)
        ...const ['cash', 'supplier', 'staff'],
      for (final r in _resets())
        if ((r['at'] as String).compareTo(made) > 0) ...(r['groups'] as List).cast<String>(),
      // The corrected copy of such an entry (see [remake]).
      for (final l in db.query('SELECT a.code FROM journal_entries e JOIN journal_lines l ON l.entry_id = e.id '
          'JOIN accounts a ON a.id = l.account_id WHERE e.source_key = ? AND a.code <> ?', ['old_money_new:$entryId', Acc.openingEquity]))
        moneyGroup(l['code'] as String),
    };
  }

  /// True when a fresh start already took this entry out of today's [group].
  bool clearedByFreshStart(String entryId, String group) => _clearedSince(entryId).contains(group);

  List<Map> _resets() => (jsonDecode(db.setting('fresh_resets') ?? '[]') as List).cast<Map>();

  /// Fresh start: sets the balances of [groups] to 0 against opening equity.
  /// Returns how many balances were cleared.
  int clearBalances(Set<String> groups, {required String date, required String at, String? createdBy}) {
    if (groups.isEmpty) return 0;
    final bals = db.query(
        'SELECT l.account_id acc, a.code, l.party_type pt, l.party_id pid, SUM(l.debit - l.credit) n FROM journal_lines l '
        "JOIN accounts a ON a.id = l.account_id WHERE a.type IN ('asset','liability') AND a.code <> ? "
        'GROUP BY l.account_id, l.party_type, l.party_id HAVING n <> 0',
        [Acc.inventory]).where((b) => groups.contains(moneyGroup(b['code'] as String))).toList();
    if (bals.isNotEmpty) {
      final lines = [
        for (final b in bals)
          (b['n'] as int) > 0
              ? JLine.cr(b['acc'] as String, b['n'] as int, partyType: b['pt'] as String?, partyId: b['pid'] as String?)
              : JLine.dr(b['acc'] as String, -(b['n'] as int), partyType: b['pt'] as String?, partyId: b['pid'] as String?),
      ];
      final net = lines.fold<int>(0, (a, l) => a + l.debit - l.credit);
      if (net > 0) lines.add(JLine.cr(Acc.openingEquity, net));
      if (net < 0) lines.add(JLine.dr(Acc.openingEquity, -net));
      post(date: date, sourceType: 'balances_reset', sourceId: groups.join(','), sourceKey: 'balances_reset:$at',
          memo: 'Set to 0 (fresh start)', createdBy: createdBy, lines: lines);
    }
    db.setSetting('fresh_resets', jsonEncode([..._resets(), {'at': at, 'groups': groups.toList()}]));
    return bals.length;
  }

  /// Books the cash, bank and supplier lines of an old entry against opening
  /// equity, so deleting or editing it does not bring old money back.
  /// Only the [groups] the fresh start cleared; the rest still changes.
  void _keepMoney(String entryId, String type, String date, Set<String> groups, {String? createdBy, bool opposite = false}) {
    final lines = db.query(
        'SELECT l.*, a.code FROM journal_lines l JOIN accounts a ON a.id = l.account_id '
        "WHERE l.entry_id = ? AND a.type IN ('asset','liability') AND a.code <> ?",
        [entryId, Acc.inventory]).where((l) => groups.contains(moneyGroup(l['code'] as String))).toList();
    if (lines.isEmpty) return;
    final jl = [
      for (final l in lines)
        JLine(l['account_id'] as String,
            debit: l[opposite ? 'credit' : 'debit'] as int, credit: l[opposite ? 'debit' : 'credit'] as int,
            partyType: l['party_type'] as String?, partyId: l['party_id'] as String?,
            vehicleId: l['vehicle_id'] as String?, routeId: l['route_id'] as String?, staffId: l['staff_id'] as String?),
    ];
    final net = jl.fold<int>(0, (a, l) => a + l.debit - l.credit);
    if (net > 0) jl.add(JLine.cr(Acc.openingEquity, net));
    if (net < 0) jl.add(JLine.dr(Acc.openingEquity, -net));
    post(date: date, sourceType: type, sourceId: entryId, sourceKey: '$type:$entryId',
        memo: 'Entry from before the fresh start: cash and supplier khata unchanged', createdBy: createdBy, lines: jl);
  }

  /// Runs [make] (the corrected copy of [oldEntryId]). When the old entry is
  /// from before the fresh start, the new one leaves today's cash alone too.
  void remake(String oldEntryId, void Function() make, {String? createdBy}) {
    final cleared = _clearedSince(oldEntryId);
    if (cleared.isEmpty) return make();
    db.tx(() {
      final had = {for (final r in db.query('SELECT id FROM journal_entries')) r['id']};
      make();
      for (final r in db.query('SELECT id, date FROM journal_entries')) {
        if (!had.contains(r['id'])) _keepMoney(r['id'] as String, 'old_money_new', r['date'] as String, cleared, createdBy: createdBy, opposite: true);
      }
    });
  }

  /// Up to 1.4.17, deleting a payment from before the fresh start brought its
  /// old udhaar and cash back. Puts that right, once per entry.
  int repairOldMoney() {
    final rows = db.query(
        'SELECT e.id, r.date FROM journal_entries e JOIN journal_entries r ON r.id = e.reversed_by '
        "WHERE EXISTS (SELECT 1 FROM journal_entries b WHERE b.source_type = 'balances_reset' AND b.source_id IS NULL "
        'AND b.created_at > e.created_at AND b.created_at < r.created_at) '
        // A later fresh start already set everything to 0 again.
        "AND NOT EXISTS (SELECT 1 FROM journal_entries b WHERE b.source_type = 'balances_reset' AND b.created_at >= r.created_at) "
        "AND NOT EXISTS (SELECT 1 FROM journal_entries k WHERE k.source_key = 'old_money_kept:' || e.id)");
    for (final r in rows) {
      _keepMoney(r['id'] as String, 'old_money_kept', r['date'] as String, const {'cash', 'supplier', 'staff'});
    }
    return rows.length;
  }

  /// Manual journal voucher by an accountant.
  String manualJournal(Actor actor, {required String date, required String memo, required List<JLine> lines}) {
    actor.require(Perm.accountingPost);
    ctx.guardWrite();
    final key = 'manual:${Ids.newId()}';
    final id = post(date: date, sourceType: 'manual', sourceKey: key, lines: lines, memo: memo, createdBy: actor.userId);
    ctx.audit(actor, 'journal.manual', entity: 'journal', entityId: id, details: {'memo': memo});
    return id;
  }

  String reverseManual(Actor actor, String entryId, String reason) {
    actor.require(Perm.accountingReverse);
    ctx.guardWrite();
    require(reason.trim().isNotEmpty, 'reason_required', 'Reason required');
    final id = reverse(entryId, date: ctx.today(), reason: reason, createdBy: actor.userId);
    ctx.audit(actor, 'journal.reverse', entity: 'journal', entityId: entryId, details: {
      'amount': db.intOf('SELECT COALESCE(SUM(debit),0) FROM journal_lines WHERE entry_id = ?', [entryId]), 'reason': reason,
    });
    return id;
  }

  /// Signed balance (debit - credit) of an account, optionally per party and
  /// up to a date (inclusive).
  int balance(String account, {String? partyType, String? partyId, String? toDate, String? fromDate,
      String? vehicleId}) {
    final where = <String>['l.account_id = ?'];
    final args = <Object?>[id(account)];
    if (partyType != null) {
      where.add('l.party_type = ?');
      args.add(partyType);
    }
    if (partyId != null) {
      where.add('l.party_id = ?');
      args.add(partyId);
    }
    if (vehicleId != null) {
      where.add('l.vehicle_id = ?');
      args.add(vehicleId);
    }
    if (toDate != null) {
      where.add('e.date <= ?');
      args.add(toDate);
    }
    if (fromDate != null) {
      where.add('e.date >= ?');
      args.add(fromDate);
    }
    return db.intOf(
        'SELECT COALESCE(SUM(l.debit - l.credit), 0) FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE ${where.join(' AND ')}',
        args);
  }

  /// Sum of balances of all accounts with [subtype].
  int balanceBySubtype(String subtype, {String? toDate}) => db.intOf(
      'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
      'WHERE a.subtype = ? ${toDate == null ? '' : 'AND e.date <= ?'}',
      [subtype, ?toDate]);

  int customerBalance(String customerId, {String? toDate}) =>
      balance(Acc.receivable, partyType: 'customer', partyId: customerId, toDate: toDate);

  /// Amount owed to the supplier (positive = we owe).
  int supplierBalance(String supplierId, {String? toDate}) =>
      -balance(Acc.payable, partyType: 'supplier', partyId: supplierId, toDate: toDate) -
      balance(Acc.supplierAdvance, partyType: 'supplier', partyId: supplierId, toDate: toDate);

  /// Customer deposit liability held (positive = we hold deposit).
  int customerDeposit(String customerId) =>
      -balance(Acc.deposits, partyType: 'customer', partyId: customerId);

  /// Trial balance rows: code, name, type, debit, credit.
  List<Row> trialBalance({String? toDate}) {
    final rows = db.query(
        'SELECT a.code, a.name, a.name_ur, a.type, COALESCE(SUM(l.debit),0) dr, COALESCE(SUM(l.credit),0) cr '
        'FROM accounts a LEFT JOIN journal_lines l ON l.account_id = a.id '
        'LEFT JOIN journal_entries e ON e.id = l.entry_id '
        '${toDate == null ? '' : 'AND e.date <= ?'} '
        'GROUP BY a.id ORDER BY a.code',
        [?toDate]);
    // When filtering by date the LEFT JOIN on entries keeps lines without
    // a matching entry; recompute with an inner join to be exact.
    if (toDate != null) {
      final exact = {
        for (final r in db.query(
            'SELECT a.code, COALESCE(SUM(l.debit),0) dr, COALESCE(SUM(l.credit),0) cr FROM journal_lines l '
            'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
            'WHERE e.date <= ? GROUP BY a.code',
            [toDate]))
          r['code']: r
      };
      for (final r in rows) {
        final x = exact[r['code']];
        r['dr'] = x?['dr'] ?? 0;
        r['cr'] = x?['cr'] ?? 0;
      }
    }
    return rows
        .map((r) {
          final net = (r['dr'] as int) - (r['cr'] as int);
          return {
            'code': r['code'], 'name': r['name'], 'name_ur': r['name_ur'], 'type': r['type'],
            'debit': net > 0 ? net : 0, 'credit': net < 0 ? -net : 0,
          };
        })
        .where((r) => r['debit'] != 0 || r['credit'] != 0)
        .toList();
  }

  int _sumType(String type, {required String from, required String to, String? subtype, bool not = false}) =>
      db.intOf(
          'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l '
          'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
          'WHERE a.type = ? AND e.date >= ? AND e.date <= ? '
          '${subtype == null ? '' : not ? 'AND COALESCE(a.subtype,\'\') <> ?' : 'AND a.subtype = ?'}',
          [type, from, to, ?subtype]);

  /// Closes every income and expense account up to [upTo] into opening
  /// equity, one entry per day, so profit and expenses of those days read 0
  /// (1.4.13 reset). Balances of customers, suppliers, cash and bank stay.
  int closeProfitUpTo(String upTo, {String? createdBy, required String key}) {
    final rows = db.query(
        'SELECT e.date d, l.account_id acc, SUM(l.debit - l.credit) n FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
        "WHERE a.type IN ('income','expense') AND e.date <= ? GROUP BY e.date, l.account_id HAVING n <> 0 ORDER BY e.date",
        [upTo]);
    final byDate = <String, List<JLine>>{};
    for (final r in rows) {
      final n = r['n'] as int;
      byDate.putIfAbsent(r['d'] as String, () => []).add(n > 0 ? JLine.cr(r['acc'] as String, n) : JLine.dr(r['acc'] as String, -n));
    }
    for (final e in byDate.entries) {
      final net = e.value.fold<int>(0, (a, l) => a + l.debit - l.credit);
      final lines = [...e.value, if (net > 0) JLine.cr(Acc.openingEquity, net) else if (net < 0) JLine.dr(Acc.openingEquity, -net)];
      post(date: e.key, sourceType: 'profit_reset', sourceKey: 'profit_reset:${e.key}:$key',
          memo: 'Profit and expenses set to 0 (fresh start of profit)', createdBy: createdBy, lines: lines);
    }
    return byDate.length;
  }

  /// True for an entry made before profit was set to 0 ("profit from").
  bool beforeProfitStart(String date, String? createdAt) {
    final at = db.setting('profit_from_at');
    if (at != null && createdAt != null) return createdAt.compareTo(at) < 0;
    final pf = db.setting('profit_from');
    return pf != null && date.compareTo(pf) < 0;
  }

  /// After a bill or expense from before the profit start date is cancelled
  /// today, its reversal would change today's profit. This books the old
  /// income/expense lines again against opening equity so today's profit
  /// stays as it was (1.4.13).
  /// [opposite] is for goods returned on such an old bill: the return's own
  /// lines are taken out of today's profit.
  void keepOldProfit(String journalId, {String? createdBy, bool opposite = false, String? date}) {
    final lines = db.query(
        'SELECT l.* FROM journal_lines l JOIN accounts a ON a.id = l.account_id '
        "WHERE l.entry_id = ? AND a.type IN ('income','expense')", [journalId]);
    if (lines.isEmpty) return;
    final jl = [
      for (final l in lines)
        JLine(l['account_id'] as String,
            debit: l[opposite ? 'credit' : 'debit'] as int, credit: l[opposite ? 'debit' : 'credit'] as int,
            vehicleId: l['vehicle_id'] as String?, routeId: l['route_id'] as String?, staffId: l['staff_id'] as String?),
    ];
    final net = jl.fold<int>(0, (a, l) => a + l.debit - l.credit);
    if (net > 0) jl.add(JLine.cr(Acc.openingEquity, net));
    if (net < 0) jl.add(JLine.dr(Acc.openingEquity, -net));
    post(date: date ?? ctx.today(), sourceType: 'old_profit_kept', sourceId: journalId, sourceKey: 'old_profit_kept:$journalId',
        memo: 'Cancelled entry from before profit start: today\'s profit unchanged', createdBy: createdBy, lines: jl);
  }

  /// True when this entry is not part of today's profit: made before the
  /// profit start, or on a bill from before it.
  bool profitLeftOut(String entryId) {
    final e = db.one('SELECT date, created_at FROM journal_entries WHERE id = ?', [entryId])!;
    return beforeProfitStart(e['date'] as String, e['created_at'] as String?) ||
        db.one('SELECT 1 FROM journal_entries WHERE source_key = ?', ['old_profit_kept:$entryId']) != null;
  }

  /// Deletes an entry made by mistake: reversed on its own day, as if it was
  /// never made. One from before the profit start does not change today's
  /// profit, nor does one whose profit was left out when it was made.
  void takeBack(String entryId, {required String reason, String? createdBy}) {
    final e = db.one('SELECT date, created_at FROM journal_entries WHERE id = ?', [entryId])!;
    final old = beforeProfitStart(e['date'] as String, e['created_at'] as String?);
    final date = old ? ctx.today() : e['date'] as String;
    reverse(entryId, date: date, reason: reason, createdBy: createdBy);
    final left = db.one("SELECT id, date FROM journal_entries WHERE source_key = ? AND reversed_by IS NULL", ['old_profit_kept:$entryId']);
    if (left != null) {
      reverse(left['id'] as String, date: old ? date : left['date'] as String, reason: reason, createdBy: createdBy);
    } else if (old) {
      keepOldProfit(entryId, createdBy: createdBy);
    }
  }

  /// Profit & loss for a period. All figures in paisa.
  ProfitLoss profitLoss({required String from, required String to}) {
    int acct(String code) => -db.intOf(
        'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE l.account_id = ? AND e.date >= ? AND e.date <= ?',
        [id(code), from, to]);
    final gross = acct(Acc.sales);
    final discounts = -acct(Acc.salesDiscounts);
    final returns = -acct(Acc.salesReturns);
    final netSales = gross - discounts - returns;
    final cogs = db.intOf(
        'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
        "WHERE a.subtype = 'cogs' AND e.date >= ? AND e.date <= ?",
        [from, to]);
    final totalIncome = -_sumType('income', from: from, to: to);
    final otherIncome = totalIncome - netSales;
    final totalExpense = _sumType('expense', from: from, to: to);
    final opex = totalExpense - cogs;
    final grossProfit = netSales - cogs;
    return ProfitLoss(
        grossSales: gross, discounts: discounts, returns: returns, netSales: netSales, cogs: cogs,
        grossProfit: grossProfit, otherIncome: otherIncome, expenses: opex,
        netProfit: grossProfit + otherIncome - opex);
  }

  /// Balance sheet as of [date]. Current-period profit is shown inside equity.
  BalanceSheet balanceSheet({required String date}) {
    int t(String type) => db.intOf(
        'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
        'WHERE a.type = ? AND e.date <= ?',
        [type, date]);
    final assets = t('asset');
    final liabilities = -t('liability');
    final equity = -t('equity');
    final profit = -t('income') - t('expense');
    final rows = db.query(
        'SELECT a.code, a.name, a.type, COALESCE(SUM(l.debit - l.credit),0) bal FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id JOIN accounts a ON a.id = l.account_id '
        "WHERE a.type IN ('asset','liability','equity') AND e.date <= ? GROUP BY a.id ORDER BY a.code",
        [date]);
    return BalanceSheet(assets: assets, liabilities: liabilities, equity: equity, retainedProfit: profit, lines: rows);
  }

  /// Cash flow (direct method) for cash, bank and wallet accounts:
  /// receipts and payments grouped by the counter-account type.
  CashFlow cashFlow({required String from, required String to}) {
    final cashIds = db
        .query("SELECT id FROM accounts WHERE subtype IN ('cash','bank','wallet')")
        .map((r) => r['id'] as String)
        .toList();
    if (cashIds.isEmpty) return CashFlow(0, 0, 0, {});
    final ph = List.filled(cashIds.length, '?').join(',');
    final opening = db.intOf(
        'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_lines l JOIN journal_entries e ON e.id=l.entry_id '
        'WHERE l.account_id IN ($ph) AND e.date < ?',
        [...cashIds, from]);
    // For each entry touching cash, attribute the net cash movement to the
    // non-cash side's account name.
    final entries = db.query(
        'SELECT DISTINCT e.id FROM journal_entries e JOIN journal_lines l ON l.entry_id = e.id '
        'WHERE l.account_id IN ($ph) AND e.date >= ? AND e.date <= ?',
        [...cashIds, from, to]);
    final by = <String, int>{};
    var closingDelta = 0;
    for (final e in entries) {
      final lines = db.query(
          'SELECT l.*, a.name, a.subtype FROM journal_lines l JOIN accounts a ON a.id=l.account_id WHERE entry_id = ?',
          [e['id']]);
      var cashNet = 0;
      final others = <Row>[];
      for (final l in lines) {
        if (cashIds.contains(l['account_id'])) {
          cashNet += (l['debit'] as int) - (l['credit'] as int);
        } else {
          others.add(l);
        }
      }
      closingDelta += cashNet;
      if (cashNet == 0) continue; // transfer between cash accounts
      final weights = others.map((o) => ((o['debit'] as int) - (o['credit'] as int)).abs()).toList();
      final parts = Money.allocate(cashNet.abs(), weights);
      for (var i = 0; i < others.length; i++) {
        final k = others[i]['name'] as String;
        by[k] = (by[k] ?? 0) + (cashNet > 0 ? parts[i] : -parts[i]);
      }
    }
    return CashFlow(opening, closingDelta, opening + closingDelta, by);
  }

  List<Row> ledgerLines(String account, {String? partyType, String? partyId, String? from, String? to}) {
    final where = <String>['l.account_id = ?'];
    final args = <Object?>[id(account)];
    if (partyType != null) {
      where.add('l.party_type = ? AND l.party_id = ?');
      args.addAll([partyType, partyId]);
    }
    if (from != null) {
      where.add('e.date >= ?');
      args.add(from);
    }
    if (to != null) {
      where.add('e.date <= ?');
      args.add(to);
    }
    return db.query(
        'SELECT e.id, e.date, e.entry_no, e.source_type, e.source_id, e.reversed_by, e.memo, l.debit, l.credit, l.memo line_memo '
        'FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id WHERE ${where.join(' AND ')} '
        'ORDER BY e.date, e.created_at, e.entry_no',
        args);
  }

  /// Resolves a payment method to its cash/bank/wallet account. Cash taken
  /// on a vehicle goes to that vehicle's own cash account until closing.
  String accountForMethod(String method, {String? vehicleId, String? accountId}) {
    if (accountId != null) return id(accountId);
    switch (method) {
      case 'cash':
        if (vehicleId != null) {
          final v = db.one('SELECT cash_account_id FROM vehicles WHERE id = ?', [vehicleId]);
          if (v != null) return v['cash_account_id'] as String;
        }
        return id(Acc.cash);
      case 'bank':
      case 'cheque':
        return id(Acc.bank);
      case 'jazzcash':
        return id(Acc.jazzcash);
      case 'easypaisa':
        return id(Acc.easypaisa);
      default:
        throw ValidationError('bad_method', 'Unknown payment method $method');
    }
  }

  static const methods = ['cash', 'bank', 'cheque', 'jazzcash', 'easypaisa'];
}

class ProfitLoss {
  final int grossSales, discounts, returns, netSales, cogs, grossProfit, otherIncome, expenses, netProfit;
  ProfitLoss({required this.grossSales, required this.discounts, required this.returns, required this.netSales,
      required this.cogs, required this.grossProfit, required this.otherIncome, required this.expenses,
      required this.netProfit});
  Map<String, int> toMap() => {
        'grossSales': grossSales, 'discounts': discounts, 'returns': returns, 'netSales': netSales,
        'cogs': cogs, 'grossProfit': grossProfit, 'otherIncome': otherIncome, 'expenses': expenses,
        'netProfit': netProfit,
      };
}

class BalanceSheet {
  final int assets, liabilities, equity, retainedProfit;
  final List<Row> lines;
  BalanceSheet({required this.assets, required this.liabilities, required this.equity,
      required this.retainedProfit, required this.lines});
  bool get balanced => assets == liabilities + equity + retainedProfit;
}

class CashFlow {
  final int opening, net, closing;
  final Map<String, int> byCounterAccount;
  CashFlow(this.opening, this.net, this.closing, this.byCounterAccount);
}
