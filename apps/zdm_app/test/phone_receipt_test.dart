import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/i18n.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_app/ui/documents.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;
import 'package:zdm_print/zdm_print.dart';

/// A bill made on a phone carries the shop's own name on top (never the
/// software's) and the Zahi Tech line at the end, and goes as a receipt.
void main() {
  testWidgets('phone bill and receipt: own business on top, Zahi Tech at the end, receipt first on WhatsApp', (t) async {
    final saved = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = saved);
    late AppState phone;
    late String shop;
    await t.runAsync(() async {
      final pc = await AppState.memory();
      pc.core.setup.run(SetupInput(businessName: 'Madina Traders', ownerName: 'S', phone: '03001234567', address: 'Main Bazar',
          businessType: 'general', adminUsername: 'owner', adminPassword: 'secret123', warehouseName: 'Main'));
      final o = pc.login('owner', 'secret123');
      pc.db.setSetting('print_header', 'Wholesale dealer');
      pc.db.setSetting('print_roll_items', 'line');
      shop = pc.core.customers.create(o, CustomerInput(name: 'Ali Store', mobile: '03007654321'), openingBalance: 500000);
      final server = SyncServer(pc.office);
      final port = await server.start(port: 0);
      phone = await AppState.memory();
      final qr = await pc.office.startPairing(o, deviceName: 'P', userId: o.userId, host: '127.0.0.1', port: port);
      await phone.device.finishPairing(qr, await SyncClient('127.0.0.1', port)
          .post('/zdm/pair', await phone.device.pairingRequest(jsonDecode(jsonEncode(qr)) as Map<String, Object?>)));
      await server.stop();
      pc.dispose();
    });
    phone.login('owner', 'secret123');

    final bill = phone.core.printing.phoneInvoice(no: 'D1-0001', customer: 'Ali Store',
        lines: const [PrintLine('Sugar 50kg', '10 Bag', '7,000', '70,000'), PrintLine('Ghee 5kg', '4 Carton', '9,500', '38,000')],
        subtotal: 10800000, total: 10800000, paid: 5000000, balance: 6300000);
    final rec = phone.core.printing.phoneReceipt(customer: 'Ali Store', amount: 200000, method: 'cash', balance: 300000);
    for (final d in [bill, rec]) {
      expect(d.businessName, 'Madina Traders');
      expect(d.businessLines, ['Main Bazar', 'Ph: 03001234567', 'Wholesale dealer']);
      expect(d.footer.last, contains('03018820444'));
      expect(d.footer.join(), isNot(contains('Provisional')));
    }
    expect([for (final k in bill.totals) k.value].first, Money.format(10800000));
    printScale(phone);
    expect(PdfRenderer.rollItems, 'line'); // the office's bill design
    PdfRenderer.rollItems = 'table';
    if (Platform.environment['OUT'] case final out?) {
      await t.runAsync(() async {
        for (final (n, d) in [('bill', bill), ('receipt', rec)]) {
          File('$out/$n.pdf').writeAsBytesSync(await PdfRenderer.render(d, Paper.roll80, await loadFonts(phone), style: printStyle(phone, Paper.roll80)));
        }
      });
    }

    // After a recovery on the phone: receipt first, text only as a choice.
    t.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late BuildContext ctx;
    await t.pumpWidget(AppScope(state: phone, child: MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })))));
    receivePayment(ctx, shop);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, '1000');
    await t.tap(find.byKey(const Key('r_save')));
    await t.pumpAndSettle();
    expect(find.text(S.text('en', 'wa_receipt')), findsOneWidget);
    await t.tap(find.byKey(const Key('wa_text')));
    await t.pumpAndSettle();
    expect(find.textContaining('Madina Traders'), findsOneWidget);
    Navigator.of(ctx).pop();
    await t.pump(const Duration(seconds: 6)); // the "saved" bar goes away
    await t.pumpAndSettle();

    // A shop without WhatsApp: SMS (on a PC a QR code for the phone).
    receivePayment(ctx, shop);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, '500');
    await t.tap(find.byKey(const Key('r_save')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sms_text')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sms_qr')), findsOneWidget);
    expect(find.textContaining('Madina Traders\nReceived: Rs 500'), findsOneWidget);
    expect(find.textContaining('Balance: Rs 3,500'), findsOneWidget);
    expect(t.takeException(), isNull);
    phone.dispose();
  });
}
