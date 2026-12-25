import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_app/app.dart';
import 'package:zdm_app/screens/activity.dart';
import 'package:zdm_app/screens/customers.dart';
import 'package:zdm_app/screens/dashboard.dart';
import 'package:zdm_app/screens/expenses.dart';
import 'package:zdm_app/screens/insights.dart';
import 'package:zdm_app/screens/manage.dart';
import 'package:zdm_app/screens/orders.dart';
import 'package:zdm_app/screens/products.dart';
import 'package:zdm_app/screens/purchases.dart';
import 'package:zdm_app/screens/reports.dart';
import 'package:zdm_app/screens/returns.dart';
import 'package:zdm_app/screens/sale.dart';
import 'package:zdm_app/screens/settings.dart';
import 'package:zdm_app/screens/stock.dart';
import 'package:zdm_app/screens/supplier_dues.dart';
import 'package:zdm_app/screens/sync.dart';
import 'package:zdm_app/screens/water.dart';
import 'package:zdm_app/state.dart';
import 'package:zdm_app/ui/zui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import 'app_test.dart' show newState;

/// Nothing may be cut off at the side of a screen (his ask, 1.4.20): filters
/// and tabs fit the width. Wide tables keep their visible scroll bar.
void main() {
  final k = GlobalKey();
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> fonts(WidgetTester t) => t.runAsync(() async {
        final m = (jsonDecode(utf8.decode((await rootBundle.load('FontManifest.json')).buffer.asUint8List())) as List).cast<Map<String, Object?>>();
        for (final f in m) {
          final l = FontLoader(f['family'] as String);
          for (final a in (f['fonts'] as List)) {
            l.addFont(rootBundle.load((a as Map)['asset'] as String));
          }
          await l.load();
        }
      });

  Future<void> shot(WidgetTester t, String name) async {
    final out = Platform.environment['OUT'];
    if (out == null) return;
    await t.runAsync(() async {
      final img = await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
      File('$out/$name.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
    });
  }

  const cats = ['BISCUIT', 'CHOCOLATE', 'COOKING OIL', 'DRINKS', 'FOOD', 'JUICES', 'KETCHUP', 'MILK', 'NOODLES', 'PICKLE', 'RECIPES', 'SALT', 'SAUCE', 'SYNTHETIC', 'TEA', 'WASHING'];
  void fill(AppState s, [List<String> list = cats]) {
    final o = s.actor!;
    for (final (i, c) in list.indexed) {
      s.core.products.create(o, ProductInput(sku: '${100 + i}', name: '$c item', category: c, baseUnit: 'Piece', purchasePrice: 9000, retailPrice: 10000, wholesalePrice: 10000, distributorPrice: 10000));
    }
    s.core.customers.create(o, CustomerInput(name: 'Ali Store', mobile: '03001234567'), openingBalance: 5000);
  }

  Widget page(AppState s, Widget w) => RepaintBoundary(
      key: k, child: AppScope(state: s, child: MaterialApp(debugShowCheckedModeBanner: false, theme: zdmTheme(Brightness.light, urdu: false),
          builder: (c, w) {
            Z.compact = MediaQuery.sizeOf(c).width < 600;
            return w!;
          }, home: KeyedSubtree(key: UniqueKey(), child: w))));

  /// What can still be pushed sideways without a scroll bar.
  List<String> cut(WidgetTester t) {
    final bad = <String>[];
    for (final e in find.byType(Scrollable).evaluate()) {
      final st = (e as StatefulElement).state as ScrollableState;
      if (axisDirectionToAxis(st.axisDirection) != Axis.horizontal || !st.position.hasContentDimensions || st.position.maxScrollExtent <= 1) continue;
      var ok = false;
      e.visitAncestorElements((a) {
        if (a.widget is EditableText || a.widget is PageView || a.widget is Scrollbar) ok = true;
        return !ok && a.widget is! Scaffold;
      });
      if (!ok) bad.add('${st.position.maxScrollExtent.round()} px');
    }
    return bad;
  }

  testWidgets('no filter row or tab bar is cut off, on the PC and on a phone', (t) async {
    await fonts(t);
    final s = await newState(t, setUp: true);
    s.login('owner', 'secret123');
    fill(s);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    final bad = <String>[];
    for (final size in const [Size(1100, 700), Size(780, 580), Size(360, 740)]) {
      t.view.physicalSize = size;
      for (final (n, w) in <(String, Widget)>[
        ('dashboard', const DashboardScreen()), ('products', const ProductsScreen()), ('stock', const StockScreen()), ('orders', const OrdersScreen()),
        ('sale', const SaleScreen()), ('customers', const CustomersScreen()), ('purchases', const PurchasesScreen()), ('expenses', const ExpensesScreen()),
        ('reports', const ReportsScreen()), ('activity', const ActivityScreen()), ('insights', const InsightsScreen()), ('manage', const ManageScreen()),
        ('return', const SalesReturnScreen()), ('staff', const StaffScreen()), ('dues', const SupplierDuesScreen()), ('sync', const SyncScreen()),
        ('water', const WaterScreen()), ('settings', const SettingsScreen()), ('routes', const RoutesScreen()),
      ]) {
        await t.pumpWidget(page(s, w));
        await settle(t);
        final e = t.takeException();
        if (e != null) bad.add('$n ${size.width}: $e');
        for (final c in cut(t)) {
          bad.add('$n ${size.width}: $c cut');
        }
        if (n == 'products' || n == 'sale' || n == 'orders') await shot(t, '$n-${size.width.toInt()}');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  testWidgets('categories: More shows the rest, the chosen one stays, Low and Out always show', (t) async {
    await fonts(t);
    final s = await newState(t, setUp: true);
    s.login('owner', 'secret123');
    fill(s, [...cats, for (var i = 0; i < 30; i++) 'GROUP $i']);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(400, 860);
    await t.pumpWidget(page(s, const ProductsScreen()));
    await settle(t);
    expect(find.byKey(const Key('filter_low')), findsOneWidget);
    expect(find.byKey(const Key('filter_out')), findsOneWidget);
    expect(find.widgetWithText(ZPill, 'WASHING'), findsNothing);
    await t.tap(find.byKey(const Key('pills_more')));
    await settle(t);
    await t.ensureVisible(find.widgetWithText(ZPill, 'WASHING'));
    await settle(t);
    await t.tap(find.widgetWithText(ZPill, 'WASHING'));
    await settle(t);
    await t.ensureVisible(find.byKey(const Key('pills_less')));
    await settle(t);
    await t.tap(find.byKey(const Key('pills_less')));
    await settle(t);
    expect(t.widget<ZPill>(find.widgetWithText(ZPill, 'WASHING')).selected, isTrue);
    expect(find.text('WASHING item'), findsOneWidget);
    expect(find.text('FOOD item'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
