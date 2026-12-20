import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'shell.dart' show ListRowTile;

/// One option inside a menu group.
class HubItem {
  final String key;
  final IconData icon;
  final Widget Function() page;
  const HubItem(this.key, this.icon, this.page);
}

/// A menu group (like Reports): coloured boxes, each opens its page inside
/// the group, so the main menu stays short. [open] opens one page at once.
class HubPage extends StatefulWidget {
  final String title;
  final List<HubItem> items;
  final String? open;
  const HubPage({super.key, required this.title, required this.items, this.open});
  @override
  State<HubPage> createState() => _HubPageState();
}

class _HubPageState extends State<HubPage> {
  final _nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final first = widget.items.where((i) => i.key == widget.open).firstOrNull;
    if (first != null) WidgetsBinding.instance.addPostFrameCallback((_) => _push(first));
  }

  void _push(HubItem i) => _nav.currentState?.push(MaterialPageRoute<void>(builder: (_) => i.page()));

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
        onPopWithResult: (_) => _nav.currentState?.maybePop(),
        child: Navigator(
          key: _nav,
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (c) => _tiles(c)),
        ),
      );

  Widget _tiles(BuildContext context) => PageFrame(
        title: widget.title,
        body: LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1100 ? 4 : c.maxWidth >= 700 ? 3 : c.maxWidth >= 520 ? 2 : 1;
          const gap = 12.0;
          final pad = Z.compact ? 10.0 : 20.0;
          final w = (c.maxWidth - pad * 2 - (cols - 1) * gap) / cols;
          if (Z.compact) {
            // Phone: one plain list, a row per page, short hint on one line.
            return ListView(padding: const EdgeInsets.all(10), children: [
              ZCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (var n = 0; n < widget.items.length; n++) ...[
                    if (n > 0) Divider(height: 1, indent: 52, color: Z.lineOf(context)),
                    ListRowTile(
                      key: Key('open_${widget.items[n].key}'),
                      icon: widget.items[n].icon,
                      tone: n,
                      label: context.tr(widget.items[n].key),
                      hint: S.maybe(AppScope.of(context).lang, '${widget.items[n].key}_hint'),
                      onTap: () => _push(widget.items[n]),
                    ),
                  ],
                ]),
              ),
            ]);
          }
          return ListView(padding: EdgeInsets.all(pad), children: [
            Wrap(spacing: gap, runSpacing: gap, children: [
              for (var n = 0; n < widget.items.length; n++)
                SizedBox(
                  width: w,
                  child: _Tile(item: widget.items[n], tone: n, onTap: () => _push(widget.items[n])),
                ),
            ]),
          ]);
        }),
      );
}

class _Tile extends StatelessWidget {
  final HubItem item;
  final int tone;
  final VoidCallback onTap;
  const _Tile({required this.item, required this.tone, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Z.chip(tone + 1);
    final hint = S.maybe(AppScope.of(context).lang, '${item.key}_hint');
    return Material(
      key: Key('open_${item.key}'),
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Z.compact ? 10 : 16),
        onTap: onTap,
        child: Ink(
          padding: EdgeInsets.all(Z.compact ? 12 : 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Z.compact ? 10 : 16),
            color: Z.card(context),
            border: Border.all(color: Z.lineOf(context)),
            // Phone: plain white tile, colour only on the icon.
            gradient: Z.compact
                ? null
                : LinearGradient(
                    colors: [colors.last.withValues(alpha: .10), Z.card(context)],
                    stops: const [0, .55],
                  ),
          ),
          child: Row(children: [
            Container(
              width: Z.compact ? 38 : 46,
              height: Z.compact ? 38 : 46,
              decoration: BoxDecoration(color: colors.last.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
              child: Icon(item.icon, color: colors.last, size: Z.compact ? 21 : 25),
            ),
            SizedBox(width: Z.compact ? 10 : 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr(item.key), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: Z.compact ? 13.5 : 15)),
                if (hint != null)
                  Text(hint, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: Z.compact ? 11 : 12)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: Z.sub(context)),
          ]),
        ),
      ),
    );
  }
}
