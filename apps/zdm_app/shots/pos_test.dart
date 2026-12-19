// Mock pictures of the point-of-sale style display (not the real app).
// Run: flutter test --update-goldens shots/pos_test.dart
import 'package:flutter/painting.dart' show debugDisableShadows;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shots_test.dart' show loadFonts;

const side = Color(0xFF1E1B4B), sideSel = Color(0xFF4F46E5), bg = Color(0xFFF1F2F8), ink = Color(0xFF1E1B4B);
const sub = Color(0xFF6B7280), line = Color(0xFFE5E7F3), indigo = Color(0xFF4F46E5), amber = Color(0xFFF59E0B);
const green = Color(0xFF16A34A), red = Color(0xFFDC2626), sky = Color(0xFF0284C7), purple = Color(0xFF7C3AED);

TextStyle t(double s, {FontWeight w = FontWeight.w500, Color c = ink}) =>
    TextStyle(fontFamily: 'Poppins', fontSize: s, fontWeight: w, color: c, fontFeatures: const [FontFeature.tabularFigures()]);

const menu = [
  ('Dashboard', Icons.space_dashboard_rounded, ''), ('New Sale', Icons.point_of_sale_rounded, 'F2'), ('Customers', Icons.people_alt_rounded, 'F3'),
  ('Products', Icons.inventory_2_rounded, 'F4'), ('Stock', Icons.warehouse_rounded, 'F5'), ('Orders', Icons.assignment_rounded, 'F6'),
  ('Route', Icons.alt_route_rounded, ''), ('Activity', Icons.history_rounded, ''), ('Reports', Icons.bar_chart_rounded, 'F7'),
  ('Accounts', Icons.account_balance_rounded, ''), ('Settings', Icons.settings_rounded, ''),
];

BoxDecoration panel({Color c = Colors.white, double r = 14}) => BoxDecoration(
    color: c, borderRadius: BorderRadius.circular(r), border: Border.all(color: line),
    boxShadow: const [BoxShadow(color: Color(0x0F1E1B4B), blurRadius: 10, offset: Offset(0, 3))]);

Widget shell(int sel, String title, Widget body, {List<Widget> actions = const []}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: bg,
        body: Row(children: [
          Container(
            width: 210,
            color: side,
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 38, height: 38, alignment: Alignment.center,
                    decoration: BoxDecoration(color: amber, borderRadius: BorderRadius.circular(10)),
                    child: Text('Z', style: t(19, w: FontWeight.w800, c: side))),
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Choudary Traders', style: t(13.5, w: FontWeight.w700, c: Colors.white)),
                  Text('Zahi Distribution', style: t(10.5, c: const Color(0xFFA5B4FC))),
                ]),
              ]),
              const SizedBox(height: 18),
              for (var i = 0; i < menu.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: i == sel ? sideSel : null, borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Icon(menu[i].$2, size: 19, color: i == sel ? Colors.white : const Color(0xFFC7D2FE)),
                    const SizedBox(width: 11),
                    Expanded(child: Text(menu[i].$1, style: t(13.5, w: i == sel ? FontWeight.w700 : FontWeight.w500, c: i == sel ? Colors.white : const Color(0xFFE0E7FF)))),
                    if (menu[i].$3.isNotEmpty)
                      Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(border: Border.all(color: const Color(0x66C7D2FE)), borderRadius: BorderRadius.circular(5)),
                          child: Text(menu[i].$3, style: t(9.5, c: const Color(0xFFC7D2FE)))),
                  ]),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x22FFFFFF), borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  CircleAvatar(radius: 15, backgroundColor: amber, child: Text('CA', style: t(11, w: FontWeight.w800, c: side))),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Choudary Amir', style: t(12, w: FontWeight.w600, c: Colors.white)),
                    Text('Owner', style: t(10.5, c: const Color(0xFFA5B4FC))),
                  ]),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: Column(children: [
              Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: line))),
                child: Row(children: [
                  Text(title, style: t(19, w: FontWeight.w800)),
                  const SizedBox(width: 18),
                  ...actions,
                  const Spacer(),
                  const Icon(Icons.calendar_today_rounded, size: 16, color: sub),
                  const SizedBox(width: 6),
                  Text('Sat, 19 Dec 2026', style: t(12.5, c: sub)),
                  const SizedBox(width: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(20)),
                    child: Row(children: [
                      const Icon(Icons.wifi_rounded, size: 14, color: green),
                      const SizedBox(width: 5),
                      Text('3 phones synced', style: t(11.5, w: FontWeight.w600, c: green)),
                    ]),
                  ),
                ]),
              ),
              Expanded(child: Padding(padding: const EdgeInsets.all(16), child: body)),
            ]),
          ),
        ]),
      ),
    );

Widget tile(String label, String value, String note, Color c, IconData icon) => Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            gradient: LinearGradient(colors: [c, Color.lerp(c, Colors.black, 0.18)!]),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [BoxShadow(color: c.withValues(alpha: 0.30), blurRadius: 12, offset: const Offset(0, 5))]),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: t(12.5, c: Colors.white70)),
              const SizedBox(height: 4),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: t(23, w: FontWeight.w800, c: Colors.white))),
              Text(note, style: t(11.5, w: FontWeight.w600, c: Colors.white)),
            ]),
          ),
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
        ]),
      ),
    );

Widget head(String s, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(children: [Text(s, style: t(14.5, w: FontWeight.w700)), const Spacer(), ?trailing]));

Widget bars(List<int> v, List<String> labels, {double h = 150}) => SizedBox(
      height: h,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < v.length; i++)
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Text('${v[i]}k', style: t(10, c: sub)),
              const SizedBox(height: 3),
              Container(
                height: (h - 40) * v[i] / v.reduce((a, b) => a > b ? a : b),
                margin: const EdgeInsets.symmetric(horizontal: 7),
                decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter,
                        colors: i == v.length - 1 ? [amber, const Color(0xFFFCD34D)] : [indigo, const Color(0xFF818CF8)]),
                    borderRadius: BorderRadius.circular(6)),
              ),
              const SizedBox(height: 4),
              Text(labels[i], style: t(10.5, c: sub)),
            ]),
          ),
      ]),
    );

Widget chip(String s, {bool on = false}) => Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: on ? indigo : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: on ? indigo : line)),
      child: Text(s, style: t(12, w: FontWeight.w600, c: on ? Colors.white : ink)),
    );

Widget dashboard() => shell(0, 'Dashboard',
    actions: [chip('Today', on: true), chip('Yesterday'), chip('This month')],
    Column(children: [
      Row(children: [
        tile('Today sale', 'Rs 1,48,200', '+12% from yesterday', indigo, Icons.trending_up_rounded),
        tile('Cash received', 'Rs 96,400', '41 bills', green, Icons.payments_rounded),
        tile('Credit (udhaar)', 'Rs 51,800', '14 shops', amber, Icons.account_balance_wallet_rounded),
        tile('Recovery', 'Rs 38,500', '9 shops paid', sky, Icons.savings_rounded),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        for (final a in [('New Sale', Icons.point_of_sale_rounded, 'F2', indigo), ('Book Order', Icons.assignment_add, 'F6', purple),
          ('Recovery', Icons.savings_rounded, '', sky), ('Customers', Icons.people_alt_rounded, 'F3', green),
          ('Stock', Icons.warehouse_rounded, 'F5', amber), ('Reports', Icons.bar_chart_rounded, 'F7', red)])
          Expanded(
            child: Container(
              height: 74,
              margin: const EdgeInsets.only(right: 12),
              decoration: panel(),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: a.$4.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
                    child: Icon(a.$2, color: a.$4)),
                const SizedBox(width: 10),
                Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.$1, style: t(13.5, w: FontWeight.w700)),
                  if (a.$3.isNotEmpty) Text('Key ${a.$3}', style: t(10.5, c: sub)),
                ]),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 14),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: panel(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                head('Sale, last 7 days', trailing: Text('Rs 8,92,000', style: t(13, w: FontWeight.w700, c: indigo))),
                Expanded(child: bars([96, 120, 88, 132, 110, 141, 148], ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], h: 300)),
              ]),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            flex: 2,
            child: Column(children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: panel(),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    head('Best selling today'),
                    for (final r in [('Pepsi 1.5L', '62 ctn', 0.95), ('Lays Masala 50g', '40 box', 0.7), ('Nestle Water 1.5L', '35 ctn', 0.6), ('Tapal Danedar 190g', '22 box', 0.4)])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [Text(r.$1, style: t(12.5, w: FontWeight.w600)), const Spacer(), Text(r.$2, style: t(12, c: sub))]),
                          const SizedBox(height: 4),
                          ClipRRect(borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(value: r.$3, minHeight: 7, color: indigo, backgroundColor: const Color(0xFFE0E7FF))),
                        ]),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: panel(),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    head('Needs attention'),
                    for (final r in [(Icons.warning_amber_rounded, red, 'Sprite 1.5L: only 3 cartons left'), (Icons.person_rounded, amber, 'Bismillah Store over credit limit'),
                      (Icons.alt_route_rounded, sky, 'Route Monday: 6 of 18 shops visited'), (Icons.assignment_rounded, purple, '7 orders waiting to be billed')])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(children: [Icon(r.$1, size: 18, color: r.$2), const SizedBox(width: 8), Text(r.$3, style: t(12.5))]),
                      ),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ]));

Widget newSale() {
  const items = [('Pepsi 1.5L', 'Rs 160', '240'), ('Sprite 1.5L', 'Rs 160', '3'), ('Nestle Water 1.5L', 'Rs 95', '180'), ('Lays Masala 50g', 'Rs 50', '300'),
    ('Tapal Danedar 190g', 'Rs 420', '60'), ('Rio Biscuit', 'Rs 25', '500'), ('Dalda Oil 1L', 'Rs 560', '40'), ('Nestle Juice 200ml', 'Rs 60', '260'),
    ('Olpers Milk 1L', 'Rs 230', '80'), ('Coca Cola 1.5L', 'Rs 160', '210'), ('Kurkure 40g', 'Rs 30', '320'), ('Surf Excel 500g', 'Rs 350', '45')];
  const colors = [indigo, green, sky, amber, red, purple];
  return shell(1, 'New Sale', actions: [chip('Counter', on: true), chip('Van'), chip('Order')], Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Expanded(
      flex: 3,
      child: Column(children: [
        Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: panel(r: 12),
          child: Row(children: [
            const Icon(Icons.search_rounded, color: sub),
            const SizedBox(width: 8),
            Text('Search product or scan barcode', style: t(13, c: sub)),
            const Spacer(),
            const Icon(Icons.qr_code_scanner_rounded, color: indigo),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [chip('All', on: true), chip('Drinks'), chip('Water'), chip('Snacks'), chip('Tea'), chip('Grocery'), chip('Dairy')]),
        const SizedBox(height: 10),
        Expanded(
          child: GridView.count(
            crossAxisCount: 4,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.25,
            children: [
              for (var i = 0; i < items.length; i++)
                Container(
                  decoration: panel(r: 12),
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(color: colors[i % 6].withValues(alpha: 0.10), borderRadius: BorderRadius.circular(9)),
                        child: Icon(Icons.local_drink_rounded, color: colors[i % 6], size: 30),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(items[i].$1, maxLines: 1, style: t(12.5, w: FontWeight.w700)),
                    Row(children: [
                      Text(items[i].$2, style: t(12.5, w: FontWeight.w800, c: indigo)),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: items[i].$3 == '3' ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(6)),
                        child: Text('${items[i].$3} left', style: t(10, w: FontWeight.w600, c: items[i].$3 == '3' ? red : green)),
                      ),
                    ]),
                  ]),
                ),
            ],
          ),
        ),
      ]),
    ),
    const SizedBox(width: 14),
    SizedBox(
      width: 420,
      child: Stack(children: [
        Container(
          decoration: panel(),
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(border: Border.all(color: indigo, width: 1.6), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Icon(Icons.person_search_rounded, color: indigo),
                const SizedBox(width: 8),
                Text('0301 88', style: t(14, w: FontWeight.w600)),
                Container(width: 1.5, height: 18, color: indigo),
                const Spacer(),
                Text('name or mobile', style: t(11.5, c: sub)),
              ]),
            ),
            const SizedBox(height: 150),
            const Divider(),
            for (final l in [('Pepsi 1.5L', '2 ctn + 3 btl', 'Rs 8,160'), ('Lays Masala 50g', '1 box', 'Rs 1,200'), ('Nestle Water 1.5L', '1 ctn', 'Rs 1,140')])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.$1, style: t(13, w: FontWeight.w700)), Text(l.$2, style: t(11.5, c: sub))])),
                  Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                      child: Row(children: [const Icon(Icons.remove, size: 16), Text('  1  ', style: t(12, w: FontWeight.w700)), const Icon(Icons.add, size: 16, color: indigo)])),
                  const SizedBox(width: 10),
                  SizedBox(width: 72, child: Text(l.$3, textAlign: TextAlign.right, style: t(13, w: FontWeight.w700))),
                ]),
              ),
            const Spacer(),
            for (final r in [('This bill', 'Rs 10,500'), ('Previous balance', 'Rs 3,500')])
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Row(children: [Text(r.$1, style: t(13, c: sub)), const Spacer(), Text(r.$2, style: t(13, w: FontWeight.w600))])),
            Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: side, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [Text('Total due', style: t(15, w: FontWeight.w600, c: Colors.white)), const Spacer(),
                Text('Rs 14,000', style: t(24, w: FontWeight.w800, c: amber))]),
            ),
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(10)),
              child: Row(children: [Text('Cash received', style: t(12.5, c: sub)), const Spacer(), Text('Rs 10,000', style: t(15, w: FontWeight.w800))]),
            ),
            const SizedBox(height: 6),
            Row(children: [Text('Balance after this bill', style: t(12.5, c: sub)), const Spacer(), Text('Rs 4,000', style: t(13, w: FontWeight.w700, c: amber))]),
            const SizedBox(height: 10),
            Row(children: [
              for (final b in [('Cash', green, Icons.payments_rounded), ('Credit', amber, Icons.account_balance_wallet_rounded), ('Save + Print', indigo, Icons.print_rounded)])
                Expanded(
                  child: Container(
                    height: 50,
                    margin: EdgeInsets.only(right: b.$1 == 'Save + Print' ? 0 : 8),
                    decoration: BoxDecoration(color: b.$2, borderRadius: BorderRadius.circular(12)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(b.$3, color: Colors.white, size: 19), const SizedBox(width: 6), Text(b.$1, style: t(13.5, w: FontWeight.w700, c: Colors.white))]),
                  ),
                ),
            ]),
          ]),
        ),
        Positioned(
          left: 14, right: 14, top: 64,
          child: Container(
            decoration: panel(r: 12),
            child: Column(children: [
              for (final c in [('Choudary General Store', '0301 8820 111 • Route Monday #3', 'Rs 3,500', 'Limit Rs 20,000', true),
                ('Choudary Medical', '0301 8899 220 • Route Tuesday #7', 'Rs 0', 'Limit Rs 10,000', false)])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: c.$5 ? const Color(0xFFEEF2FF) : null, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    CircleAvatar(radius: 17, backgroundColor: indigo.withValues(alpha: 0.15), child: Text(c.$1[0], style: t(14, w: FontWeight.w800, c: indigo))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.$1, style: t(13, w: FontWeight.w700)), Text(c.$2, style: t(11, c: sub))])),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(c.$3, style: t(12.5, w: FontWeight.w800, c: c.$3 == 'Rs 0' ? green : amber)), Text(c.$4, style: t(10.5, c: sub))]),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    ),
  ]));
}

Widget reports() {
  const cards = [
    ('Sales', 'Day, customer, item, route', Icons.point_of_sale_rounded, indigo), ('Credit (udhaar) day by day', 'Sale, cash and credit each day', Icons.account_balance_wallet_rounded, amber),
    ('Recovery', 'Who paid, by whom, how', Icons.savings_rounded, sky), ('Best selling items', 'Top items by sale', Icons.trending_up_rounded, green),
    ('Slow selling items', 'Least sold, not sold', Icons.trending_down_rounded, red), ('Stock and value', 'In hand, cost and sale value', Icons.warehouse_rounded, purple),
    ('Customer balances', 'Who owes how much', Icons.people_alt_rounded, amber), ('Market outstanding by route', 'Balance on each route', Icons.alt_route_rounded, sky),
    ('Profit and loss', 'Sale, cost, expenses, profit', Icons.query_stats_rounded, green), ('Cash and bank', 'Cash in hand, bank, transfers', Icons.account_balance_rounded, indigo),
    ('Expenses', 'By head and day', Icons.receipt_long_rounded, red), ('Purchases', 'From suppliers', Icons.shopping_cart_rounded, purple),
  ];
  return shell(8, 'Reports',
      actions: [chip('Today'), chip('Yesterday'), chip('Last 7 days'), chip('This month', on: true), chip('Last month'), chip('Pick dates')],
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          tile('Sale', 'Rs 28,40,500', '612 bills', indigo, Icons.trending_up_rounded),
          tile('Cash', 'Rs 19,10,200', '67% of sale', green, Icons.payments_rounded),
          tile('Credit', 'Rs 9,30,300', '148 shops', amber, Icons.account_balance_wallet_rounded),
          tile('Recovery', 'Rs 7,85,000', '84% of credit', sky, Icons.savings_rounded),
          tile('Profit', 'Rs 3,12,600', 'after expenses', purple, Icons.query_stats_rounded),
        ]),
        const SizedBox(height: 14),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 6,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: panel(),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  head('All reports', trailing: Text('Tap a report to open it here', style: t(11.5, c: sub))),
                  Expanded(
                    child: GridView.count(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 2.9,
                      children: [
                        for (var i = 0; i < cards.length; i++)
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                                color: i == 1 ? const Color(0xFFFFFBEB) : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: i == 1 ? amber : line, width: i == 1 ? 1.6 : 1)),
                            child: Row(children: [
                              Container(width: 38, height: 38, decoration: BoxDecoration(color: cards[i].$4.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                                  child: Icon(cards[i].$3, color: cards[i].$4, size: 21)),
                              const SizedBox(width: 10),
                              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(cards[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(12.5, w: FontWeight.w700)),
                                Text(cards[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(10.5, c: sub)),
                              ])),
                            ]),
                          ),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 4,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: panel(),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  head('Credit (udhaar) day by day', trailing: Row(children: [
                    const Icon(Icons.print_rounded, size: 18, color: indigo), const SizedBox(width: 12), const Icon(Icons.download_rounded, size: 18, color: indigo)])),
                  bars([42, 55, 31, 61, 48, 70, 52], ['13', '14', '15', '16', '17', '18', '19'], h: 130),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
                    child: Row(children: [for (final h in ['Day', 'Bills', 'Sale', 'Cash', 'Credit']) Expanded(child: Text(h, style: t(11.5, w: FontWeight.w700, c: sub)))]),
                  ),
                  for (final r in [('19 Dec', '41', '1,48,200', '96,400', '51,800'), ('18 Dec', '38', '1,41,000', '71,000', '70,000'),
                    ('17 Dec', '35', '1,10,500', '62,500', '48,000'), ('16 Dec', '44', '1,32,000', '71,000', '61,000'), ('15 Dec', '29', '88,000', '57,000', '31,000')])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                      child: Row(children: [
                        Expanded(child: Text(r.$1, style: t(12, w: FontWeight.w600))), Expanded(child: Text(r.$2, style: t(12))),
                        Expanded(child: Text(r.$3, style: t(12))), Expanded(child: Text(r.$4, style: t(12, c: green))),
                        Expanded(child: Text(r.$5, style: t(12, w: FontWeight.w700, c: amber))),
                      ]),
                    ),
                ]),
              ),
            ),
          ]),
        ),
      ]));
}

Widget settings() {
  Widget card(String title, IconData icon, List<Widget> kids) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: panel(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(icon, color: indigo, size: 20), const SizedBox(width: 8), Text(title, style: t(14.5, w: FontWeight.w700))]),
          const SizedBox(height: 8),
          ...kids,
        ]),
      );
  Widget row(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [Text(a, style: t(12.5, c: sub)), const Spacer(), Text(b, style: t(12.5, w: FontWeight.w600)), const SizedBox(width: 8),
        const Icon(Icons.edit_rounded, size: 15, color: indigo)]));
  return shell(10, 'Settings', Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Expanded(child: Column(children: [
      card('Businesses', Icons.store_rounded, [
        row('Choudary Traders', 'Open now'), row('Choudary Traders Wanda', 'Open'),
        Padding(padding: const EdgeInsets.only(top: 6), child: chip('+ Add business')),
      ]),
      card('Company', Icons.business_rounded, [
        row('Business name', 'Choudary Traders'), row('Phone', '0301 8820444'), row('Address', 'Main Bazar, Khairpur Tamewali'),
        row('Company logo', 'logo.png'),
      ]),
      card('Printer', Icons.print_rounded, [
        Row(children: [Text('Bill text size  ', style: t(12.5, c: sub)), chip('Small'), chip('Normal', on: true), chip('Large'), chip('Extra large')]),
        row('Extra line under name', 'Wholesale only'), row('Thank-you line', 'Shukriya, phir aaiye'),
        Text('Every bill ends with: Software by Zahi Tech: 03018820444', style: t(11.5, c: sub)),
      ]),
    ])),
    const SizedBox(width: 14),
    Expanded(child: Column(children: [
      card('Language and look', Icons.palette_rounded, [
        Row(children: [Text('Language  ', style: t(12.5, c: sub)), chip('English', on: true), chip('Urdu')]),
        const SizedBox(height: 8),
        Row(children: [Text('Colours  ', style: t(12.5, c: sub)), chip('Royal Indigo', on: true), chip('Hara Bazaar'), chip('Teal'), chip('Gold')]),
        const SizedBox(height: 8),
        Row(children: [Text('Theme  ', style: t(12.5, c: sub)), chip('Light', on: true), chip('Dark'), chip('System')]),
      ]),
      card('Users', Icons.people_alt_rounded, [
        row('Choudary Amir', 'Owner'), row('Imran Amjad', 'Accountant'), row('Asif', 'Order booker'),
        Padding(padding: const EdgeInsets.only(top: 6), child: chip('+ Add user')),
      ]),
      card('Security and backup', Icons.lock_rounded, [row('Lock after idle', '15 minutes'), row('Daily backup', 'D:\\ZDM Data\\Backups')]),
      card('Fresh start', Icons.restart_alt_rounded, [
        Text('Keep customers only, start products, stock and balances from zero. Backup first.', style: t(12, c: sub)),
      ]),
    ])),
  ]));
}

Widget route() => shell(6, 'Customer routes', actions: [chip('+ New route', on: true)], Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 360,
        child: Column(children: [
          for (final r in [('Monday: Main Bazar', '18 shops • Mon', 'Booker: Asif', true), ('Tuesday: Railway Road', '14 shops • Tue', 'Booker: Asif', false),
            ('Wednesday: Wanda', '22 shops • Wed, Sat', 'no booker', false), ('Thursday: Grid Station', '11 shops • Thu', 'Booker: Bilal', false)])
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: r.$4 ? const Color(0xFFEEF2FF) : Colors.white, borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: r.$4 ? indigo : line, width: r.$4 ? 1.6 : 1)),
              child: Row(children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: indigo.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
                    child: const Icon(Icons.alt_route_rounded, color: indigo)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, style: t(13.5, w: FontWeight.w700)), Text('${r.$2} • ${r.$3}', style: t(11.5, c: sub))])),
                const Icon(Icons.edit_rounded, size: 17, color: sub),
              ]),
            ),
        ]),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: panel(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            head('Monday: Main Bazar  •  shops in visit order', trailing: chip('+ Add shop', on: true)),
            Text('Hold and drag a shop to change its number. Changes save at once.', style: t(11.5, c: sub)),
            const SizedBox(height: 8),
            for (final (i, s) in [('Bismillah General Store', 'Rs 3,500'), ('Choudary Medical', 'Rs 0'), ('Al Madina Karyana', 'Rs 12,200'),
              ('Hafiz Bakers', 'Rs 1,800'), ('New Punjab Store', 'Rs 0'), ('Usman Traders', 'Rs 6,400'), ('Pak Mart', 'Rs 950')].indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)),
                child: Row(children: [
                  CircleAvatar(radius: 15, backgroundColor: indigo, child: Text('${i + 1}', style: t(13, w: FontWeight.w800, c: Colors.white))),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s.$1, style: t(13, w: FontWeight.w600))),
                  Text('Balance ${s.$2}', style: t(12, c: s.$2 == 'Rs 0' ? green : amber, w: FontWeight.w600)),
                  const SizedBox(width: 14),
                  const Icon(Icons.remove_circle_outline_rounded, size: 19, color: red),
                  const SizedBox(width: 10),
                  const Icon(Icons.drag_indicator_rounded, color: sub),
                ]),
              ),
          ]),
        ),
      ),
    ]));

void main() {
  setUpAll(loadFonts);
  testWidgets('pos style', (tester) async {
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(1440, 860) * 2;
    tester.view.devicePixelRatio = 2;
    for (final (n, w) in [('1-dashboard', dashboard()), ('2-new-sale', newSale()), ('3-reports', reports()), ('4-settings', settings()), ('5-route', route())]) {
      await tester.pumpWidget(w);
      await tester.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/pos_$n.png'));
    }
  });
}
