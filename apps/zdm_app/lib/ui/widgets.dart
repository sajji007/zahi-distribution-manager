import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import 'zui.dart';

String rs(Object? paisa) => Money.format((paisa as num?)?.toInt() ?? 0);

/// Message for an error from the business core, in plain words.
String errorText(Object e) {
  if (e is ZdmException) return e.message;
  if (e is LicenseError) return e.message;
  return 'Something went wrong: $e';
}

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    duration: Duration(seconds: error ? 6 : 3),
  ));
}

/// Runs a business action; shows the core's own message if it is refused.
T? guarded<T>(BuildContext context, T Function() action, {String? success}) {
  AppScope.read(context).touch();
  try {
    final r = action();
    if (success != null) toast(context, success);
    return r;
  } catch (e) {
    toast(context, errorText(e), error: true);
    return null;
  }
}

Future<T?> guardedAsync<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  AppScope.read(context).touch();
  try {
    final r = await action();
    if (success != null && context.mounted) toast(context, success);
    return r;
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
    return null;
  }
}

Future<bool> confirm(BuildContext context, String message) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => ZDialog(
      compact: true,
      title: Row(children: [
        Chip3D(icon: Icons.help_outline, colors: Z.orange, size: 40),
        const SizedBox(width: 12),
        Expanded(child: Text(context.tr('confirm'))),
      ]),
      content: Text(message, style: const TextStyle(fontSize: 15)),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('no'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.tr('yes'))),
      ],
    ),
  );
  return r ?? false;
}

/// Money input in rupees (e.g. 1,250.50) returning paisa.
class MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool required;
  final ValueChanged<String>? onChanged;
  const MoneyField({super.key, required this.controller, required this.label, this.required = false, this.onChanged});

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label, prefixText: 'Rs '),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: onChanged,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return required ? '$label?' : null;
          return Money.parse(v!) == null ? 'Enter an amount like 1,250 or 99.50' : null;
        },
      );
}

int paisa(TextEditingController c) => Money.parse(c.text) ?? 0;
int intOf(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

class IntField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool required;
  final ValueChanged<String>? onChanged;
  const IntField({super.key, required this.controller, required this.label, this.required = false, this.onChanged});
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        keyboardType: TextInputType.number,
        onChanged: onChanged,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return required ? '$label?' : null;
          return int.tryParse(v!.trim()) == null ? 'Whole number' : null;
        },
      );
}

/// Searchable list in a dialog, for choosing a customer, product, etc.
/// With [scan], a barcode typed by a USB scanner (it types and presses
/// Enter) or read with the phone camera picks the matching row at once.
Future<DbRow?> pickRow(BuildContext context, String title, List<DbRow> rows, String Function(DbRow) label,
    {String Function(DbRow)? subtitle, DbRow? Function(String code)? scan, String? addLabel, Future<DbRow?> Function()? onAdd}) {
  return showDialog<DbRow>(
    context: context,
    builder: (c) {
      var q = '';
      return StatefulBuilder(builder: (c, set) {
        final shown = rows.where((r) => '${label(r)} ${subtitle?.call(r) ?? ''}'.toLowerCase().contains(q.toLowerCase())).take(200).toList();
        final scanBtn = scan != null && Platform.isAndroid
            ? SquareIconButton(
                key: const Key('scan_barcode'),
                tooltip: context.tr('barcode'),
                icon: Icons.qr_code_scanner,
                onTap: () async {
                  final code = await scanBarcode(c);
                  if (code == null || !c.mounted) return;
                  final hit = scan(code);
                  if (hit != null) {
                    Navigator.pop(c, hit);
                  } else {
                    toast(c, 'No product with barcode $code', error: true);
                  }
                },
              )
            : null;
        return ZDialog(
          title: Row(children: [
            Expanded(child: Text(title)),
            ?scanBtn,
          ]),
          content: SizedBox(
            width: 520,
            height: 480,
            child: Column(children: [
              TextField(
                  key: const Key('pick_search'),
                  autofocus: true,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search')),
                  onChanged: (v) => set(() => q = v),
                  onSubmitted: (v) {
                    final hit = scan == null || v.trim().isEmpty ? null : scan(v.trim());
                    if (hit != null) {
                      Navigator.pop(c, hit);
                    } else if (shown.length == 1) {
                      Navigator.pop(c, shown.first);
                    }
                  }),
              const SizedBox(height: 10),
              Expanded(
                child: shown.isEmpty
                    ? EmptyState(context.tr('no_data'), icon: Icons.search_off)
                    : ZCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: ListView.builder(
                          itemCount: shown.length,
                          itemBuilder: (c, i) => ZRow(
                            leading: LetterAvatar(label(shown[i]), size: 38),
                            title: label(shown[i]),
                            subtitle: subtitle?.call(shown[i]),
                            trailing: Icon(Icons.chevron_right, color: Z.sub(c)),
                            divider: i < shown.length - 1,
                            onTap: () => Navigator.pop(c, shown[i]),
                          ),
                        ),
                      ),
              ),
            ]),
          ),
          actions: [
            if (onAdd != null)
              TextButton.icon(
                key: const Key('pick_add'),
                icon: const Icon(Icons.add),
                label: Text(addLabel ?? context.tr('add')),
                onPressed: () async {
                  final r = await onAdd();
                  if (r != null && c.mounted) Navigator.pop(c, r);
                },
              ),
            OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
          ],
        );
      });
    },
  );
}

/// Plain table of query rows. Columns listed in [money] show as rupees.
class RowsTable extends StatelessWidget {
  final List<DbRow> rows;
  final List<String> columns;
  final Set<String> money;
  final Map<String, String> headers;
  final void Function(DbRow)? onTap;
  /// Adds a Total line that adds up the money columns.
  final bool total;
  /// Money columns left out of the total row (rates per unit).
  final Set<String> noSum;
  const RowsTable({super.key, required this.rows, required this.columns, this.money = const {}, this.headers = const {}, this.onTap, this.total = false,
      this.noSum = const {}});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return Padding(padding: const EdgeInsets.all(12), child: EmptyState(context.tr('no_data'), icon: Icons.inbox_outlined));
    String cell(DbRow r, String c) => money.contains(c) ? rs(r[c]) : '${r[c] ?? ''}';
    String head(String c) => headers[c] ?? context.tr(c);
    final sums = {for (final c in columns) if (total && money.contains(c) && !noSum.contains(c)) c: rows.fold<int>(0, (a, r) => a + ((r[c] as num?)?.toInt() ?? 0))};
    // Phones get one card per row, which is easier to read than a wide table.
    if (MediaQuery.sizeOf(context).width < 600 && columns.length > 1) {
      return Column(children: [
        for (final r in rows)
          ZCard(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            onTap: onTap == null ? null : () => onTap!(r),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cell(r, columns.first), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 4),
              Wrap(spacing: 14, runSpacing: 2, children: [
                for (final c in columns.skip(1))
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${head(c)}: ', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                    TextSpan(
                        text: cell(r, c),
                        style: TextStyle(fontWeight: money.contains(c) ? FontWeight.w800 : FontWeight.w600, fontSize: 13,
                            color: money.contains(c) ? Z.accent(context) : null)),
                  ])),
              ]),
            ]),
          ),
        if (sums.isNotEmpty)
          ZCard(
            key: const Key('rows_total'),
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            color: Z.softOf(context),
            child: Wrap(spacing: 14, runSpacing: 2, children: [
              const Text('Total', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              for (final e in sums.entries) Text('${head(e.key)}: ${rs(e.value)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
          ),
      ]);
    }
    return ZCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: LayoutBuilder(builder: (context, box) => _HScroll(
        child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: box.maxWidth),
        child: DataTable(
          showCheckboxColumn: false,
          // Tighter columns so a report fits the screen; wider ones scroll sideways (bar shown).
          columnSpacing: columns.length > 6 ? 18 : 32,
          horizontalMargin: 14,
          dataRowMinHeight: 38,
          dataRowMaxHeight: 44,
          headingRowHeight: 42,
          columns: [for (final c in columns) DataColumn(label: Text(head(c)), numeric: money.contains(c))],
          rows: [
            for (final r in rows)
              DataRow(
                onSelectChanged: onTap == null ? null : (_) => onTap!(r),
                cells: [
                  for (final c in columns)
                    DataCell(Text(cell(r, c),
                        style: money.contains(c) ? const TextStyle(fontWeight: FontWeight.w700) : null)),
                ],
              ),
            if (sums.isNotEmpty)
              DataRow(
                key: const ValueKey('rows_total'),
                color: WidgetStatePropertyAll(Z.softOf(context)),
                cells: [
                  for (final (i, c) in columns.indexed)
                    DataCell(Text(sums.containsKey(c) ? rs(sums[c]) : (i == 0 ? 'Total' : ''),
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                ],
              ),
          ],
        ),
      ),
      )),
    );
  }
}

/// Sideways scrolling with a scroll bar that is always visible, so a wide
/// table shows that more columns are to the right.
class _HScroll extends StatefulWidget {
  final Widget child;
  const _HScroll({required this.child});
  @override
  State<_HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<_HScroll> {
  final ctrl = ScrollController();
  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
        controller: ctrl,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: ctrl,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 10),
          child: widget.child,
        ),
      );
}

class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final int tone;
  final double width;
  final VoidCallback? onTap;
  const StatCard({super.key, required this.label, required this.value, required this.icon, this.color, this.tone = 0, this.width = 220, this.onTap});
  @override
  Widget build(BuildContext context) {
    // Point-of-sale tile: a solid coloured box with white text.
    final colors = color == null ? Z.chip(tone) : [Color.lerp(color, Colors.white, .35)!, color!];
    final base = colors.last;
    if (Z.compact) {
      // Phone: small white box, coloured figure.
      return SizedBox(
        width: width,
        child: Material(
          color: Z.card(context),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: Z.lineOf(context))),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: 11)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(value, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: Z.isDark(context) ? colors.first : base)),
                ),
              ]),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [base, Color.lerp(base, Colors.black, .2)!]),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [BoxShadow(color: base.withValues(alpha: .28), blurRadius: 12, offset: const Offset(0, 5))],
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19, color: Colors.white)),
                  ),
                ]),
              ),
              if (width == double.infinity || width >= 150)
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(11)),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Standard page with a title and optional floating action.
class PageFrame extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? fab;
  final PreferredSizeWidget? bottom;
  const PageFrame({super.key, required this.title, required this.body, this.actions = const [], this.fab, this.bottom});
  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    final menu = ShellMenu.of(context);
    Widget? leading;
    if (nav.canPop()) {
      leading = Z.compact
          ? IconButton(icon: const Icon(Icons.arrow_back, size: 22), tooltip: 'Back', onPressed: () => nav.maybePop())
          : Padding(padding: const EdgeInsets.all(7), child: SquareIconButton(icon: Icons.arrow_back, tooltip: 'Back', onTap: () => nav.maybePop()));
    } else if (menu != null) {
      leading = Z.compact
          ? IconButton(icon: const Icon(Icons.menu, size: 22), tooltip: 'Menu', onPressed: menu)
          : Padding(padding: const EdgeInsets.all(7), child: SquareIconButton(icon: Icons.menu, tooltip: 'Menu', onTap: menu));
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: Z.compact ? 50 : 64,
        leadingWidth: leading == null ? null : (Z.compact ? 48 : 58),
        backgroundColor: Z.compact ? Z.card(context) : null,
        shape: Z.compact ? Border(bottom: BorderSide(color: Z.lineOf(context))) : null,
        automaticallyImplyLeading: false,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          ...actions,
          // Phone: Sync now on every page, easy to find.
          if (AppScope.of(context).isFieldDevice) const SyncNowButton(),
          const SizedBox(width: 8),
        ],
        leading: leading,
        bottom: bottom,
      ),
      body: body,
      floatingActionButton: fab,
    );
  }
}

String today(BuildContext context) => AppScope.read(context).core.ctx.today();

/// Lets pages open the phone menu from their own app bar.
class ShellMenu extends InheritedWidget {
  final VoidCallback open;
  const ShellMenu({super.key, required this.open, required super.child});
  static VoidCallback? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellMenu>()?.open;
  @override
  bool updateShouldNotify(ShellMenu old) => false;
}

/// Opens the phone camera and returns the first barcode it reads.
Future<String?> scanBarcode(BuildContext context) => showDialog<String>(
      context: context,
      builder: (d) {
        var done = false;
        return ZDialog(
          title: const Text('Scan barcode'),
          content: SizedBox(
            width: 320,
            height: 320,
            child: MobileScanner(onDetect: (cap) {
              final v = cap.barcodes.firstOrNull?.rawValue;
              if (v != null && !done) {
                done = true;
                Navigator.pop(d, v);
              }
            }),
          ),
          actions: [OutlinedButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel')))],
        );
      },
    );

/// Barcode lookup for [pickRow]: the product row, with the unit the code
/// belongs to (e.g. the carton barcode picks the carton) under `scan_unit_id`.
DbRow? Function(String) productScan(ZdmCore core) => (code) {
      final hit = core.products.byBarcode(code);
      if (hit == null || hit.product['active'] != 1) return null;
      return {...hit.product, 'scan_unit_id': hit.unit['id']};
    };

/// Quick date choices for reports and the activity list: one tap shows
/// today, yesterday, the last 7 days, this month or last month.
class QuickDates extends StatelessWidget {
  final String from;
  final String to;
  final void Function(String from, String to) onChanged;
  const QuickDates({super.key, required this.from, required this.to, required this.onChanged});

  static Map<String, (String, String)> ranges(String todayKey) {
    final t = DateTime.parse(todayKey);
    String k(DateTime d) => Clock.dateKey(d);
    final y = t.subtract(const Duration(days: 1));
    final firstThis = DateTime(t.year, t.month, 1);
    final lastPrev = firstThis.subtract(const Duration(days: 1));
    return {
      'Today': (k(t), k(t)),
      'Yesterday': (k(y), k(y)),
      'Last 7 days': (k(t.subtract(const Duration(days: 6))), k(t)),
      'This month': (k(firstThis), k(t)),
      'Last month': (k(DateTime(lastPrev.year, lastPrev.month, 1)), k(lastPrev)),
    };
  }

  @override
  Widget build(BuildContext context) {
    final r = ranges(today(context));
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final e in r.entries)
        ChoiceChip(
          key: Key('qd_${e.key}'),
          label: Text(e.key),
          selected: from == e.value.$1 && to == e.value.$2,
          onSelected: (_) => onChanged(e.value.$1, e.value.$2),
        ),
    ]);
  }
}

/// Owner/manager approval on the spot: they type their username and PIN
/// (or password) on this screen. Returns them as the approver, or null.
Future<Actor?> askApproval(BuildContext context, {required String perm, required String what}) async {
  final app = AppScope.read(context);
  final user = TextEditingController();
  final pin = TextEditingController();
  return showDialog<Actor>(
    context: context,
    builder: (c) => ZDialog(
      title: const Text('Owner / manager approval'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(what),
          const SizedBox(height: 10),
          TextField(key: const Key('approve_user'), controller: user, autofocus: true, decoration: const InputDecoration(labelText: 'Username')),
          const SizedBox(height: 8),
          TextField(key: const Key('approve_pin'), controller: pin, obscureText: true, decoration: const InputDecoration(labelText: 'PIN or password')),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: Text(context.tr('cancel'))),
        FilledButton(
          key: const Key('approve_ok'),
          onPressed: () {
            final a = guarded(c, () => app.core.users.approve(user.text, pin.text, perm: perm, forWhat: what));
            if (a != null) Navigator.pop(c, a);
          },
          child: const Text('Approve'),
        ),
      ],
    ),
  );
}

/// Runs [action]; when the core says it needs approval (discount over the
/// limit, credit limit, stock loss), asks the owner/manager and runs it
/// again with them as the approver.
Future<T?> withApproval<T>(BuildContext context, T Function(Actor? approver) action, {String? success}) async {
  const perms = {'discount_limit': Perm.salesDiscount, 'credit_limit': Perm.creditOverride, 'needs_approval': Perm.stockLossApprove};
  AppScope.read(context).touch();
  try {
    final r = action(null);
    if (success != null) toast(context, success);
    return r;
  } on ZdmException catch (e) {
    final perm = perms[e.code];
    if (perm == null || AppScope.read(context).isFieldDevice) {
      toast(context, errorText(e), error: true);
      return null;
    }
    final approver = await askApproval(context, perm: perm, what: e.message);
    if (approver == null || !context.mounted) return null;
    return guarded(context, () => action(approver), success: success);
  } catch (e) {
    toast(context, errorText(e), error: true);
    return null;
  }
}

/// Phone top bar: sends this phone's work and brings office changes now.
class SyncNowButton extends StatefulWidget {
  const SyncNowButton({super.key});
  @override
  State<SyncNowButton> createState() => _SyncNowButtonState();
}

class _SyncNowButtonState extends State<SyncNowButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: FilledButton.tonalIcon(
        key: const Key('top_sync_now'),
        onPressed: busy
            ? null
            : () async {
                setState(() => busy = true);
                final app = AppScope.read(context);
                final msg = await guardedAsync(context, app.syncNow);
                if (!mounted) return;
                setState(() => busy = false);
                if (msg != null) toast(context, msg);
              },
        icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded, size: 18),
        label: Text(context.tr('sync_now')),
        style: FilledButton.styleFrom(minimumSize: const Size(40, 36), padding: const EdgeInsets.symmetric(horizontal: 10), visualDensity: VisualDensity.compact),
      ),
    );
  }
}
