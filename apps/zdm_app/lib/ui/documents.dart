import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;
import 'package:zdm_print/zdm_print.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/zui.dart';
import 'widgets.dart';

final _fonts = <String, PrintFonts>{};

/// Bill font from Printer settings: Poppins (with a real bold, default)
/// or Noto Sans (thin). Urdu always prints in Noto Naskh.
Future<PrintFonts> loadFonts([AppState? app]) async {
  final choice = app?.billSetting('print_font') ?? 'poppins';
  return _fonts[choice] ??= choice == 'noto'
      ? PrintFonts.fromBytes(await rootBundle.load('assets/fonts/NotoSans.ttf'), await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf'))
      : PrintFonts.fromBytes(await rootBundle.load('assets/fonts/Poppins-Regular.ttf'), await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf'),
          latinBold: await rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
}

/// Bill design from Printer settings: A4 classic by default, roll paper
/// (80mm/58mm) "Bold total" by default.
PrintStyle printStyle(AppState app, Paper paper) {
  final key = paper == Paper.a4 ? 'print_style_a4' : 'print_style_roll';
  final def = paper == Paper.a4 ? PrintStyle.classic : PrintStyle.modern;
  return PrintStyle.values.firstWhere((s) => s.name == app.billSetting(key), orElse: () => def);
}

Paper paperFromSetting(String? s) => Paper.values.firstWhere((p) => p.name == s, orElse: () => Paper.a4);

/// Asks for paper size (A4, 80mm, 58mm), then prints or shares a PDF.
Future<void> showDocument(BuildContext context, PrintDoc Function(String lang) build, {required String fileName}) =>
    showDocuments(context, (l) => [build(l)], fileName: fileName);

/// Prints or shares several documents as one PDF (e.g. all bills of a route).
Future<void> showDocuments(BuildContext context, List<PrintDoc> Function(String lang) build, {required String fileName}) async {
  final app = AppScope.read(context);
  var paper = paperFromSetting(app.db.setting('default_paper'));
  var lang = app.lang;
  final action = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text(context.tr('print')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SegmentedButton<Paper>(
            segments: const [
              ButtonSegment(value: Paper.a4, label: Text('A4')),
              ButtonSegment(value: Paper.roll80, label: Text('80mm')),
              ButtonSegment(value: Paper.roll58, label: Text('58mm')),
            ],
            selected: {paper},
            onSelectionChanged: (s) => set(() => paper = s.first),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
            selected: {lang},
            onSelectionChanged: (s) => set(() => lang = s.first),
          ),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'share'), icon: const Icon(Icons.share), label: Text(context.tr('share'))),
          FilledButton.icon(onPressed: () => Navigator.pop(c, 'print'), icon: const Icon(Icons.print), label: Text(context.tr('print'))),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  app.db.setSetting('default_paper', paper.name);
  await guardedAsync(context, () async {
    // Printer settings "Bill copies": 2 = shop copy + office copy on paper.
    // Sharing (WhatsApp / PDF) always sends one copy.
    final copies = action == 'print' && app.db.setting('print_copies') == '2' ? 2 : 1;
    final docs = PrintDoc.withCopies(build(lang), copies);
    final fonts = await loadFonts(app);
    if (action == 'print' && paper != Paper.a4 && Platform.isWindows) {
      // Long slips are not cut at the paper length set in Windows.
      final def = await defaultPrinter(app);
      await RollPrint.run(docs, paper,
          (d, len) => PdfRenderer.renderMeasured(d, paper, fonts, scale: printScale(app), style: printStyle(app, paper), layout: printLayout(app), rollLength: len),
          (format, layout) async {
            if (def != null) {
              await Printing.directPrintPdf(printer: def, onLayout: layout, name: fileName, format: format);
            } else {
              await Printing.layoutPdf(onLayout: layout, name: fileName, format: format);
            }
          },
          oneByOne: def != null);
      return;
    }
    final bytes = await PdfRenderer.renderAll(docs, paper, fonts, scale: printScale(app), style: printStyle(app, paper), layout: printLayout(app));
    if (action == 'print') {
      // Printer settings: default printer prints at once, without asking.
      final def = await defaultPrinter(app);
      if (def != null) {
        await Printing.directPrintPdf(printer: def, onLayout: (_) async => bytes, name: fileName, format: PdfRenderer.format(paper));
        return;
      }
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: fileName, format: PdfRenderer.format(paper));
    } else {
      await Printing.sharePdf(bytes: bytes, filename: '$fileName.pdf');
    }
  });
}

/// Opens WhatsApp with the message filled in. The user checks it and taps
/// Send there; nothing is sent automatically.
Future<void> openWhatsApp(BuildContext context, String? phone, String text) async {
  await guardedAsync(context, () async {
    final uri = WhatsApp.link(phone ?? '', text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(context.tr('whatsapp')),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Open WhatsApp')),
        ],
      ),
    );
    if (ok == true && !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw ZdmException('whatsapp', 'WhatsApp could not be opened on this device');
    }
  });
}

/// Sends [text] as an SMS, for a customer without WhatsApp (his ask, after
/// 1.4.21). Phone: the message app opens with number and text filled in. A PC
/// has no SIM, so it shows a QR code that does the same on any phone.
Future<void> sendSms(BuildContext context, String? phone, String text) async {
  await guardedAsync(context, () async {
    if (isPhone) {
      if (!await launchUrl(WhatsApp.smsLink(phone ?? '', text), mode: LaunchMode.externalApplication)) {
        throw ZdmException('sms', 'The message app could not be opened on this phone');
      }
      return;
    }
    final qr = WhatsApp.smsQr(phone ?? '', text);
    await showDialog<void>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(context.tr('sms_text')),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Scan with your phone camera. The message opens on the phone, then press Send.'),
              const SizedBox(height: 10),
              Container(key: const Key('sms_qr'), color: Colors.white, padding: const EdgeInsets.all(8), child: QrImageView(data: qr, size: 220)),
              const SizedBox(height: 10),
              SelectableText(text),
            ]),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  });
}

/// The picture as PNG on white paper. The page itself is see-through, and
/// WhatsApp shows pictures on black, so black text could not be read.
Future<Uint8List> whitePng(ui.Image page) async {
  final rec = ui.PictureRecorder();
  final size = Size(page.width.toDouble(), page.height.toDouble());
  Canvas(rec)
    ..drawRect(Offset.zero & size, Paint()..color = Colors.white)
    ..drawImage(page, Offset.zero, Paint());
  final img = await rec.endRecording().toImage(page.width, page.height);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  page.dispose();
  img.dispose();
  return data!.buffer.asUint8List();
}

bool get isPhone => Platform.isAndroid || Platform.isIOS;

const _whatsApp = MethodChannel('zdm/whatsapp');

/// Sends a bill or receipt as a picture on WhatsApp, with no text (his ask).
/// Phone: WhatsApp opens at the customer with the picture ready; without
/// WhatsApp on the phone the share sheet opens instead. Windows: the picture
/// is copied and the customer's chat opens; Ctrl+V and Send there. When the
/// copy does not work its folder opens. Nothing is sent by itself.
Future<void> sendDocOnWhatsApp(BuildContext context, {required String? phone, required PrintDoc Function(String lang) build,
    required String fileName}) async {
  final app = AppScope.read(context);
  await guardedAsync(context, () async {
    final pdf = await PdfRenderer.render(build(app.lang), Paper.roll80, await loadFonts(app), scale: printScale(app), style: printStyle(app, Paper.roll80), layout: printLayout(app));
    final page = await Printing.raster(pdf, dpi: 200).first;
    final png = await whitePng(await page.toImage());
    final safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    if (isPhone) {
      // android BillProvider hands out only this folder.
      final dir = Directory('${(await getTemporaryDirectory()).path}/bills');
      await dir.create(recursive: true);
      final f = File('${dir.path}/$safe.png');
      await f.writeAsBytes(png, flush: true);
      var opened = false;
      try {
        opened = await _whatsApp.invokeMethod<bool>('send', {'path': f.path, 'phone': WhatsApp.normalize(phone)}) ?? false;
      } catch (_) {}
      if (!opened) await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'image/png')]));
      return;
    }
    final dir = Directory('${app.dataDir}${Platform.pathSeparator}Bills');
    await dir.create(recursive: true);
    final f = File('${dir.path}${Platform.pathSeparator}$safe.png');
    await f.writeAsBytes(png, flush: true);
    final copied = await copyPictureOnWindows(f.path);
    if (Platform.isWindows && !copied) await Process.start('explorer.exe', ['/select,', f.path]);
    await launchUrl(WhatsApp.link(phone ?? '', ''), mode: LaunchMode.externalApplication);
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => ZDialog(
          title: const Text('Bill picture ready'),
          content: Text(copied
              ? 'The bill picture is copied. In the WhatsApp chat press Ctrl+V, then Send.\n\nIt is also saved here:\n${f.path}'
              : 'The bill picture is saved and shown in its folder:\n${f.path}\n\n'
                  'In WhatsApp, drag the picture into the chat (or click the clip and pick it), then press Send.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    }
  });
}

/// The Windows command that puts the picture at [path] on the clipboard.
List<String> copyPictureCommand(String path) => [
      '-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'Bypass', '-Command',
      'Add-Type -AssemblyName System.Windows.Forms, System.Drawing; '
          "\$ErrorActionPreference = 'Stop'; "
          "\$i = [System.Drawing.Image]::FromFile('${path.replaceAll("'", "''")}'); "
          r'[System.Windows.Forms.Clipboard]::SetImage($i); $i.Dispose()',
    ];

Future<bool> copyPictureOnWindows(String path) async {
  if (!Platform.isWindows) return false;
  try {
    final r = await Process.run('powershell.exe', copyPictureCommand(path)).timeout(const Duration(seconds: 15));
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Saves a file the user asked for (CSV export, backup, sync package).
/// On Windows a Save dialog opens; on a phone the share sheet opens, so the
/// user can keep it in Files, Google Drive or send it to the office.
/// Returns where it went, or null if the user cancelled.
Future<String?> saveOrShareFile(BuildContext context, List<int> bytes, String fileName, {String? text}) async {
  return guardedAsync<String?>(context, () async {
    if (isPhone) {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$fileName');
      await f.writeAsBytes(bytes, flush: true);
      final r = await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: text, subject: fileName));
      return r.status == ShareResultStatus.dismissed ? null : 'shared';
    }
    final path = await FilePicker.platform.saveFile(fileName: fileName, bytes: Uint8List.fromList(bytes));
    if (path == null) return null;
    final f = File(path);
    if (!await f.exists() || await f.length() != bytes.length) await f.writeAsBytes(bytes, flush: true);
    return path;
  });
}

/// Lets the user choose a file to open (sync package, backup, license).
Future<({String name, Uint8List bytes, String? path})?> pickFile(BuildContext context, {List<String>? extensions}) async {
  return guardedAsync<({String name, Uint8List bytes, String? path})?>(context, () async {
    final r = await FilePicker.platform.pickFiles(
        type: extensions == null ? FileType.any : FileType.custom, allowedExtensions: extensions, withData: true);
    final f = r?.files.firstOrNull;
    if (f == null) return null;
    final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
    if (bytes == null) throw ZdmException('file', 'The file could not be read');
    return (name: f.name, bytes: bytes, path: f.path);
  });
}

/// Print text size from Settings > Printer (1.0 = normal).
double printScale(AppState app) {
  // Every print path reads the scale, so the 80mm printable width is set here too.
  PdfRenderer.roll80Width = double.tryParse(app.db.setting('local_roll80_width') ?? '') ?? 72;
  PdfRenderer.rollItems = app.billSetting('print_roll_items') == 'line' ? 'line' : 'table';
  return double.tryParse(app.billSetting('print_font_scale') ?? '') ?? 1.0;
}

/// Bill designer: order and text size of each part (Settings > Printer > Layout).
PrintLayout printLayout(AppState app) => PrintLayout.parse(app.billSetting('print_layout'));


/// The printer chosen in Printer settings on this computer, if it is still
/// connected; null means "ask every time" (the print window opens).
Future<Printer?> defaultPrinter(AppState app) async {
  final url = app.db.setting('local_printer_url') ?? '';
  if (url.isEmpty) return null;
  try {
    if (!(await Printing.info()).canListPrinters) return null;
    for (final p in await Printing.listPrinters()) {
      if (p.url == url) return p;
    }
  } catch (_) {}
  return null;
}

/// Lets the user pick this computer's default printer (or "ask every time").
Future<void> pickDefaultPrinter(BuildContext context) async {
  final app = AppScope.read(context);
  List<Printer> list = const [];
  await guardedAsync(context, () async {
    if (!(await Printing.info()).canListPrinters) {
      throw ZdmException('printers', 'This device cannot list printers. The print window will open each time.');
    }
    list = await Printing.listPrinters();
  });
  if (!context.mounted) return;
  final cur = app.db.setting('local_printer_url') ?? '';
  final pick = await showDialog<String>(
    context: context,
    builder: (c) => ZDialog(
      title: const Text('Default printer'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('printer_ask'),
            leading: Icon(cur.isEmpty ? Icons.radio_button_checked : Icons.radio_button_off),
            title: const Text('Ask every time (print window)'),
            onTap: () => Navigator.pop(c, ''),
          ),
          for (final p in list)
            ListTile(
              leading: Icon(cur == p.url ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(p.name),
              subtitle: p.isDefault ? const Text('Windows default') : null,
              onTap: () => Navigator.pop(c, p.url),
            ),
          if (list.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No printer found. Connect the printer and try again.')),
        ]),
      ),
    ),
  );
  if (pick == null) return;
  app.db.setSetting('local_printer_url', pick);
  app.db.setSetting('local_printer_name', pick.isEmpty ? '' : list.firstWhere((p) => p.url == pick).name);
}


/// Live picture of a bill with the current Printer settings (Settings >
/// Printer). Built again whenever a printer setting changes.
class BillPreview extends StatefulWidget {
  const BillPreview({super.key});
  @override
  State<BillPreview> createState() => _BillPreviewState();
}

class _BillPreviewState extends State<BillPreview> {
  Paper? paper;
  Future<Uint8List?>? _png;

  Future<Uint8List?> _render(AppState app, Paper p) async {
    try {
      if (!(await Printing.info()).canRaster) return null;
      final doc = app.core.printing.sampleBill(app.actor!, lang: app.lang == 'ur' ? 'ur' : 'en');
      final bytes = await PdfRenderer.render(doc, p, await loadFonts(app), scale: printScale(app), style: printStyle(app, p), layout: printLayout(app));
      await for (final page in Printing.raster(bytes, pages: [0], dpi: p == Paper.a4 ? 60 : 110)) {
        return await whitePng(await page.toImage());
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = paper ?? paperFromSetting(app.db.setting('default_paper'));
    _png ??= _render(app, p);
    return ZCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Bill preview', style: TextStyle(fontWeight: FontWeight.w700))),
          SegmentedButton<Paper>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: Paper.a4, label: Text('A4')),
              ButtonSegment(value: Paper.roll80, label: Text('80')),
              ButtonSegment(value: Paper.roll58, label: Text('58')),
            ],
            selected: {p},
            onSelectionChanged: (v) => setState(() {
              paper = v.first;
              _png = null;
            }),
          ),
        ]),
        const SizedBox(height: 8),
        FutureBuilder<Uint8List?>(
          future: _png,
          builder: (c, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
            }
            final img = snap.data;
            if (img == null) {
              return const Padding(padding: EdgeInsets.all(12), child: Text('Preview not available on this device. Use "Print a test bill".'));
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 520),
              child: SingleChildScrollView(child: Center(child: Image.memory(img, fit: BoxFit.contain))),
            );
          },
        ),
        Text('Changes as you change the settings.', style: TextStyle(color: Z.sub(context), fontSize: 12)),
      ]),
    );
  }
}


/// Route customer list (1.4.13): pick which shops (from - to) and how many on
/// each slip (all, 10, 20 or 30); each slip prints on its own so a roll
/// printer cuts after it.
Future<void> printRouteList(BuildContext context, String routeName, List<Map<String, Object?>> rows) async {
  final app = AppScope.read(context);
  final from = TextEditingController(text: '1');
  final to = TextEditingController(text: '${rows.length}');
  var per = int.tryParse(app.db.setting('local_route_slip') ?? '') ?? 0;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => ZDialog(
        title: Text('Print $routeName (${rows.length} shops)'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: TextField(key: const Key('route_from'), controller: from, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'From shop no.'))),
              const SizedBox(width: 12),
              Expanded(child: TextField(key: const Key('route_to'), controller: to, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'To shop no.'))),
            ]),
            const SizedBox(height: 14),
            const Text('Shops on each slip'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final n in const [0, 10, 20, 30])
                ChoiceChip(key: Key('route_slip_$n'), label: Text(n == 0 ? 'All on one' : '$n'), selected: per == n, onSelected: (_) => set(() => per = n)),
            ]),
            const SizedBox(height: 8),
            const Text('Each slip prints on its own, so the printer cuts after it.', style: TextStyle(fontSize: 12.5)),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(key: const Key('route_print_go'), onPressed: () => Navigator.pop(c, true), child: Text(context.tr('print'))),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  app.db.setSetting('local_route_slip', '$per');
  final a = int.tryParse(from.text.trim()) ?? 1, b = int.tryParse(to.text.trim()) ?? rows.length;
  await showDocuments(context, (l) => app.core.printing.routeCustomerSlips(app.actor!, routeName, rows, perSlip: per, from: a, to: b, lang: l),
      fileName: '$routeName customers');
}

/// What went on a bill: each item with quantity, rate and amount, then the
/// totals (his ask, after 1.4.18). [bill] is what printing.billFor gives, on
/// the PC from its books and on a phone from the last sync.
class BillItems extends StatelessWidget {
  final Map<String, Object?> bill;
  const BillItems(this.bill, {super.key});

  @override
  Widget build(BuildContext context) {
    final lang = AppScope.of(context).lang;
    String l(String k) => PrintLabels.of(k, lang);
    int n(String k) => bill[k] as int? ?? 0;
    final back = n('cr') + n('rf');
    Widget total(String label, int amount, {bool strong = false}) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w500))),
            Text(rs(amount), style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w600)),
          ]),
        );
    return Column(key: const Key('bill_items'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final i in (bill['l'] as List).cast<List>()) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i[0]}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${i[1]} × ${i[2]}', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
              ]),
            ),
            const SizedBox(width: 10),
            Text('${i[3]}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ),
        const Divider(height: 1),
      ],
      const SizedBox(height: 4),
      if (n('dis') != 0) total(l('discount'), n('dis')),
      if (n('x') != 0) total(l('tax'), n('x')),
      total(l('total'), n('t'), strong: true),
      if (back > 0) total(l('returned'), -back),
      if (back > 0) total(l('after_return'), n('t') - back, strong: true),
      total(l('paid'), n('p')),
    ]);
  }
}
