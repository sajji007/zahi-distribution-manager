// Mock pictures of compact phone styles (not the real app).
// Run: flutter test --update-goldens shots/compact_test.dart
import 'package:flutter/painting.dart' show debugDisableShadows;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shots_test.dart' show loadFonts;

const indigo = Color(0xFF4F46E5), ink = Color(0xFF111827), sub = Color(0xFF6B7280), line = Color(0xFFE5E7EB);
const bg = Color(0xFFF6F7FB), amber = Color(0xFFF59E0B), green = Color(0xFF16A34A), red = Color(0xFFDC2626);

TextStyle t(double s, {FontWeight w = FontWeight.w500, Color c = ink}) => TextStyle(fontFamily: 'NotoSans', fontSize: s, fontWeight: w, color: c);

Widget phone(String title, Widget body, {int tab = 0}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          toolbarHeight: 48,
          titleSpacing: 14,
          title: Row(children: [
            Text(title, style: t(17, w: FontWeight.w700)),
            const Spacer(),
            const Icon(Icons.search, size: 20, color: sub),
            const SizedBox(width: 14),
            const Icon(Icons.sync, size: 20, color: sub),
          ]),
          bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: line)),
        ),
        body: body,
        bottomNavigationBar: Container(
          height: 56,
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: line))),
          child: Row(children: [
            for (final (i, n) in [(Icons.home_outlined, 'Home'), (Icons.point_of_sale, 'Sale'), (Icons.people_outline, 'Customers'),
              (Icons.alt_route, 'Route'), (Icons.menu, 'More')].indexed)
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(n.$1, size: 21, color: i == tab ? indigo : sub),
                  Text(n.$2, style: t(10.5, w: i == tab ? FontWeight.w700 : FontWeight.w500, c: i == tab ? indigo : sub)),
                ]),
              ),
          ]),
        ),
      ),
    );

const shops = [
  ('Bismillah General Store', 'Main Bazar #1 • 0301 8820111', 'Rs 3,500'),
  ('Choudary Medical', 'Main Bazar #2 • 0301 8899220', 'Rs 0'),
  ('Al Madina Karyana', 'Main Bazar #3 • 0300 1234567', 'Rs 12,200'),
  ('Hafiz Bakers', 'Main Bazar #4 • 0315 6006077', 'Rs 1,800'),
  ('New Punjab Store', 'Railway Road #1 • 0302 4455667', 'Rs 0'),
  ('Usman Traders', 'Railway Road #2 • 0333 7788990', 'Rs 6,400'),
  ('Pak Mart', 'Railway Road #3 • 0301 2223334', 'Rs 950'),
  ('Abdul Aziz Karyana', 'Madina Chowk #1 • 0346 1112223', 'Rs 0'),
  ('786 Karyana Store', 'Madina Chowk #2 • 0300 9998887', 'Rs 2,150'),
  ('Al Haram Bakers', 'Madina Chowk #3 • 0301 6860577', 'Rs 0'),
  ('Haji Rafiq Store', 'Grid Station #1 • 0305 1231231', 'Rs 4,700'),
];

/// Option A: plain list, small text, no 3D. Staff view (no totals).
Widget aCustomers() => phone('Customers', tab: 2, ListView(padding: EdgeInsets.zero, children: [
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(children: [
          for (final (i, c) in ['All', 'Today route', 'Udhaar'].indexed)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: i == 1 ? indigo : bg, borderRadius: BorderRadius.circular(14)),
              child: Text(c, style: t(12, w: FontWeight.w600, c: i == 1 ? Colors.white : ink)),
            ),
        ]),
      ),
      for (final s in shops)
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: line))),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(children: [
            CircleAvatar(radius: 16, backgroundColor: const Color(0xFFE0E7FF), child: Text(s.$1[0], style: t(13, w: FontWeight.w700, c: indigo))),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.$1, style: t(13.5, w: FontWeight.w600)),
              Text(s.$2, style: t(11.5, c: sub)),
            ])),
            Text(s.$3, style: t(12.5, w: FontWeight.w700, c: s.$3 == 'Rs 0' ? green : amber)),
          ]),
        ),
    ]));

/// Option A: owner home, small cards, totals only for owner.
Widget aHome() => phone('Choudary Traders', ListView(padding: const EdgeInsets.all(10), children: [
      Row(children: [
        for (final k in [('Today sale', 'Rs 1,48,200', indigo), ('Cash', 'Rs 96,400', green), ('Udhaar', 'Rs 51,800', amber)])
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k.$1, style: t(11, c: sub)),
                Text(k.$2, style: t(13.5, w: FontWeight.w800, c: k.$3)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
        child: GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.05,
          children: [
            for (final m in [(Icons.point_of_sale, 'New sale'), (Icons.assignment, 'Book order'), (Icons.savings, 'Recovery'), (Icons.people, 'Customers'),
              (Icons.alt_route, 'Route'), (Icons.local_shipping, 'Deliveries'), (Icons.inventory_2, 'Products'), (Icons.warehouse, 'Stock'),
              (Icons.receipt_long, 'Expenses'), (Icons.fact_check, 'Closing'), (Icons.bar_chart, 'Reports'), (Icons.history, 'Activity')])
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(m.$1, size: 22, color: indigo),
                const SizedBox(height: 4),
                Text(m.$2, style: t(11, w: FontWeight.w600), textAlign: TextAlign.center),
              ]),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Text('  Today', style: t(12.5, w: FontWeight.w700, c: sub)),
      for (final r in [('INV-000041', 'Bismillah General Store', 'Rs 10,500'), ('RCP-000017', 'Al Madina Karyana', 'Rs 5,000'),
        ('INV-000040', 'Hafiz Bakers', 'Rs 3,240'), ('INV-000039', 'Usman Traders', 'Rs 8,100')])
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
          child: Row(children: [
            Text(r.$1, style: t(11.5, c: sub)),
            const SizedBox(width: 8),
            Expanded(child: Text(r.$2, style: t(12.5, w: FontWeight.w600))),
            Text(r.$3, style: t(12.5, w: FontWeight.w700)),
          ]),
        ),
    ]));

/// Option B: dark header bar, two-line compact list with action chips.
Widget bCustomers() => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.white,
        body: Column(children: [
          Container(
            color: const Color(0xFF1E1B4B),
            padding: const EdgeInsets.fromLTRB(14, 34, 14, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('Customers', style: t(17, w: FontWeight.w700, c: Colors.white)),
                const Spacer(),
                const Icon(Icons.person_add_alt, color: Colors.white, size: 20),
              ]),
              const SizedBox(height: 8),
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  const Icon(Icons.search, size: 18, color: Colors.white70),
                  const SizedBox(width: 6),
                  Text('Name or mobile', style: t(12.5, c: Colors.white70)),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              for (final s in shops)
                Container(
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
                  padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.$1, style: t(13.5, w: FontWeight.w700)),
                      Text(s.$2, style: t(11.5, c: sub)),
                    ])),
                    for (final i in [Icons.point_of_sale, Icons.savings, Icons.call])
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        width: 30, height: 30,
                        decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(7)),
                        child: Icon(i, size: 16, color: indigo),
                      ),
                  ]),
                ),
            ]),
          ),
          Container(
            height: 54,
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: line))),
            child: Row(children: [
              for (final (i, n) in [(Icons.home_outlined, 'Home'), (Icons.point_of_sale, 'Sale'), (Icons.people_outline, 'Customers'),
                (Icons.alt_route, 'Route'), (Icons.menu, 'More')].indexed)
                Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(n.$1, size: 20, color: i == 2 ? indigo : sub),
                  Text(n.$2, style: t(10.5, w: i == 2 ? FontWeight.w700 : FontWeight.w500, c: i == 2 ? indigo : sub)),
                ])),
            ]),
          ),
        ]),
      ),
    );

void main() {
  setUpAll(loadFonts);
  testWidgets('compact', (tester) async {
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 820) * 3;
    tester.view.devicePixelRatio = 3;
    for (final (n, w) in [('A-home-owner', aHome()), ('A-customers-staff', aCustomers()), ('B-customers-staff', bCustomers())]) {
      await tester.pumpWidget(w);
      await tester.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/compact_$n.png'));
    }
  });
}
