import 'dart:convert';
import 'dart:typed_data';

import '../context.dart';
import '../db/database.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// A picture taken with a sale, delivery or payment: the customer's
/// signature or a photo of the delivered goods.
class AttachmentInput {
  final String kind; // signature | photo
  final String mime; // image/png | image/jpeg
  final Uint8List data;
  const AttachmentInput(this.kind, this.mime, this.data);

  Map<String, Object?> toJson() => {'kind': kind, 'mime': mime, 'data': base64Encode(data)};
  factory AttachmentInput.fromJson(Map<String, Object?> j) =>
      AttachmentInput(j['kind'] as String, j['mime'] as String, base64Decode(j['data'] as String));
}

/// Proof of delivery and location kept inside the company database, so it
/// is in every backup and travels with phone sync.
class AttachmentService {
  final Ctx ctx;
  AttachmentService(this.ctx);
  ZdmDatabase get db => ctx.db;

  static const kinds = {'signature', 'photo'};
  static const mimes = {'image/png', 'image/jpeg'};
  static const maxBytes = 2 * 1024 * 1024;
  static const entities = {'invoice', 'receipt'};

  /// Adds one picture. The id is fixed per record and kind, so syncing the
  /// same event twice never stores it twice.
  String add(Actor actor, String entity, String entityId, AttachmentInput a) {
    require(actor.can(Perm.salesCreate) || actor.can(Perm.recoveryCreate), 'permission', 'Not allowed');
    ctx.guardWrite();
    require(entities.contains(entity), 'bad_entity', 'Pictures can be kept with invoices and receipts only');
    require(kinds.contains(a.kind), 'bad_kind', 'Unknown picture type');
    require(mimes.contains(a.mime), 'bad_mime', 'Only PNG or JPEG pictures');
    require(a.data.isNotEmpty && a.data.length <= maxBytes, 'too_big', 'Picture must be smaller than 2 MB');
    final table = entity == 'invoice' ? 'invoices' : 'receipts';
    require(db.one('SELECT 1 FROM $table WHERE id = ?', [entityId]) != null, 'not_found', 'Record not found');
    final id = '$entity:$entityId:${a.kind}';
    db.exec('INSERT OR IGNORE INTO attachments(id, entity, entity_id, kind, mime, data, created_at, created_by) '
        'VALUES (?,?,?,?,?,?,?,?)', [id, entity, entityId, a.kind, a.mime, a.data, ctx.now(), actor.userId]);
    ctx.audit(actor, 'attachment.add', entity: entity, entityId: entityId, details: {'kind': a.kind, 'bytes': a.data.length});
    return id;
  }

  void addAll(Actor actor, String entity, String entityId, List<AttachmentInput> list) {
    for (final a in list) {
      add(actor, entity, entityId, a);
    }
  }

  List<Row> list(String entity, String entityId) => db.query(
      'SELECT id, kind, mime, length(data) AS size, created_at FROM attachments WHERE entity = ? AND entity_id = ? ORDER BY kind',
      [entity, entityId]);

  Uint8List? data(String id) => db.one('SELECT data FROM attachments WHERE id = ?', [id])?['data'] as Uint8List?;

  /// Where the sale or payment was made (from the phone's GPS, only when the
  /// user allowed location). Set once; a later value does not overwrite it.
  void setLocation(String entity, String entityId, double? lat, double? lng) {
    if (lat == null || lng == null) return;
    require(entities.contains(entity), 'bad_entity', 'Location can be kept with invoices and receipts only');
    require(lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180, 'bad_location', 'Invalid location');
    final table = entity == 'invoice' ? 'invoices' : 'receipts';
    db.exec('UPDATE $table SET lat = ?, lng = ? WHERE id = ? AND lat IS NULL', [lat, lng, entityId]);
    // The first sale or payment with a location also marks the shop on the map.
    db.exec('UPDATE customers SET lat = ?, lng = ?, rev = rev + 1 WHERE lat IS NULL AND id = (SELECT customer_id FROM $table WHERE id = ?)',
        [lat, lng, entityId]);
  }
}
