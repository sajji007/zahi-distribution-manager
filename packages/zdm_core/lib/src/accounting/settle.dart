import 'dart:convert';

import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';
import 'ledger.dart';

/// Putting figures right in plain steps (his ask, after 1.4.23): the real
/// money in the drawer and bank, a khata settled to an agreed balance, and the
/// night cash count. Owner/Admin only. Every entry can be deleted again.
class SettleService {
  final Ctx ctx;
  final Ledger ledger;
  SettleService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  /// Where money is kept, in the order it is shown.
  static const places = {'cash': Acc.cash, 'bank': Acc.bank, 'jazzcash': Acc.jazzcash, 'easypaisa': Acc.easypaisa};

  int money(String place) => ledger.balance(places[place]!);

  void _allow(Actor actor) {
    actor.require(Perm.setup);
    actor.require(Perm.totalsView);
    ctx.guardWrite();
  }

  /// Makes the app show the [real] amount of each place. The difference is old
  /// or own money (not profit), or with [inProfit] money short or extra.
  /// Returns how many places changed.
  int setRealMoney(Actor actor, Map<String, int> real, {bool inProfit = false, String? note}) {
    _allow(actor);
    for (final e in real.entries) {
      require(places.containsKey(e.key), 'bad_method', 'Unknown place ${e.key}');
      require(e.value >= 0, 'negative', 'Amount cannot be negative');
    }
    return db.tx(() {
      var n = 0;
      for (final e in real.entries) {
        if (_setMoney(actor, e.key, e.value, inProfit, note) != null) n++;
      }
      return n;
    });
  }

  String? _setMoney(Actor actor, String place, int real, bool inProfit, String? note) {
    final was = money(place), diff = real - was;
    if (diff == 0) return null;
    final id = Ids.newId(), acct = places[place]!;
    final other = !inProfit ? Acc.openingEquity : diff > 0 ? Acc.cashExcess : Acc.cashShortage;
    final what = '${const {'cash': 'Cash', 'bank': 'Bank', 'jazzcash': 'JazzCash', 'easypaisa': 'Easypaisa'}[place]} set to the real amount';
    final jid = ledger.post(date: ctx.today(), sourceType: 'money_set', sourceId: id, sourceKey: 'money_set:$id',
        memo: note == null || note.trim().isEmpty ? what : '$what: ${note.trim()}', createdBy: actor.userId,
        lines: diff > 0 ? [JLine.dr(acct, diff), JLine.cr(other, diff)] : [JLine.dr(other, -diff), JLine.cr(acct, -diff)]);
    ctx.audit(actor, 'money.set', entity: 'journal', entityId: jid,
        details: {'place': place, 'amount': diff, 'in_profit': inProfit, 'note': ?note});
    return jid;
  }

  /// Settles a customer's khata to [newBalance] (plus = the shop owes us). What
  /// is let go comes off profit, what is added counts as other income.
  String settleCustomer(Actor actor, String customerId, int newBalance, String reason) {
    _allow(actor);
    _reason(reason);
    final c = db.one('SELECT name FROM customers WHERE id = ?', [customerId]);
    require(c != null, 'not_found', 'Customer not found');
    final diff = newBalance - ledger.customerBalance(customerId);
    require(diff != 0, 'no_change', 'The khata already shows this balance');
    return _settle(actor, 'customer', customerId, c!['name'] as String, diff, reason, [
      if (diff < 0) JLine.dr(Acc.salesReturns, -diff) else JLine.cr(Acc.otherIncome, diff),
      JLine(Acc.receivable, debit: diff > 0 ? diff : 0, credit: diff < 0 ? -diff : 0, partyType: 'customer', partyId: customerId),
    ]);
  }

  /// Settles a staff khata to [newBalance] (plus = we owe them, minus = they
  /// took it in advance). The difference goes with salaries in profit.
  String settleStaff(Actor actor, String staffId, int newBalance, String reason) {
    _allow(actor);
    actor.require(Perm.staffManage);
    _reason(reason);
    final s = db.one('SELECT name FROM staff WHERE id = ?', [staffId]);
    require(s != null, 'not_found', 'Staff member not found');
    final owed = _staffOwed(staffId), advance = _staffAdvance(staffId);
    final diff = newBalance - (owed - advance), n = diff.abs();
    require(diff != 0, 'no_change', 'The khata already shows this balance');
    // First it closes what is open the other way, the rest is new.
    final open = diff > 0 ? advance : owed;
    final closes = open <= 0 ? 0 : open < n ? open : n;
    JLine line(String acct, int v) => JLine(acct, debit: diff < 0 ? v : 0, credit: diff > 0 ? v : 0,
        partyType: 'staff', partyId: staffId, staffId: staffId);
    return _settle(actor, 'staff', staffId, s!['name'] as String, diff, reason, [
      JLine(Acc.salaries, debit: diff > 0 ? n : 0, credit: diff < 0 ? n : 0, staffId: staffId),
      line(diff > 0 ? Acc.staffAdvances : Acc.staffPayable, closes),
      line(diff > 0 ? Acc.staffPayable : Acc.staffAdvances, n - closes),
    ]);
  }

  int _staffOwed(String id) => -ledger.balance(Acc.staffPayable, partyType: 'staff', partyId: id);
  int _staffAdvance(String id) => ledger.balance(Acc.staffAdvances, partyType: 'staff', partyId: id);

  void _reason(String r) => require(r.trim().length >= 3, 'reason_required', 'Write a reason (3+ letters)');

  String _settle(Actor actor, String kind, String partyId, String name, int diff, String reason, List<JLine> lines) => db.tx(() {
        final id = Ids.newId();
        final jid = ledger.post(date: ctx.today(), sourceType: 'settlement', sourceId: id, sourceKey: 'settlement:$id',
            memo: 'Settlement: ${reason.trim()}', createdBy: actor.userId, lines: lines);
        ctx.audit(actor, 'khata.settle', entity: kind, entityId: partyId, details: {kind: name, 'amount': diff, 'reason': reason.trim()});
        return jid;
      });

  /// Settlements and real-money entries that are not deleted, newest first.
  /// amount is plus when the khata or the money went up.
  List<Row> entries({String? type, String? entryId, int limit = 100}) => db.query(
      'SELECT e.id, e.source_type type, e.date, e.entry_no no, e.memo, u.display_name by_name, '
      "COALESCE((SELECT c.name FROM journal_lines l JOIN customers c ON c.id = l.party_id WHERE l.entry_id = e.id AND l.party_type = 'customer'), "
      "(SELECT s.name FROM journal_lines l JOIN staff s ON s.id = l.party_id WHERE l.entry_id = e.id AND l.party_type = 'staff' LIMIT 1), e.memo) party, "
      "(SELECT SUM(CASE WHEN l.party_type = 'staff' THEN l.credit - l.debit ELSE l.debit - l.credit END) FROM journal_lines l "
      "JOIN accounts a ON a.id = l.account_id WHERE l.entry_id = e.id AND (l.party_id IS NOT NULL OR a.subtype IN ('cash','bank','wallet'))) amount "
      "FROM journal_entries e LEFT JOIN users u ON u.id = e.created_by WHERE e.source_type IN ('settlement','money_set') "
      'AND e.reversed_by IS NULL ${type == null ? '' : 'AND e.source_type = ? '}${entryId == null ? '' : 'AND e.id = ? '}'
      'ORDER BY e.created_at DESC, e.rowid DESC LIMIT ?', [?type, ?entryId, limit]);

  /// Deletes a wrong settlement or real-money entry, as if it was never made.
  void delete(Actor actor, String entryId, String reason) {
    _allow(actor);
    _reason(reason);
    final e = entries(entryId: entryId).firstOrNull;
    require(e != null, 'not_found', 'Entry not found or already deleted');
    db.tx(() {
      ledger.takeBack(entryId, reason: reason, createdBy: actor.userId);
      final staff = db.one("SELECT party_id FROM journal_lines WHERE entry_id = ? AND party_type = 'staff' LIMIT 1", [entryId]);
      if (staff != null) {
        final id = staff['party_id'] as String;
        require(_staffOwed(id) >= 0 && _staffAdvance(id) >= 0, 'used_later',
            'A later salary or payment already counted this. Delete that one first');
      }
      ctx.audit(actor, '${e!['type']}.delete', entity: 'journal', entityId: entryId,
          details: {'entry': e['party'], 'amount': e['amount'], 'reason': reason});
    });
  }

  // ---- night cash count ----

  static const _counts = 'cash_counts';

  /// Night cash counts, newest first: at, date, by, app, counted, fixed.
  List<Row> cashCounts() =>
      [for (final r in (jsonDecode(db.setting(_counts) ?? '[]') as List).reversed) (r as Map).cast<String, Object?>()];

  /// Keeps what was counted beside what the app says. With [fix] the app is
  /// also made to show the counted cash; the difference then counts in profit.
  /// Returns counted less the app's figure.
  int countCash(Actor actor, int counted, {bool fix = false, String? note}) {
    _allow(actor);
    require(counted >= 0, 'negative', 'Amount cannot be negative');
    return db.tx(() {
      final app = money('cash');
      final entry = fix ? _setMoney(actor, 'cash', counted, true, 'night count') : null;
      final all = [
        ...cashCounts().reversed,
        {'at': ctx.now(), 'date': ctx.today(), 'by': actor.displayName, 'app': app, 'counted': counted, 'fixed': entry != null, 'note': ?note},
      ];
      // About a year of nights.
      db.setSetting(_counts, jsonEncode(all.length > 400 ? all.sublist(all.length - 400) : all));
      ctx.audit(actor, 'cash.count', details: {'app': app, 'counted': counted, 'fixed': entry != null});
      return counted - app;
    });
  }
}
