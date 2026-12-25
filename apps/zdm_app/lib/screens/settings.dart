import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import 'cloud.dart';
import 'sync.dart' show DevicePairScreen;
import '../ui/zui.dart';
import '../ui/documents.dart' show pickFile, pickDefaultPrinter, showDocument, BillPreview;
import 'package:zdm_print/zdm_print.dart' show PrintLayout;
import '../ui/widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Section shown on its own; null shows the coloured section boxes.
  String? _open;

  static const _secIcons = <String, IconData>{
    'Businesses': Icons.storefront_rounded, 'Language and look': Icons.palette_rounded, 'Security': Icons.shield_rounded,
    'Printer': Icons.print_rounded, 'Fresh start': Icons.restart_alt_rounded, 'About': Icons.info_rounded,
    'Limits and safety': Icons.gpp_good_rounded, 'Features': Icons.toggle_on_rounded,
  };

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
          subtitle: Text(app.isFieldDevice ? 'Phone connected to ${app.businessName.isEmpty ? 'office' : app.businessName}' : company['business_name'] ?? ''),
          trailing: FilledButton.tonalIcon(onPressed: app.logout, icon: const Icon(Icons.logout), label: Text(context.tr('logout'))),
        ),
        if (!app.officeView) ...[
          _section(context, 'Businesses'),
          const Text('Each business has its own customers, products, stock, accounts and users.'),
          for (final b in app.businesses.list)
            ListTile(
              dense: true,
              leading: Icon(Icons.store, color: b['id'] == app.businesses.current ? Z.g2 : null),
              title: Text(b['id'] == app.businesses.current ? (app.businessName.isEmpty ? app.businesses.nameOf(b) : app.businessName) : app.businesses.nameOf(b)),
              trailing: b['id'] == app.businesses.current
                  ? const Text('Open now')
                  : OutlinedButton(
                      key: Key('open_${b['id']}'),
                      onPressed: () => guardedAsync(context, () => app.switchBusiness(b['id'] as String)),
                      child: const Text('Open'),
                    ),
            ),
          if (app.isFieldDevice)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('pair_another'),
                icon: const Icon(Icons.add_business),
                label: Text(context.tr('pair_another')),
                onPressed: () => DevicePairScreen.another(context),
              ),
            )
          else if (app.can(Perm.setup))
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
        if (app.can(Perm.setup)) ...[
          _section(context, 'Features'),
          Text(app.isFieldDevice
              ? 'Switch off what this business does not use. It goes to the office and all phones at the next sync.'
              : 'Switch off what this business does not use. It disappears from the menu, dashboard and phones.',
              style: TextStyle(color: Z.sub(context), fontSize: 12)),
          for (final e in SetupService.features.entries)
            SwitchListTile(
              key: Key('feature_${e.key}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(e.value),
              value: app.featureOn(e.key),
              onChanged: (v) => guarded(context, () => app.setFeature(e.key, v)),
            ),
        ],
        if (manage) ...[
          _section(context, 'Limits and safety'),
          _sub(context, 'Largest discount without approval (% of the bill)'),
          for (final r in core.users.roles())
            if (!const {'Owner', 'Administrator'}.contains(r['name']))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(r['name'] as String),
                subtitle: Text(app.db.setting('discount_max:${r['name']}') == null ? 'No limit' : '${app.db.setting('discount_max:${r['name']}')}%'),
                trailing: const Icon(Icons.edit_rounded, size: 18),
                onTap: () async {
                  final v = await _ask(context, 'Max discount % for ${r['name']} (empty = no limit)', app.db.setting('discount_max:${r['name']}') ?? '');
                  if (v == null) return;
                  if (v.isEmpty) {
                    app.db.exec('DELETE FROM settings WHERE key = ?', ['discount_max:${r['name']}']);
                  } else if (double.tryParse(v) != null) {
                    app.db.setSetting('discount_max:${r['name']}', v);
                  }
                  setState(() {});
                },
              ),
          _sub(context, 'Staff login hours'),
          ListTile(
            key: const Key('login_hours'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Staff can log in only between'),
            subtitle: Text(app.db.setting('login_hours') ?? 'Any time (owner and administrator always can)'),
            trailing: const Icon(Icons.schedule_rounded),
            onTap: () async {
              final v = await _ask(context, 'Hours like 08:00-22:00 (empty = any time)', app.db.setting('login_hours') ?? '');
              if (v == null) return;
              if (v.isEmpty) {
                app.db.exec("DELETE FROM settings WHERE key = 'login_hours'");
              } else if (RegExp(r'^\d\d:\d\d-\d\d:\d\d$').hasMatch(v)) {
                app.db.setSetting('login_hours', v);
              } else if (context.mounted) {
                toast(context, 'Write it like 08:00-22:00', error: true);
              }
              setState(() {});
            },
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.lock_clock_rounded),
            title: Text('10 wrong PINs or passwords lock that login for 15 minutes.'),
          ),
        ],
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
          _logoTile(context),
          ..._companyTiles(context, const ['business_name', 'owner_name', 'phone', 'whatsapp', 'address', 'city', 'ntn', 'strn', 'invoice_footer', 'receipt_footer']),
          _section(context, 'Printer'),
          _printerPanel(context),
          SwitchListTile(
            key: const Key('sale_tiles_switch'),
            title: const Text('Product pictures in New Sale'),
            subtitle: const Text('Off: product boxes without pictures'),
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
        // Fresh start with ticks (his ask, 1.4.18): only what is ticked is cleared.
        // Owner only, on the PC only, with the owner's password, a typed word and a backup first.
        if (app.can(Perm.licenseManage) && !app.isFieldDevice) const FreshStartBox(),
        _section(context, 'About'),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Zahi Distribution Manager $appVersion'),
          subtitle: Text('Zahi Tech • Stock • Sales • Delivery • Recovery'),
        ),
      ]),
    );
  }

  Widget _section(BuildContext context, String t) => _Sec(t);

  /// Bill designer rows (Printer > Layout): one row per part of the bill.
  List<Widget> _layoutRows(BuildContext context) {
    final app = AppScope.read(context);
    final core = app.core;
    final lay = PrintLayout.parse(core.db.setting('print_layout'));
    void save(PrintLayout l) {
      guarded(context, () {
        core.setup.setSetting(app.actor!, 'print_layout', l.isStandard ? '' : l.toJson());
        return true;
      });
      setState(() {});
    }

    // Texts that can be changed for a part (setting key, label).
    const texts = <String, List<(String, String)>>{
      'name': [('business_name', 'Business name')],
      'address': [('print_header', 'Extra header line'), ('address', 'Address'), ('city', 'City'), ('phone', 'Phone'), ('whatsapp', 'WhatsApp')],
      'totals': [('print_qr_label', 'Words under the QR')],
      'footer': [('invoice_footer', 'Bill footer'), ('receipt_footer', 'Receipt footer'), ('print_thanks', 'Thank-you line')],
    };
    Future<void> editText(String part) async {
      final list = texts[part]!;
      final pick = list.length == 1
          ? list.first
          : await showDialog<(String, String)>(
              context: context,
              builder: (c) => ZDialog(
                title: Text('Change text: ${PrintLayout.labels[part]}'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final t in list)
                    ListTile(
                      dense: true,
                      title: Text(t.$2),
                      subtitle: Text(core.db.setting(t.$1) ?? '-'),
                      trailing: const Icon(Icons.edit, size: 18),
                      onTap: () => Navigator.pop(c, t),
                    ),
                ]),
              ),
            );
      if (pick == null || !context.mounted) return;
      final v = await _ask(context, pick.$2, core.db.setting(pick.$1) ?? '');
      if (v == null || !context.mounted) return;
      guarded(context, () {
        core.setup.setSetting(app.actor!, pick.$1, v);
        return true;
      });
      setState(() {});
    }

    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Text('Each part of the bill: make its text bigger or smaller, move it up or down, or change its words. The preview shows it.',
            style: TextStyle(fontSize: 12.5)),
      ),
      for (var i = 0; i < lay.order.length; i++)
        Builder(builder: (context) {
          final k = lay.order[i];
          final size = lay.size[k] ?? 0;
          return ListTile(
            key: Key('layout_$k'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(PrintLayout.labels[k]!),
            subtitle: Text(size == 0 ? 'Normal size' : 'Size ${size > 0 ? '+' : ''}$size'),
            trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              IconButton(key: Key('layout_${k}_smaller'), tooltip: 'Smaller', icon: const Icon(Icons.text_decrease_rounded),
                  onPressed: size <= PrintLayout.minSize ? null : () => save(lay.sized(k, -1))),
              IconButton(key: Key('layout_${k}_bigger'), tooltip: 'Bigger', icon: const Icon(Icons.text_increase_rounded),
                  onPressed: size >= PrintLayout.maxSize ? null : () => save(lay.sized(k, 1))),
              IconButton(key: Key('layout_${k}_up'), tooltip: 'Move up', icon: const Icon(Icons.arrow_upward_rounded),
                  onPressed: i == 0 ? null : () => save(lay.moved(k, -1))),
              IconButton(key: Key('layout_${k}_down'), tooltip: 'Move down', icon: const Icon(Icons.arrow_downward_rounded),
                  onPressed: i == lay.order.length - 1 ? null : () => save(lay.moved(k, 1))),
              if (texts.containsKey(k))
                IconButton(key: Key('layout_${k}_text'), tooltip: 'Change text', icon: const Icon(Icons.edit_note_rounded), onPressed: () => editText(k))
              else
                const SizedBox(width: 40),
            ]),
          );
        }),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('layout_reset'),
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Back to normal'),
            onPressed: lay.isStandard ? null : () => save(PrintLayout.standard),
          ),
        ),
      ),
    ];
  }

  /// Company logo: upload / remove (Settings > Company and Printer > Business).
  Widget _logoTile(BuildContext context) {
    final app = AppScope.read(context);
    final core = app.core;
    return Builder(builder: (context) {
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
          });
  }

  /// Business name, phone, address and other profile lines.
  List<Widget> _companyTiles(BuildContext context, List<String> keys) {
    final app = AppScope.read(context);
    final core = app.core;
    final company = core.setup.company();
    return [
          for (final k in keys)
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
    ];
  }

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
    final icons = {
      ..._secIcons,
      context.tr('company'): Icons.business_rounded,
      context.tr('modules'): Icons.extension_rounded,
      context.tr('users'): Icons.manage_accounts_rounded,
    };
    // Coloured boxes, one per section; tap one to see only that section.
    final open = cards.where((g) => g.$1 != null && g.$1 == _open).firstOrNull;
    if (open != null) {
      return ListView(padding: EdgeInsets.all(Z.compact ? 10 : 16), children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('settings_back'),
            onPressed: () => setState(() => _open = null),
            icon: const Icon(Icons.arrow_back_rounded),
            label: Text(context.tr('settings')),
          ),
        ),
        Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: open.$1 == 'Printer' ? 1240 : 760), child: card(open))),
      ]);
    }
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 1100 ? 4 : c.maxWidth >= 700 ? 3 : 2;
      final pad = Z.compact ? 10.0 : 16.0;
      final w = (c.maxWidth - pad * 2 - (cols - 1) * 12) / cols;
      final named = [for (final g in cards) if (g.$1 != null) g];
      return ListView(padding: EdgeInsets.all(pad), children: [
        for (final g in cards) if (g.$1 == null) card(g),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (var i = 0; i < named.length; i++)
            SizedBox(
              width: w,
              child: _SecTile(
                key: Key('sec_${named[i].$1}'),
                title: named[i].$1!,
                icon: icons[named[i].$1] ?? Icons.tune_rounded,
                colors: Z.chip(i + 2),
                count: named[i].$2.length,
                onTap: () => setState(() => _open = named[i].$1),
              ),
            ),
        ]),
      ]);
    });
  }


  /// 1.4.11 Printer settings (his pick): tabs, with the bill preview beside
  /// them that changes as settings change.
  Widget _printerPanel(BuildContext context) {
    final app = AppScope.of(context);
    final core = app.core;
    Widget tab(List<Widget> children) => ListView(padding: const EdgeInsets.only(top: 8, bottom: 8), children: children);
    final look = core.db.query("SELECT key, value FROM settings WHERE key LIKE 'print%' OR key IN ('default_paper', 'company_logo', "
            "'business_name', 'phone', 'whatsapp', 'address', 'city', 'invoice_footer', 'receipt_footer', 'local_roll80_width') ORDER BY key")
        .map((r) => '${r['key']}=${(r['value'] as String? ?? '').length}${r['value'].hashCode}')
        .join('|');
    final tabs = DefaultTabController(
      length: 7,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [Tab(text: 'Business'), Tab(text: 'Layout'), Tab(text: 'Design'), Tab(text: 'What prints'), Tab(text: 'Payment QR'), Tab(text: 'Printer'), Tab(text: 'Texts')],
        ),
        SizedBox(
          height: 470,
          child: TabBarView(children: [
            // 1.4.12 (his ask): logo and business profile here too, for the bill top.
            tab([
              _logoTile(context),
              ..._companyTiles(context, const ['business_name', 'phone', 'whatsapp', 'address', 'city', 'invoice_footer', 'receipt_footer']),
            ]),
            // 1.4.12 (his ask): bill designer, each part bigger/smaller, up/down, text edit.
            tab(_layoutRows(context)),
            tab([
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
          // 1.4.9: bill design, font and what prints.
          for (final g in const [
            ('print_style_a4', 'A4 bill design', 'classic', [('Classic', 'classic'), ('Modern', 'modern'), ('Simple', 'simple')]),
            ('print_style_roll', 'Thermal bill design (80mm, 58mm)', 'modern', [('Classic', 'classic'), ('Bold total', 'modern'), ('Less paper', 'simple')]),
            ('print_roll_items', 'Thermal bill items', 'table', [('Table: Item, Qty, Rate, Amount', 'table'), ('Line under each item', 'line')]),
            ('print_font', 'Bill font', 'poppins', [('Poppins (bold totals)', 'poppins'), ('Noto Sans (thin)', 'noto')]),
            ('print_copies', 'Bill copies', '1', [('1 copy (shop)', '1'), ('2 copies (shop + office)', '2')]),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(g.$2),
                for (final o in g.$4)
                  ChoiceChip(
                    key: Key('${g.$1}_${o.$2}'),
                    label: Text(o.$1),
                    selected: (core.db.setting(g.$1) ?? g.$3) == o.$2,
                    onSelected: (_) {
                      guarded(context, () {
                        core.setup.setSetting(app.actor!, g.$1, o.$2);
                        return true;
                      });
                      setState(() {});
                    },
                  ),
              ]),
            ),
            ]),
            tab([
          for (final o in const [
            ('logo', 'Company logo', true), ('address', 'Address', true), ('phone', 'Phone number', true),
            ('customer_code', 'Customer code (C-000001)', true), ('customer_mobile', 'Customer mobile', false),
            ('salesman', 'Salesman name', true), ('previous', 'Previous balance and total due', true),
            ('paid', 'Paid and remaining balance', true), ('containers', 'Bottles/crates with the customer', true),
            ('thanks', 'Thank-you line', true), ('qr', 'Payment QR picture', true),
            ('deposit_slips', 'Deposit slips: bank deposit, salesman cash, day recovery summary', false),
          ])
            CheckboxListTile(
              key: Key('print_show_${o.$1}'),
              dense: true,
              title: Text(o.$2),
              value: o.$3 ? core.db.setting('print_show_${o.$1}') != '0' : core.db.setting('print_show_${o.$1}') == '1',
              onChanged: (v) {
                guarded(context, () {
                  core.setup.setSetting(app.actor!, 'print_show_${o.$1}', v == true ? '1' : '0');
                  return true;
                });
                setState(() {});
              },
            ),
            ]),
            tab([
          // 1.4.9: payment QR picture (JazzCash / Easypaisa / bank) for bills.
          Builder(builder: (context) {
            final qr = printQr(core.db);
            return ListTile(
              key: const Key('print_qr_tile'),
              leading: qr == null
                  ? const Icon(Icons.qr_code_2_rounded)
                  : Image.memory(qr, width: 44, height: 44, fit: BoxFit.contain),
              title: const Text('Payment QR on bills'),
              subtitle: Text(qr == null ? 'Upload your JazzCash, Easypaisa or bank QR picture' : 'Prints near the total when "Payment QR picture" is ticked'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: const Key('print_qr_upload'),
                  tooltip: 'Upload QR picture',
                  icon: const Icon(Icons.upload_rounded),
                  onPressed: () async {
                    final f = await pickFile(context, extensions: ['png', 'jpg', 'jpeg']);
                    if (f == null || !context.mounted) return;
                    guarded(context, () => core.setup.setPrintQr(app.actor!, f.bytes), success: 'QR saved');
                    setState(() {});
                  },
                ),
                if (qr != null)
                  IconButton(
                    tooltip: 'Remove QR',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      guarded(context, () => core.setup.setPrintQr(app.actor!, null));
                      setState(() {});
                    },
                  ),
              ]),
            );
          }),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Tick "Payment QR picture" in What prints to print it. The words under it are in Texts.'),
              ),
            ]),
            tab([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Bill paper'),
              for (final p in const [('A4', 'a4'), ('80mm thermal', 'roll80'), ('58mm thermal', 'roll58')])
                ChoiceChip(
                  key: Key('paper_${p.$2}'),
                  label: Text(p.$1),
                  selected: (core.db.setting('default_paper') ?? 'a4') == p.$2,
                  onSelected: (_) {
                    core.db.setSetting('default_paper', p.$2);
                    setState(() {});
                  },
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('80mm printer prints'),
              for (final w in const ['72', '76', '80'])
                ChoiceChip(
                  key: Key('roll80_$w'),
                  label: Text('${w}mm wide'),
                  selected: (core.db.setting('local_roll80_width') ?? '72') == w,
                  onSelected: (_) {
                    core.db.setSetting('local_roll80_width', w);
                    setState(() {});
                  },
                ),
              Text('If the right side of an 80mm bill is cut, pick 72mm.', style: TextStyle(color: Z.sub(context), fontSize: 12)),
            ]),
          ),
          ListTile(
            key: const Key('default_printer'),
            leading: const Icon(Icons.print_rounded),
            title: const Text('Default printer'),
            subtitle: Text((core.db.setting('local_printer_name') ?? '').isEmpty
                ? 'Ask every time (print window opens)'
                : '${core.db.setting('local_printer_name')}: bills print at once'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await pickDefaultPrinter(context);
              setState(() {});
            },
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('A thermal printer shows in this list once its Windows driver is installed (driver CD or the maker\'s website, then plug in USB).',
                style: TextStyle(fontSize: 12.5)),
          ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.icon(
                    key: const Key('print_test_bill'),
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: const Text('Print a test bill'),
                    onPressed: () => showDocument(context, (l) => core.printing.sampleBill(app.actor!, lang: l), fileName: 'Test bill'),
                  ),
                ),
              ),
            ]),
            tab([
          for (final k in const [('print_qr_label', 'Words under the QR (empty = "Scan to pay / For online payment")'), ('print_header', 'Extra line under business name'), ('print_thanks', 'Thank-you line (empty = default)')])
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
            ]),
          ]),
        ),
      ]),
    );
    final preview = BillPreview(key: ValueKey(look));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 860
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: tabs),
                const SizedBox(width: 16),
                SizedBox(width: 340, child: preview),
              ])
            : Column(children: [tabs, const SizedBox(height: 8), preview]),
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
                app.shareOwnerLogin();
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
              // 1.4.11: one login in more than one business (owner's tick, off by default).
              if (!app.isFieldDevice && app.businesses.list.length > 1 && !self &&
                  role != DefaultRoles.owner && role != DefaultRoles.admin && app.can(Perm.setup)) ...[
                const SizedBox(height: 12),
                const Text('Also works in', style: TextStyle(fontWeight: FontWeight.bold)),
                const Text('Same username and password there. Routes, recovery and cash stay separate in each business; '
                    'the business is picked at login.'),
                for (final bz in app.businesses.list)
                  if (bz['id'] != app.businesses.current)
                    CheckboxListTile(
                      key: Key('user_in_${bz['id']}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(app.businesses.nameOf(bz)),
                      value: app.sharedBusinessesOf(uid).contains(bz['id']),
                      onChanged: (v) {
                        guarded(c, () {
                          app.setUserInBusiness(uid, bz['id'] as String, v == true);
                          return true;
                        });
                        set(() {});
                      },
                    ),
              ],
              // His ask, 1.4.19: the one looked for most, on top.
              const SizedBox(height: 12),
              CheckboxListTile(
                key: const Key('perm_balance'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Can see customer credit (udhaar)', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Without the tick: customers show, but no balance, khata or previous balance on bills. For this business only.'),
                value: granted.contains(Perm.balanceView),
                onChanged: self || !app.can(Perm.balanceView)
                    ? null
                    : (v) => set(() => v! ? granted.add(Perm.balanceView) : granted.remove(Perm.balanceView)),
              ),
              const SizedBox(height: 12),
              const Text('Permissions', style: TextStyle(fontWeight: FontWeight.bold)),
              const Text('Ticked by the role; you can add or remove single ones for this user.'),
              for (final p in Perm.all)
                if (p != Perm.balanceView)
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


/// A settings section as a coloured box (icon, name, how many options).
class _SecTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Color> colors;
  final int count;
  final VoidCallback onTap;
  const _SecTile({super.key, required this.title, required this.icon, required this.colors, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) => !Z.compact
      ? ZCard(
          onTap: onTap,
          child: Row(children: [
            Chip3D(icon: icon, colors: colors, size: 46, solid: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                Text('$count options', style: TextStyle(color: Z.sub(context), fontSize: 12)),
              ]),
            ),
          ]),
        )
      : Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Ink(
            height: 96,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
            ),
            child: Stack(children: [
              Positioned(right: -6, bottom: -10, child: Icon(icon, size: 54, color: Colors.white.withValues(alpha: .18))),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: Colors.white, size: 22),
                const Spacer(),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
                Text('$count options', style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 11.5)),
              ]),
            ]),
          ),
        ),
      );
}

/// Settings > Fresh start: ticks for what goes to zero.
class FreshStartBox extends StatefulWidget {
  const FreshStartBox({super.key});
  @override
  State<FreshStartBox> createState() => _FreshStartBoxState();
}

class _FreshStartBoxState extends State<FreshStartBox> {
  static const _options = [
    ('sales', 'Sales, profit and expenses', 'Totals up to now go to zero. Old bills stay only in the customer khata.'),
    ('supplier', 'Supplier khata and payments', 'Every supplier starts from zero. Supplier names stay.'),
    ('cash', 'Cash, bank and wallets', 'Cash in hand, bank, JazzCash and EasyPaisa go to zero.'),
    ('staff', 'Staff khata', 'Money given to staff and salary due go to zero. Staff names stay.'),
    ('stock', 'Stock', 'Stock goes to zero. Without a tick the stock stays with its cost, and its profit shows when it is sold.'),
    ('udhaar', 'Customer udhaar', 'Every customer khata goes to zero. Without a tick udhaar stays exactly the same.'),
    ('customers', 'Customer list', 'Customers are taken off the list. Works only with Customer udhaar ticked.'),
  ];
  final ticks = <String>{'sales', 'supplier', 'cash', 'staff'};

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final from = app.db.setting('profit_from');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 18),
      const Text('Fresh start: choose what to clear', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('Only what you tick goes to zero. What you leave without a tick stays exactly as it is. '
          'Products and their rates always stay. A backup is saved first.'),
      for (final o in _options)
        CheckboxListTile(
          key: Key('fresh_${o.$1}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(o.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(o.$3),
          value: ticks.contains(o.$1),
          onChanged: (v) => setState(() {
            v == true ? ticks.add(o.$1) : ticks.remove(o.$1);
            // The list can only go together with the udhaar.
            if (o.$1 == 'customers' && v == true) ticks.add('udhaar');
            if (o.$1 == 'udhaar' && v != true) ticks.remove('customers');
          }),
        ),
      if (from != null) Text('Profit is counted from $from.', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: const Key('reset_stock_profit'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          icon: const Icon(Icons.restart_alt_rounded),
          label: const Text('Fresh start'),
          onPressed: ticks.isEmpty ? null : () => _run(app),
        ),
      ),
    ]);
  }

  Future<void> _run(AppState app) async {
    String names(bool on) => [for (final o in _options) if (ticks.contains(o.$1) == on) o.$2].join(', ');
    final keeps = names(false);
    final owner = await askApproval(context, perm: Perm.licenseManage,
        what: 'Owner only.\nGoes to zero: ${names(true)}.\nStays the same: ${keeps.isEmpty ? '' : '$keeps, '}Products and rates.');
    if (owner == null || !mounted) return;
    final typed = await _ask(context, 'Type ZERO to clear: ${names(true)}', '');
    if (typed?.trim().toUpperCase() != 'ZERO' || !mounted) return;
    String? saved;
    final r = await guardedAsync(context, () async {
      saved = (await app.core.backups.create(Actor.system(), await app.backupDir(), kind: 'auto')).path;
      return app.core.stock.freshStart(owner,
          sales: ticks.contains('sales'), supplier: ticks.contains('supplier'), cash: ticks.contains('cash'), staff: ticks.contains('staff'),
          stock: ticks.contains('stock'), udhaar: ticks.contains('udhaar'), customers: ticks.contains('customers'));
    });
    if (r != null && mounted) {
      toast(context, 'Done. Everything without a tick is as before. Backup from just before: '
          '${(saved ?? '').split(Platform.pathSeparator).last} (Backup > Restore brings it back).');
      setState(() {});
    }
  }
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
