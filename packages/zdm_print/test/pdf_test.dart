import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';
import 'package:zdm_print/zdm_print.dart';

void main() {
  final fonts = PrintFonts.fromBytes(
    ByteData.sublistView(File('assets/fonts/NotoSans.ttf').readAsBytesSync()),
    ByteData.sublistView(File('assets/fonts/NotoNaskhArabic.ttf').readAsBytesSync()),
  );
  PrintDoc doc(String lang) => PrintDoc(
        lang: lang,
        businessName: 'Ali Water',
        businessLines: ['Ph: 03001234567'],
        title: PrintLabels.of('invoice', lang),
        meta: [PrintKV(PrintLabels.of('no', lang), 'INV-000001'), PrintKV(PrintLabels.of('customer', lang), 'علی اسٹور')],
        columns: [for (final k in ['item', 'qty', 'rate', 'amount']) PrintLabels.of(k, lang)],
        lines: [for (var i = 0; i < 60; i++) PrintLine(lang == 'ur' ? 'پانی ۱۹ لیٹر' : 'Water 19L', '10 Bottle', '150', '1,500')],
        totals: [PrintKV(PrintLabels.of('total', lang), 'Rs 90,000', strong: true)],
        footer: [PrintLabels.of('thanks', lang)],
      );

  for (final lang in ['en', 'ur']) {
    for (final paper in Paper.values) {
      test('renders $lang on ${paper.name}', () async {
        final bytes = await PdfRenderer.render(doc(lang), paper, fonts);
        expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
        expect(bytes.length, greaterThan(2000));
        final out = Directory('build/test-pdf')..createSync(recursive: true);
        File('${out.path}/invoice-$lang-${paper.name}.pdf').writeAsBytesSync(bytes);
      });
    }
  }
}
