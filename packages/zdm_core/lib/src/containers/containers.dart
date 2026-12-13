import '../accounting/ledger.dart';
import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

class Holder {
  final String type; // location | customer | supplier | void
  final String id;
  final String state; // full | empty | damaged | repair | held | lost | written_off | new
  const Holder(this.type, this.id, this.state);
  factory Holder.location(String id, String state) => Holder('location', id, state);
  factory Holder.customer(String id) => Holder('customer', id, 'held');
  factory Holder.supplier(String id) => Holder('supplier', id, 'held');
  static const newStock = Holder('void', 'new', 'new');
  static const lost = Holder('void', 'lost', 'lost');
  static const writtenOff = Holder('void', 'written_off', 'written_off');
}

const containerKinds = ['bottle_19l', 'glass_bottle', 'crate', 'gas_cylinder', 'reusable', 'custom'];

/// Returnable packaging. Quantity ledger (container_movements /
/// container_balances) is separate from the money ledger (deposits,
/// charges). Physical containers are partitioned by holder and state, so a
/// filled bottle is counted once: as `full` at its location.
class ContainerService {
  final Ctx ctx;
  final Ledger ledger;
  ContainerService(this.ctx, this.ledger);
  ZdmDatabase get db => ctx.db;

  String createType(Actor actor, {required String name, String? nameUr, required String kind, int deposit = 0,
      int lostCharge = 0, int damagedCharge = 0, String? id}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    require(containerKinds.contains(kind), 'bad_kind', 'Invalid container type');
    require(deposit >= 0 && lostCharge >= 0 && damagedCharge >= 0, 'negative', 'Amounts cannot be negative');
    final tid = id ?? Ids.newId();
    db.insert('container_types', {
      'id': tid, 'name': name, 'name_ur': nameUr, 'kind': kind, 'deposit_amount': deposit,
      'lost_charge': lostCharge, 'damaged_charge': damagedCharge, 'created_at': ctx.now(),
    });
    ctx.audit(actor, 'container.type', entity: 'container_type', entityId: tid);
    return tid;
  }

  Row type(String id) {
    final r = db.one('SELECT * FROM container_types WHERE id = ?', [id]);
    if (r == null) throw ValidationError('container_missing', 'Container type not found');
    return r;
  }

  List<Row> types() => db.query('SELECT * FROM container_types WHERE active = 1 ORDER BY name');

  int qty(String typeId, Holder h) => db.intOf(
      'SELECT COALESCE(qty,0) FROM container_balances WHERE container_type_id = ? AND holder_type = ? AND holder_id = ? AND state = ?',
      [typeId, h.type, h.id, h.state]);

  void _add(String typeId, Holder h, int delta) {
    db.exec(
        'INSERT INTO container_balances(container_type_id, holder_type, holder_id, state, qty) VALUES (?,?,?,?,?) '
        'ON CONFLICT(container_type_id, holder_type, holder_id, state) DO UPDATE SET qty = qty + excluded.qty',
        [typeId, h.type, h.id, h.state, delta]);
  }

  /// Core movement. Callers are idempotent by transaction id (see
  /// [txnRecorded]) so the same movement is never deducted twice.
  void move({required String txnId, required String txnType, required String typeId, required Holder from,
      required Holder to, required int qty, String? note, String? by, String? date, bool allowNegative = false}) {
    if (qty == 0) return;
    require(qty > 0, 'qty_positive', 'Container quantity must be positive');
    if (from.type != 'void' && !allowNegative) {
      final have = qty0(typeId, from);
      if (have < qty) {
        final what = from.type == 'customer' ? 'Customer only has $have containers' : 'Only $have ${from.state} containers available';
        throw ValidationError('insufficient_containers', what);
      }
    }
    db.insert('container_movements', {
      'id': Ids.newId(), 'txn_id': txnId, 'txn_type': txnType, 'date': date ?? ctx.today(),
      'container_type_id': typeId, 'from_holder_type': from.type, 'from_holder_id': from.id, 'from_state': from.state,
      'to_holder_type': to.type, 'to_holder_id': to.id, 'to_state': to.state, 'qty': qty, 'note': note,
      'created_by': by, 'created_at': ctx.now(),
    });
    if (from.type != 'void') _add(typeId, from, -qty);
    if (to.type != 'void') _add(typeId, to, qty);
  }

  int qty0(String typeId, Holder h) => qty(typeId, h);

  bool txnRecorded(String txnId) => db.one('SELECT 1 FROM container_movements WHERE txn_id = ?', [txnId]) != null;

  /// New containers bought or counted in (e.g. empty bottles at warehouse).
  String addStock(Actor actor, {required String typeId, required String locationId, required int qty,
      String state = 'empty', int amount = 0, String method = 'cash', String? note}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    return db.tx(() {
      final txn = Ids.newId();
      move(txnId: txn, txnType: 'container_in', typeId: typeId, from: Holder.newStock,
          to: Holder.location(locationId, state), qty: qty, note: note, by: actor.userId);
      if (amount > 0) {
        ledger.post(date: ctx.today(), sourceType: 'container_purchase', sourceId: txn, sourceKey: 'container_in:$txn',
            memo: 'Containers purchased', createdBy: actor.userId,
            lines: [JLine.dr(Acc.containersAsset, amount), JLine.cr(ledger.accountForMethod(method), amount)]);
      }
      ctx.audit(actor, 'container.add', entity: 'container_type', entityId: typeId, details: {'qty': qty});
      return txn;
    });
  }

  /// Opening containers already with a customer at setup time.
  void openingWithCustomer(Actor actor, {required String typeId, required String customerId, required int qty}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    db.tx(() => move(txnId: 'opening:$customerId:$typeId', txnType: 'opening', typeId: typeId,
        from: Holder.newStock, to: Holder.customer(customerId), qty: qty, by: actor.userId));
  }

  /// Delivery and empty collection in one transaction. Example: deliver 10
  /// full, collect 8 empty → customer's container balance rises by 2.
  void exchange({required String txnId, required String typeId, required String locationId,
      required String customerId, required int fullDelivered, required int emptyCollected, String? by,
      String? date, bool fullFromStock = true}) {
    if (fullDelivered > 0) {
      move(txnId: txnId, txnType: 'delivery', typeId: typeId,
          from: fullFromStock ? Holder.location(locationId, 'full') : Holder.newStock,
          to: Holder.customer(customerId), qty: fullDelivered, by: by, date: date);
    }
    if (emptyCollected > 0) {
      move(txnId: txnId, txnType: 'empty_collection', typeId: typeId, from: Holder.customer(customerId),
          to: Holder.location(locationId, 'empty'), qty: emptyCollected, by: by, date: date,
          allowNegative: ctx.settingBool('allow_extra_empties'));
    }
  }

  /// Standalone empty collection (no sale).
  String collectEmpties(Actor actor, {required String typeId, required String customerId, required String locationId,
      required int qty, String? txnId}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    final txn = txnId ?? Ids.newId();
    if (txnRecorded(txn)) return txn; // duplicate import / retry
    db.tx(() {
      exchange(txnId: txn, typeId: typeId, locationId: locationId, customerId: customerId, fullDelivered: 0,
          emptyCollected: qty, by: actor.userId);
      ctx.audit(actor, 'container.collect', entity: 'customer', entityId: customerId, details: {'qty': qty});
    });
    return txn;
  }

  /// Customer lost containers: moves them to "lost", charges the customer,
  /// and optionally settles the charge from their security deposit.
  String customerLost(Actor actor, {required String typeId, required String customerId, required int qty,
      int? chargePerUnit, bool adjustFromDeposit = false}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    final t = type(typeId);
    final charge = (chargePerUnit ?? t['lost_charge'] as int) * qty;
    return db.tx(() {
      final txn = Ids.newId();
      move(txnId: txn, txnType: 'lost', typeId: typeId, from: Holder.customer(customerId), to: Holder.lost, qty: qty,
          by: actor.userId);
      if (charge > 0) {
        ledger.post(date: ctx.today(), sourceType: 'container_charge', sourceId: txn, sourceKey: 'container_lost:$txn',
            memo: 'Lost ${t['name']} x$qty', createdBy: actor.userId, lines: [
          JLine.dr(Acc.receivable, charge, partyType: 'customer', partyId: customerId),
          JLine.cr(Acc.containerIncome, charge),
        ]);
        if (adjustFromDeposit) {
          final held = ledger.customerDeposit(customerId);
          final use = held < charge ? held : charge;
          if (use > 0) {
            ledger.post(date: ctx.today(), sourceType: 'deposit_adjust', sourceId: txn, sourceKey: 'deposit_adjust:$txn',
                memo: 'Deposit adjusted for lost containers', createdBy: actor.userId, lines: [
              JLine.dr(Acc.deposits, use, partyType: 'customer', partyId: customerId),
              JLine.cr(Acc.receivable, use, partyType: 'customer', partyId: customerId),
            ]);
            db.insert('customer_deposits', {
              'id': Ids.newId(), 'deposit_no': ctx.docNo('deposit', 'DEP-'), 'customer_id': customerId,
              'container_type_id': typeId, 'date': ctx.today(), 'kind': 'adjusted', 'qty': qty, 'amount': use,
              'note': 'Lost containers', 'created_by': actor.userId, 'created_at': ctx.now(),
            });
          }
        }
      }
      ctx.audit(actor, 'container.lost', entity: 'customer', entityId: customerId, details: {'qty': qty, 'charge': charge});
      return txn;
    });
  }

  /// Customer returned a broken container: it comes back as damaged, the
  /// customer is optionally charged.
  String customerDamaged(Actor actor, {required String typeId, required String customerId, required String locationId,
      required int qty, bool charge = true}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    final t = type(typeId);
    return db.tx(() {
      final txn = Ids.newId();
      move(txnId: txn, txnType: 'damaged_return', typeId: typeId, from: Holder.customer(customerId),
          to: Holder.location(locationId, 'damaged'), qty: qty, by: actor.userId);
      final amt = (t['damaged_charge'] as int) * qty;
      if (charge && amt > 0) {
        ledger.post(date: ctx.today(), sourceType: 'container_charge', sourceId: txn, sourceKey: 'container_damaged:$txn',
            memo: 'Damaged ${t['name']} x$qty', createdBy: actor.userId, lines: [
          JLine.dr(Acc.receivable, amt, partyType: 'customer', partyId: customerId),
          JLine.cr(Acc.containerIncome, amt),
        ]);
      }
      return txn;
    });
  }

  /// Internal state changes at a location: damaged, repair, repaired (back
  /// to empty), write-off, send to / receive from supplier.
  String changeState(Actor actor, {required String typeId, required String locationId, required String action,
      required int qty, String? supplierId, String? note}) {
    actor.require(Perm.containersManage);
    ctx.guardWrite();
    return db.tx(() {
      final txn = Ids.newId();
      final (Holder from, Holder to) = switch (action) {
        'damage_empty' => (Holder.location(locationId, 'empty'), Holder.location(locationId, 'damaged')),
        'send_repair' => (Holder.location(locationId, 'damaged'), Holder.location(locationId, 'repair')),
        'repaired' => (Holder.location(locationId, 'repair'), Holder.location(locationId, 'empty')),
        'write_off' => (Holder.location(locationId, 'damaged'), Holder.writtenOff),
        'to_supplier' => (Holder.location(locationId, 'empty'), Holder.supplier(supplierId!)),
        'from_supplier' => (Holder.supplier(supplierId!), Holder.location(locationId, 'empty')),
        _ => throw ValidationError('bad_action', 'Invalid container action'),
      };
      move(txnId: txn, txnType: action, typeId: typeId, from: from, to: to, qty: qty, note: note, by: actor.userId);
      ctx.audit(actor, 'container.$action', entity: 'container_type', entityId: typeId, details: {'qty': qty});
      return txn;
    });
  }

  /// Security deposit received (liability, never revenue).
  String receiveDeposit(Actor actor, {required String customerId, required int amount, String? typeId, int qty = 0,
      String method = 'cash', String? vehicleId, String? id, String? date}) {
    actor.require(Perm.depositsManage);
    ctx.guardWrite();
    require(amount > 0, 'amount_positive', 'Deposit amount must be more than zero');
    final did = id ?? Ids.newId();
    return db.tx(() {
      final acct = ledger.accountForMethod(method, vehicleId: vehicleId);
      final d = date ?? ctx.today();
      final jid = ledger.post(date: d, sourceType: 'deposit', sourceId: did, sourceKey: 'deposit:$did',
          memo: 'Security deposit', createdBy: actor.userId, lines: [
        JLine.dr(acct, amount, vehicleId: vehicleId),
        JLine.cr(Acc.deposits, amount, partyType: 'customer', partyId: customerId),
      ]);
      db.insert('customer_deposits', {
        'id': did, 'deposit_no': ctx.docNo('deposit', 'DEP-'), 'customer_id': customerId, 'container_type_id': typeId,
        'date': d, 'kind': 'received', 'qty': qty, 'amount': amount, 'method': method, 'account_id': acct,
        'vehicle_id': vehicleId, 'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'deposit.receive', entity: 'customer', entityId: customerId, details: {'amount': amount});
      return did;
    });
  }

  String refundDeposit(Actor actor, {required String customerId, required int amount, String method = 'cash',
      String? vehicleId, String? note}) {
    actor.require(Perm.depositsManage);
    actor.require(Perm.refunds);
    ctx.guardWrite();
    final held = ledger.customerDeposit(customerId);
    require(amount > 0 && amount <= held, 'deposit_exceeds', 'Refund is more than the deposit held (${Money.format(held)})');
    return db.tx(() {
      final did = Ids.newId();
      final acct = ledger.accountForMethod(method, vehicleId: vehicleId);
      final jid = ledger.post(date: ctx.today(), sourceType: 'deposit_refund', sourceId: did, sourceKey: 'deposit_refund:$did',
          memo: 'Deposit refund', createdBy: actor.userId, lines: [
        JLine.dr(Acc.deposits, amount, partyType: 'customer', partyId: customerId),
        JLine.cr(acct, amount, vehicleId: vehicleId),
      ]);
      db.insert('customer_deposits', {
        'id': did, 'deposit_no': ctx.docNo('deposit', 'DEP-'), 'customer_id': customerId, 'date': ctx.today(),
        'kind': 'refunded', 'amount': amount, 'method': method, 'account_id': acct, 'vehicle_id': vehicleId,
        'note': note, 'journal_id': jid, 'created_by': actor.userId, 'created_at': ctx.now(),
      });
      ctx.audit(actor, 'deposit.refund', entity: 'customer', entityId: customerId, details: {'amount': amount});
      return did;
    });
  }

  int customerBalance(String customerId, String typeId) => qty(typeId, Holder.customer(customerId));

  /// Totals per state across all holders.
  Map<String, int> summary(String typeId) {
    final out = <String, int>{
      'warehouse_full': 0, 'warehouse_empty': 0, 'vehicle_full': 0, 'vehicle_empty': 0, 'customers': 0,
      'suppliers': 0, 'damaged': 0, 'repair': 0, 'lost': 0, 'written_off': 0,
    };
    for (final r in db.query(
        'SELECT b.holder_type, b.state, l.type ltype, SUM(b.qty) q FROM container_balances b '
        "LEFT JOIN locations l ON b.holder_type = 'location' AND l.id = b.holder_id "
        'WHERE b.container_type_id = ? GROUP BY b.holder_type, b.state, l.type',
        [typeId])) {
      final q = r['q'] as int;
      final ht = r['holder_type'], st = r['state'], lt = r['ltype'];
      if (ht == 'customer') {
        out['customers'] = out['customers']! + q;
      } else if (ht == 'supplier') {
        out['suppliers'] = out['suppliers']! + q;
      } else if (st == 'damaged') {
        out['damaged'] = out['damaged']! + q;
      } else if (st == 'repair') {
        out['repair'] = out['repair']! + q;
      } else if (lt == 'vehicle') {
        out['vehicle_$st'] = (out['vehicle_$st'] ?? 0) + q;
      } else {
        out['warehouse_$st'] = (out['warehouse_$st'] ?? 0) + q;
      }
    }
    out['lost'] = db.intOf("SELECT COALESCE(SUM(qty),0) FROM container_movements WHERE container_type_id = ? AND to_state = 'lost'", [typeId]);
    out['written_off'] =
        db.intOf("SELECT COALESCE(SUM(qty),0) FROM container_movements WHERE container_type_id = ? AND to_state = 'written_off'", [typeId]);
    return out;
  }

  List<Row> customerBalances(String typeId) => db.query(
      "SELECT c.id, c.code, c.name, c.mobile, b.qty FROM container_balances b JOIN customers c ON c.id = b.holder_id "
      "WHERE b.holder_type = 'customer' AND b.container_type_id = ? AND b.qty <> 0 ORDER BY c.name",
      [typeId]);

  List<Row> history({String? typeId, String? customerId, int limit = 500}) => db.query(
      'SELECT * FROM container_movements WHERE 1=1 ${typeId == null ? '' : 'AND container_type_id = ? '}'
      "${customerId == null ? '' : "AND ((from_holder_type='customer' AND from_holder_id = ?) OR (to_holder_type='customer' AND to_holder_id = ?)) "}"
      'ORDER BY created_at DESC LIMIT ?',
      [?typeId, ?customerId, ?customerId, limit]);

  List<Row> depositBalances() => db.query(
      "SELECT c.id, c.code, c.name, -SUM(l.debit - l.credit) held FROM journal_lines l JOIN accounts a ON a.id = l.account_id "
      "JOIN customers c ON c.id = l.party_id WHERE a.code = ? AND l.party_type = 'customer' GROUP BY c.id HAVING held <> 0 ORDER BY c.name",
      [Acc.deposits]);
}
