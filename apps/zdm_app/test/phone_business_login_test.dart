import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/state.dart';

void main() {
  testWidgets('phone login offers the business and connecting another one', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('zdm_ph2');
    final app = (await t.runAsync(() => AppState.open(dir.path)))!;
    app.db
      ..setSetting('sync_key', 'x')
      ..setSetting('business_name', 'Shop One');
    app.businesses.add('Shop Two');
    await t.pumpWidget(ZdmApp(state: app));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('login_business')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('pair_another')));
    await t.tap(find.byKey(const Key('pair_another')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('open the other business first'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    app.dispose();
    app.db.close();
    dir.deleteSync(recursive: true);
  });
}
