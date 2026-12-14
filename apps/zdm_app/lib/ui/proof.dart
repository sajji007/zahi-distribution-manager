import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../state.dart';
import '../ui/zui.dart';
import 'widgets.dart';

/// Optional proof kept with a sale or delivery: customer signature, a photo
/// of the delivered goods, and where it happened (only if the user allows).
class Proof extends ChangeNotifier {
  Uint8List? signature;
  Uint8List? photo;
  double? lat, lng;

  bool get isEmpty => signature == null && photo == null && lat == null;
  List<AttachmentInput> get attachments => [
        if (signature != null) AttachmentInput('signature', 'image/png', signature!),
        if (photo != null) AttachmentInput('photo', 'image/jpeg', photo!),
      ];

  void clear() {
    signature = null;
    photo = null;
    lat = null;
    lng = null;
    notifyListeners();
  }

  void set({Uint8List? signature, Uint8List? photo, double? lat, double? lng}) {
    if (signature != null) this.signature = signature;
    if (photo != null) this.photo = photo;
    if (lat != null && lng != null) {
      this.lat = lat;
      this.lng = lng;
    }
    notifyListeners();
  }

  /// Saves pictures and location with an office-side invoice.
  void saveTo(ZdmCore core, Actor actor, String entity, String id) {
    core.attachments.addAll(actor, entity, id, attachments);
    core.attachments.setLocation(entity, id, lat, lng);
  }
}

/// Buttons for signature, photo and location, shown under a sale.
class ProofSection extends StatelessWidget {
  final Proof proof;
  final bool allowLocation;
  const ProofSection({super.key, required this.proof, this.allowLocation = true});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: proof,
        builder: (context, _) => Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton.icon(
            key: const Key('proof_signature'),
            onPressed: () async {
              final png = await showDialog<Uint8List>(context: context, builder: (_) => const SignatureDialog());
              if (png != null) proof.set(signature: png);
            },
            icon: Icon(proof.signature == null ? Icons.draw : Icons.check_circle, color: proof.signature == null ? null : Colors.green),
            label: Text(proof.signature == null ? 'Signature' : 'Signed'),
          ),
          OutlinedButton.icon(
            key: const Key('proof_photo'),
            onPressed: () async {
              final bytes = await takePhoto(context);
              if (bytes != null) proof.set(photo: bytes);
            },
            icon: Icon(proof.photo == null ? Icons.photo_camera : Icons.check_circle, color: proof.photo == null ? null : Colors.green),
            label: Text(proof.photo == null ? 'Photo' : 'Photo added'),
          ),
          if (allowLocation && locationSupported)
            OutlinedButton.icon(
              key: const Key('proof_location'),
              onPressed: () async {
                final p = await currentLocation(context);
                if (p != null) proof.set(lat: p.$1, lng: p.$2);
              },
              icon: Icon(proof.lat == null ? Icons.my_location : Icons.check_circle, color: proof.lat == null ? null : Colors.green),
              label: Text(proof.lat == null ? 'Add location' : 'Location added'),
            ),
          if (!proof.isEmpty) TextButton(onPressed: proof.clear, child: const Text('Clear')),
        ]),
      );
}

bool get locationSupported => Platform.isAndroid;

/// Camera on the phone, a picture file on Windows. Kept small so phone sync
/// stays quick.
Future<Uint8List?> takePhoto(BuildContext context) async {
  try {
    final x = await ImagePicker().pickImage(
        source: Platform.isAndroid ? ImageSource.camera : ImageSource.gallery, maxWidth: 1280, maxHeight: 1280, imageQuality: 70);
    if (x == null) return null;
    final bytes = await x.readAsBytes();
    if (bytes.length > AttachmentService.maxBytes) {
      if (context.mounted) toast(context, 'Picture is too large (over 2 MB)', error: true);
      return null;
    }
    final isJpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    if (!isJpeg) {
      if (context.mounted) toast(context, 'Please choose a JPEG photo', error: true);
      return null;
    }
    return bytes;
  } catch (e) {
    if (context.mounted) toast(context, 'Could not open the camera: $e', error: true);
    return null;
  }
}

/// Asks Android for location permission (only now, never in the background)
/// and reads one GPS point.
Future<(double, double)?> currentLocation(BuildContext context) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (context.mounted) toast(context, 'Turn on Location in the phone settings', error: true);
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      if (context.mounted) toast(context, 'Location permission was not given', error: true);
      return null;
    }
    final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
    return (p.latitude, p.longitude);
  } catch (e) {
    if (context.mounted) toast(context, 'Could not read location: $e', error: true);
    return null;
  }
}

/// Finger or mouse signature box. Returns a PNG.
class SignatureDialog extends StatefulWidget {
  const SignatureDialog({super.key});
  @override
  State<SignatureDialog> createState() => _SignatureDialogState();
}

class _SignatureDialogState extends State<SignatureDialog> {
  final strokes = <List<Offset>>[];
  static const size = Size(420, 200);

  @override
  Widget build(BuildContext context) => ZDialog(
        title: const Text('Customer signature'),
        content: Container(
          width: size.width,
          height: size.height,
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.grey)),
          child: GestureDetector(
            key: const Key('signature_pad'),
            onPanStart: (d) => setState(() => strokes.add([d.localPosition])),
            onPanUpdate: (d) => setState(() => strokes.last.add(d.localPosition)),
            child: CustomPaint(painter: _SigPainter(strokes), size: size),
          ),
        ),
        actions: [
          TextButton(onPressed: () => setState(strokes.clear), child: const Text('Clear')),
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            key: const Key('signature_done'),
            onPressed: strokes.isEmpty
                ? null
                : () async {
                    final png = await signaturePng(strokes, size);
                    if (context.mounted) Navigator.pop(context, png);
                  },
            child: const Text('Done'),
          ),
        ],
      );
}

Future<Uint8List> signaturePng(List<List<Offset>> strokes, Size size) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Offset.zero & size);
  canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
  _SigPainter(strokes).paint(canvas, size);
  final img = await rec.endRecording().toImage(size.width.toInt(), size.height.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class _SigPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _SigPainter(this.strokes);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) canvas.drawCircle(s.first, 1.5, p..style = PaintingStyle.fill);
      p.style = PaintingStyle.stroke;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_SigPainter old) => true;
}

/// Latest invoices of a customer that have a signature or photo, with the
/// pictures one tap away (office side).
class ProofList extends StatelessWidget {
  final String customerId;
  const ProofList({super.key, required this.customerId});

  @override
  Widget build(BuildContext context) {
    final core = AppScope.of(context).core;
    final rows = core.db.query(
        "SELECT i.id, i.invoice_no, i.date, GROUP_CONCAT(a.kind, ', ') AS kinds FROM invoices i "
        "JOIN attachments a ON a.entity = 'invoice' AND a.entity_id = i.id WHERE i.customer_id = ? "
        'GROUP BY i.id ORDER BY i.date DESC, i.invoice_no DESC LIMIT 20', [customerId]);
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Text('Delivery proof', style: Theme.of(context).textTheme.titleMedium),
      for (final r in rows)
        ListTile(
          key: Key('proof_${r['invoice_no']}'),
          dense: true,
          leading: const Icon(Icons.verified),
          title: Text('${r['invoice_no']} • ${r['date']}'),
          subtitle: Text('${r['kinds']}'),
          onTap: () => showDialog<void>(
            context: context,
            builder: (d) => ZDialog(
              title: Text('${r['invoice_no']}'),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final a in core.attachments.list('invoice', r['id'] as String)) ...[
                    Text(a['kind'] == 'signature' ? 'Signature' : 'Photo'),
                    Image.memory(core.attachments.data(a['id'] as String)!, width: 420, fit: BoxFit.contain),
                    const SizedBox(height: 8),
                  ],
                ]),
              ),
              actions: [OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Close'))],
            ),
          ),
        ),
    ]);
  }
}
