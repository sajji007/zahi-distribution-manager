/// PDF rendering of ZDM print documents (A4, 80mm and 58mm roll paper).
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zdm_core/zdm_core.dart';

enum Paper { a4, roll80, roll58 }

/// Fonts must be passed in (the app loads them from its assets): Noto Sans
/// for English and Noto Naskh Arabic for Urdu.
class PrintFonts {
  final pw.Font latin;
  final pw.Font urdu;
  PrintFonts(this.latin, this.urdu);
  factory PrintFonts.fromBytes(ByteData latin, ByteData urdu) => PrintFonts(pw.Font.ttf(latin), pw.Font.ttf(urdu));
}

final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

/// Numbers and English read left to right; any Urdu text right to left.
pw.TextDirection _dirOf(String s) => _arabic.hasMatch(s) ? pw.TextDirection.rtl : pw.TextDirection.ltr;

class PdfRenderer {
  static PdfPageFormat format(Paper p) => switch (p) {
        Paper.a4 => PdfPageFormat.a4.copyWith(
            marginLeft: 15 * PdfPageFormat.mm, marginRight: 15 * PdfPageFormat.mm,
            marginTop: 12 * PdfPageFormat.mm, marginBottom: 12 * PdfPageFormat.mm),
        Paper.roll80 => const PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm),
        Paper.roll58 => const PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 2.5 * PdfPageFormat.mm),
      };

  static Future<Uint8List> render(PrintDoc d, Paper paper, PrintFonts fonts, {double scale = 1.0}) =>
      renderAll([d], paper, fonts, scale: scale);

  /// Several documents (e.g. every bill of a route) in one PDF, each on its own page.
  /// [scale] makes all print text smaller or larger (printer settings).
  static Future<Uint8List> renderAll(List<PrintDoc> docs, Paper paper, PrintFonts fonts, {double scale = 1.0}) async {
    final doc = pw.Document(title: docs.isEmpty ? 'ZDM' : docs.first.title,
        author: docs.isEmpty ? '' : docs.first.businessName, creator: 'Zahi Distribution Manager');
    for (final d in docs) {
      _addPage(doc, d, paper, fonts, scale);
    }
    return doc.save();
  }

  static void _addPage(pw.Document doc, PrintDoc d, Paper paper, PrintFonts fonts, double scale) {
    final small = paper != Paper.a4;
    final base = (paper == Paper.roll58 ? 7.0 : (paper == Paper.roll80 ? 8.5 : 10.0)) * scale.clamp(0.7, 1.6);
    // Urdu documents use the Arabic-script font first so words are joined
    // and shaped right to left; English text falls back to Noto Sans.
    final main = d.rtl ? fonts.urdu : fonts.latin;
    final fallback = d.rtl ? fonts.latin : fonts.urdu;
    final theme = pw.ThemeData.withFont(base: main, bold: main, fontFallback: [fallback])
        .copyWith(defaultTextStyle: pw.TextStyle(font: main, fontSize: base, fontFallback: [fallback]));
    final dir = d.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final strong = pw.TextStyle(fontSize: base + 1, fontWeight: pw.FontWeight.bold);
    final blue = PdfColor.fromHex('#1E5AA8');

    pw.Widget kv(PrintKV k) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(k.label, style: k.strong ? strong : null)),
            pw.Text(k.value, style: k.strong ? strong : null, textDirection: _dirOf(k.value)),
          ]),
        );

    pw.Widget table() {
      if (d.lines.isEmpty) return pw.SizedBox();
      final cell = pw.TextStyle(fontSize: base);
      pw.Widget c(String s, {bool num = false, bool head = false}) => pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 2),
            child: pw.Text(s,
                style: head ? cell.copyWith(fontWeight: pw.FontWeight.bold, color: small ? null : PdfColors.white) : cell,
                textAlign: num ? (d.rtl ? pw.TextAlign.left : pw.TextAlign.right) : null,
                textDirection: num ? _dirOf(s) : null),
          );
      // Tables do not mirror by themselves, so Urdu rows are laid out from
      // the right: item first on the right, amount on the left.
      List<pw.Widget> order(List<pw.Widget> w) => d.rtl ? w.reversed.toList() : w;
      final widths = [pw.FlexColumnWidth(small ? 2.2 : 4), const pw.FlexColumnWidth(1.4),
        const pw.FlexColumnWidth(1.2), const pw.FlexColumnWidth(1.5)];
      final ws = d.rtl ? widths.reversed.toList() : widths;
      return pw.Table(
        columnWidths: {for (var i = 0; i < ws.length; i++) i: ws[i]},
        border: small ? null : pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        children: [
          pw.TableRow(
              decoration: small ? const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.5))) : pw.BoxDecoration(color: blue),
              children: order([for (var i = 0; i < d.columns.length; i++) c(d.columns[i], head: true, num: i > 0)])),
          for (final l in d.lines)
            pw.TableRow(children: order([c(l.name), c(l.qty, num: true), c(l.rate, num: true), c(l.amount, num: true)])),
        ],
      );
    }

    final body = <pw.Widget>[
      if (d.logo != null) pw.Center(child: pw.Image(pw.MemoryImage(d.logo!), height: small ? 36 : 56, fit: pw.BoxFit.contain)),
      pw.Center(child: pw.Text(d.businessName, style: pw.TextStyle(fontSize: base + (small ? 3 : 7), fontWeight: pw.FontWeight.bold, color: small ? null : blue))),
      for (final l in d.businessLines) pw.Center(child: pw.Text(l)),
      pw.SizedBox(height: 4),
      pw.Center(child: pw.Text(d.title, style: strong)),
      pw.Divider(thickness: 0.5),
      ...d.meta.map(kv),
      pw.SizedBox(height: 4),
      table(),
      pw.SizedBox(height: 4),
      if (!small)
        pw.Row(children: [pw.Spacer(), pw.SizedBox(width: 220, child: pw.Column(children: d.totals.map(kv).toList()))])
      else
        ...d.totals.map(kv),
      pw.Divider(thickness: 0.5),
      for (final f in d.footer) pw.Center(child: pw.Text(f, style: pw.TextStyle(fontSize: base - 1))),
    ];

    if (paper == Paper.a4) {
      doc.addPage(pw.MultiPage(theme: theme, pageFormat: format(paper), textDirection: dir, build: (_) => body));
    } else {
      doc.addPage(pw.Page(theme: theme, pageFormat: format(paper), textDirection: dir,
          build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: body)));
    }
  }
}
