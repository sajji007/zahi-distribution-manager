import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../ui/widgets.dart' show ShellMenu;

import '../i18n.dart';
import '../state.dart';
import 'backup.dart';
import 'customers.dart';
import 'dashboard.dart';
import 'expenses.dart';
import 'field.dart';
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

  List<_Dest> _dests(AppState app) {
    bool can(String p) => app.can(p);
    if (app.isFieldDevice) {
      return [
        const _Dest('dashboard', Icons.today, FieldTodayScreen.new),
        if (can(Perm.salesCreate)) const _Dest('new_sale', Icons.point_of_sale, SaleScreen.new),
        if (can(Perm.recoveryCreate)) const _Dest('customers', Icons.people, CustomersScreen.new),
        if (can(Perm.ordersCreate)) const _Dest('book_order', Icons.assignment, _bookOrder),
        if (can(Perm.expensesCreate)) const _Dest('expenses', Icons.receipt_long, FieldExpenseScreen.new),
        if (can(Perm.closingSubmit)) const _Dest('closing', Icons.fact_check, FieldClosingScreen.new),
        const _Dest('sync', Icons.sync, SyncScreen.new),
        const _Dest('settings', Icons.settings, SettingsScreen.new),
      ];
    }
    return [
      if (can(Perm.reportsView)) const _Dest('dashboard', Icons.dashboard, DashboardScreen.new),
      if (can(Perm.salesCreate)) const _Dest('new_sale', Icons.point_of_sale, SaleScreen.new),
      if (can(Perm.customersView)) const _Dest('customers', Icons.people, CustomersScreen.new),
      if (can(Perm.productsView)) const _Dest('products', Icons.inventory_2, ProductsScreen.new),
      if (can(Perm.stockView)) const _Dest('stock', Icons.warehouse, StockScreen.new),
      if (can(Perm.purchasesManage)) const _Dest('purchases', Icons.shopping_cart, PurchasesScreen.new),
      if (can(Perm.ordersCreate) && app.moduleOn('orders')) const _Dest('orders', Icons.assignment, OrdersScreen.new),
      if ((can(Perm.loadingManage) || can(Perm.closingApprove)) && app.moduleOn('vehicles')) const _Dest('vehicles', Icons.local_shipping, VehiclesScreen.new),
      if (can(Perm.expensesCreate)) const _Dest('expenses', Icons.receipt_long, ExpensesScreen.new),
      if (can(Perm.waterManage) && app.moduleOn('water')) const _Dest('water', Icons.water_drop, WaterScreen.new),
      if (can(Perm.reportsView)) const _Dest('reports', Icons.bar_chart, ReportsScreen.new),
      if (can(Perm.routesManage) || can(Perm.staffManage) || can(Perm.schemesManage) || can(Perm.accountingView))
        const _Dest('manage', Icons.tune, ManageScreen.new),
      if (can(Perm.syncManage)) const _Dest('sync', Icons.sync, SyncScreen.new),
      if (can(Perm.backupManage)) const _Dest('backup', Icons.backup, BackupScreen.new),
      if (can(Perm.licenseManage)) const _Dest('license', Icons.verified, LicenseScreen.new),
      const _Dest('settings', Icons.settings, SettingsScreen.new),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final dests = _dests(app);
    if (index >= dests.length) index = 0;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final menu = ListView(children: [
      DrawerHeader(
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
          Text(app.db.setting('business_name') ?? context.tr('app_name'),
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          Text('${app.actor!.displayName} • ${app.actor!.roleName}', style: const TextStyle(color: Colors.white70)),
        ]),
      ),
      for (var i = 0; i < dests.length; i++)
        ListTile(
          key: Key('nav_${dests[i].key}'),
          leading: Icon(dests[i].icon),
          title: Text(context.tr(dests[i].key)),
          trailing: wide && shellShortcuts[dests[i].key] != null
              ? Text(shellShortcuts[dests[i].key]!.keyLabel, style: Theme.of(context).textTheme.labelSmall)
              : null,
          selected: i == index,
          onTap: () {
            setState(() => index = i);
            if (!wide) Navigator.of(context).maybePop();
          },
        ),
      const Divider(),
      ListTile(leading: const Icon(Icons.logout), title: Text(context.tr('logout')), onTap: app.logout),
    ]);
    final page = KeyedSubtree(key: ValueKey(dests[index].key), child: dests[index].page());
    final body = Column(children: [
      _LicenseBanner(state: app.license),
      Expanded(child: page),
    ]);
    if (wide) {
      return CallbackShortcuts(
        bindings: {
          for (var i = 0; i < dests.length; i++)
            if (shellShortcuts[dests[i].key] != null) SingleActivator(shellShortcuts[dests[i].key]!): () => setState(() => index = i),
          const SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true): app.logout,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(body: Row(children: [SizedBox(width: 250, child: Material(elevation: 1, child: menu)), Expanded(child: body)])),
        ),
      );
    }
    return Scaffold(
      key: _scaffold,
      drawer: Drawer(child: menu),
      body: ShellMenu(open: () => _scaffold.currentState?.openDrawer(), child: body),
    );
  }
}

class _LicenseBanner extends StatelessWidget {
  final LicenseState state;
  const _LicenseBanner({required this.state});
  @override
  Widget build(BuildContext context) {
    if (!state.readOnly && !state.expiringSoon && state.status != LicenseStatus.trial) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final bad = state.readOnly;
    return Material(
      color: bad ? cs.errorContainer : cs.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Icon(bad ? Icons.lock : Icons.info_outline, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(bad ? '${context.tr('read_only')}: ${state.message}' : state.message)),
          ]),
        ),
      ),
    );
  }
}
