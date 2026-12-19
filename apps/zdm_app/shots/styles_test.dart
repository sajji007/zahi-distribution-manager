// Mock pictures of display-style options (not the real app screens).
// Run: flutter test --update-goldens shots/styles_test.dart
import 'package:flutter/painting.dart' show debugDisableShadows;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shots_test.dart' show loadFonts;

class S {
  final String name, font;
  final Color bg, panel, side, sideText, sideSel, sideSelText, text, sub, line, accent, accent2, good, bad;
  final double radius;
  final bool border, shadow, topNav, mono;
  const S({required this.name, this.font = 'Poppins', required this.bg, required this.panel, required this.side, required this.sideText,
      required this.sideSel, required this.sideSelText, required this.text, required this.sub, required this.line, required this.accent,
      required this.accent2, this.good = const Color(0xFF16A34A), this.bad = const Color(0xFFDC2626), this.radius = 8, this.border = true,
      this.shadow = false, this.topNav = false, this.mono = false});
}

const styles = [
  S(name: 'A-clean-flat', bg: Color(0xFFFFFFFF), panel: Color(0xFFFFFFFF), side: Color(0xFFF7F7F5), sideText: Color(0xFF37352F),
      sideSel: Color(0xFFEDEDEB), sideSelText: Color(0xFF111111), text: Color(0xFF191919), sub: Color(0xFF787774), line: Color(0xFFE9E9E7),
      accent: Color(0xFF0F766E), accent2: Color(0xFF0F766E), radius: 6),
  S(name: 'B-pro-dark-board', bg: Color(0xFF0D1117), panel: Color(0xFF161B22), side: Color(0xFF0D1117), sideText: Color(0xFF8B949E),
      sideSel: Color(0xFF1F6FEB), sideSelText: Color(0xFFFFFFFF), text: Color(0xFFE6EDF3), sub: Color(0xFF8B949E), line: Color(0xFF30363D),
      accent: Color(0xFF2F81F7), accent2: Color(0xFF3FB950), good: Color(0xFF3FB950), bad: Color(0xFFF85149), radius: 4, topNav: true, mono: true),
  S(name: 'C-windows-fluent', bg: Color(0xFFF3F3F3), panel: Color(0xFFFFFFFF), side: Color(0xFFF3F3F3), sideText: Color(0xFF1F1F1F),
      sideSel: Color(0xFFE5E5E5), sideSelText: Color(0xFF000000), text: Color(0xFF1F1F1F), sub: Color(0xFF616161), line: Color(0xFFE0E0E0),
      accent: Color(0xFF0067C0), accent2: Color(0xFF0067C0), radius: 8, shadow: true),
];

const menu = ['Dashboard', 'New Sale', 'Customers', 'Products', 'Stock', 'Orders', 'Route', 'Activity', 'Insights', 'Reports', 'Settings'];
const icons = [Icons.space_dashboard_outlined, Icons.point_of_sale_outlined, Icons.people_outline, Icons.inventory_2_outlined,
  Icons.warehouse_outlined, Icons.assignment_outlined, Icons.alt_route_outlined, Icons.history, Icons.insights_outlined,
  Icons.bar_chart_outlined, Icons.settings_outlined];
const items = [
  ('Pepsi 1.5L', 'Drinks', 180, 240), ('Mineral Water 500ml', 'Water', 40, 600), ('Lays Masala Chips', 'Snacks', 50, 300),
  ('Fresh Milk 1L', 'Dairy', 230, 80), ('Tapal Tea 190g', 'Tea', 420, 6), ('Rio Biscuit', 'Snacks', 25, 500),
  ('Dalda Cooking Oil 1L', 'Grocery', 560, 40), ('Sprite 1.5L', 'Drinks', 180, 120), ('Nestle Juice 200ml', 'Drinks', 60, 260),
];

Widget app(S s, int sel, Widget body) {
  TextStyle t(double size, {FontWeight w = FontWeight.w500, Color? c}) => TextStyle(fontFamily: s.font, fontSize: size, fontWeight: w, color: c ?? s.text);
  final nav = s.topNav
      ? Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: s.side, border: Border(bottom: BorderSide(color: s.line))),
          child: Row(children: [
            Text('ZDM', style: t(18, w: FontWeight.w800, c: s.accent)),
            const SizedBox(width: 6),
            Text('Al Noor Traders', style: t(13, c: s.sub)),
            const SizedBox(width: 24),
            for (var i = 0; i < 9; i++)
              Container(
                margin: const EdgeInsets.only(right: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: i == sel ? s.sideSel : null, borderRadius: BorderRadius.circular(s.radius)),
                child: Text(menu[i], style: t(13, c: i == sel ? s.sideSelText : s.sideText)),
              ),
            const Spacer(),
            Text('Sajjad • Owner', style: t(13, c: s.sub)),
          ]),
        )
      : null;
  final side = s.topNav
      ? null
      : Container(
          width: 230,
          decoration: BoxDecoration(color: s.side, border: Border(right: BorderSide(color: s.line))),
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 18),
              child: Row(children: [
                Container(width: 30, height: 30, alignment: Alignment.center,
                    decoration: BoxDecoration(color: s.accent, borderRadius: BorderRadius.circular(s.radius)),
                    child: Text('Z', style: t(15, w: FontWeight.w800, c: Colors.white))),
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Al Noor Traders', style: t(14, w: FontWeight.w700)),
                  Text('Business 1', style: t(11, c: s.sub)),
                ]),
              ]),
            ),
            for (var i = 0; i < menu.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: i == sel ? s.sideSel : null, borderRadius: BorderRadius.circular(s.radius)),
                child: Row(children: [
                  if (i == sel && !s.shadow) Container(width: 3, height: 16, margin: const EdgeInsets.only(right: 8), color: s.accent),
                  if (i == sel && s.shadow) Container(width: 3, height: 16, margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(color: s.accent, borderRadius: BorderRadius.circular(2))),
                  Icon(icons[i], size: 18, color: i == sel ? s.sideSelText : s.sideText),
                  const SizedBox(width: 10),
                  Text(menu[i], style: t(13.5, w: i == sel ? FontWeight.w600 : FontWeight.w500, c: i == sel ? s.sideSelText : s.sideText)),
                ]),
              ),
            const Spacer(),
            Text('Sajjad • Owner', style: t(12, c: s.sub)),
          ]),
        );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      backgroundColor: s.bg,
      body: s.topNav
          ? Column(children: [nav!, Expanded(child: body)])
          : Row(children: [side!, Expanded(child: body)]),
    ),
  );
}

BoxDecoration card(S s) => BoxDecoration(
      color: s.panel,
      borderRadius: BorderRadius.circular(s.radius),
      border: s.border ? Border.all(color: s.line) : null,
      boxShadow: s.shadow ? [const BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2))] : null,
    );

Widget dashboard(S s) {
  TextStyle t(double size, {FontWeight w = FontWeight.w500, Color? c, bool num = false}) =>
      TextStyle(fontFamily: num && s.mono ? 'NotoSans' : s.font, fontSize: size, fontWeight: w, color: c ?? s.text,
          fontFeatures: const [FontFeature.tabularFigures()]);
  Widget kpi(String l, String v, String d, bool up) => Expanded(
        child: Container(
          margin: const EdgeInsets.only(right: 12),
          padding: const EdgeInsets.all(16),
          decoration: card(s),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l, style: t(12.5, c: s.sub)),
            const SizedBox(height: 6),
            Text(v, style: t(24, w: FontWeight.w700, num: true)),
            const SizedBox(height: 4),
            Text(d, style: t(12, w: FontWeight.w600, c: up ? s.good : s.bad)),
          ]),
        ),
      );
  const bars = [62, 80, 45, 58, 92, 88, 30];
  const days = ['Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', 'Mon'];
  return Padding(
    padding: const EdgeInsets.all(24),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dashboard', style: t(24, w: FontWeight.w700)),
      Text('Saturday, 19 December 2026', style: t(13, c: s.sub)),
      const SizedBox(height: 18),
      Row(children: [
        kpi("Today's sales", 'Rs 1,070', '+12% vs yesterday', true),
        kpi('Cash in hand', 'Rs 1,400', '+Rs 300 today', true),
        kpi('Receivables', 'Rs 25,140', 'Rs 1,200 recovered today', true),
        kpi('Stock value', 'Rs 119,990', '2 items low', false),
      ]),
      const SizedBox(height: 16),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: card(s),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sales, last 7 days', style: t(14, w: FontWeight.w700)),
                const SizedBox(height: 12),
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text('${bars[i] * 15}', style: t(10, c: s.sub, num: true)),
                          const SizedBox(height: 4),
                          Container(height: bars[i] * 2.6, margin: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(color: i == 6 ? s.accent2 : s.accent.withValues(alpha: i == 6 ? 1 : .85),
                                  borderRadius: BorderRadius.vertical(top: Radius.circular(s.radius / 2)))),
                          const SizedBox(height: 6),
                          Text(days[i], style: t(11, c: s.sub)),
                        ]),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: card(s),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Best sellers (30 days)', style: t(14, w: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final (i, r) in [('Mineral Water 500ml', 412, 16480), ('Pepsi 1.5L', 188, 33840), ('Rio Biscuit', 160, 4000),
                  ('Lays Masala Chips', 122, 6100), ('Nestle Juice 200ml', 98, 5880), ('Tapal Tea 190g', 6, 2520)].indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: s.line))),
                    child: Row(children: [
                      SizedBox(width: 22, child: Text('${i + 1}', style: t(12, c: s.sub))),
                      Expanded(child: Text(r.$1, style: t(13))),
                      Text('${r.$2}', style: t(13, c: s.sub, num: true)),
                      const SizedBox(width: 16),
                      SizedBox(width: 80, child: Text('Rs ${r.$3}', textAlign: TextAlign.end, style: t(13, w: FontWeight.w600, num: true,
                          c: i == 5 ? s.bad : s.text))),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    ]),
  );
}

Widget newSale(S s) {
  TextStyle t(double size, {FontWeight w = FontWeight.w500, Color? c}) => TextStyle(fontFamily: s.font, fontSize: size, fontWeight: w, color: c ?? s.text);
  Widget field(String hint, {double? w}) => Container(
        width: w, height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: s.panel, border: Border.all(color: s.line), borderRadius: BorderRadius.circular(s.radius)),
        child: Text(hint, style: t(13, c: s.sub)),
      );
  return Padding(
    padding: const EdgeInsets.all(24),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        flex: 3,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New Sale', style: t(24, w: FontWeight.w700)),
          const SizedBox(height: 14),
          field('Search product or scan barcode'),
          const SizedBox(height: 10),
          Row(children: [
            for (final (i, c) in ['All', 'Drinks', 'Snacks', 'Dairy', 'Grocery', 'Tea', 'Water'].indexed)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: i == 0 ? s.accent : null, border: Border.all(color: i == 0 ? s.accent : s.line),
                    borderRadius: BorderRadius.circular(s.radius)),
                child: Text(c, style: t(12.5, c: i == 0 ? Colors.white : s.text)),
              ),
          ]),
          const SizedBox(height: 12),
          Container(
            decoration: card(s),
            child: Column(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: s.line))),
                child: Row(children: [
                  Expanded(flex: 4, child: Text('Product', style: t(12, w: FontWeight.w700, c: s.sub))),
                  Expanded(flex: 2, child: Text('Category', style: t(12, w: FontWeight.w700, c: s.sub))),
                  Expanded(child: Text('Stock', textAlign: TextAlign.end, style: t(12, w: FontWeight.w700, c: s.sub))),
                  Expanded(child: Text('Rate', textAlign: TextAlign.end, style: t(12, w: FontWeight.w700, c: s.sub))),
                  const SizedBox(width: 60),
                ]),
              ),
              for (final it in items)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: s.line))),
                  child: Row(children: [
                    Expanded(flex: 4, child: Text(it.$1, style: t(13.5))),
                    Expanded(flex: 2, child: Text(it.$2, style: t(12.5, c: s.sub))),
                    Expanded(child: Text('${it.$4}', textAlign: TextAlign.end, style: t(13, c: it.$4 < 10 ? s.bad : s.text))),
                    Expanded(child: Text('Rs ${it.$3}', textAlign: TextAlign.end, style: t(13, w: FontWeight.w600))),
                    SizedBox(width: 60, child: Align(alignment: Alignment.centerRight,
                        child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(border: Border.all(color: s.accent), borderRadius: BorderRadius.circular(s.radius)),
                            child: Text('Add', style: t(12, w: FontWeight.w600, c: s.accent))))),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      const SizedBox(width: 18),
      SizedBox(
        width: 380,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: card(s),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Customer', style: t(12, c: s.sub)),
            const SizedBox(height: 4),
            Text('Bilal General Store', style: t(15, w: FontWeight.w700)),
            Text('Old balance: Rs 2,400', style: t(12.5, c: s.bad)),
            const SizedBox(height: 14),
            for (final (n, q, a) in [('Pepsi 1.5L', '6 × 180', '1,080'), ('Rio Biscuit', '12 × 25', '300'), ('Mineral Water 500ml', '24 × 40', '960')])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(n, style: t(13.5, w: FontWeight.w600)),
                    Text(q, style: t(12, c: s.sub)),
                  ])),
                  Text('Rs $a', style: t(13.5, w: FontWeight.w600)),
                ]),
              ),
            Divider(color: s.line),
            for (final (k, v, b) in [('Subtotal', 'Rs 2,340', false), ('Previous balance', 'Rs 2,400', false), ('Total due', 'Rs 4,740', true)])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: Text(k, style: t(13, c: b ? s.text : s.sub, w: b ? FontWeight.w700 : FontWeight.w500))),
                  Text(v, style: t(b ? 17 : 13.5, w: b ? FontWeight.w800 : FontWeight.w600)),
                ]),
              ),
            const SizedBox(height: 12),
            field('Cash received: 4,740'),
            const SizedBox(height: 8),
            Row(children: [
              for (final p in ['Full cash', 'Bill + old balance', 'JazzCash'])
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(border: Border.all(color: s.line), borderRadius: BorderRadius.circular(s.radius)),
                  child: Text(p, style: t(12)),
                ),
            ]),
            const Spacer(),
            Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: s.accent, borderRadius: BorderRadius.circular(s.radius)),
              child: Text('Save sale  (F10)', style: t(15, w: FontWeight.w700, c: Colors.white)),
            ),
          ]),
        ),
      ),
    ]),
  );
}

void main() {
  setUpAll(loadFonts);
  testWidgets('styles', (tester) async {
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(1440, 900) * 2;
    tester.view.devicePixelRatio = 2;
    for (final s in styles) {
      await tester.pumpWidget(app(s, 0, dashboard(s)));
      await tester.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/style_${s.name}_dashboard.png'));
      await tester.pumpWidget(app(s, 1, newSale(s)));
      await tester.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/style_${s.name}_sale.png'));
    }
  });
}
