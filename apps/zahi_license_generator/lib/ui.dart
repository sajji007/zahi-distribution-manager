import 'package:material_ui/material_ui.dart';

/// The "Hara Bazaar" look shared with Zahi Distribution Manager:
/// green and orange, soft cards and 3D icon chips.
class G {
  static const g1 = Color(0xFF22C55E);
  static const g2 = Color(0xFF059669);
  static const o1 = Color(0xFFFDBA74);
  static const o2 = Color(0xFFF97316);
  static const bg = Color(0xFFF2F7F4);
  static const ink = Color(0xFF0E2A1F);
  static const muted = Color(0xFF6B8077);
  static const soft = Color(0xFFDCFCE7);
  static const line = Color(0xFFE3ECE6);
  static const green = [g1, g2];
  static const orange = [o1, o2];
  static const blue = [Color(0xFF7DD3FC), Color(0xFF2563EB)];
  static const purple = [Color(0xFFC4B5FD), Color(0xFF7C3AED)];
  static const red = [Color(0xFFFCA5A5), Color(0xFFDC2626)];
  static const font = 'Poppins';
  static const fallback = ['NotoSans', 'Segoe UI', 'Segoe UI Emoji'];

  static LinearGradient grad(List<Color> c) => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c);
}

ThemeData generatorTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: G.g2, primary: G.g2, secondary: G.o2, surface: Colors.white);
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
  const text = TextStyle(fontFamily: G.font, fontFamilyFallback: G.fallback);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: G.font,
    fontFamilyFallback: G.fallback,
    scaffoldBackgroundColor: G.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: G.bg,
      foregroundColor: G.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(fontFamily: G.font, fontSize: 21, fontWeight: FontWeight.w800, color: G.ink),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: b(G.line),
      enabledBorder: b(G.line),
      focusedBorder: b(G.g2, 2),
      labelStyle: const TextStyle(color: G.muted, fontWeight: FontWeight.w500),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: G.g2,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: text.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: G.ink,
        backgroundColor: Colors.white,
        side: const BorderSide(color: G.line),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: text.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: G.g2,
      side: const BorderSide(color: G.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: text.copyWith(fontWeight: FontWeight.w600, color: G.ink),
      secondaryLabelStyle: text.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
      checkmarkColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: G.muted,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      indicator: BoxDecoration(gradient: G.grad(G.green), borderRadius: BorderRadius.circular(999)),
      labelStyle: text.copyWith(fontWeight: FontWeight.w700),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      titleTextStyle: const TextStyle(fontFamily: G.font, fontSize: 20, fontWeight: FontWeight.w800, color: G.ink),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: G.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

/// A rounded square icon with a gradient, a coloured shadow and a gloss: the "3D" chip.
class Chip3D extends StatelessWidget {
  final IconData icon;
  final List<Color> colors;
  final double size;
  const Chip3D(this.icon, {super.key, this.colors = G.green, this.size = 48});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: G.grad(colors),
          borderRadius: BorderRadius.circular(size * .32),
          boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .35), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Stack(children: [
          Positioned(
            left: size * .12,
            right: size * .12,
            top: size * .06,
            height: size * .38,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(size * .25),
                gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: .45), Colors.white.withValues(alpha: 0)]),
              ),
            ),
          ),
          Center(child: Icon(icon, color: Colors.white, size: size * .5)),
        ]),
      );
}

class GCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  const GCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.margin});
  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: G.line),
          boxShadow: [BoxShadow(color: G.g2.withValues(alpha: .06), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: child,
      );
}

class CardTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? sub;
  final List<Color> colors;
  final Widget? trailing;
  const CardTitle(this.icon, this.title, {super.key, this.sub, this.colors = G.green, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          Chip3D(icon, colors: colors, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: G.ink)),
              if (sub != null) Text(sub!, style: const TextStyle(fontSize: 12.5, color: G.muted)),
            ]),
          ),
          ?trailing,
        ]),
      );
}

/// Big green call-to-action button with a gradient.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final List<Color> colors;
  final bool busy;
  const GradientButton({super.key, required this.label, this.icon, this.onPressed, this.colors = G.green, this.busy = false});
  @override
  Widget build(BuildContext context) {
    final on = onPressed != null && !busy;
    return Opacity(
      opacity: on ? 1 : .6,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: G.grad(colors),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .35), blurRadius: 16, offset: const Offset(0, 8))],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: on ? onPressed : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 17),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                if (busy)
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                else if (icon != null)
                  Icon(icon, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Text(busy ? 'Please wait…' : label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class Badge2 extends StatelessWidget {
  final String text;
  final Color color;
  const Badge2(this.text, {super.key, this.color = G.g2});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(9)),
        child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11.5)),
      );
}

/// The Zahi Tech mark: a white shield on a green chip.
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 46});
  @override
  Widget build(BuildContext context) => Chip3D(Icons.verified_user_rounded, colors: G.orange, size: size);
}
