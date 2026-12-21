import 'dart:io';
import 'dart:typed_data';

import 'package:zdm_core/zdm_core.dart';
import 'package:zdm_print/zdm_print.dart';

Future<void> main(List<String> args) async {
  ByteData f(String p) => ByteData.sublistView(File(p).readAsBytesSync());
  const app = '../../apps/zdm_app/assets/fonts';
  final fonts = args.length > 2 && args[2] == 'poppins'
      ? PrintFonts.fromBytes(f('$app/Poppins-Regular.ttf'), f('assets/fonts/NotoNaskhArabic.ttf'), latinBold: f('$app/Poppins-Bold.ttf'))
      : PrintFonts.fromBytes(f('assets/fonts/NotoSans.ttf'), f('assets/fonts/NotoNaskhArabic.ttf'));
  final items = [
    ('Pepsi 1.5L', '4 Crate', '1,440', '5,760'),
    ('7Up 500ml', '2 Crate', '1,150', '2,300'),
    ('Mirinda 1L', '3 Crate', '1,320', '3,960'),
    ('Aquafina 1.5L', '5 Crate', '780', '3,900'),
    ('Sting 500ml', '1 Crate', '1,620', '1,620'),
  ];
  final logo = args.length > 1 ? File(args[1]).readAsBytesSync() : null;
  final d = PrintDoc(
    logo: logo,
    qr: args.length > 3 ? File(args[3]).readAsBytesSync() : null,
    qrLabel: 'JazzCash / Easypaisa: scan to pay',
    lang: 'en',
    businessName: 'Al Noor Traders',
    businessLines: const ['Main Bazar, Khairpur Tamewali', 'Ph: 0300-1234567'],
    title: 'Invoice',
    meta: const [PrintKV('No', 'INV-000245'), PrintKV('Date', '21-12-2026'), PrintKV('Customer', 'Bilal General Store'), PrintKV('Salesman', 'Asif')],
    columns: const ['Item', 'Qty', 'Rate', 'Amount'],
    lines: [for (final i in items) PrintLine(i.$1, i.$2, i.$3, i.$4)],
    totals: const [PrintKV('Subtotal', 'Rs 17,540'), PrintKV('Total', 'Rs 17,540', strong: true), PrintKV('Previous balance', 'Rs 6,200'), PrintKV('Total due', 'Rs 23,740', strong: true)],
    footer: const ['Thank you!', 'Software by Zahi Tech: 03018820444'],
  );
  final out = Directory(args.isEmpty ? 'build/styles' : args.first)..createSync(recursive: true);
  for (final paper in Paper.values) {
    for (final st in PrintStyle.values) {
      File('${out.path}/${paper.name}-${st.name}.pdf').writeAsBytesSync(await PdfRenderer.render(d, paper, fonts, style: st));
    }
  }
}
