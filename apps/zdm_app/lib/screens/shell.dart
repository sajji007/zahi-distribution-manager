import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../ui/zui.dart';

import '../i18n.dart';
import '../state.dart';
import 'backup.dart';
import 'cloud.dart';
import 'customers.dart';
import 'dashboard.dart';
import 'expenses.dart';
import 'field.dart';
import 'activity.dart';
import 'field_team.dart';
import 'hub.dart';
import 'office_view.dart';
import 'recovery_list.dart';
import 'returns.dart';
import 'supplier_dues.dart';
import 'insights.dart';
import 'license.dart';
import 'manage.dart';
import 'orders.dart';
import 'products.dart';
import 'purchases.dart';
import 'reports.dart';
import 'sale.dart';
import 'settings.dart';
import 'stock.dart';
import 'sync.dart';
import 'vehicles.dart';
import 'water.dart';

Widget _bookOrder() => const SaleScreen(orderMode: true);
Widget _suppliers() => const PurchasesScreen(show: 'suppliers');
Widget _supplierPays() => const PurchasesScreen(show: 'payments');

class _Dest {
  final String key;
  final IconData icon;
  final Widget Function() page;
  const _Dest(this.key, this.icon, this.page);
}

/// Main frame after login: side menu on wide screens (Windows), drawer on
/// phones. Each user sees only what their role and the license allow.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

/// Windows keyboard shortcuts: F1 dashboard, F2 new sale, F3 customers,
/// F4 products, F5 stock, F6 orders, F7 reports, F8 sync, F9 backup.
const shellShortcuts = <String, LogicalKeyboardKey>{
  'dashboard': LogicalKeyboardKey.f1,
  'new_sale': LogicalKeyboardKey.f2,
  'customers': LogicalKeyboardKey.f3,
  'products': LogicalKeyboardKey.f4,
  'stock': LogicalKeyboardKey.f5,
  'orders': LogicalKeyboardKey.f6,
  'reports': LogicalKeyboardKey.f7,
  'sync': LogicalKeyboardKey.f8,
  'backup': LogicalKeyboardKey.f9,
};

class _ShellState extends State<Shell> {
  int index = 0;
  final _scaffold = GlobalKey<ScaffoldState>();

  /// Office menu groups: the main menu shows only these; each opens its
  /// pages inside (a group with one page opens that page directly).
  static const _groups = <(String, IconData, List<String>)>[
    ('dashboard', Icons.dashboard, ['dashboard']),
    ('new_sale', Icons.point_of_sale, ['new_sale']),
    ('hub_customers', Icons.people, ['customers', 'return_sale', 'recovery_list', 'route']),
    ('hub_goods', Icons.inventory_2, ['products', 'stock', 'purchases', 'suppliers', 'supplier_pays', 'water']),
    ('hub_delivery', Icons.local_shipping, ['orders', 'dispatch', 'vehicles', 'team_today']),
    ('hub_money', Icons.account_balance_wallet, ['expenses', 'staff_pay', 'supplier_dues']),
    ('hub_reports', Icons.bar_chart, ['reports', 'insights', 'activity']),
    ('hub_settings', Icons.settings, ['settings', 'manage', 'sync', 'zdm_cloud', 'backup', 'license']),
  ];

  /// Page to open inside a group after a shortcut or a quick button.
  String? _open;
  int _openSeq = 0;

  /// Pages this user can open.
  List<_Dest> _shown(AppState app) {
    // Pages the owner switched off in Settings > Features are hidden.
    // On the owner phone's office copy, backup, license, phones and cloud
    // stay on the office PC.
    const pcOnly = {'backup', 'license', 'sync', 'zdm_cloud'};
    return _pages(app).where((p) => app.core.setup.featureOn(const {'suppliers', 'supplier_pays'}.contains(p.key) ? 'purchases' : p.key) && !(app.officeView && pcOnly.contains(p.key))).toList();
  }

  List<_Dest> _dests(AppState app) {
    final pages = _shown(app);
    if (app.isFieldDevice) return pages;
    final out = <_Dest>[];
    for (final (key, icon, keys) in _groups) {
      final kids = [for (final k in keys) ...pages.where((p) => p.key == k)];
      if (kids.isEmpty) continue;
      if (kids.length == 1) {
        out.add(kids.single);
        continue;
      }
      final open = kids.any((k) => k.key == _open) ? _open : null;
      out.add(_Dest(key, icon, () => HubPage(
            key: ValueKey('$key:$open:$_openSeq'),
            title: context.tr(key),
            open: open,
            items: [for (final k in kids) HubItem(k.key, k.icon, k.page)],
          )));
    }
    return out;
  }

  /// The group that holds page [key] (or the page itself at top level).
  int _indexFor(List<_Dest> dests, String key) {
    final direct = dests.indexWhere((d) => d.key == key);
    if (direct >= 0) return direct;
    for (final (g, _, keys) in _groups) {
      if (keys.contains(key)) return dests.indexWhere((d) => d.key == g);
    }
    return -1;
  }

  List<_Dest> _pages(AppState app) {
    bool can(String p) => app.can(p);
    if (app.isFieldDevice) {
      // Owner/admin phone: the office screens (view only) come first, and
      // the van/driver pages show only when the phone has a vehicle.
      final boss = can(Perm.totalsView);
      final van = app.device.vehicleId != null;
      return [
        if (boss) const _Dest('office', Icons.business_center_rounded, OfficeViewScreen.new),
        const _Dest('dashboard', Icons.today, FieldTodayScreen.new),
        if (can(Perm.visitsCreate) && (!boss || van)) const _Dest('my_route', Icons.route, RouteVisitsScreen.new),
        if (can(Perm.deliveryRun) && (!boss || van)) const _Dest('my_deliveries', Icons.local_shipping, MyDeliveriesScreen.new),
        if (can(Perm.salesCreate)) const _Dest('new_sale', Icons.point_of_sale, SaleScreen.new),
        if (can(Perm.recoveryCreate)) const _Dest('customers', Icons.people, CustomersScreen.new),
        if (can(Perm.ordersCreate)) const _Dest('book_order', Icons.assignment, _bookOrder),
        if (can(Perm.expensesCreate)) const _Dest('expenses', Icons.receipt_long, FieldExpenseScreen.new),
        if (can(Perm.closingSubmit) && (!boss || van)) const _Dest('closing', Icons.fact_check, FieldClosingScreen.new),
        const _Dest('sync', Icons.sync, SyncScreen.new),
        const _Dest('settings', Icons.settings, SettingsScreen.new),
      ];
    }
    return [
      if (can(Perm.reportsView)) const _Dest('dashboard', Icons.dashboard, DashboardScreen.new),
      if (can(Perm.salesCreate)) const _Dest('new_sale', Icons.point_of_sale, SaleScreen.new),
      if (can(Perm.customersView)) const _Dest('customers', Icons.people, CustomersScreen.new),
      if (can(Perm.salesReturn)) const _Dest('return_sale', Icons.assignment_return, SalesReturnScreen.new),
      if (can(Perm.productsView)) const _Dest('products', Icons.inventory_2, ProductsScreen.new),
      if (can(Perm.stockView)) const _Dest('stock', Icons.warehouse, StockScreen.new),
      if (can(Perm.purchasesManage)) const _Dest('purchases', Icons.shopping_cart, PurchasesScreen.new),
      // Shown on their own, not hidden in a tab of Purchases.
      if (can(Perm.purchasesManage)) const _Dest('suppliers', Icons.factory, _suppliers),
      if (can(Perm.purchasesManage)) const _Dest('supplier_pays', Icons.payments, _supplierPays),
      if (can(Perm.ordersCreate) && app.moduleOn('orders')) const _Dest('orders', Icons.assignment, OrdersScreen.new),
      if (can(Perm.dispatchManage) && app.moduleOn('orders')) const _Dest('dispatch', Icons.alt_route, DispatchScreen.new),
      if ((can(Perm.loadingManage) || can(Perm.closingApprove)) && app.moduleOn('vehicles')) const _Dest('vehicles', Icons.local_shipping, VehiclesScreen.new),
      if (can(Perm.routesManage)) const _Dest('route', Icons.alt_route, RoutesScreen.new),
      if (can(Perm.reportsView) && can(Perm.recoveryCreate) && can(Perm.balanceView)) const _Dest('recovery_list', Icons.savings, RecoveryListScreen.new),
      if (can(Perm.teamView)) const _Dest('team_today', Icons.groups, TeamTodayScreen.new),
      if (can(Perm.reportsView)) const _Dest('activity', Icons.history, ActivityScreen.new),
      if (can(Perm.expensesCreate)) const _Dest('expenses', Icons.receipt_long, ExpensesScreen.new),
      if (can(Perm.staffManage)) const _Dest('staff_pay', Icons.badge, StaffScreen.new),
      if (can(Perm.purchasesManage)) const _Dest('supplier_dues', Icons.event_note, SupplierDuesScreen.new),
      if (can(Perm.waterManage) && app.moduleOn('water')) const _Dest('water', Icons.water_drop, WaterScreen.new),
      if (can(Perm.reportsView)) const _Dest('insights', Icons.insights, InsightsScreen.new),
      if (can(Perm.reportsView)) const _Dest('reports', Icons.bar_chart, ReportsScreen.new),
      if (can(Perm.routesManage) || can(Perm.staffManage) || can(Perm.schemesManage) || can(Perm.accountingView))
        const _Dest('manage', Icons.tune, ManageScreen.new),
      if (can(Perm.syncManage)) const _Dest('sync', Icons.sync, SyncScreen.new),
      if (can(Perm.cloudManage) || app.cloud.linked && can(Perm.syncManage)) const _Dest('zdm_cloud', Icons.cloud, CloudScreen.new),
      if (can(Perm.backupManage)) const _Dest('backup', Icons.backup, BackupScreen.new),
      if (can(Perm.licenseManage)) const _Dest('license', Icons.verified, LicenseScreen.new),
      const _Dest('settings', Icons.settings, SettingsScreen.new),
    ];
  }

  /// -1 shows the "More" page on phones.
  bool _more = false;

  void _go(List<_Dest> dests, String key) {
    final i = _indexFor(dests, key);
    if (i >= 0) {
      setState(() {
        index = i;
        _more = false;
        _open = dests[i].key == key ? null : key;
        _openSeq++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final dests = _dests(app);
    if (index >= dests.length) index = 0;
    final width = MediaQuery.sizeOf(context).width;
    // Tablets in landscape get the side menu too; it is narrower there.
    final wide = width >= 840;
    final page = KeyedSubtree(key: ValueKey(dests[index].key), child: dests[index].page());
    final shown = {for (final p in _shown(app)) p.key};
    final nav = ShellNav(go: (k) => _go(dests, k), has: (k) => dests.any((d) => d.key == k) || shown.contains(k), child: page);
    if (wide) {
      final body = Column(children: [if (!app.viewOnly) _LicenseBanner(state: app.license), Expanded(child: nav)]);
      return CallbackShortcuts(
        bindings: {
          for (var i = 0; i < dests.length; i++)
            if (shellShortcuts[dests[i].key] != null) SingleActivator(shellShortcuts[dests[i].key]!): () => setState(() => index = i),
          for (final e in shellShortcuts.entries)
            if (!dests.any((d) => d.key == e.key) && _indexFor(dests, e.key) >= 0) SingleActivator(e.value): () => _go(dests, e.key),
          const SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true): app.logout,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: Row(children: [
              SizedBox(width: Z.compact ? 210 : width >= 1200 ? 256 : 224, child: _Sidebar(dests: dests, index: index, onPick: (i) => setState(() {
                index = i;
                _open = null;
                _openSeq++;
              }))),
              Expanded(child: body),
            ]),
          ),
        ),
      );
    }

    // Phone: bottom bar with the main pages, a big orange New Sale button
    // in the middle, and everything else on the More page.
    bool has(String k) => dests.any((d) => d.key == k);
    final mainKeys = app.isFieldDevice
        ? has('office')
            ? ['office', 'dashboard', 'customers']
            : ['dashboard', has('my_route') ? 'my_route' : 'customers', has('my_deliveries') ? 'my_deliveries' : 'book_order']
        : ['dashboard', has('hub_goods') ? 'hub_goods' : 'products', has('hub_customers') ? 'hub_customers' : 'customers'];
    final tabs = [for (final k in mainKeys) if (dests.any((d) => d.key == k)) dests.firstWhere((d) => d.key == k)];
    final sale = dests.where((d) => d.key == 'new_sale').firstOrNull;
    final current = dests[index].key;
    final body = _more
        ? _MorePage(
            dests: dests,
            onPick: (i) => setState(() {
              index = i;
              _more = false;
              _open = null;
              _openSeq++;
            }),
          )
        : nav;
    return PopScope(
      canPop: !_more && index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() {
            _more = false;
            index = 0;
          });
        }
      },
      child: Scaffold(
        key: _scaffold,
        body: Column(children: [
          if (!app.viewOnly) _LicenseBanner(state: app.license),
          Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: KeyedSubtree(key: ValueKey(_more ? '_more' : current), child: body))),
        ]),
        // While typing the page gets the room, not the menu.
        bottomNavigationBar: Z.compact && MediaQuery.viewInsetsOf(context).bottom > 0 ? null : _BottomBar(
          items: [
            for (final t in tabs)
              _NavItem(t.key, t.icon, context.tr(t.key == 'dashboard' && !app.isFieldDevice ? 'home' : t.key == 'hub_goods' ? 'stock' : t.key),
                  !_more && current == t.key,
                  () => _go(dests, t.key)),
            _NavItem('more', Icons.grid_view_rounded, context.tr('more'), _more || !tabs.any((t) => t.key == current) && current != 'new_sale',
                () => setState(() => _more = true)),
          ],
          fab: sale == null
              ? null
              : _NavItem('new_sale', Icons.add_shopping_cart_rounded, context.tr('new_sale'), !_more && current == 'new_sale', () => _go(dests, 'new_sale')),
        ),
      ),
    );
  }
}

/// Lets a page open another page of the main frame (for example the
/// dashboard's quick buttons). Outside the frame it does nothing.
class ShellNav extends InheritedWidget {
  final void Function(String key) go;
  final bool Function(String key) has;
  const ShellNav({super.key, required this.go, required this.has, required super.child});
  static ShellNav? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellNav>();
  @override
  bool updateShouldNotify(ShellNav old) => false;
}

class _Sidebar extends StatelessWidget {
  final List<_Dest> dests;
  final int index;
  final ValueChanged<int> onPick;
  const _Sidebar({required this.dests, required this.index, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final logo = companyLogo(app.db);
    // White, or dark on the PC (his pick, after 1.4.23); the open page is marked.
    final menu = Z.darkMenu;
    final fg = menu != null ? Colors.white : Z.text(context);
    return Container(
      decoration: BoxDecoration(color: menu?.$1 ?? Z.card(context), border: BorderDirectional(end: BorderSide(color: Z.lineOf(context)))),
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
            child: Row(children: [
              logo == null
                  ? AppLogo(key: ValueKey(Z.current), size: 44)
                  : ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(logo, width: 44, height: 44, fit: BoxFit.contain)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(app.businessName.isEmpty ? context.tr('app_name') : app.businessName,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: Z.compact ? 14 : 15.5, color: fg)),
                  Text('Zahi Distribution', style: TextStyle(color: fg.withValues(alpha: Z.compact ? .65 : .85), fontSize: 11.5)),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 6), children: [
              for (var i = 0; i < dests.length; i++) _item(context, i),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: fg.withValues(alpha: menu != null ? .1 : .05), borderRadius: BorderRadius.circular(Z.compact ? 8 : 14)),
            child: Row(children: [
              LetterAvatar(app.actor!.displayName, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(app.actor!.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
                  Text(app.actor!.roleName, style: TextStyle(color: fg.withValues(alpha: Z.compact ? .65 : .85), fontSize: 11.5)),
                ]),
              ),
              IconButton(
                key: const Key('nav_logout'),
                tooltip: '${context.tr('logout')} (Ctrl+Shift+L)',
                onPressed: app.logout,
                icon: Icon(Icons.logout_rounded, color: menu != null ? const Color(0xFFFCA5A5) : Z.red),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _item(BuildContext context, int i) {
    final d = dests[i];
    final on = i == index;
    final key = shellShortcuts[d.key];
    final c = Z.compact;
    final menu = Z.darkMenu;
    final idle = menu != null ? Colors.white70 : Z.sub(context);
    final fg = on ? (c ? Z.accent(context) : Colors.white) : menu != null ? Colors.white : Z.text(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: c ? 1 : 2),
      child: Container(
        decoration: on
            ? BoxDecoration(color: c ? Z.softOf(context) : menu?.$2 ?? Z.g2, borderRadius: BorderRadius.circular(c ? 8 : 12))
            : null,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('nav_${d.key}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => onPick(i),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: c ? 7 : 10),
              child: Row(children: [
                Icon(d.icon, size: c ? 19 : 21, color: on ? fg : idle),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(context.tr(d.key),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: on ? FontWeight.w700 : c ? FontWeight.w500 : FontWeight.w600, fontSize: c ? 13 : null, color: fg)),
                ),
                if (key != null) KeyHint(key.keyLabel, color: on ? fg : idle),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final String key;
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback tap;
  const _NavItem(this.key, this.icon, this.label, this.on, this.tap);
}

class _BottomBar extends StatelessWidget {
  final List<_NavItem> items;
  final _NavItem? fab;
  const _BottomBar({required this.items, this.fab});

  @override
  Widget build(BuildContext context) {
    if (Z.compact) {
      // Phone: flat white bar, New Sale is a normal tab in the middle.
      final tabs = <Widget>[for (final it in items) Expanded(child: _flat(context, it))];
      if (fab != null) tabs.insert(tabs.length ~/ 2, Expanded(child: _flat(context, fab!, strong: true)));
      return Container(
        decoration: BoxDecoration(color: Z.card(context), border: Border(top: BorderSide(color: Z.lineOf(context)))),
        child: SafeArea(top: false, child: SizedBox(height: 56, child: Row(children: tabs))),
      );
    }
    final all = <Widget>[for (final it in items) Expanded(child: _tab(context, it))];
    if (fab != null) all.insert(all.length ~/ 2, const Expanded(child: SizedBox()));
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 100,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            height: 70,
            child: Container(
              decoration: BoxDecoration(color: Z.card(context), borderRadius: BorderRadius.circular(26), boxShadow: Z.shadow(context, strength: 1.4)),
              child: Row(children: all),
            ),
          ),
          if (fab != null) Positioned(left: 0, right: 0, top: 0, child: Center(child: _fab(context, fab!))),
        ]),
      ),
    );
  }

  Widget _flat(BuildContext context, _NavItem it, {bool strong = false}) {
    final c = it.on || strong ? (strong ? Z.o2 : Z.accent(context)) : Z.sub(context);
    return InkWell(
      key: Key('nav_${it.key}'),
      onTap: it.tap,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(it.icon, size: strong ? 24 : 21, color: c),
        const SizedBox(height: 2),
        // Whole word, shrunk to fit (no "Custo..." on big phone fonts).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(it.label,
                maxLines: 1,
                style: TextStyle(fontSize: 10.5, fontWeight: it.on || strong ? FontWeight.w700 : FontWeight.w500, color: c)),
          ),
        ),
      ]),
    );
  }

  Widget _tab(BuildContext context, _NavItem it) => InkWell(
        key: Key('nav_${it.key}'),
        borderRadius: BorderRadius.circular(20),
        onTap: it.tap,
        child: SizedBox(
          height: 70,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(color: it.on ? Z.softOf(context) : Colors.transparent, borderRadius: BorderRadius.circular(999)),
              child: Icon(it.icon, size: 23, color: it.on ? Z.accent(context) : Z.sub(context)),
            ),
            const SizedBox(height: 3),
            Text(it.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: it.on ? FontWeight.w700 : FontWeight.w500, color: it.on ? Z.accent(context) : Z.sub(context))),
          ]),
        ),
      );

  Widget _fab(BuildContext context, _NavItem it) => GestureDetector(
        key: Key('nav_${it.key}'),
        onTap: it.tap,
        child: SizedBox(
          width: 84,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Z.bgOf(context), width: 5)),
              child: Chip3D(icon: it.icon, colors: Z.orange, size: 58, radius: 29, iconSize: 27),
            ),
            const SizedBox(height: 2),
            Text(it.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: it.on ? Z.o2 : Z.sub(context))),
          ]),
        ),
      );
}

/// Phone "More" page: every other part of the app as big coloured tiles.
class _MorePage extends StatelessWidget {
  final List<_Dest> dests;
  final ValueChanged<int> onPick;
  const _MorePage({required this.dests, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
          Text(context.tr('more'), style: TextStyle(fontSize: Z.compact ? 18 : 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (Z.compact) ...[
            // Phone: one small line for who is signed in.
            Row(children: [
              LetterAvatar(app.actor!.displayName, size: 34, colors: Z.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${app.actor!.displayName} • ${app.actor!.roleName}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
            ]),
            const SizedBox(height: 10),
            // A plain list: one row each, nothing overlaps.
            ZCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (var i = 0; i < dests.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 52, color: Z.lineOf(context)),
                  _ListRow(key: Key('more_${dests[i].key}'), icon: dests[i].icon, tone: i, label: context.tr(dests[i].key), onTap: () => onPick(i)),
                ],
                Divider(height: 1, indent: 52, color: Z.lineOf(context)),
                _ListRow(key: const Key('more_logout'), icon: Icons.logout_rounded, tone: 6, label: context.tr('logout'), onTap: app.logout, chevron: false),
              ]),
            ),
          ]
          else ...[
          ZCard(
            gradient: Z.grad(Z.green),
            child: Row(children: [
              LetterAvatar(app.actor!.displayName, size: 52, colors: Z.orange),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(app.actor!.displayName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                  Text('${app.actor!.roleName} • ${app.businessName}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth > 520 ? 4 : 3;
            final w = (c.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (var i = 0; i < dests.length; i++)
                SizedBox(
                  width: w,
                  child: ZCard(
                    key: Key('more_${dests[i].key}'),
                    padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
                    onTap: () => onPick(i),
                    child: Column(children: [
                      Chip3D(icon: dests[i].icon, colors: Z.chip(i), size: 50),
                      const SizedBox(height: 9),
                      Text(context.tr(dests[i].key),
                          textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                    ]),
                  ),
                ),
            ]);
          }),
          const SizedBox(height: 16),
          ZCard(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ZRow(
              key: const Key('more_logout'),
              leading: Chip3D(icon: Icons.logout_rounded, colors: Z.chip(6), size: 40),
              title: context.tr('logout'),
              divider: false,
              onTap: app.logout,
            ),
          ),
          ],
        ]),
      ),
    );
  }
}

/// The ZDM app mark: a green 3D tile with a box and an orange arrow.
class AppLogo extends StatelessWidget {
  final double size;
  const AppLogo({super.key, this.size = 56});
  @override
  Widget build(BuildContext context) => Chip3D(
        size: size,
        child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.inventory_2_rounded, color: Colors.white, size: size * .52),
          Positioned(
            right: size * .1,
            bottom: size * .1,
            child: Container(
              width: size * .3,
              height: size * .3,
              decoration: BoxDecoration(gradient: Z.grad(Z.orange), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: size * .03)),
              child: Icon(Icons.arrow_forward_rounded, color: Colors.white, size: size * .2),
            ),
          ),
        ]),
      );
}

class _LicenseBanner extends StatelessWidget {
  final LicenseState state;
  const _LicenseBanner({required this.state});
  @override
  Widget build(BuildContext context) {
    if (!state.readOnly && !state.expiringSoon && state.status != LicenseStatus.trial) return const SizedBox.shrink();
    final bad = state.readOnly;
    return SafeArea(
      bottom: false,
      child: Container(
        margin: EdgeInsets.fromLTRB(Z.compact ? 8 : 12, Z.compact ? 4 : 8, Z.compact ? 8 : 12, 0),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: Z.compact ? 6 : 10),
        decoration: BoxDecoration(
          color: bad ? const Color(0xFFFEE2E2) : const Color(0xFFFFEDD5),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          Icon(bad ? Icons.lock : Icons.info_outline, size: 18, color: bad ? Z.red : Z.o2),
          const SizedBox(width: 8),
          Expanded(
            child: Text(bad ? '${context.tr('read_only')}: ${state.message}' : state.message,
                style: TextStyle(color: bad ? const Color(0xFF991B1B) : const Color(0xFF9A3412), fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        ]),
      ),
    );
  }
}

/// Phone list row: small coloured icon, one-line name, chevron.
class ListRowTile extends StatelessWidget {
  final IconData icon;
  final int tone;
  final String label;
  final String? hint;
  final VoidCallback onTap;
  final bool chevron;
  const ListRowTile({super.key, required this.icon, required this.tone, required this.label, this.hint, required this.onTap, this.chevron = true});
  @override
  Widget build(BuildContext context) {
    final c = Z.chip(tone + 1).last;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: c.withValues(alpha: .13), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 17, color: c),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              if (hint != null)
                Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 11.5)),
            ]),
          ),
          if (chevron) Icon(Icons.chevron_right_rounded, size: 20, color: Z.sub(context)),
        ]),
      ),
    );
  }
}

typedef _ListRow = ListRowTile;
