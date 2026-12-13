import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Commission = sales % (basis points) on net sales + fixed amount per
/// base unit sold (net of returns) + recovery % on recoveries.
/// Only posted invoices count: cancelled invoices and returned quantities
/// reduce eligibility. Accrued as Dr Commission / Cr Staff payable;
/// payment is a separate staff transaction (kind 'commission').
class CommissionService {
  final Ctx ctx;
  final Ledger ledger;
  CommissionService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  Map<String, int> compute(String staffId, {required String from, required String to}) {
    final s = db.one('SELECT * FROM staff WHERE id = ?', [staffId]) ??
        (throw ValidationError('staff_missing', 'Staff not found'));
    final gross = db.intOf(
        "SELECT COALESCE(SUM(total - tax),0) FROM invoices WHERE salesman_id = ? AND status = 'posted' AND date BETWEEN ? AND ?",
        [staffId, from, to]);
    final units = db.intOf(
        "SELECT COALESCE(SUM(l.base_qty - l.returned_base_qty),0) FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id "
        "WHERE i.salesman_id = ? AND i.status = 'posted' AND i.date BETWEEN ? AND ?",
        [staffId, from, to]);
    final returns = db.intOf(
        "SELECT COALESCE(SUM(r.total),0) FROM sales_returns r JOIN invoices i ON i.id = r.invoice_id "
        "WHERE i.salesman_id = ? AND i.status = 'posted' AND i.date BETWEEN ? AND ?",
        [staffId, from, to]);
    final recovery = db.intOf(
        "SELECT COALESCE(SUM(amount),0) FROM receipts WHERE salesman_id = ? AND kind = 'recovery' AND status = 'posted' AND date BETWEEN ? AND ?",
        [staffId, from, to]);
    final net = gross - returns;
    final salesComm = Money.mulDiv(net, s['sales_commission_bp'] as int, 10000);
    final unitComm = units * (s['sales_commission_fixed'] as int);
    final recComm = Money.mulDiv(recovery, s['recovery_commission_bp'] as int, 10000);
    return {
      'gross_sales': gross, 'returns': returns, 'net_sales': net, 'net_units': units, 'recovery': recovery,
      'sales_commission': salesComm, 'unit_commission': unitComm, 'recovery_commission': recComm,
      'total': salesComm + unitComm + recComm,
      'monthly_sales_target': s['monthly_sales_target'] as int, 'monthly_recovery_target': s['monthly_recovery_target'] as int,
    };
  }

  /// Accrues commission for a period once ([period] e.g. '2026-12').
  String? accrue(Actor actor, String staffId, {required String period, required String from, required String to}) {
    actor.require(Perm.staffManage);
    ctx.guardWrite();
    final r = compute(staffId, from: from, to: to);
    final amt = r['total']!;
    if (amt <= 0) return null;
    return ledger.post(date: to, sourceType: 'commission', sourceId: staffId, sourceKey: 'commission:$staffId:$period',
        memo: 'Commission $period', createdBy: actor.userId, lines: [
      JLine.dr(Acc.commission, amt, staffId: staffId),
      JLine.cr(Acc.staffPayable, amt, partyType: 'staff', partyId: staffId, staffId: staffId),
    ]);
  }

  int payable(String staffId) => -ledger.balance(Acc.staffPayable, partyType: 'staff', partyId: staffId);
}
