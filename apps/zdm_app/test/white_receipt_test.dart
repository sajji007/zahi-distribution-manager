import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/ui/documents.dart';

/// The WhatsApp picture must be black on white: a see-through page looked
/// empty on WhatsApp's black screen.
void main() {
  testWidgets('a see-through page becomes a picture on solid white', (t) async {
    await t.runAsync(() async {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = Colors.black); // "text"; the rest is see-through
      final png = await whitePng(await rec.endRecording().toImage(20, 10));
      final img = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
      final px = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      List<int> at(int x, int y) => px.sublist((y * 20 + x) * 4, (y * 20 + x) * 4 + 4);
      expect((img.width, img.height), (20, 10));
      expect(at(1, 1), [0, 0, 0, 255]);
      expect(at(15, 5), [255, 255, 255, 255]);
      expect([for (var i = 3; i < px.length; i += 4) px[i]].every((a) => a == 255), isTrue);
    });
  });
}
