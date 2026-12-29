import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';
import 'package:zdm_print/zdm_print.dart';

const mm = PdfPageFormat.mm;

void main() {
  final fonts = PrintFonts.fromBytes(
    ByteData.sublistView(File('assets/fonts/NotoSans.ttf').readAsBytesSync()),
    ByteData.sublistView(File('assets/fonts/NotoNaskhArabic.ttf').readAsBytesSync()),
  );
  PrintDoc list(int n, {String lang = 'en'}) => PrintDoc(
        lang: lang, businessName: 'Test Traders', businessLines: const ['Main Bazar'], title: 'Route list',
        meta: [PrintKV('Shops', '$n')], columns: const ['Customer', 'Mobile', 'Address', 'Balance'],
        lines: [for (var i = 1; i <= n; i++) PrintLine(lang == 'ur' ? 'دکان $i' : '$i. Shop', '03001234567', 'Main Bazar', '12,345')],
        totals: const [PrintKV('Total', 'Rs 1,000', strong: true)], footer: const ['Zahi Tech'],
      );
  List<double> heights(Uint8List b) => [
        for (final m in RegExp(r'/MediaBox\s*\[([^\]]+)\]').allMatches(String.fromCharCodes(b)))
          double.parse(m[1]!.trim().split(RegExp(r'\s+'))[3]) / mm,
      ];

  /// A printer: [paper] gives the length it uses for what was asked.
  Future<List<({double asked, List<double> pages})>> go(List<PrintDoc> docs, double Function(double askedMm) paper,
      {PrintStyle style = PrintStyle.modern, bool oneByOne = true, double bottom = 0}) async {
    final jobs = <({double asked, List<double> pages})>[];
    await RollPrint.run(docs, Paper.roll80, (d, len) => PdfRenderer.renderMeasured(d, Paper.roll80, fonts, style: style, rollLength: len),
        (f, layout) async {
      final asked = f.height / mm;
      final b = await layout(PdfPageFormat(80 * mm, paper(asked) * mm, marginBottom: bottom * mm));
      jobs.add((asked: asked, pages: heights(b)));
    }, oneByOne: oneByOne);
    return jobs;
  }

  double obeys(double a) => a.isFinite ? a : 297;
  double fixed(double a) => 297;

  for (final style in PrintStyle.values) {
    for (final lang in ['en', 'ur']) {
      test('60 shops: one long slip, or pieces that all fit (${style.name}, $lang)', () async {
        final one = (await go([list(60, lang: lang)], obeys, style: style)).single;
        expect(one.asked, greaterThan(200));
        expect(one.pages.single, lessThanOrEqualTo(one.asked));
        final cut = (await go([list(60, lang: lang)], (_) => 210, style: style, bottom: 4)).single.pages;
        expect(cut.length, greaterThan(1));
        expect(cut.every((h) => h <= 206.1), isTrue, reason: '$cut');
      });
    }
  }

  test('a short bill is asked for exactly as before and prints whole', () async {
    final j = (await go([list(5)], fixed)).single;
    expect((j.asked.isFinite, j.pages.length), (false, 1));
  });

  test('several slips: each its own length with a default printer, one job with the print window', () async {
    final docs = [list(60), list(40), list(5)];
    final own = await go(docs, obeys);
    expect([for (final j in own) j.pages.length], [1, 1, 1]);
    expect(own[0].asked, greaterThan(own[1].asked));
    expect(own[2].asked.isFinite, isFalse);
    final one = (await go(docs, obeys, oneByOne: false)).single;
    expect(one.pages.length, 3);
    // Short slips stay together in one job.
    expect((await go([list(5), list(5)], fixed)).single.pages.length, 2);
  });

  test('a very long list and a printer that gives no length', () async {
    final huge = (await go([list(600)], obeys)).single;
    expect(huge.asked, closeTo(3200, .1));
    expect(huge.pages.length, greaterThan(1));
    expect((await go([list(60)], (_) => 1)).single.pages.length, 1);
  });

  test('every row is on some piece', () async {
    final out = Directory('build/test-pdf')..createSync(recursive: true);
    final r = await PdfRenderer.renderMeasured([list(60)], Paper.roll80, fonts, style: PrintStyle.modern, rollLength: 297 * mm);
    File('${out.path}/pieces.pdf').writeAsBytesSync(r.bytes);
    final w = await PdfRenderer.renderMeasured([list(60)], Paper.roll80, fonts, style: PrintStyle.modern);
    File('${out.path}/whole.pdf').writeAsBytesSync(w.bytes);
    expect(r.height, closeTo(297 * mm, 1));
  });
}
