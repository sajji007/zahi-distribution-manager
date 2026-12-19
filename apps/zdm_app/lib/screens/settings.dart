import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import 'cloud.dart';
import '../ui/zui.dart';
import '../ui/documents.dart' show pickFile;
import '../ui/widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    final manage = app.can(Perm.settingsManage) && !app.isFieldDevice;
    final company = core.setup.company();
    return PageFrame(
      title: context.tr('settings'),
      body: _cards(context, [
        ListTile(
          leading: const Icon(Icons.person),
          title: Text(app.actor?.displayName ?? ''),
          subtitle: Text(app.isFieldDevice ? 'Phone connected to ${company['business_name'] ?? 'office'}' : company['business_name'] ?? ''),
          trailing: FilledButton.tonalIcon(onPressed: app.logout, icon: const Icon(Icons.logout), label: Text(context.tr('logout'))),
        ),
        if (!app.isFieldDevice) ...[
          _section(context, 'Businesses'),
          const Text('Each business has its own customers, products, stock, accounts and users.'),
          for (final b in app.businesses.list)
            ListTile(
              dense: true,
              leading: Icon(Icons.store, color: b['id'] == app.businesses.current ? Z.g2 : null),
              title: Text(b['id'] == app.businesses.current ? (company['business_name'] ?? app.businesses.nameOf(b)) : app.businesses.nameOf(b)),
              trailing: b['id'] == app.businesses.current
                  ? const Text('Open now')
                  : OutlinedButton(
                      key: Key('open_${b['id']}'),
                      onPressed: () => guardedAsync(context, () => app.switchBusiness(b['id'] as String)),
                      child: const Text('Open'),
                    ),
            ),
          if (app.can(Perm.setup))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('add_business'),
                icon: const Icon(Icons.add_business),
                label: const Text('Add business'),
                onPressed: () async {
                  final name = await _ask(context, 'New business name', '');
                  if (name == null || name.trim().isEmpty || !context.mounted) return;
                  await guardedAsync(context, () => app.addBusiness(name.trim()));
                },
              ),
            ),
        ],
        const Divider(),
        _section(context, 'Language and look'),
        _sub(context, context.tr('language')),
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
          selected: {app.lang},
          onSelectionChanged: (s) => app.setLang(s.first),
        ),
        _sub(context, 'Colours'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in Z.palettes.entries)
            ChoiceChip(
              key: Key('palette_${e.key}'),
              avatar: CircleAvatar(backgroundColor: Color(e.value.$2[1]), radius: 9),
              label: Text(e.value.$1),
              selected: app.palette == e.key,
              onSelected: (_) => app.setPalette(e.key),
            ),
        ]),
        _sub(context, context.tr('theme')),
        SegmentedButton<ThemeMode>(
          segments: [
            ButtonSegment(value: ThemeMode.light, label: Text(context.tr('light'))),
            ButtonSegment(value: ThemeMode.dark, label: Text(context.tr('dark'))),
            ButtonSegment(value: ThemeMode.system, label: Text(context.tr('system'))),
          ],
          selected: {app.themeMode},
          onSelectionChanged: (s) => app.setTheme(s.first),
        ),
        _sub(context, context.tr('text_size')),
        SegmentedButton<double>(
          key: const Key('text_size'),
          segments: const [
            ButtonSegment(value: .9, label: Text('A-')),
            ButtonSegment(value: 1.0, label: Text('A')),
            ButtonSegment(value: 1.15, label: Text('A+')),
            ButtonSegment(value: 1.3, label: Text('A++')),
          ],
          selected: {const [.9, 1.0, 1.15, 1.3].contains(app.textScale) ? app.textScale : 1.0},
          onSelectionChanged: (s) => app.setTextScale(s.first),
        ),
        if (app.isFieldDevice)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr('visit_gps')),
            subtitle: Text(context.tr('visit_gps_hint')),
            value: app.db.setting('visit_gps') != 'off',
            onChanged: (v) => setState(() => app.db.setSetting('visit_gps', v ? 'on' : 'off')),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.admin_panel_settings),
          title: Text(context.tr('owner_login')),
          subtitle: Text(context.tr('owner_login_short')),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OwnerCloudScreen())),
        ),
        _section(context, 'Security'),
        ListTile(
          title: const Text('Lock the app after (minutes idle)'),
          trailing: DropdownButton<int>(
            value: [0, 5, 15, 30, 60].contains(app.autoLockMinutes) ? app.autoLockMinutes : 15,
            items: [for (final m in [0, 5, 15, 30, 60]) DropdownMenuItem(value: m, child: Text(m == 0 ? 'Never' : '$m'))],
            onChanged: (v) {
              app.db.setSetting('auto_lock_minutes', '$v');
              setState(() {});
            },
          ),
        ),
        ListTile(
          title: const Text('Change my password'),
          leading: const Icon(Icons.password),
          onTap: () => _changePassword(context),
        ),
        if (manage) ...[
          _section(context, context.tr('company')),
          Builder(builder: (context) {
            final logo = companyLogo(app.db);
            return ListTile(
              key: const Key('company_logo'),
              leading: logo == null ? const Icon(Icons.image_outlined) : Image.memory(logo, width: 48, height: 48, fit: BoxFit.contain),
              title: const Text('Company logo'),
              subtitle: Text(logo == null ? 'Printed at the top of invoices and receipts (PNG or JPEG, under 512 KB)' : 'Printed on invoices and receipts'),
              trailing: Wrap(children: [
                IconButton(
                  tooltip: 'Choose logo',
                  icon: const Icon(Icons.upload_file),
                  onPressed: () async {
                    final f = await pickFile(context, extensions: ['png', 'jpg', 'jpeg']);
                    if (f == null || !context.mounted) return;
                    guarded(context, () => core.setup.setLogo(app.actor!, f.bytes), success: 'Logo saved');
                    setState(() {});
                  },
                ),
                if (logo != null)
                  IconButton(
                    tooltip: 'Remove logo',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      guarded(context, () => core.setup.setLogo(app.actor!, null));
                      setState(() {});
                    },
                  ),
              ]),
            );
          }),
          for (final k in ['business_name', 'owner_name', 'phone', 'whatsapp', 'address', 'city', 'ntn', 'strn', 'invoice_footer', 'receipt_footer'])
            ListTile(
              dense: true,
              title: Text(k == 'business2_name' ? 'Second business name (empty = one business)' : k.replaceAll('_', ' ')),
              subtitle: Text((k == 'business2_name' ? core.db.setting(k) : company[k]) ?? '-'),
              trailing: const Icon(Icons.edit, size: 18),
              onTap: () async {
                final v = await _ask(context, k.replaceAll('_', ' '), (k == 'business2_name' ? core.db.setting(k) : company[k]) ?? '');
                if (v == null || !context.mounted) return;
                guarded(context, () {
                  core.setup.setSetting(app.actor!, k, v);
                  return true;
                });
                setState(() {});
              },
            ),
          _section(context, 'Printer'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Bill text size'),
              for (final f in const [('Small', '0.9'), ('Normal', '1.0'), ('Large', '1.15'), ('Extra large', '1.3')])
                ChoiceChip(
                  key: Key('print_font_${f.$2}'),
                  label: Text(f.$1),
                  selected: (core.db.setting('print_font_scale') ?? '1.0') == f.$2,
                  onSelected: (_) {
                    guarded(context, () {
                      core.setup.setSetting(app.actor!, 'print_font_scale', f.$2);
                      return true;
                    });
                    setState(() {});
                  },
                ),
            ]),
          ),
          for (final k in const [('print_header', 'Extra line under business name'), ('print_thanks', 'Thank-you line (empty = default)')])
            ListTile(
              dense: true,
              title: Text(k.$2),
              subtitle: Text(core.db.setting(k.$1) ?? '-'),
              trailing: const Icon(Icons.edit, size: 18),
              onTap: () async {
                final v = await _ask(context, k.$2, core.db.setting(k.$1) ?? '');
                if (v == null || !context.mounted) return;
                guarded(context, () {
                  core.setup.setSetting(app.actor!, k.$1, v);
                  return true;
                });
                setState(() {});
              },
            ),
          const ListTile(dense: true, leading: Icon(Icons.verified_outlined), title: Text('Every bill ends with: Software by Zahi Tech: 03018820444')),
          SwitchListTile(
            key: const Key('sale_tiles_switch'),
            title: const Text('Product pictures in New Sale (small boxes)'),
            subtitle: const Text('Off: add items by typing in the product box'),
            value: core.db.setting('sale_tiles') == '1',
            onChanged: (v) {
              guarded(context, () {
                core.setup.setSetting(app.actor!, 'sale_tiles', v ? '1' : '0');
                return true;
              });
              setState(() {});
            },
          ),
          SwitchListTile(
            title: const Text('Allow selling below zero stock (owner approval needed)'),
            value: core.db.setting('allow_negative_stock') == '1',
            onChanged: (v) {
              guarded(context, () {
                core.setup.setSetting(app.actor!, 'allow_negative_stock', v ? '1' : '0');
                return true;
              });
              setState(() {});
            },
          ),
          _section(context, context.tr('modules')),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in allModules)
              FilterChip(
                label: Text(m.replaceAll('_', ' ')),
                selected: core.setup.moduleOn(m),
                onSelected: (on) {
                  guarded(context, () {
                    core.setup.setModule(app.actor!, m, on);
                    return true;
                  });
                  app.changed();
                },
              ),
          ]),
        ],
        if (app.can(Perm.usersManage) && !app.isFieldDevice) ...[
          _section(context, context.tr('users')),
          for (final u in core.users.users())
            ListTile(
              key: Key('user_${u['username']}'),
              onTap: () async {
                if (await _editUser(context, u)) setState(() {});
              },
              leading: Icon(Icons.badge, color: (u['active'] as int) == 1 ? null : Colors.grey),
              title: Text('${u['display_name']} (${u['username']})'),
              subtitle: Text('${u['role']}${(u['active'] as int) == 1 ? '' : ' • blocked'}'),
              trailing: u['id'] == app.actor?.userId
                  ? null
                  : Switch(
                      value: (u['active'] as int) == 1,
                      onChanged: (v) {
                        guarded(context, () {
                          core.users.setActive(app.actor!, u['id'] as String, v);
                          return true;
                        });
                        setState(() {});
                      },
                    ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('add_user'),
              onPressed: () async {
                if (await _addUser(context)) setState(() {});
              },
              icon: const Icon(Icons.person_add),
              label: Text('${context.tr('add')} user'),
            ),
          ),
        ],
        if (app.can(Perm.setup) && !app.isFieldDevice) ...[
          _section(context, 'Fresh start'),
          const Text('Keeps customers with their route, shop no. and credit limit, plus staff, users and settings. '
              'Removes products, stock, bills, payments, purchases, expenses and every balance, so you start from zero. '
              'A backup is saved first.'),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('fresh_start'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
              icon: const Icon(Icons.restart_alt),
              label: const Text('Fresh start: keep customers only'),
              onPressed: () async {
                final name = core.setup.company()['business_name'] ?? '';
                final typed = await _ask(context, 'Type FRESH to start $name from zero', '');
                if (typed?.trim().toUpperCase() != 'FRESH' || !context.mounted) return;
                final path = await guardedAsync(context, () => app.freshStart());
                if (path != null && context.mounted) {
                  toast(context, 'Done. Backup saved first: ${path.split(Platform.pathSeparator).last}');
                  setState(() {});
                }
              },
            ),
          ),
        ],
        _section(context, 'About'),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Zahi Distribution Manager 1.4.5'),
          subtitle: Text('Zahi Tech • Stock • Sales • Delivery • Recovery'),
        ),
      ]),
    );
  }

  Widget _section(BuildContext context, String t) => _Sec(t);

  Widget _sub(BuildContext context, String t) =>
      Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(t, style: Theme.of(context).textTheme.labelLarge));

  /// Settings as cards: each section in its own box, two columns on a wide
  /// screen so less scrolling and no empty space.
  Widget _cards(BuildContext context, List<Widget> items) {
    final groups = <(String?, List<Widget>)>[(null, [])];
    for (final w in items) {
      if (w is _Sec) {
        groups.add((w.title, []));
      } else {
        groups.last.$2.add(w);
      }
    }
    Widget card((String?, List<Widget>) g) => ZCard(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (g.$1 != null) Text(g.$1!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ...g.$2,
          ]),
        );
    final cards = [for (final g in groups) if (g.$2.isNotEmpty) g];
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) {
        return ListView(padding: const EdgeInsets.all(12), children: [for (final g in cards) card(g)]);
      }
      // Two columns; each card goes to the shorter column.
      final cols = [<(String?, List<Widget>)>[], <(String?, List<Widget>)>[]];
      final size = [0, 0];
      for (final g in cards) {
        final i = size[0] <= size[1] ? 0 : 1;
        cols[i].add(g);
        size[i] += g.$2.length + 2;
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(children: [for (final g in cols[0]) card(g)])),
          const SizedBox(width: 12),
          Expanded(child: Column(children: [for (final g in cols[1]) card(g)])),
        ]),
      );
    });
  }

  Future<String?> _ask(BuildContext context, String title, String initial) {
    final t = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => ZDialog(
        title: Text(title),
        content: TextField(controller: t, autofocus: true),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: Text(context.tr('save'))),
        ],
      ),
    );
  }

  Future<void> _changePassword(BuildContext context) async {
    final app = AppScope.read(context);
    final old = TextEditingController();
    final nw = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (c) => ZDialog(
        title: const Text('Change my password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: old, obscureText: true, decoration: const InputDecoration(labelText: 'Current password')),
          TextField(controller: nw, obscureText: true, decoration: const InputDecoration(labelText: 'New password (at least 8 characters)')),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          FilledButton(
            onPressed: () {
              final r = guarded(c, () {
                app.core.users.changePassword(app.actor!, app.actor!.userId, newPassword: nw.text, oldPassword: old.text);
                return true;
              }, success: 'Password changed');
              if (r != null) Navigator.pop(c);
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
  }

  /// Edit a user: role, single permissions on top of the role, new
  /// password or PIN. Your own role cannot be changed here.
  Future<bool> _editUser(BuildContext context, Map<String, Object?> u) async {
    final app = AppScope.read(context);
    final core = app.core;
    final uid = u['id'] as String;
    final self = uid == app.actor?.userId;
    final access = core.users.access(uid);
    var role = access.role;
    final roles = core.users.roles();
    Set<String> rolePerms() => core.users.rolePermissions(role);
    // What the user can do now: the role, plus extras, minus removed ones.
    var granted = {...rolePerms(), ...access.extra}..removeAll(access.denied);
    final password = TextEditingController();
    final pin = TextEditingController();
    String label(String p) {
      final parts = p.split('.');
      final words = parts.map((w) => w.replaceAll('_', ' ')).toList();
      return '${words.first[0].toUpperCase()}${words.first.substring(1)}: ${words.skip(1).join(' ')}';
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text('Edit ${u['display_name']} (${u['username']})'),
          content: SizedBox(
            width: 460,
            height: 520,
            child: ListView(children: [
              DropdownButtonFormField<String>(
                key: const Key('edit_role'),
                initialValue: role,
                decoration: InputDecoration(labelText: context.tr('role')),
                items: [for (final r in roles) DropdownMenuItem(value: r['name'] as String, child: Text(r['name'] as String))],
                onChanged: self
                    ? null
                    : (v) => set(() {
                          role = v!;
                          granted = rolePerms();
                        }),
              ),
              if (self)
                const Padding(padding: EdgeInsets.only(top: 6), child: Text('You cannot change your own role or permissions.')),
              TextField(controller: password, obscureText: true,
                  decoration: InputDecoration(labelText: 'New ${context.tr('password')} (leave empty to keep)')),
              TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'New PIN for phone (4-6 digits, leave empty to keep)')),
              const SizedBox(height: 12),
              const Text('Permissions', style: TextStyle(fontWeight: FontWeight.bold)),
              const Text('Ticked by the role; you can add or remove single ones for this user.'),
              for (final p in Perm.all)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(label(p)),
                  subtitle: rolePerms().contains(p) == granted.contains(p) ? null : const Text('changed for this user'),
                  value: granted.contains(p),
                  onChanged: self || !app.can(p) ? null : (v) => set(() => v! ? granted.add(p) : granted.remove(p)),
                ),
            ]),
          ),
          actions: [
            if (!self)
              TextButton(
                key: const Key('delete_user'),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () async {
                  if (!await confirm(c, 'Delete ${u['display_name']}? A user with sales or payments is blocked instead, so the record keeps the name.') ||
                      !c.mounted) {
                    return;
                  }
                  final del = guarded(c, () => core.users.delete(app.actor!, uid));
                  if (del == null || !c.mounted) return;
                  toast(c, del ? 'Deleted.' : 'Blocked: this user has work on record.');
                  Navigator.pop(c, true);
                },
                child: const Text('Delete'),
              ),
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              key: const Key('edit_user_save'),
              onPressed: () {
                final r = guarded(c, () => core.db.tx(() {
                      if (!self) {
                        final base = rolePerms();
                        core.users.setRole(app.actor!, uid, role,
                            extra: [for (final p in granted) if (!base.contains(p)) p],
                            denied: [for (final p in base) if (!granted.contains(p)) p]);
                      }
                      if (password.text.isNotEmpty) {
                        // Your own password is changed from your profile, with the old one.
                        if (self) throw ValidationError('self', 'Change your own password from your profile');
                        core.users.changePassword(app.actor!, uid, newPassword: password.text);
                      }
                      if (pin.text.isNotEmpty) core.users.setPin(app.actor!, uid, pin.text);
                      return true;
                    }));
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

  Future<bool> _addUser(BuildContext context) async {
    final app = AppScope.read(context);
    final core = app.core;
    final username = TextEditingController();
    final name = TextEditingController();
    final password = TextEditingController();
    final pin = TextEditingController();
    final roles = core.users.roles();
    String role = DefaultRoles.salesman;
    var staffKind = 'salesman';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ZDialog(
          title: Text('${context.tr('add')} user'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: InputDecoration(labelText: context.tr('name'))),
              TextField(key: const Key('u_username'), controller: username, decoration: InputDecoration(labelText: context.tr('username'))),
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: InputDecoration(labelText: context.tr('role')),
                items: [for (final r in roles) DropdownMenuItem(value: r['name'] as String, child: Text(r['name'] as String))],
                onChanged: (v) => set(() {
                  role = v!;
                  // Staff type follows the role; it can still be changed below.
                  staffKind = switch (role) {
                    DefaultRoles.salesman || DefaultRoles.orderBooker => 'salesman',
                    DefaultRoles.driver => 'driver',
                    DefaultRoles.warehouse => 'warehouse',
                    DefaultRoles.accountant => 'accountant',
                    DefaultRoles.cashier => 'cashier',
                    DefaultRoles.manager || DefaultRoles.admin || DefaultRoles.owner => 'manager',
                    _ => 'other',
                  };
                }),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('This role can do ${core.users.rolePermissions(role).length} of ${Perm.all.length} things. '
                    'After saving, tap the user to tick or untick single permissions.',
                    style: const TextStyle(fontSize: 12)),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('kind_$staffKind'),
                initialValue: staffKind,
                decoration: const InputDecoration(labelText: 'Staff type (for commission and vehicles)'),
                items: [for (final k in ['salesman', 'driver', 'warehouse', 'accountant', 'cashier', 'manager', 'other']) DropdownMenuItem(value: k, child: Text(k))],
                onChanged: (v) => set(() => staffKind = v!),
              ),
              TextField(controller: password, obscureText: true, decoration: InputDecoration(labelText: '${context.tr('password')} (6+ characters)')),
              TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: '${context.tr('pin')} (4-6 digits, optional)')),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
            FilledButton(
              onPressed: () {
                final r = guarded(c, () => core.db.tx(() {
                      final sid = core.staff.create(app.actor!, name: name.text.trim(), kind: staffKind);
                      return core.users.create(app.actor!, username: username.text.trim(), displayName: name.text.trim(), role: role,
                          password: password.text.isEmpty ? null : password.text, pin: pin.text.isEmpty ? null : pin.text, staffId: sid);
                    }));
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

/// Marks where a new settings card starts.
class _Sec extends StatelessWidget {
  final String title;
  const _Sec(this.title);
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
