import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/opening_stock.dart';
import 'package:zdm_app/screens/stock.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_app/ui/zui.dart';
import 'package:zdm_app/ui/widgets.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

void main() {
  for (final (size, tag) in [(const Size(1366, 768), 'pc'), (const Size(360, 740), 'phone')]) {
    testWidgets('old godown stock is typed on one page and the bank shows on the home page ($tag)', (tester) async {
      await tester.runAsync(() async {
        final l = FontLoader('Poppins');
        for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
          l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Poppins-$w.ttf').readAsBytesSync())));
        }
        await l.load();
        await (FontLoader('NotoSans')..addFont(rootBundle.load('assets/fonts/NotoSans.ttf'))).load();
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await newState(tester, setUp: true);
      s.login('owner', 'secret123');
      final c = s.core, o = s.actor!;
      final wh = c.stock.warehouses().first['id'] as String;
      final tea = c.products.create(o, ProductInput(name: 'Tea', sku: 'T', baseUnit: 'Piece', purchasePrice: 10000, retailPrice: 12000));
      final chips = c.products.create(o, ProductInput(name: 'Chips', sku: 'C', baseUnit: 'Piece', purchasePrice: 5000, retailPrice: 6000));
      c.products.setCarton(o, chips, pieces: 12, purchasePrice: 60000);
      c.ledger.manualJournal(o, date: c.ctx.today(), memo: 'Bank', lines: [JLine.dr(Acc.bank, 1500000), JLine.cr(Acc.capital, 1500000)]);
      final k = GlobalKey();
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      Future<void> shot(String n) async {
        final out = Platform.environment['OUT'];
        if (out == null) return;
        await tester.runAsync(() async {
          final img = await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          File('$out/$n-$tag.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
        });
      }

      await tester.pumpWidget(RepaintBoundary(key: k, child: ZdmApp(state: s)));
      await settle();
      expect(find.text('Cash in bank'), findsOneWidget);
      expect(find.text(rs(1500000)), findsOneWidget);
      await shot('home');
      tester.state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: s, child: const StockScreen())));
      await settle();
      await tester.tap(find.byKey(const Key('opening_stock')));
      await settle();
      expect(find.byType(OpeningStockScreen), findsOneWidget);
      await tester.enterText(find.byKey(Key('open_qty_$tea')), 'abc');
      await settle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('opening_save'))).onPressed, isNull);
      await tester.enterText(find.byKey(Key('open_qty_$tea')), '40');
      await tester.enterText(find.byKey(Key('open_ctn_$chips')), '2');
      await tester.enterText(find.byKey(Key('open_qty_$chips')), '6');
      await settle();
      await shot('opening');
      await tester.tap(find.byKey(const Key('opening_save')));
      await settle();
      expect(find.textContaining('Cash, supplier khata and profit stay the same'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(ZDialog), matching: find.byType(FilledButton)));
      await settle();
      expect((c.stock.onHand(tea, wh), c.stock.onHand(chips, wh)), (40, 30));
      expect(c.stock.inventoryValue(), 40 * 10000 + 150000);
      expect((c.ledger.balance(Acc.cash), c.ledger.balance(Acc.payable)), (0, 0));
      expect(tester.takeException(), isNull);
    });
  }
}
