import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../screens/shell.dart' show AppLogo;
import 'zui.dart';

/// Frame for the first screens (setup and login): a green welcome panel
/// beside the form on Windows, and a green curved header above it on phones.
class AuthFrame extends StatelessWidget {
  final Widget child;
  final String? headline;
  final String? subline;
  final List<Widget> topActions;
  const AuthFrame({super.key, required this.child, this.headline, this.subline, this.topActions = const []});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;
    final title = headline ?? context.tr('app_name');
    final sub = subline ?? context.tr('tagline');
    if (wide) {
      return Scaffold(
        body: Row(children: [
          Expanded(
            flex: 5,
            child: _Hero(title: title, sub: sub, big: true),
          ),
          Expanded(
            flex: 6,
            child: Stack(children: [
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: child),
                ),
              ),
              PositionedDirectional(top: 16, end: 16, child: Row(children: topActions)),
            ]),
          ),
        ]),
      );
    }
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(children: [
          SizedBox(
            height: 250,
            child: Stack(children: [
              Positioned.fill(child: _Hero(title: title, sub: sub, big: false)),
              PositionedDirectional(top: MediaQuery.paddingOf(context).top + 8, end: 12, child: Row(children: topActions)),
            ]),
          ),
          Transform.translate(
            offset: const Offset(0, -40),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child),
          ),
        ]),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final String title;
  final String sub;
  final bool big;
  const _Hero({required this.title, required this.sub, required this.big});

  @override
  Widget build(BuildContext context) {
    final r = big ? BorderRadius.zero : const BorderRadius.vertical(bottom: Radius.circular(36));
    return Container(
      decoration: BoxDecoration(borderRadius: r, gradient: Z.grad(const [Color(0xFF2BD46B), Z.g2])),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned(right: -60, top: -60, child: _circle(240, .12)),
        Positioned(left: -40, bottom: -70, child: _circle(200, .10)),
        if (big) ...[
          const Positioned(right: 70, bottom: 150, child: _Float(icon: Icons.local_shipping_rounded, tone: 2, size: 74)),
          const Positioned(right: 190, bottom: 90, child: _Float(icon: Icons.inventory_2_rounded, tone: 1, size: 60)),
          const Positioned(right: 60, bottom: 50, child: _Float(icon: Icons.payments_rounded, tone: 4, size: 56)),
        ],
        SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(big ? 48 : 22, big ? 48 : 18, big ? 48 : 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: big ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .25), borderRadius: BorderRadius.circular(big ? 26 : 22)),
                  child: AppLogo(size: big ? 72 : 54),
                ),
                SizedBox(height: big ? 26 : 14),
                Text(title, style: TextStyle(color: Colors.white, fontSize: big ? 34 : 23, fontWeight: FontWeight.w800, height: 1.15)),
                const SizedBox(height: 6),
                Text(sub, style: TextStyle(color: Colors.white.withValues(alpha: .92), fontSize: big ? 16 : 13.5, fontWeight: FontWeight.w500)),
                if (big) ...[
                  const SizedBox(height: 28),
                  for (final f in const [
                    (Icons.wifi_off_rounded, 'Works without internet'),
                    (Icons.phone_android_rounded, 'Windows office + salesman phones'),
                    (Icons.lock_rounded, 'Your data stays on your computer'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(11)),
                          child: Icon(f.$1, color: Colors.white, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Text(f.$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  const SizedBox(height: 30),
                  Text('Zahi Tech', style: TextStyle(color: Colors.white.withValues(alpha: .8), fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _circle(double s, double a) => Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: a)));
}

class _Float extends StatelessWidget {
  final IconData icon;
  final int tone;
  final double size;
  const _Float({required this.icon, required this.tone, required this.size});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .9), borderRadius: BorderRadius.circular(size * .4)),
        child: Chip3D(icon: icon, colors: Z.chip(tone), size: size),
      );
}
