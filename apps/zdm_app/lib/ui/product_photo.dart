import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../state.dart';
import 'documents.dart';
import 'widgets.dart';

/// Product pictures, read once per screen and kept in memory so a grid of
/// hundreds of products scrolls smoothly.
class ProductPhotos {
  final ZdmCore core;
  late Set<String> _has = core.attachments.productsWithPhoto();
  final _cache = <String, Uint8List?>{};
  ProductPhotos(this.core);

  Uint8List? of(String productId) {
    if (!_has.contains(productId)) return null;
    return _cache.putIfAbsent(productId, () => core.attachments.productPhoto(productId));
  }

  void reload() {
    _has = core.attachments.productsWithPhoto();
    _cache.clear();
  }
}

/// Lets the user choose a product picture: camera or gallery on the phone,
/// a picture file on Windows. The picture is made small (under 400 KB)
/// before it is saved.
Future<(String, Uint8List)?> pickProductPhoto(BuildContext context) async {
  Uint8List? raw;
  if (Platform.isAndroid || Platform.isIOS) {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_rounded), title: const Text('Camera'), onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Gallery'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (source == null) return null;
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 640, maxHeight: 640, imageQuality: 75);
      if (x == null) return null;
      raw = await x.readAsBytes();
    } catch (e) {
      if (context.mounted) toast(context, 'Could not open the picture: $e', error: true);
      return null;
    }
  } else {
    if (!context.mounted) return null;
    final f = await pickFile(context, extensions: ['png', 'jpg', 'jpeg']);
    raw = f?.bytes;
  }
  if (raw == null) return null;
  final out = await shrinkPicture(raw);
  if (out == null) {
    if (context.mounted) toast(context, 'This picture could not be read. Please choose a PNG or JPEG.', error: true);
    return null;
  }
  return out;
}

bool _isJpeg(Uint8List b) => b.length > 2 && b[0] == 0xFF && b[1] == 0xD8;
bool _isPng(Uint8List b) => b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

/// Returns the picture as it is when it is already small, otherwise a
/// smaller PNG copy. Null when it is not a picture.
Future<(String, Uint8List)?> shrinkPicture(Uint8List raw) async {
  if (!_isJpeg(raw) && !_isPng(raw)) return null;
  if (raw.length <= AttachmentService.productPhotoMax) return (_isJpeg(raw) ? 'image/jpeg' : 'image/png', raw);
  for (final side in [480, 360, 256, 192]) {
    try {
      final codec = await ui.instantiateImageCodec(raw, targetWidth: side);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      // Keep the picture square-ish: scale the long side to [side].
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (data == null) continue;
      final bytes = data.buffer.asUint8List();
      if (bytes.length <= AttachmentService.productPhotoMax) return ('image/png', bytes);
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// The picture area at the top of the product form.
class ProductPhotoPicker extends StatelessWidget {
  final Widget thumb;
  final bool hasPhoto;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  const ProductPhotoPicker({super.key, required this.thumb, required this.hasPhoto, required this.onPick, required this.onRemove});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Row(children: [
      thumb,
      const SizedBox(width: 14),
      Expanded(
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            key: const Key('p_photo'),
            onPressed: app.license.readOnly ? null : onPick,
            icon: const Icon(Icons.add_a_photo_rounded),
            label: Text(hasPhoto ? 'Change picture' : 'Add picture'),
          ),
          if (hasPhoto) TextButton.icon(onPressed: onRemove, icon: const Icon(Icons.delete_outline_rounded), label: const Text('Remove')),
        ]),
      ),
    ]);
  }
}
