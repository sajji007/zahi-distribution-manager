import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'activity.dart' show editEntry;
import 'manage.dart' show cashBankDialog;

/// True when this user may open "Cash and bank" (Owner/Admin, and at least
/// one part of it switched on in Features).
bool canOpenMoney(AppState app) =>
    !app.viewOnly && app.can(Perm.setup) && app.can(Perm.totalsView) && (app.featureOn('real_money') || app.featureOn('cash_count'));

void openMoney(BuildContext context, VoidCallback done) {
  final app = AppScope.read(context);
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const MoneyScreen())))
      .then((_) => done());
}

const _placeIcons = {
  'cash': Icons.payments_rounded, 'bank': Icons.account_balance_rounded,
  'jazzcash': Icons.phone_android_rounded, 'easypaisa': Icons.phone_iphone_rounded,
};

/// Cash and bank on one page (his ask, after 1.4.23): how much is where, put
/// a difference right, and the night count. No debit/credit words.
class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key});
  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  Future<void> _then(Future<bool> f) async {
    if (await f && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final settle = app.core.settle;
    final real = app.featureOn('real_money'), count = app.featureOn('cash_count');
    final counts = count ? settle.cashCounts().take(60).toList() : const <DbRow>[];
    final entries = settle.entries(type: 'money_set');
    return PageFrame(
      title: 'Cash and bank',
      body: ListView(padding: EdgeInsets.all(Z.compact ? 10 : 20), children: [
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth > 700 ? 4 : 2;
          final w = (c.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final (i, p) in SettleService.places.keys.indexed)
              SizedBox(
                key: Key('money_$p'),
                width: w,
                child: StatCard(label: p == 'cash' ? context.tr('cash_in_hand') : PrintLabels.of(p, app.lang), value: rs(settle.money(p)),
                    icon: _placeIcons[p]!, tone: i, width: double.infinity),
              ),
          ]);
        }),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (real)
            FilledButton.icon(key: const Key('real_money'), icon: const Icon(Icons.edit_rounded), label: const Text('Set real amount'),
                onPressed: () => _then(realMoneyDialog(context))),
          if (count)
            FilledButton.icon(key: const Key('cash_count'), icon: const Icon(Icons.nightlight_round), label: const Text('Night cash count'),
                onPressed: () => _then(cashCountDialog(context))),
          if (app.can(Perm.accountingPost))
            OutlinedButton.icon(key: const Key('money_move'), icon: const Icon(Icons.swap_horiz), label: const Text('Cash to bank'),
                onPressed: () => _then(cashBankDialog(context))),
        ]),
        if (count) ...[
          const SectionTitle('Night counts'),
          if (counts.isEmpty) Text('Nothing counted yet.', style: TextStyle(color: Z.sub(context))),
          if (counts.isNotEmpty)
            RowsTable(
              rows: [
                for (final r in counts)
                  () {
                    final d = (r['counted'] as int) - (r['app'] as int);
                    return {...r, 'result': d == 0 ? 'Right' : '${rs(d.abs())} ${d < 0 ? 'short' : 'extra'}${r['fixed'] == true ? ' (put right)' : ''}'};
                  }(),
              ],
              columns: const ['date', 'app', 'counted', 'result', 'by'],
              headers: const {'date': 'Date', 'app': 'App says', 'counted': 'Counted', 'result': 'Difference', 'by': 'By'},
              money: const {'app', 'counted'},
            ),
        ],
        if (entries.isNotEmpty) ...[
          const SectionTitle('Amounts set by hand'),
          Text('Tap one to delete it if it is wrong.', style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
          RowsTable(
            rows: entries,
            columns: const ['date', 'memo', 'amount', 'by_name'],
            headers: const {'date': 'Date', 'memo': 'Details', 'amount': 'Difference', 'by_name': 'By'},
            money: const {'amount'},
            onTap: (r) async {
              if (await editEntry(context, {...r, 'status': ''}) && mounted) setState(() {});
            },
          ),
        ],
      ]),
    );
  }
}

/// Types what is really there; the app then shows it. True when saved.
Future<bool> realMoneyDialog(BuildContext context) async {
  final app = AppScope.read(context);
  final settle = app.core.settle;
  final boxes = {for (final p in SettleService.places.keys) p: TextEditingController()};
  var inProfit = false;
  Map<String, int> typed() => {for (final e in boxes.entries) if (e.value.text.trim().isNotEmpty) e.key: paisa(e.value)};
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final real = typed();
      final changed = {for (final e in real.entries) if (e.value != settle.money(e.key)) e.key: e.value - settle.money(e.key)};
      return ZDialog(
        title: const Text('Set real amount'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Type what is really there now. Leave a box empty to keep it as it is.'),
              for (final p in SettleService.places.keys) ...[
                const SizedBox(height: 10),
                MoneyField(key: Key('real_$p'), controller: boxes[p]!, label: p == 'cash' ? context.tr('cash_in_hand') : PrintLabels.of(p, app.lang),
                    onChanged: (_) => set(() {})),
                Text('App says ${rs(settle.money(p))}'
                    '${changed[p] == null ? '' : ' • ${rs(changed[p]!.abs())} will be ${changed[p]! > 0 ? 'put in' : 'taken out'}'}',
                    style: TextStyle(color: changed[p] == null ? Z.sub(c) : Z.accent(c), fontSize: 12.5, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 12),
              const Text('What is the difference?', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ZPill('Old or own money (not in profit)', selected: !inProfit, onTap: () => set(() => inProfit = false)),
                ZPill('Short or extra (in profit)', selected: inProfit, onTap: () => set(() => inProfit = true)),
              ]),
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('real_save'),
            onPressed: changed.isEmpty
                ? null
                : () {
                    final r = guarded(c, () => settle.setRealMoney(app.actor!, typed(), inProfit: inProfit));
                    if (r != null) Navigator.pop(c, true);
                  },
            child: Text(context.tr('save')),
          ),
        ],
      );
    }),
  );
  if (ok == true && context.mounted) toast(context, context.tr('saved'));
  return ok ?? false;
}

/// Counts the drawer at closing time. True when saved.
Future<bool> cashCountDialog(BuildContext context) async {
  final app = AppScope.read(context);
  final settle = app.core.settle;
  final says = settle.money('cash');
  final held = app.can(Perm.teamView)
      ? app.core.team.staffCash(app.actor!).where((r) => r['user_id'] != app.actor!.userId && (r['in_hand'] as int) > 0).toList()
      : const <DbRow>[];
  final amount = TextEditingController();
  var fix = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final empty = amount.text.trim().isEmpty;
      final d = paisa(amount) - says;
      return ZDialog(
        title: const Text('Night cash count'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('App says: ${rs(says)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              if (held.isNotEmpty)
                Text('Not handed to the office yet: ${held.map((r) => '${r['name']} ${rs(r['in_hand'])}').join(', ')}. '
                    'This is inside the app\'s figure, so add it to your count if they still have it.',
                    style: TextStyle(color: Z.sub(c), fontSize: 12.5)),
              const SizedBox(height: 10),
              MoneyField(key: const Key('count_amount'), controller: amount, label: 'Cash you counted', required: true, onChanged: (_) => set(() {})),
              if (!empty) ...[
                const SizedBox(height: 10),
                Text(d == 0 ? 'Right, nothing is missing.' : '${rs(d.abs())} ${d < 0 ? 'short' : 'extra'}',
                    key: const Key('count_result'),
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: d < 0 ? Z.red : Z.accent(c))),
                if (d != 0) ...[
                  Text('First look for ${d < 0 ? 'an expense or payment' : 'a sale or recovery'} that was not entered.',
                      style: TextStyle(color: Z.sub(c), fontSize: 12.5)),
                  CheckboxListTile(
                    key: const Key('count_fix'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: fix,
                    onChanged: (v) => set(() => fix = v!),
                    title: Text('Make the app show ${rs(paisa(amount))} (counts as ${d < 0 ? 'loss' : 'profit'})'),
                  ),
                ],
              ],
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('count_save'),
            onPressed: empty
                ? null
                : () {
                    final r = guarded(c, () => settle.countCash(app.actor!, paisa(amount), fix: fix && d != 0));
                    if (r != null) Navigator.pop(c, true);
                  },
            child: Text(context.tr('save')),
          ),
        ],
      );
    }),
  );
  if (ok == true && context.mounted) toast(context, context.tr('saved'));
  return ok ?? false;
}

/// True when this user may settle a khata.
bool canSettle(AppState app) =>
    app.featureOn('khata_settlement') && !app.isFieldDevice && !app.viewOnly && app.can(Perm.setup) && app.can(Perm.totalsView);

/// Settles a khata to the balance both sides agreed on. [up] and [down] name
/// the two directions; [balance] plus means [up]. True when saved.
Future<bool> settleDialog(BuildContext context, {required String name, required int balance, required String up, required String down,
    required String Function(int newBalance, String reason) save}) async {
  final amount = TextEditingController(), reason = TextEditingController();
  var plus = balance >= 0;
  String says(int b) => b == 0 ? 'clear' : '${rs(b.abs())} (${b > 0 ? up : down})';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final empty = amount.text.trim().isEmpty;
      final now = plus ? paisa(amount) : -paisa(amount), d = now - balance;
      return ZDialog(
        title: Text('Settlement: $name'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('App says: ${says(balance)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 10),
              MoneyField(key: const Key('settle_amount'), controller: amount, label: 'Right balance (0 = clear)', required: true,
                  onChanged: (_) => set(() {})),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ZPill(up, selected: plus, onTap: () => set(() => plus = true)),
                ZPill(down, selected: !plus, onTap: () => set(() => plus = false)),
              ]),
              const SizedBox(height: 10),
              TextField(key: const Key('settle_reason'), controller: reason, decoration: InputDecoration(labelText: context.tr('reason'))),
              if (!empty && d != 0) ...[
                const SizedBox(height: 10),
                Text('Difference ${rs(d.abs())}. After this: ${says(now)}',
                    key: const Key('settle_diff'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
              const SizedBox(height: 6),
              Text('Only the khata and profit change by the difference. Cash and bank stay. Money really given or received goes in as a payment.',
                  style: TextStyle(color: Z.sub(c), fontSize: 12.5)),
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('settle_save'),
            onPressed: empty || d == 0
                ? null
                : () {
                    if (guarded(c, () => save(now, reason.text)) != null) Navigator.pop(c, true);
                  },
            child: Text(context.tr('save')),
          ),
        ],
      );
    }),
  );
  if (ok == true && context.mounted) toast(context, context.tr('saved'));
  return ok ?? false;
}

/// What we owed a supplier from before the app. True when saved.
Future<bool> supplierOldBalanceDialog(BuildContext context, String supplierId) async {
  final app = AppScope.read(context);
  final sup = app.core.suppliers;
  final was = sup.opening(supplierId)?['amount'] as int? ?? 0, bal = sup.balance(supplierId);
  final amount = TextEditingController(text: was == 0 ? '' : Money.format(was.abs(), symbol: false).replaceAll(',', ''));
  var owe = was >= 0;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final now = owe ? paisa(amount) : -paisa(amount), after = bal - was + now;
      return ZDialog(
        title: Text('Old balance: ${sup.get(supplierId)['name']}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('What was left from before the bills entered in this app. Do not add new bills here: they count by themselves.'),
              const SizedBox(height: 10),
              MoneyField(key: const Key('old_amount'), controller: amount, label: 'Old balance (0 = none)', onChanged: (_) => set(() {})),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ZPill('We owe the supplier', selected: owe, onTap: () => set(() => owe = true)),
                ZPill('Our advance', selected: !owe, onTap: () => set(() => owe = false)),
              ]),
              const SizedBox(height: 10),
              Text('Khata now: ${rs(bal)}\nAfter this: ${rs(after)}', key: const Key('old_after'), style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('Cash, bank, stock and profit do not change.', style: TextStyle(color: Z.sub(c), fontSize: 12.5)),
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(
            key: const Key('old_save'),
            onPressed: now == was
                ? null
                : () {
                    final r = guarded(c, () {
                      sup.setOpening(app.actor!, supplierId, now);
                      return true;
                    });
                    if (r == true) Navigator.pop(c, true);
                  },
            child: Text(context.tr('save')),
          ),
        ],
      );
    }),
  );
  if (ok == true && context.mounted) toast(context, context.tr('saved'));
  return ok ?? false;
}
