/// PDF rendering of ZDM print documents (A4, 80mm and 58mm roll paper).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zdm_core/zdm_core.dart';

enum Paper { a4, roll80, roll58 }

/// Bill designs (Printer settings). classic is the look up to 1.4.8.
/// modern: coloured header band and a highlighted total due (A4), bold
/// boxed total due on roll paper. simple: black and white, thin lines,
/// smallest paper use on roll paper.
enum PrintStyle { classic, modern, simple }

/// Bill designer (1.4.12, Printer settings > Layout): the order of the
/// bill's parts and a bigger or smaller text size for each part.
class PrintLayout {
  static const parts = ['logo', 'name', 'address', 'title', 'details', 'items', 'totals', 'footer'];
  static const labels = {
    'logo': 'Logo', 'name': 'Business name', 'address': 'Address, phone and header line', 'title': 'Bill title',
    'details': 'Bill no., date and customer', 'items': 'Items', 'totals': 'Totals and payment QR', 'footer': 'Footer and thank-you line',
  };
  static const minSize = -3, maxSize = 8;
  final List<String> order;
  final Map<String, int> size;
  const PrintLayout({this.order = parts, this.size = const {}});
  static const standard = PrintLayout();

  double delta(String part) => (size[part] ?? 0).toDouble();
  bool get isStandard => size.values.every((v) => v == 0) && order.join(',') == parts.join(',');

  /// Reads the saved layout; unknown parts are dropped and missing ones added at the end.
  factory PrintLayout.parse(String? json) {
    if (json == null || json.isEmpty) return standard;
    try {
      final m = jsonDecode(json) as Map<String, dynamic>;
      final o = <String>[for (final k in (m['order'] as List? ?? const [])) if (parts.contains(k)) k as String];
      for (final k in parts) {
        if (!o.contains(k)) o.add(k);
      }
      final sz = <String, int>{
        for (final e in (m['size'] as Map? ?? const {}).entries)
          if (parts.contains(e.key)) e.key as String: (e.value as num).toInt().clamp(minSize, maxSize),
      };
      return PrintLayout(order: o.toSet().toList(), size: sz);
    } catch (_) {
      return standard;
    }
  }

  String toJson() => jsonEncode({'order': order, 'size': size});

  /// Moves a part one place up (-1) or down (+1).
  PrintLayout moved(String part, int dir) {
    final o = [...order];
    final i = o.indexOf(part), j = i + dir;
    if (i < 0 || j < 0 || j >= o.length) return this;
    o[i] = o[j];
    o[j] = part;
    return PrintLayout(order: o, size: size);
  }

  /// Text of a part one step bigger (+1) or smaller (-1).
  PrintLayout sized(String part, int step) =>
      PrintLayout(order: order, size: {...size, part: ((size[part] ?? 0) + step).clamp(minSize, maxSize)});
}

/// Fonts must be passed in (the app loads them from its assets): Noto Sans
/// for English and Noto Naskh Arabic for Urdu.
class PrintFonts {
  final pw.Font latin;
  final pw.Font urdu;
  /// Bold English font (totals, names); the regular one when not given.
  final pw.Font? latinBold;
  PrintFonts(this.latin, this.urdu, {this.latinBold});
  factory PrintFonts.fromBytes(ByteData latin, ByteData urdu, {ByteData? latinBold}) =>
      PrintFonts(pw.Font.ttf(latin), pw.Font.ttf(urdu), latinBold: latinBold == null ? null : pw.Font.ttf(latinBold));
}

final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

/// Numbers and English read left to right; any Urdu text right to left.
pw.TextDirection _dirOf(String s) => _arabic.hasMatch(s) ? pw.TextDirection.rtl : pw.TextDirection.ltr;

class PdfRenderer {
  /// Printable width of the 80mm roll printer in mm (Printer settings; 72 by default).
  static double roll80Width = 72;

  /// How items print on roll paper (1.4.14, Printer settings): 'line' = name,
  /// then "35 Bag x 3,950" and the amount in full black; 'table' = columns
  /// Item | Qty | Rate | Amount.
  static String rollItems = 'table'; // his pick (B), 22 Dec 2026
  static PdfPageFormat format(Paper p) => switch (p) {
        Paper.a4 => PdfPageFormat.a4.copyWith(
            marginLeft: 15 * PdfPageFormat.mm, marginRight: 15 * PdfPageFormat.mm,
            marginTop: 12 * PdfPageFormat.mm, marginBottom: 12 * PdfPageFormat.mm),
        // Most 80mm printers print only 72mm wide (1.4.12): the bill is laid
        // out on the printable width so the right side is not cut.
        Paper.roll80 => PdfPageFormat(roll80Width * PdfPageFormat.mm, double.infinity, marginAll: (roll80Width >= 78 ? 4 : 2) * PdfPageFormat.mm),
        Paper.roll58 => const PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 2.5 * PdfPageFormat.mm),
      };

  static Future<Uint8List> render(PrintDoc d, Paper paper, PrintFonts fonts,
          {double scale = 1.0, PrintStyle style = PrintStyle.classic, PrintLayout layout = PrintLayout.standard}) =>
      renderAll([d], paper, fonts, scale: scale, style: style, layout: layout);

  /// Several documents (e.g. every bill of a route) in one PDF, each on its own page.
  /// [scale] makes all print text smaller or larger (printer settings).
  static Future<Uint8List> renderAll(List<PrintDoc> docs, Paper paper, PrintFonts fonts,
      {double scale = 1.0, PrintStyle style = PrintStyle.classic, PrintLayout layout = PrintLayout.standard}) async {
    final doc = pw.Document(title: docs.isEmpty ? 'ZDM' : docs.first.title,
        author: docs.isEmpty ? '' : docs.first.businessName, creator: 'Zahi Distribution Manager');
    for (final d in docs) {
      if (style == PrintStyle.classic) {
        _addPage(doc, d, paper, fonts, scale, layout);
      } else {
        _addStyled(doc, d, paper, fonts, scale, style, layout);
      }
    }
    return doc.save();
  }

  static void _addPage(pw.Document doc, PrintDoc d, Paper paper, PrintFonts fonts, double scale, PrintLayout lay) {
    final small = paper != Paper.a4;
    final base0 = (paper == Paper.roll58 ? 7.0 : (paper == Paper.roll80 ? 8.5 : 10.0)) * scale.clamp(0.7, 1.6);
    var base = base0;
    // Urdu documents use the Arabic-script font first so words are joined
    // and shaped right to left; English text falls back to Noto Sans.
    final main = d.rtl ? fonts.urdu : fonts.latin;
    final fallback = d.rtl ? fonts.latin : fonts.urdu;
    final theme = pw.ThemeData.withFont(base: main, bold: d.rtl ? main : (fonts.latinBold ?? main), fontFallback: [fallback])
        .copyWith(defaultTextStyle: pw.TextStyle(font: main, fontBold: d.rtl ? main : (fonts.latinBold ?? main), fontSize: base0, fontFallback: [fallback]));
    final dir = d.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    pw.TextStyle strong() => pw.TextStyle(fontSize: base + 1, fontWeight: pw.FontWeight.bold);
    final blue = PdfColor.fromHex('#1E5AA8');
    final parts = <String, List<pw.Widget>>{};
    // Each part gets its own text size (bill designer); [wrap] false keeps a
    // long items table able to run onto the next A4 page.
    void part(String k, void Function(List<pw.Widget> out) build, {bool wrap = true}) {
      base = base0 + lay.delta(k);
      final out = <pw.Widget>[];
      build(out);
      final size = base;
      parts[k] = wrap ? [for (final w in out) pw.DefaultTextStyle.merge(style: pw.TextStyle(fontSize: size), child: w)] : out;
      base = base0;
    }

    pw.Widget kv(PrintKV k) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(k.label, style: k.strong ? strong() : null)),
            pw.Text(k.value, style: k.strong ? strong() : null, textDirection: _dirOf(k.value)),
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

    part('logo', (o) {
      if (d.logo != null) o.add(pw.Center(child: pw.Image(pw.MemoryImage(d.logo!), height: (small ? 36 : 56) + lay.delta('logo') * 4, fit: pw.BoxFit.contain)));
    });
    part('name', (o) => o.add(pw.Center(child: pw.Text(d.businessName, textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontSize: base + (small ? 3 : 7), fontWeight: pw.FontWeight.bold, color: small ? null : blue)))));
    part('address', (o) {
      for (final l in d.businessLines) {
        o.add(pw.Center(child: pw.Text(l, textAlign: pw.TextAlign.center)));
      }
    });
    part('title', (o) {
      o.add(pw.SizedBox(height: 4));
      o.add(pw.Center(child: pw.Text(d.title, style: strong())));
      o.add(pw.Divider(thickness: 0.5));
    });
    part('details', (o) {
      o.addAll(d.meta.map(kv));
      o.add(pw.SizedBox(height: 4));
    });
    part('items', (o) {
      o.add(table());
      o.add(pw.SizedBox(height: 4));
    }, wrap: small);
    part('totals', (o) {
      final qr = _qr(d, small ? (paper == Paper.roll58 ? 56 : 70) : 80, base, labelWidth: small ? (paper == Paper.roll58 ? 64 : 80) : null);
      if (!small) {
        o.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (qr != null) qr,
          pw.Spacer(),
          pw.SizedBox(width: 220 + lay.delta('totals') * 8, child: pw.Column(children: d.totals.map(kv).toList())),
        ]));
      } else if (qr != null && d.totals.length > 1) {
        o.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          qr,
          pw.SizedBox(width: 6),
          pw.Expanded(child: pw.Column(children: d.totals.sublist(0, d.totals.length - 1).map(kv).toList())),
        ]));
        o.add(kv(d.totals.last));
      } else {
        o.addAll(d.totals.map(kv));
      }
    });
    part('footer', (o) {
      o.add(pw.Divider(thickness: 0.5));
      for (final f in d.footer) {
        o.add(pw.Center(child: pw.Text(f, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: base - 1))));
      }
    });
    final body = [for (final k in lay.order) ...?parts[k]];

    if (paper == Paper.a4) {
      doc.addPage(pw.MultiPage(theme: theme, pageFormat: format(paper), textDirection: dir, build: (_) => body));
    } else {
      doc.addPage(pw.Page(theme: theme, pageFormat: format(paper), textDirection: dir,
          build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: body)));
    }
  }

  static void _addStyled(pw.Document doc, PrintDoc d, Paper paper, PrintFonts fonts, double scale, PrintStyle style, PrintLayout lay) {
    final small = paper != Paper.a4;
    final modern = style == PrintStyle.modern;
    final base0 = (paper == Paper.roll58 ? 7.0 : (paper == Paper.roll80 ? 8.5 : 10.0)) * scale.clamp(0.7, 1.6) * (style == PrintStyle.simple && small ? 0.92 : 1);
    var base = base0;
    final main = d.rtl ? fonts.urdu : fonts.latin;
    final fallback = d.rtl ? fonts.latin : fonts.urdu;
    final theme = pw.ThemeData.withFont(base: main, bold: d.rtl ? main : (fonts.latinBold ?? main), fontFallback: [fallback])
        .copyWith(defaultTextStyle: pw.TextStyle(font: main, fontBold: d.rtl ? main : (fonts.latinBold ?? main), fontSize: base0, fontFallback: [fallback]));
    final dir = d.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    pw.TextStyle bold() => pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: base);
    final accent = PdfColor.fromHex('#4F46E5');
    final soft = PdfColor.fromHex('#EEF0FF');
    final grey = PdfColors.grey600;
    final parts = <String, List<pw.Widget>>{};
    void part(String k, void Function(List<pw.Widget> out) build, {bool wrap = true}) {
      base = base0 + lay.delta(k);
      final out = <pw.Widget>[];
      build(out);
      final size = base;
      parts[k] = wrap ? [for (final w in out) pw.DefaultTextStyle.merge(style: pw.TextStyle(fontSize: size), child: w)] : out;
      base = base0;
    }

    pw.Widget dashed() => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Container(height: 0, decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.6, style: pw.BorderStyle.dashed)))));
    pw.Widget kv(PrintKV k, {pw.TextStyle? style}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(k.label, style: style ?? (k.strong ? bold() : null))),
            pw.Text(k.value, style: style ?? (k.strong ? bold() : null), textDirection: _dirOf(k.value)),
          ]),
        );
    final last = d.totals.isEmpty ? null : d.totals.last;
    final rest = d.totals.isEmpty ? <PrintKV>[] : d.totals.sublist(0, d.totals.length - 1);
    double sz(String k) => base0 + lay.delta(k);

    if (!small) {
      // ---------- A4 ----------
      // The top band holds logo, name, address, title and bill details side by
      // side, so it moves as one block (at the place of "Business name").
      part('name', (o) {
        final metaCol = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(d.title.toUpperCase(), style: pw.TextStyle(fontSize: sz('title') + 8, fontWeight: pw.FontWeight.bold, color: modern ? PdfColors.white : null)),
          for (final m in d.meta) pw.Text('${m.label}: ${m.value}', style: pw.TextStyle(fontSize: sz('details'), color: modern ? PdfColors.white : grey)),
        ]);
        final bizCol = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (d.logo != null)
            pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: pw.Image(pw.MemoryImage(d.logo!), height: 44 + lay.delta('logo') * 4, fit: pw.BoxFit.contain)),
          pw.Text(d.businessName, style: pw.TextStyle(fontSize: sz('name') + 7, fontWeight: pw.FontWeight.bold, color: modern ? PdfColors.white : null)),
          for (final l in d.businessLines) pw.Text(l, style: pw.TextStyle(fontSize: sz('address'), color: modern ? PdfColors.white : grey)),
        ]);
        o.add(pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: modern
              ? pw.BoxDecoration(color: accent, borderRadius: pw.BorderRadius.circular(6))
              : const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 1.2))),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [pw.Expanded(child: bizCol), metaCol]),
        ));
        o.add(pw.SizedBox(height: 14));
      });
      part('items', (o) {
        if (d.lines.isEmpty) return;
        List<pw.Widget> order(List<pw.Widget> w) => d.rtl ? w.reversed.toList() : w;
        pw.Widget c(String t, {bool num = false, bool head = false}) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
              child: pw.Text(t,
                  style: head ? pw.TextStyle(fontSize: base, fontWeight: pw.FontWeight.bold, color: modern ? accent : null) : pw.TextStyle(fontSize: base),
                  textAlign: num ? (d.rtl ? pw.TextAlign.left : pw.TextAlign.right) : null,
                  textDirection: num ? _dirOf(t) : null),
            );
        final widths = [const pw.FlexColumnWidth(4), const pw.FlexColumnWidth(1.4), const pw.FlexColumnWidth(1.2), const pw.FlexColumnWidth(1.5)];
        final ws = d.rtl ? widths.reversed.toList() : widths;
        o.add(pw.Table(
          columnWidths: {for (var i = 0; i < ws.length; i++) i: ws[i]},
          children: [
            pw.TableRow(
                decoration: modern
                    ? pw.BoxDecoration(color: soft)
                    : const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.8), top: pw.BorderSide(width: 0.8))),
                children: order([for (var i = 0; i < d.columns.length; i++) c(d.columns[i], head: true, num: i > 0)])),
            for (var i = 0; i < d.lines.length; i++)
              pw.TableRow(
                  decoration: modern
                      ? (i.isOdd ? const pw.BoxDecoration(color: PdfColors.grey100) : null)
                      : const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.3, color: PdfColors.grey400))),
                  children: order([c(d.lines[i].name), c(d.lines[i].qty, num: true), c(d.lines[i].rate, num: true), c(d.lines[i].amount, num: true)])),
          ],
        ));
        o.add(pw.SizedBox(height: 12));
      }, wrap: false);
      part('totals', (o) {
        final qrA4 = _qr(d, 80, base);
        o.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (qrA4 != null) qrA4,
          pw.Spacer(),
          pw.SizedBox(
            width: 230 + lay.delta('totals') * 8,
            child: pw.Column(children: [
              ...rest.map((k) => kv(k)),
              if (last != null)
                pw.Container(
                  margin: const pw.EdgeInsets.only(top: 4),
                  padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: modern
                      ? pw.BoxDecoration(color: accent, borderRadius: pw.BorderRadius.circular(4))
                      : const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 1.2), bottom: pw.BorderSide(width: 1.2))),
                  child: kv(last, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: base + 3, color: modern ? PdfColors.white : null)),
                ),
            ]),
          ),
        ]));
      });
      part('footer', (o) {
        o.add(pw.SizedBox(height: 24));
        o.add(pw.Divider(thickness: 0.4, color: PdfColors.grey400));
        for (final f in d.footer) {
          o.add(pw.Center(child: pw.Text(f, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: base - 1, color: grey))));
        }
      });
      final body = [for (final k in lay.order) ...?parts[k]];
      doc.addPage(pw.MultiPage(theme: theme, pageFormat: format(paper), textDirection: dir, build: (_) => body));
      return;
    }

    // ---------- Roll paper ----------
    part('logo', (o) {
      if (d.logo != null && style != PrintStyle.simple) {
        o.add(pw.Center(child: pw.Image(pw.MemoryImage(d.logo!), height: (modern ? 34 : 28) + lay.delta('logo') * 3)));
      }
    });
    part('name', (o) => o.add(pw.Center(child: pw.Text(d.businessName, textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: base + (modern ? 4 : 2))))));
    part('address', (o) {
      for (final l in d.businessLines) {
        o.add(pw.Center(child: pw.Text(l, textAlign: pw.TextAlign.center)));
      }
    });
    part('title', (o) {
      if (modern) {
        o.add(pw.SizedBox(height: 3));
        o.add(pw.Container(
            color: PdfColors.black,
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Center(child: pw.Text(d.title.toUpperCase(), style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: base)))));
      } else {
        o.add(dashed());
      }
    });
    part('details', (o) {
      if (style == PrintStyle.simple) {
        o.add(pw.Text(d.meta.map((m) => '${m.label}: ${m.value}').join('  ')));
      } else {
        o.addAll(d.meta.map((m) => kv(m)));
      }
      o.add(dashed());
    });
    part('items', (o) {
      if (rollItems == 'table' && style != PrintStyle.simple && d.lines.isNotEmpty) {
        // Thermal printers make grey dots, so every text here is full black.
        List<pw.Widget> order(List<pw.Widget> w) => d.rtl ? w.reversed.toList() : w;
        pw.Widget c(String t, {bool num = false, bool head = false}) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1.5, horizontal: 1),
              child: pw.Text(t,
                  style: pw.TextStyle(fontSize: base, fontWeight: head ? pw.FontWeight.bold : null, color: PdfColors.black),
                  textAlign: num ? (d.rtl ? pw.TextAlign.left : pw.TextAlign.right) : null,
                  textDirection: num ? _dirOf(t) : null),
            );
        final widths = [const pw.FlexColumnWidth(2.6), const pw.FlexColumnWidth(1.5), const pw.FlexColumnWidth(1.3), const pw.FlexColumnWidth(1.6)];
        final ws = d.rtl ? widths.reversed.toList() : widths;
        o.add(pw.Table(
          columnWidths: {for (var i = 0; i < ws.length; i++) i: ws[i]},
          children: [
            pw.TableRow(
                decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.8))),
                children: order([for (var i = 0; i < d.columns.length; i++) c(d.columns[i], head: true, num: i > 0)])),
            for (final l in d.lines)
              pw.TableRow(
                  decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 0.3))),
                  children: order([c(l.name), c(l.qty, num: true), c(l.rate, num: true), c(l.amount, num: true)])),
          ],
        ));
        o.add(dashed());
        return;
      }
      for (final l in d.lines) {
        if (style == PrintStyle.simple) {
          o.add(pw.Row(children: [
            pw.Expanded(child: pw.Text('${l.name} x${l.qty.split(' ').first}', maxLines: 1)),
            pw.Text(l.amount, textDirection: _dirOf(l.amount)),
          ]));
        } else {
          o.add(pw.Text(l.name, style: bold()));
          // Full black (grey turns into faint dots on thermal paper).
          o.add(pw.Row(children: [
            pw.Expanded(child: pw.Text('${l.qty} x ${l.rate}', style: pw.TextStyle(fontSize: base + 0.5, color: PdfColors.black))),
            pw.Text(l.amount, style: pw.TextStyle(fontSize: base + 0.5, fontWeight: pw.FontWeight.bold), textDirection: _dirOf(l.amount)),
          ]));
          o.add(pw.SizedBox(height: 2));
        }
      }
      o.add(dashed());
    });
    part('totals', (o) {
      // QR beside Subtotal / Total / Previous balance (saves paper), total due below.
      final qrRoll = _qr(d, paper == Paper.roll58 ? 56 : 70, base, labelWidth: paper == Paper.roll58 ? 64 : 80);
      if (qrRoll != null) {
        o.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          qrRoll,
          pw.SizedBox(width: 6),
          pw.Expanded(child: pw.Column(children: rest.map((k) => kv(k)).toList())),
        ]));
      } else {
        o.addAll(rest.map((k) => kv(k)));
      }
      if (last != null) {
        o.add(modern
            ? pw.Container(
                margin: const pw.EdgeInsets.only(top: 3),
                padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.2)),
                child: kv(last, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: base + 3)))
            : kv(last, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: base + 1)));
      }
      o.add(dashed());
    });
    part('footer', (o) {
      for (final f in d.footer) {
        o.add(pw.Center(child: pw.Text(f, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: base - 1))));
      }
    });
    final body = [for (final k in lay.order) ...?parts[k]];
    doc.addPage(pw.Page(theme: theme, pageFormat: format(paper), textDirection: dir,
        build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: body)));
  }

  /// The payment QR picture with its line under it, or null.
  static pw.Widget? _qr(PrintDoc d, double size, double base, {double? labelWidth}) {
    if (d.qr == null) return null;
    return pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
      pw.Image(pw.MemoryImage(d.qr!), width: size, height: size, fit: pw.BoxFit.contain),
      if ((d.qrLabel ?? '').isNotEmpty)
        pw.SizedBox(
            width: labelWidth ?? size + 80,
            child: pw.Text(d.qrLabel!, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: base - 1.5),
                textDirection: _dirOf(d.qrLabel!))),
    ]);
  }
}
