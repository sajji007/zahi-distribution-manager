import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import 'staff_khata.dart';
import '../ui/zui.dart';
import '../ui/widgets.dart';
import 'activity.dart';
import '../ui/documents.dart' show openWhatsApp, showDocument, printRouteList;

/// Office setup that changes less often: routes, staff, schemes and the
/// chart of accounts. Every action goes through the core services, which
/// check permissions and keep the audit trail.
class ManageScreen extends StatelessWidget {
  const ManageScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final tabs = <(String, Widget)>[
      if (app.can(Perm.routesManage)) ('Routes', const _RoutesTab()),
      if (app.can(Perm.staffManage)) ('Staff', const _StaffTab()),
      if (app.can(Perm.schemesManage)) ('Schemes', const _SchemesTab()),
      if (app.can(Perm.accountingView)) ('Accounts', const _AccountsTab()),
    ];
    if (tabs.isEmpty) return PageFrame(title: 'Manage', body: EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined));
    return DefaultTabController(
      length: tabs.length,
      child: PageFrame(
        title: 'Manage',
        body: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(text: t.$1)])),
          Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
        ]),
      ),
    );
  }
}

/// Routes as their own screen in the menu: add, edit, close a route, and
/// put customers on it in visit order.
class RoutesScreen extends StatelessWidget {
  const RoutesScreen({super.key});
  @override
  Widget build(BuildContext context) => PageFrame(title: context.tr('route'), body: const _RoutesTab());
}

String _days(String d) {
  const n = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  if (d.isEmpty) return 'Every day';
  return d.split(',').map((x) => n[int.parse(x)]).join(', ');
}

// ---------------------------------------------------------------- routes

class _RoutesTab extends StatefulWidget {
  const _RoutesTab();
  @override
  State<_RoutesTab> createState() => _RoutesTabState();
}

class _RoutesTabState extends State<_RoutesTab> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final routes = core.routes.routes();
    final today = core.ctx.today();
    final planned = core.routes.plannedFor(today).map((r) => r['id']).toSet();
    final staff = {for (final s in core.staff.all()) s['id']: s['name']};
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
          key: const Key('add_route'),
          onPressed: () async {
            final id = await _routeForm(context);
            if (id == null || !context.mounted) return;
            setState(() {});
            final r = core.routes.routes().where((x) => x['id'] == id).firstOrNull;
            if (r != null) _openShops(context, r);
          },
          icon: const Icon(Icons.add_road),
          label: const Text('Route')),
      body: routes.isEmpty
          ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
          : ListView(children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('Customer routes: tap a route to see its shops in visit order 1, 2, 3 and add or move shops.'),
              ),
              // Customers with no route yet; move each to a route from here.
              ListTile(
                key: const Key('route_general'),
                leading: const Icon(Icons.groups_rounded),
                title: const Text('General (no route)'),
                subtitle: Text('${core.customers.listFor(app.actor!).where((c) => c['route_id'] == null).length} shops • put them on a route'),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const _GeneralRoute())))
                    .then((_) => setState(() {})),
              ),
              for (final r in routes)
                ListTile(
                  leading: Icon(Icons.alt_route, color: planned.contains(r['id']) ? Colors.green : null),
                  title: Text(r['name'] as String),
                  subtitle: Text('${core.routes.routeCustomers(r['id'] as String).length} shops • ${_days(r['visit_days'] as String)}'
                      '${staff[r['salesman_id']] != null ? ' • booker: ${staff[r['salesman_id']]}' : ''}'
                      '${planned.contains(r['id']) ? ' • due today' : ''}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      key: Key('sheet_route_${r['name']}'),
                      tooltip: 'Route sheet',
                      icon: const Icon(Icons.receipt_long_rounded),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AppScope(state: app, child: RouteSheetScreen(routeId: r['id'] as String, name: r['name'] as String)))),
                    ),
                    IconButton(
                      key: Key('edit_route_${r['name']}'),
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit),
                      onPressed: () async {
                        if (await _routeForm(context, existing: r) != null) setState(() {});
                      },
                    ),
                  ]),
                  onTap: () => _openShops(context, r),
                ),
            ]),
    );
  }

  void _openShops(BuildContext context, DbRow r) {
    final app = AppScope.read(context);
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: _RouteCustomers(route: r))))
        .then((_) => setState(() {}));
  }

  /// Returns the route id when saved, '' when closed, null when cancelled.
  Future<String?> _routeForm(BuildContext context, {DbRow? existing}) async {
    final app = AppScope.read(context);
    final core = app.core;
    final e = existing;
    String m(String k) => e == null || (e[k] as int? ?? 0) == 0 ? '' : Money.format(e[k] as int, symbol: false);
    final name = TextEditingController(text: e?['name'] as String?);
    final target = TextEditingController(text: m('monthly_sales_target'));
    final recTarget = TextEditingController(text: m('monthly_recovery_target'));
    final days = <int>{
      if (e != null && (e['visit_days'] as String).isNotEmpty) ...(e['visit_days'] as String).split(',').map(int.parse),
    };
    String? salesman = e?['salesman_id'] as String?;
    String? vehicle = e?['vehicle_id'] as String?;
    // Any staff member can run a route (booker, salesman, manager).
    final salesmen = core.staff.all();
    final vehicles = core.vehicles.all();
    final ok = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text(e == null ? 'New route' : 'Edit route'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(key: const Key('route_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  initialValue: salesman,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Booker / salesman (optional)'),
                  items: [const DropdownMenuItem(value: null, child: Text('-')), for (final s in salesmen) DropdownMenuItem(value: s['id'] as String, child: Text(s['name'] as String))],
                  onChanged: (v) => set(() => salesman = v),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  initialValue: vehicle,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vehicle (optional)'),
                  items: [const DropdownMenuItem(value: null, child: Text('-')), for (final v in vehicles) DropdownMenuItem(value: v['id'] as String, child: Text(v['number'] as String))],
                  onChanged: (v) => set(() => vehicle = v),
                ),
                const SizedBox(height: 8),
                const Align(alignment: AlignmentDirectional.centerStart, child: Text('Visit days (none = every day)')),
                Wrap(spacing: 4, children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(label: Text(_days('$d')), selected: days.contains(d), onSelected: (on) => set(() => on ? days.add(d) : days.remove(d))),
                ]),
                MoneyField(controller: target, label: 'Monthly sales target'),
                MoneyField(controller: recTarget, label: 'Monthly recovery target'),
              ]),
            ),
          ),
          actions: [
            if (e != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () async {
                  if (!await confirm(c, 'Delete route ${e['name']}? Its customers stay, in General (no route).') || !c.mounted) return;
                  final r = guarded(c, () => core.db.tx(() {
                        core.db.exec('UPDATE customers SET route_id = NULL, rev = rev + 1 WHERE route_id = ?', [e['id']]);
                        core.routes.updateRoute(app.actor!, e['id'] as String, {'active': 0});
                        return true;
                      }));
                  if (r != null) Navigator.pop(c, '');
                },
                child: const Text('Delete route'),
              ),
            OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('route_save'),
              onPressed: () {
                final r = guarded(c, () {
                  if (e == null) return null;
                  core.routes.updateRoute(app.actor!, e['id'] as String, {
                    'name': name.text.trim(), 'salesman_id': salesman, 'vehicle_id': vehicle,
                    'visit_days': (days.toList()..sort()).join(','), 'monthly_sales_target': paisa(target),
                    'monthly_recovery_target': paisa(recTarget),
                  });
                  return e['id'] as String;
                }) ?? (e != null ? null : guarded(c, () => core.routes.createRoute(app.actor!, name: name.text, salesmanId: salesman, vehicleId: vehicle,
                    visitDays: (days.toList()..sort()).join(','), monthlyTarget: paisa(target), recoveryTarget: paisa(recTarget))));
                if (r != null) Navigator.pop(c, r);
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    return ok;
  }
}

class _GeneralRoute extends StatefulWidget {
  const _GeneralRoute();
  @override
  State<_GeneralRoute> createState() => _GeneralRouteState();
}

class _GeneralRouteState extends State<_GeneralRoute> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final list = core.customers.listFor(app.actor!).where((c) => c['route_id'] == null).toList();
    final routes = core.routes.routes();
    return PageFrame(
      title: 'General (no route)',
      body: list.isEmpty
          ? const Center(child: Text('Every customer is on a route.'))
          : ListView(children: [
              for (final c in list)
                ListTile(
                  title: Text(c['name'] as String),
                  subtitle: Text([c['mobile'], c['address']].where((e) => e != null && '$e'.isNotEmpty).join(' • ')),
                  trailing: routes.isEmpty
                      ? const Text('Make a route first')
                      : PopupMenuButton<String>(
                          key: Key('move_${c['id']}'),
                          tooltip: 'Put on a route',
                          icon: const Icon(Icons.alt_route_rounded),
                          itemBuilder: (_) => [for (final r in routes) PopupMenuItem(value: r['id'] as String, child: Text('${r['name']}'))],
                          onSelected: (rid) {
                            final shops = core.routes.routeCustomers(rid);
                            guarded(context, () {
                              core.routes.setVisitSequence(app.actor!, rid, [for (final s in shops) s['id'] as String, c['id'] as String]);
                              return true;
                            }, success: '${c['name']} is shop ${shops.length + 1} on the route');
                            setState(() {});
                          },
                        ),
                ),
            ]),
    );
  }
}

class _RouteCustomers extends StatefulWidget {
  final DbRow route;
  const _RouteCustomers({required this.route});
  @override
  State<_RouteCustomers> createState() => _RouteCustomersState();
}

class _RouteCustomersState extends State<_RouteCustomers> {
  List<DbRow>? order;

  // Every change is saved at once, so nothing is lost on leaving the page.
  void _save(List<DbRow> list) {
    final app = AppScope.read(context);
    guarded(context, () {
      app.core.routes.setVisitSequence(app.actor!, widget.route['id'] as String, [for (final c in list) c['id'] as String]);
      return true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final rid = widget.route['id'] as String;
    final list = order ??= [...core.routes.routeCustomers(rid)];
    return PageFrame(
      title: '${widget.route['name']}: shops in visit order',
      body: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('route_add_shop'),
          icon: const Icon(Icons.add_business),
          label: const Text('Add shop'),
          onPressed: () async {
            final c = await pickRow(context, context.tr('customer'),
                core.customers.listFor(app.actor!).where((c) => !list.any((x) => x['id'] == c['id'])).toList(),
                (r) => '${r['name']}${r['route_id'] != null && r['route_id'] != rid ? ' (on another route)' : ''}');
            if (c == null) return;
            setState(() => list.add(c));
            _save(list);
          },
        ),
        body: list.isEmpty
            ? const Center(child: Text('No shops on this route yet. Tap Add shop.'))
            : ReorderableListView(
                padding: const EdgeInsets.only(bottom: 80),
                header: const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text('Hold and drag a shop to change its number.'),
                ),
                onReorder: (a, b) {
                  setState(() {
                    if (b > a) b--;
                    list.insert(b, list.removeAt(a));
                  });
                  _save(list);
                },
                children: [
                  for (var i = 0; i < list.length; i++)
                    ListTile(
                      key: ValueKey(list[i]['id']),
                      leading: CircleAvatar(child: Text('${i + 1}')),
                      title: Text(list[i]['name'] as String),
                      subtitle: Text('${list[i]['address'] ?? ''}'),
                      trailing: IconButton(
                        key: Key('route_remove_$i'),
                        tooltip: 'Remove from route',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () {
                          setState(() => list.removeAt(i));
                          _save(list);
                        },
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

// ----------------------------------------------------------------- staff

/// Staff in the Money menu: salaries, money given and each one's khata.
class StaffScreen extends StatelessWidget {
  const StaffScreen({super.key});
  @override
  Widget build(BuildContext context) => PageFrame(title: context.tr('staff_pay'), body: const _StaffTab());
}

class _StaffTab extends StatefulWidget {
  const _StaffTab();
  @override
  State<_StaffTab> createState() => _StaffTabState();
}

class _StaffTabState extends State<_StaffTab> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final today = core.ctx.today();
    final att = {
      for (final r in app.db.query('SELECT staff_id, status FROM attendance WHERE date = ?', [today])) r['staff_id']: r['status']
    };
    final staff = core.staff.all();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
          key: const Key('add_staff'),
          onPressed: () async {
            if (await _staffForm(context)) setState(() {});
          },
          icon: const Icon(Icons.person_add),
          label: const Text('Staff')),
      body: staff.isEmpty
          ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
          : ListView(padding: const EdgeInsets.only(bottom: 90), children: [
              for (final s in staff)
                ListTile(
                  key: Key('staff_${s['name']}'),
                  title: Text('${s['name']} (${s['kind']})'),
                  subtitle: Text('Salary ${rs(s['salary_monthly'])} • ${staffBalanceText(core.staff.khataBalance(s['id'] as String))}'
                      ' • today: ${att[s['id']] ?? 'not marked'}'),
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => AppScope(state: app, child: StaffKhataScreen(staffId: s['id'] as String))));
                    if (mounted) setState(() {});
                  },
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) => _act(context, s, v).then((_) => setState(() {})),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'present', child: Text('Mark present today')),
                      PopupMenuItem(value: 'absent', child: Text('Mark absent today')),
                      PopupMenuItem(value: 'leave', child: Text('Mark leave today')),
                      PopupMenuItem(value: 'salary', child: Text('Pay salary')),
                      PopupMenuItem(value: 'advance', child: Text('Give money (advance)')),
                      PopupMenuItem(value: 'advance_recovery', child: Text('Advance paid back')),
                      PopupMenuItem(value: 'commission_view', child: Text('Commission this month')),
                      PopupMenuItem(value: 'commission', child: Text('Pay commission')),
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'remove', child: Text('Remove')),
                    ],
                  ),
                ),
            ]),
    );
  }

  Future<void> _act(BuildContext context, DbRow s, String v) async {
    final app = AppScope.read(context);
    final core = app.core;
    final sid = s['id'] as String;
    final today = core.ctx.today();
    if (['present', 'absent', 'leave'].contains(v)) {
      guarded(context, () {
        core.staff.markAttendance(app.actor!, sid, today, v);
        return true;
      });
      return;
    }
    if (v == 'salary') {
      await paySalaryDialog(context, sid);
      return;
    }
    if (v == 'advance') {
      await giveMoneyDialog(context, sid);
      return;
    }
    if (v == 'edit') {
      await _staffForm(context, existing: s);
      return;
    }
    if (v == 'remove') {
      if (core.staff.khataBalance(sid) != 0) {
        toast(context, 'Clear the khata first: ${staffBalanceText(core.staff.khataBalance(sid))}', error: true);
        return;
      }
      if (!await confirm(context, 'Remove ${s['name']} from the staff list? Old records stay.') || !context.mounted) return;
      guarded(context, () {
        core.staff.update(app.actor!, sid, {'active': 0});
        return true;
      });
      return;
    }
    if (v == 'commission_view') {
      final month = today.substring(0, 7);
      final r = core.commissions.compute(sid, from: '$month-01', to: today);
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => ZDialog(
          title: Text('${s['name']}: commission $month'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in r.entries)
              Text('${e.key.replaceAll('_', ' ')}: ${e.key.contains('units') ? e.value : rs(e.value)}'),
            const SizedBox(height: 8),
            const Text('Returns and cancelled invoices are taken out before commission.'),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            if (r['total']! > 0) FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Record as payable')),
          ],
        ),
      );
      if (ok == true && context.mounted) {
        guarded(context, () => core.commissions.accrue(app.actor!, sid, period: month, from: '$month-01', to: today) ?? '',
            success: 'Commission recorded');
      }
      return;
    }
    final amount = TextEditingController();
    var method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text('${s['name']}: ${v.replaceAll('_', ' ')}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            MoneyField(controller: amount, label: context.tr('amount'), required: true),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: const InputDecoration(labelText: 'Paid from'),
              items: [for (final m in Ledger.methods) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (x) => set(() => method = x!),
            ),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('save'))),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      guarded(context, () => core.staff.transaction(app.actor!, staffId: sid, kind: v, amount: paisa(amount), method: method, period: today.substring(0, 7)),
          success: 'Saved');
    }
  }

  Future<bool> _staffForm(BuildContext context, {DbRow? existing}) async {
    final app = AppScope.read(context);
    final e = existing;
    String money(String k) => (e?[k] as int? ?? 0) == 0 ? '' : Money.format(e![k] as int, symbol: false);
    String pct(String k) => (e?[k] as int? ?? 0) == 0 ? '' : '${(e![k] as int) / 100}';
    final name = TextEditingController(text: e?['name'] as String? ?? '');
    final phone = TextEditingController(text: e?['phone'] as String? ?? '');
    final salary = TextEditingController(text: money('salary_monthly'));
    final salesPct = TextEditingController(text: pct('sales_commission_bp'));
    final recPct = TextEditingController(text: pct('recovery_commission_bp'));
    final target = TextEditingController(text: money('monthly_sales_target'));
    var kind = e?['kind'] as String? ?? 'salesman';
    int bp(TextEditingController c) => ((double.tryParse(c.text.trim()) ?? 0) * 100).round();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text(e == null ? 'New staff member' : 'Edit ${e['name']}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(key: const Key('staff_name'), controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
                TextField(controller: phone, decoration: InputDecoration(labelText: context.tr('phone'))),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: [for (final k in staffKinds) DropdownMenuItem(value: k, child: Text(k))],
                  onChanged: (v) => set(() => kind = v!),
                ),
                MoneyField(key: const Key('staff_salary'), controller: salary, label: 'Monthly salary'),
                TextField(controller: salesPct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sales commission %')),
                TextField(controller: recPct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Recovery commission %')),
                MoneyField(controller: target, label: 'Monthly sales target'),
              ]),
            ),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('staff_save'),
              onPressed: () {
                if (e != null) {
                  final ok = guarded(c, () {
                    if (name.text.trim().isEmpty) throw ValidationError('name_required', 'Name required');
                    if (bp(salesPct) < 0 || bp(salesPct) > 10000 || bp(recPct) < 0 || bp(recPct) > 10000) {
                      throw ValidationError('bad_commission', 'Commission must be 0 to 100%');
                    }
                    app.core.staff.update(app.actor!, e['id'] as String, {
                      'name': name.text.trim(), 'phone': phone.text.trim().isEmpty ? null : phone.text.trim(), 'kind': kind,
                      'salary_monthly': paisa(salary), 'sales_commission_bp': bp(salesPct), 'recovery_commission_bp': bp(recPct),
                      'monthly_sales_target': paisa(target),
                    });
                    return true;
                  });
                  if (ok == true) Navigator.pop(c, true);
                  return;
                }
                final r = guarded(c, () => app.core.staff.create(app.actor!, name: name.text, kind: kind, phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                    salary: paisa(salary), salesCommissionBp: bp(salesPct), recoveryCommissionBp: bp(recPct), monthlySalesTarget: paisa(target)));
                if (r != null) Navigator.pop(c, true);
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }
}

// --------------------------------------------------------------- schemes

class _SchemesTab extends StatefulWidget {
  const _SchemesTab();
  @override
  State<_SchemesTab> createState() => _SchemesTabState();
}

class _SchemesTabState extends State<_SchemesTab> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.db.query('SELECT s.*, p.name product FROM schemes s LEFT JOIN products p ON p.id = s.product_id ORDER BY s.active DESC, s.end_date DESC');
    String describe(DbRow s) => switch (s['type']) {
          'buy_x_get_y' => 'Buy ${s['buy_base_qty']} get ${s['free_base_qty']} free',
          'percent' => '${(s['value'] as int) / 100}% off',
          'fixed' => '${rs(s['value'])} off per line',
          _ => '${rs(s['value'])} off from ${s['min_base_qty']} pcs',
        };
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
          key: const Key('add_scheme'),
          onPressed: () async {
            if (await _schemeForm(context)) setState(() {});
          },
          icon: const Icon(Icons.local_offer),
          label: const Text('Scheme')),
      body: rows.isEmpty
          ? EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined)
          : ListView(children: [
              for (final s in rows)
                ListTile(
                  enabled: s['active'] == 1,
                  title: Text('${s['name']} • ${s['product'] ?? s['category'] ?? ''}'),
                  subtitle: Text('${describe(s)} • ${s['start_date']} to ${s['end_date']}${s['supplier_funded'] == 1 ? ' • supplier funded' : ''}'),
                  trailing: s['active'] == 1
                      ? TextButton(
                          onPressed: () {
                            guarded(context, () {
                              app.core.schemes.deactivate(app.actor!, s['id'] as String);
                              return true;
                            });
                            setState(() {});
                          },
                          child: const Text('Stop'))
                      : const Text('stopped'),
                ),
            ]),
    );
  }

  Future<bool> _schemeForm(BuildContext context) async {
    final app = AppScope.read(context);
    final core = app.core;
    final name = TextEditingController();
    final buy = TextEditingController();
    final free = TextEditingController();
    final value = TextEditingController();
    final minQty = TextEditingController();
    final today = core.ctx.today();
    final start = TextEditingController(text: today);
    final end = TextEditingController(text: '${today.substring(0, 7)}-28');
    var type = 'buy_x_get_y';
    DbRow? product;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: const Text('New scheme'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
                ListTile(
                  title: Text(product?['name'] as String? ?? context.tr('product')),
                  trailing: const Icon(Icons.arrow_drop_down),
                  onTap: () async {
                    final p = await pickRow(c, context.tr('product'), core.products.all(activeOnly: true), (r) => r['name'] as String);
                    if (p != null) set(() => product = p);
                  },
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(value: 'buy_x_get_y', child: Text('Buy X get Y free')),
                    DropdownMenuItem(value: 'percent', child: Text('Percent discount')),
                    DropdownMenuItem(value: 'fixed', child: Text('Fixed discount per line')),
                    DropdownMenuItem(value: 'qty_discount', child: Text('Discount from a quantity')),
                  ],
                  onChanged: (v) => set(() => type = v!),
                ),
                if (type == 'buy_x_get_y') ...[
                  IntField(controller: buy, label: 'Buy (base units, e.g. bottles)'),
                  IntField(controller: free, label: 'Free (base units)'),
                ] else ...[
                  if (type == 'qty_discount') IntField(controller: minQty, label: 'From quantity (base units)'),
                  TextField(controller: value, keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: type == 'percent' ? 'Percent (e.g. 5)' : 'Amount (Rs)')),
                ],
                TextField(controller: start, decoration: const InputDecoration(labelText: 'Start date (YYYY-MM-DD)')),
                TextField(controller: end, decoration: const InputDecoration(labelText: 'End date (YYYY-MM-DD)')),
              ]),
            ),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () {
                final v = type == 'percent'
                    ? ((double.tryParse(value.text.trim()) ?? 0) * 100).round()
                    : (Money.parse(value.text) ?? 0);
                final r = guarded(c, () => core.schemes.create(app.actor!, name: name.text.trim(), type: type, productId: product?['id'] as String?,
                    buyBaseQty: intOf(buy), freeBaseQty: intOf(free), minBaseQty: intOf(minQty), value: v,
                    startDate: start.text.trim(), endDate: end.text.trim()));
                if (r != null) Navigator.pop(c, true);
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }
}

// -------------------------------------------------------------- accounts

class _AccountsTab extends StatefulWidget {
  const _AccountsTab();
  @override
  State<_AccountsTab> createState() => _AccountsTabState();
}

class _AccountsTabState extends State<_AccountsTab> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final accounts = app.db.query(
        'SELECT a.*, COALESCE((SELECT SUM(debit - credit) FROM journal_lines l WHERE l.account_id = a.id),0) bal FROM accounts a '
        'WHERE a.active = 1 ORDER BY a.code');
    final entries = app.db.query(
        "SELECT e.*, (SELECT SUM(debit) FROM journal_lines l WHERE l.entry_id = e.id) amount FROM journal_entries e "
        "ORDER BY e.created_at DESC LIMIT 50");
    final post = app.can(Perm.accountingPost);
    return ListView(padding: const EdgeInsets.all(8), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (post)
          FilledButton.icon(
              key: const Key('journal'),
              onPressed: () async {
                if (await _journalForm(context, accounts)) setState(() {});
              },
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Journal entry (capital, withdrawal, transfer)')),
        if (post)
          FilledButton.tonalIcon(
              key: const Key('cash_to_bank'),
              onPressed: () async {
                if (await _cashBankForm(context)) setState(() {});
              },
              icon: const Icon(Icons.account_balance),
              label: const Text('Cash to bank')),
        if (post)
          OutlinedButton.icon(
              onPressed: () async {
                if (await _accountForm(context)) setState(() {});
              },
              icon: const Icon(Icons.add),
              label: const Text('New account')),
      ]),
      const SizedBox(height: 8),
      Text('Chart of accounts', style: Theme.of(context).textTheme.titleMedium),
      for (final a in accounts)
        ListTile(
          dense: true,
          leading: Text(a['code'] as String),
          title: Text(a['name'] as String),
          subtitle: Text(a['type'] as String),
          trailing: Text(rs(['asset', 'expense'].contains(a['type']) ? a['bal'] : -(a['bal'] as int))),
        ),
      const Divider(),
      Text('Latest journal entries', style: Theme.of(context).textTheme.titleMedium),
      for (final e in entries)
        ListTile(
          dense: true,
          title: Text('${e['entry_no']} • ${e['memo'] ?? e['source_type']}'),
          subtitle: Text('${e['date']} • ${e['source_type']}${e['reversed_by'] != null ? ' • reversed' : ''}${e['reversal_of'] != null ? ' • reversal' : ''}'),
          // Owner/Admin: tap a "Cash to bank" entry to edit or delete it.
          onTap: e['source_type'] == 'manual' && e['reversed_by'] == null && '${e['memo']}'.startsWith('Cash to bank') && app.can(Perm.setup)
              ? () async {
                  if (await editEntry(context, {
                    'type': 'bank_transfer', 'id': e['id'], 'status': '', 'amount': e['amount'], 'no': e['entry_no'],
                    'party': e['memo'], 'date': e['date'], 'by_name': null,
                  })) setState(() {});
                }
              : null,
          trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(rs(e['amount'])),
            if (e['source_type'] == 'manual' && e['reversed_by'] == null && app.can(Perm.accountingReverse))
              IconButton(
                tooltip: 'Reverse',
                icon: const Icon(Icons.undo),
                onPressed: () async {
                  final reason = TextEditingController();
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => ZDialog(
                      title: Text('Reverse ${e['entry_no']}?'),
                      content: TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason')),
                      actions: [
                        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Reverse')),
                      ],
                    ),
                  );
                  if (ok == true && context.mounted) {
                    guarded(context, () => app.core.ledger.reverseManual(app.actor!, e['id'] as String, reason.text));
                    setState(() {});
                  }
                },
              ),
          ]),
        ),
    ]);
  }

  Future<bool> _journalForm(BuildContext context, List<DbRow> accounts) async {
    final app = AppScope.read(context);
    final memo = TextEditingController();
    final amount = TextEditingController();
    DbRow? dr;
    DbRow? cr;
    String label(DbRow a) => '${a['code']} ${a['name']}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: const Text('Journal entry'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Examples: owner puts in money = Debit Cash, Credit Owner capital. '
                  'Owner takes money = Debit Owner withdrawals, Credit Cash. Bank deposit = Debit Bank, Credit Cash.'),
              const SizedBox(height: 8),
              ListTile(
                title: Text(dr == null ? 'Debit (money goes to)' : 'Debit: ${label(dr!)}'),
                trailing: const Icon(Icons.arrow_drop_down),
                onTap: () async {
                  final a = await pickRow(c, 'Debit', accounts, label);
                  if (a != null) set(() => dr = a);
                },
              ),
              ListTile(
                title: Text(cr == null ? 'Credit (money comes from)' : 'Credit: ${label(cr!)}'),
                trailing: const Icon(Icons.arrow_drop_down),
                onTap: () async {
                  final a = await pickRow(c, 'Credit', accounts, label);
                  if (a != null) set(() => cr = a);
                },
              ),
              MoneyField(controller: amount, label: context.tr('amount'), required: true),
              TextField(controller: memo, decoration: const InputDecoration(labelText: 'Description')),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () {
                if (dr == null || cr == null) return toast(c, 'Choose both accounts', error: true);
                final amt = paisa(amount);
                final r = guarded(c, () => app.core.ledger.manualJournal(app.actor!, date: app.core.ctx.today(), memo: memo.text.trim(),
                    lines: [JLine.dr(dr!['code'] as String, amt), JLine.cr(cr!['code'] as String, amt)]));
                if (r != null) Navigator.pop(c, true);
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }

  /// Money moved between cash in hand and the bank, both ways.
  Future<bool> _cashBankForm(BuildContext context) async {
    final app = AppScope.read(context);
    final l = app.core.ledger;
    final amount = TextEditingController();
    final note = TextEditingController();
    var toBank = true;
    String? entryId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: const Text('Cash and bank'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cash in hand: ${rs(l.balance(Acc.cash))}   •   Bank: ${rs(l.balance(Acc.bank))}'),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Cash to bank')),
                  ButtonSegment(value: false, label: Text('Bank to cash')),
                ],
                selected: {toBank},
                onSelectionChanged: (v) => set(() => toBank = v.first),
              ),
              MoneyField(controller: amount, label: context.tr('amount'), required: true),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (bank name, slip no.)')),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('cash_bank_save'),
              onPressed: () {
                final amt = paisa(amount);
                if (amt <= 0) return toast(c, 'Enter the amount', error: true);
                final memo = '${toBank ? 'Cash to bank' : 'Bank to cash'}${note.text.trim().isEmpty ? '' : ': ${note.text.trim()}'}';
                final r = guarded(c, () => l.manualJournal(app.actor!, date: app.core.ctx.today(), memo: memo, lines: [
                      JLine.dr(toBank ? Acc.bank : Acc.cash, amt),
                      JLine.cr(toBank ? Acc.cash : Acc.bank, amt),
                    ]));
                if (r != null) {
                  entryId = toBank ? r : null;
                  Navigator.pop(c, true);
                }
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    // Printer settings "Deposit slips" on: print the bank deposit slip.
    if (ok == true && entryId != null && app.core.printing.depositSlips && context.mounted) {
      await showDocument(context, (lang) => app.core.printing.bankDepositSlip(app.actor!, entryId!, lang: lang),
          fileName: 'Bank deposit slip');
    }
    return ok ?? false;
  }

  Future<bool> _accountForm(BuildContext context) async {
    final app = AppScope.read(context);
    final code = TextEditingController();
    final name = TextEditingController();
    var type = 'expense';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: const Text('New account'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: code, decoration: const InputDecoration(labelText: 'Code (e.g. 6550)')),
            TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
            DropdownButtonFormField<String>(
              initialValue: type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [for (final t in ['asset', 'liability', 'equity', 'income', 'expense']) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (v) => set(() => type = v!),
            ),
          ]),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () {
                final r = guarded(c, () => app.core.ledger.createAccount(app.actor!, code: code.text.trim(), name: name.text.trim(), type: type));
                if (r != null) Navigator.pop(c, true);
              },
              child: Text(context.tr('save')),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }
}

/// Route sheet: the route's shops in visit order with each shop's balance
/// and last bill, to read on screen or send on WhatsApp. The total udhaar
/// shows only for the owner and admin.
class RouteSheetScreen extends StatelessWidget {
  final String routeId;
  final String name;
  const RouteSheetScreen({super.key, required this.routeId, required this.name});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final rows = app.core.reports.routeSheet(app.actor!, routeId);
    final total = rows.fold<int>(0, (a, r) => a + (r['balance'] as int? ?? 0));
    final sees = app.seesBalance, showTotal = sees && app.can(Perm.totalsView);
    String text() {
      final b = StringBuffer('*Route sheet: $name* (${app.core.ctx.today()})\n');
      for (final r in rows) {
        b.writeln('${r['seq']}. ${r['shop']}${sees ? ': ${rs(r['balance'])}' : ''}${r['last_bill'] != null ? ' (last bill ${r['last_bill']})' : ''}');
      }
      if (showTotal) b.writeln('Total udhaar: ${rs(total)}');
      return b.toString();
    }

    return PageFrame(
      title: 'Route sheet: $name',
      actions: [
        IconButton(key: const Key('route_sheet_print'), tooltip: 'Print customer list', icon: const Icon(Icons.print_rounded),
            onPressed: () => printRouteList(context, 'Route $name',
                [for (final r in rows) {'name': r['shop'], 'mobile': r['mobile'], 'address': r['address'], 'visit_seq': r['seq'], 'balance': r['balance']}])),
        IconButton(key: const Key('route_sheet_share'), tooltip: 'Send on WhatsApp', icon: const Icon(Icons.share_rounded),
            onPressed: () => openWhatsApp(context, null, text())),
      ],
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text('${rows.length} shops${showTotal ? ' • udhaar ${rs(total)}' : ''}', style: TextStyle(color: Z.sub(context))),
        const SizedBox(height: 6),
        for (final r in rows)
          ListTile(
            dense: true,
            leading: CircleAvatar(radius: 14, child: Text('${r['seq']}', style: const TextStyle(fontSize: 12))),
            title: Text(r['shop'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(r['last_bill'] == null ? 'No bill yet' : 'Last bill ${r['last_bill']} • ${rs(r['last_amount'])}'),
            trailing: sees ? Text(rs(r['balance']), style: TextStyle(fontWeight: FontWeight.w700, color: (r['balance'] as int) > 0 ? Z.o2 : null)) : null,
          ),
      ]),
    );
  }
}
