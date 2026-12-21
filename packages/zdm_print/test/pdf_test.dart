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
  PrintDoc doc(String lang, {Uint8List? logo}) => PrintDoc(
        logo: logo,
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

  test('company logo prints at the top', () async {
    final logo = File('../../apps/zdm_app/android/app/src/main/res/mipmap-mdpi/ic_launcher.png').readAsBytesSync();
    final without = await PdfRenderer.render(doc('en'), Paper.a4, fonts);
    final withLogo = await PdfRenderer.render(doc('en', logo: logo), Paper.a4, fonts);
    expect(String.fromCharCodes(withLogo.sublist(0, 5)), '%PDF-');
    expect(withLogo.length, greaterThan(without.length));
    final out = Directory('build/test-pdf')..createSync(recursive: true);
    File('${out.path}/invoice-logo.pdf').writeAsBytesSync(withLogo);
  });

  test('bill designer: parts move and change size; every design and paper still renders', () async {
    var l = PrintLayout.parse(null).moved('footer', -1).sized('name', 3).sized('items', -9);
    expect(l.order.indexOf('footer'), PrintLayout.parts.length - 2);
    expect(l.size['name'], 3);
    expect(l.size['items'], PrintLayout.minSize);
    l = PrintLayout.parse(l.toJson());
    expect(l.size['name'], 3);
    expect(l.isStandard, isFalse);
    expect(PrintLayout.parse('{"order":["footer","bogus"]}').order.first, 'footer');
    expect(PrintLayout.parse('not json').isStandard, isTrue);
    final top = PrintLayout.standard.moved('totals', -1).moved('totals', -1).moved('totals', -1);
    for (final style in PrintStyle.values) {
      for (final paper in Paper.values) {
        final bytes = await PdfRenderer.render(doc('en'), paper, fonts, style: style, layout: top.sized('footer', 4));
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      }
    }
  });
}
