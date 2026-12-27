import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// "Hara Bazaar" design system: fresh green with orange, soft 3D cards,
/// rounded fields and shopping-app style tiles. Every screen takes its
/// colours and shapes from here so the look stays the same everywhere.
class Z {
  // The colour set (palette) can be changed in Settings; see [apply].
  /// Phone (narrow screen) look: small fonts, flat white cards, no 3D.
  /// Set by the app on every build from the screen width.
  static bool compact = false;

  static Color g1 = const Color(0xFF6366F1);
  static Color g2 = const Color(0xFF4F46E5);
  static Color o1 = const Color(0xFFFCD34D);
  static Color o2 = const Color(0xFFF59E0B);
  static const red = Color(0xFFEF4444);
  static Color bg = const Color(0xFFF5F6FC);
  static Color ink = const Color(0xFF1E1B4B);
  static Color muted = const Color(0xFF6B7280);
  static Color soft = const Color(0xFFE0E7FF);
  static Color line = const Color(0xFFE5E7F3);
  static Color shadowTint = const Color(0xFF312E81);

  static Color dBg = const Color(0xFF0E1022);
  static Color dCard = const Color(0xFF181B33);
  static Color dLine = const Color(0xFF2A2E52);
  static Color dInk = const Color(0xFFEEF0FF);
  static Color dMuted = const Color(0xFF9CA3C7);
  static Color dSoft = const Color(0xFF23264A);

  static List<Color> get green => [g1, g2];
  static List<Color> get orange => [o1, o2];

  /// Colour sets the owner can pick in Settings. Order: g1 g2 o1 o2 bg ink
  /// muted soft line shadow, then dark bg card line ink muted soft.
  static const palettes = <String, (String, List<int>)>{
    'indigo': ('Royal Indigo', [0xFF818CF8, 0xFF4F46E5, 0xFFFCD34D, 0xFFF59E0B, 0xFFF5F6FC, 0xFF1E1B4B, 0xFF6B7280, 0xFFE0E7FF, 0xFFE5E7F3, 0xFF312E81,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFF9CA3C7, 0xFF23264A]),
    'hara': ('Hara Bazaar', [0xFF22C55E, 0xFF059669, 0xFFFDBA74, 0xFFF97316, 0xFFF2F7F4, 0xFF0E2A1F, 0xFF6B8077, 0xFFDCFCE7, 0xFFE3ECE6, 0xFF105E3C,
      0xFF0B1712, 0xFF14261E, 0xFF24402F, 0xFFE6F2EC, 0xFF93AC9F, 0xFF173A28]),
    'teal': ('Teal & Coral', [0xFF2DD4BF, 0xFF0F766E, 0xFFFDA4AF, 0xFFF43F5E, 0xFFF0F9F8, 0xFF0B2B2A, 0xFF5F7C7A, 0xFFCCFBF1, 0xFFDCEDEA, 0xFF134E4A,
      0xFF081A19, 0xFF10292A, 0xFF1F4342, 0xFFE6F5F3, 0xFF8FB3AF, 0xFF143634]),
    'gold': ('Midnight Gold', [0xFFFACC15, 0xFFCA8A04, 0xFFFDBA74, 0xFFEA580C, 0xFFF7F6F2, 0xFF1C1917, 0xFF78716C, 0xFFFEF9C3, 0xFFE7E5E4, 0xFF422006,
      0xFF0B0F19, 0xFF141B2B, 0xFF232D45, 0xFFF1F5F9, 0xFF94A3B8, 0xFF2A2412]),
    'sky': ('Sky Blue & Lime', [0xFF38BDF8, 0xFF0284C7, 0xFFBEF264, 0xFF65A30D, 0xFFF2F8FC, 0xFF0C2233, 0xFF64788A, 0xFFE0F2FE, 0xFFE1ECF4, 0xFF0C4A6E,
      0xFF07141D, 0xFF0F2130, 0xFF1D3A50, 0xFFE6F3FB, 0xFF8FA9BC, 0xFF0F2C40]),
  };

  /// The PC's own colour sets (his pick, after 1.4.23): dark main colours,
  /// near-black text and clear lines. The first one is the default. The phone
  /// keeps [palettes].
  static const pcPalettes = <String, (String, List<int>)>{
    'navy': ('Navy Blue', [0xFF3B82F6, 0xFF1E40AF, 0xFFFBBF24, 0xFFEA580C, 0xFFEDF1F6, 0xFF0A0F1A, 0xFF334155, 0xFFD6E2FB, 0xFFBCC7D6, 0xFF0F172A,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
    'green': ('Dark Green', [0xFF10B981, 0xFF047857, 0xFFFBBF24, 0xFFEA580C, 0xFFEDF3F0, 0xFF07130E, 0xFF33443C, 0xFFCDEBDD, 0xFFBACBC2, 0xFF064E3B,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
    'blue': ('Deep Blue', [0xFF3B82F6, 0xFF1D4ED8, 0xFFFBBF24, 0xFFEA580C, 0xFFE9F0FA, 0xFF07111F, 0xFF30405A, 0xFFCFE0FF, 0xFFB7C6DE, 0xFF1E3A8A,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
    'violet': ('Deep Indigo', [0xFF818CF8, 0xFF4338CA, 0xFFFBBF24, 0xFFD97706, 0xFFEBEDF7, 0xFF0B0A1F, 0xFF343A4D, 0xFFD5DAFE, 0xFFBFC4DB, 0xFF312E81,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
    'teal_dark': ('Teal', [0xFF22D3EE, 0xFF155E75, 0xFFFBBF24, 0xFFEA580C, 0xFFEBF2F4, 0xFF06151A, 0xFF30464E, 0xFFC9E8EF, 0xFFB5CAD0, 0xFF083344,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
    'maroon': ('Maroon', [0xFFFB7185, 0xFF9F1239, 0xFFFBBF24, 0xFFD97706, 0xFFF5F0F1, 0xFF18090D, 0xFF4A3A3E, 0xFFF9D7DF, 0xFFD3C3C7, 0xFF4C0519,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
    'black': ('Black and Orange', [0xFFFB923C, 0xFFC2410C, 0xFFFBBF24, 0xFFEA580C, 0xFFF1F1F1, 0xFF111111, 0xFF3F3F46, 0xFFFFDFC8, 0xFFC6C6CB, 0xFF27272A,
      0xFF0E1022, 0xFF181B33, 0xFF2A2E52, 0xFFEEF0FF, 0xFFB4BBD6, 0xFF23264A]),
  };

  /// PC side menu in a dark colour: the menu and the mark of the open page.
  static const _menus = <String, (int, int)>{
    'navy': (0xFF0F1B33, 0xFF2563EB), 'green': (0xFF06281C, 0xFF059669), 'teal_dark': (0xFF062A30, 0xFF0E7490),
    'maroon': (0xFF3B0A17, 0xFFBE123C), 'black': (0xFF18181B, 0xFFEA580C),
  };
  static (Color, Color)? get darkMenu {
    final m = desktop && !compact ? _menus[current] : null;
    return m == null ? null : (Color(m.$1), Color(m.$2));
  }

  /// The PC program (not a phone); decides the colour sets and bigger text.
  static bool desktop = !Platform.isAndroid && !Platform.isIOS;

  static Map<String, (String, List<int>)> get choices => desktop ? pcPalettes : palettes;

  /// The colour set in use for a saved name. On the PC the older light sets
  /// turn into the nearest new one.
  static String keyFor(String? name) {
    final n = desktop ? const {'hara': 'green', 'teal': 'teal_dark', 'gold': 'black', 'sky': 'blue'}[name] ?? name : name;
    return choices.containsKey(n) ? n! : choices.keys.first;
  }

  static String current = 'indigo';

  static void apply(String? name) {
    current = keyFor(name);
    final p = choices[current]!;
    final c = [for (final v in p.$2) Color(v)];
    g1 = c[0]; g2 = c[1]; o1 = c[2]; o2 = c[3]; bg = c[4]; ink = c[5]; muted = c[6]; soft = c[7]; line = c[8]; shadowTint = c[9];
    dBg = c[10]; dCard = c[11]; dLine = c[12]; dInk = c[13]; dMuted = c[14]; dSoft = c[15];
  }

  /// Colour pairs for the 3D icon chips (light, dark end of the gradient).
  static const chips = <List<Color>>[
    [Color(0xFF34D399), Color(0xFF059669)],
    [Color(0xFF60A5FA), Color(0xFF2563EB)],
    [Color(0xFFFBBF24), Color(0xFFEA580C)],
    [Color(0xFFF472B6), Color(0xFFDB2777)],
    [Color(0xFFA78BFA), Color(0xFF6D28D9)],
    [Color(0xFF22D3EE), Color(0xFF0891B2)],
    [Color(0xFFFB7185), Color(0xFFE11D48)],
    [Color(0xFF94A3B8), Color(0xFF475569)],
  ];
  static List<Color> chip(int i) => chips[i.abs() % chips.length];

  /// Pastel backgrounds for product pictures.
  static const pastels = <List<Color>>[
    [Color(0xFFE0F2FE), Color(0xFFBAE6FD)],
    [Color(0xFFFEE2E2), Color(0xFFFECACA)],
    [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
    [Color(0xFFECFCCB), Color(0xFFD9F99D)],
    [Color(0xFFCFFAFE), Color(0xFFA5F3FC)],
    [Color(0xFFFCE7F3), Color(0xFFFBCFE8)],
    [Color(0xFFEDE9FE), Color(0xFFDDD6FE)],
    [Color(0xFFDCFCE7), Color(0xFFBBF7D0)],
  ];

  static bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
  static Color card(BuildContext c) => isDark(c) ? dCard : Colors.white;
  static Color text(BuildContext c) => isDark(c) ? dInk : ink;
  static Color sub(BuildContext c) => isDark(c) ? dMuted : muted;
  static Color lineOf(BuildContext c) => isDark(c) ? dLine : line;
  static Color softOf(BuildContext c) => isDark(c) ? dSoft : soft;
  static Color bgOf(BuildContext c) => isDark(c) ? dBg : bg;
  static Color accent(BuildContext c) => isDark(c) ? g1 : g2;

  static List<BoxShadow> shadow(BuildContext c, {double strength = 1}) => compact
      ? const []
      : [BoxShadow(color: Colors.black.withValues(alpha: (isDark(c) ? .25 : .04) * strength), blurRadius: 6, offset: const Offset(0, 1))];

  static LinearGradient grad(List<Color> c) => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c);

  static int hash(String s) {
    var h = 0;
    for (final u in s.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return h;
  }

  /// Picture for a product without a photo: an emoji for common goods
  /// (works on Windows and Android), otherwise the first letters.
  static String? emojiFor(String name, String? category) {
    final s = '$name ${category ?? ''}'.toLowerCase();
    const map = <String, String>{
      'milk': '🥛', 'dairy': '🥛', 'doodh': '🥛', 'yogurt': '🥛', 'dahi': '🥛',
      'water': '💧', 'pani': '💧', 'bottle 19': '💧',
      'cola': '🥤', 'drink': '🥤', 'juice': '🧃', 'pepsi': '🥤', 'sprite': '🥤', 'soda': '🥤', 'beverage': '🥤',
      'chips': '🍟', 'snack': '🍟', 'nimko': '🍟', 'biscuit': '🍪', 'cookie': '🍪', 'cake': '🍰',
      'oil': '🫒', 'ghee': '🧈', 'butter': '🧈', 'tea': '🍵', 'chai': '🍵', 'coffee': '☕',
      'rice': '🍚', 'chawal': '🍚', 'flour': '🌾', 'atta': '🌾', 'sugar': '🍬', 'cheeni': '🍬', 'candy': '🍬', 'toffee': '🍬',
      'soap': '🧼', 'shampoo': '🧴', 'detergent': '🧺', 'surf': '🧺', 'powder': '🧺', 'cream': '🧴', 'lotion': '🧴',
      'egg': '🥚', 'anda': '🥚', 'bread': '🍞', 'noodle': '🍜', 'spice': '🌶️', 'masala': '🌶️', 'salt': '🧂', 'namak': '🧂',
      'chocolate': '🍫', 'ice cream': '🍦', 'fruit': '🍎', 'tissue': '🧻', 'medicine': '💊', 'tablet': '💊',
    };
    for (final e in map.entries) {
      if (s.contains(e.key)) return e.value;
    }
    return null;
  }

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final a = parts.first.characters.first.toUpperCase();
    return parts.length > 1 ? a + parts[1].characters.first.toUpperCase() : a;
  }
}

/// Theme for the whole app (light and dark).
ThemeData zahiTheme(Brightness b, {required bool urdu, String? font}) {
  // PC (his ask, after 1.4.23): the phone's plain font, bolder and easy to read.
  final pc = Z.desktop && font == null;
  final body = pc ? FontWeight.w600 : null;
  final dark = b == Brightness.dark;
  final ink = dark ? Z.dInk : Z.ink;
  final muted = dark ? Z.dMuted : Z.muted;
  final line = dark ? Z.dLine : Z.line;
  final card = dark ? Z.dCard : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: Z.g2, brightness: b).copyWith(
    primary: dark ? Z.g1 : Z.g2,
    onPrimary: Colors.white,
    primaryContainer: dark ? Z.dSoft : Z.soft,
    onPrimaryContainer: dark ? Z.dInk : const Color(0xFF064E3B),
    secondary: Z.o2,
    onSecondary: Colors.white,
    secondaryContainer: dark ? const Color(0xFF3B2414) : const Color(0xFFFFEDD5),
    onSecondaryContainer: dark ? const Color(0xFFFED7AA) : const Color(0xFF9A3412),
    tertiary: const Color(0xFF2563EB),
    surface: card,
    onSurface: ink,
    onSurfaceVariant: muted,
    outline: line,
    outlineVariant: line,
    error: Z.red,
    errorContainer: dark ? const Color(0xFF3F1515) : const Color(0xFFFEE2E2),
    surfaceContainerLowest: card,
    surfaceContainerLow: card,
    surfaceContainer: dark ? const Color(0xFF182C22) : const Color(0xFFF7FBF8),
    surfaceContainerHigh: dark ? const Color(0xFF1B3127) : const Color(0xFFF1F6F3),
    surfaceContainerHighest: dark ? const Color(0xFF203A2E) : const Color(0xFFEAF2ED),
  );
  final family = urdu ? 'NotoNaskh' : (font ?? (pc ? 'NotoSans' : 'Poppins'));
  final fallback = urdu ? const ['Poppins', 'NotoSans', 'Noto Color Emoji', 'Segoe UI Emoji'] : const ['NotoSans', 'NotoNaskh', 'Noto Color Emoji', 'Segoe UI Emoji'];
  final radius16 = BorderRadius.circular(12);
  final base = ThemeData(useMaterial3: true, brightness: b, colorScheme: scheme, fontFamily: family, fontFamilyFallback: fallback);
  final tt = base.textTheme.apply(bodyColor: ink, displayColor: ink);
  return base.copyWith(
    scaffoldBackgroundColor: dark ? Z.dBg : Z.bg,
    canvasColor: dark ? Z.dBg : Z.bg,
    textTheme: tt.copyWith(
      headlineSmall: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 21),
      titleMedium: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      bodyLarge: tt.bodyLarge?.copyWith(fontWeight: body),
      bodyMedium: tt.bodyMedium?.copyWith(fontWeight: body),
      bodySmall: tt.bodySmall?.copyWith(color: muted, fontWeight: body),
      labelLarge: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? Z.dBg : Z.bg,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontSize: 21, fontWeight: FontWeight.w800, color: ink),
    ),
    cardTheme: CardThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: line)),
      clipBehavior: Clip.antiAlias,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w500),
      floatingLabelStyle: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700),
      hintStyle: TextStyle(color: muted.withValues(alpha: .8)),
      prefixIconColor: scheme.primary,
      suffixIconColor: muted,
      border: OutlineInputBorder(borderRadius: radius16, borderSide: BorderSide(color: line, width: 1)),
      enabledBorder: OutlineInputBorder(borderRadius: radius16, borderSide: BorderSide(color: line, width: 1)),
      focusedBorder: OutlineInputBorder(borderRadius: radius16, borderSide: BorderSide(color: scheme.primary, width: 2)),
      errorBorder: OutlineInputBorder(borderRadius: radius16, borderSide: const BorderSide(color: Z.red, width: 1)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: radius16, borderSide: const BorderSide(color: Z.red, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 46),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: radius16),
        elevation: 0,
        textStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: card,
        foregroundColor: scheme.primary,
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: radius16),
        elevation: 0,
        textStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        side: BorderSide(color: line, width: 1),
        shape: RoundedRectangleBorder(borderRadius: radius16),
        backgroundColor: card,
        textStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Z.o2,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      extendedTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 15),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: card,
      selectedColor: scheme.primary,
      secondarySelectedColor: scheme.primary,
      checkmarkColor: Colors.white,
      side: BorderSide(color: line),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w600, color: ink),
      secondaryLabelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        side: WidgetStatePropertyAll(BorderSide(color: line, width: 1)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primaryContainer : card),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : muted),
        textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700)),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: Colors.white,
      unselectedLabelColor: muted,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      labelStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 14),
      unselectedLabelStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w600, fontSize: 14),
      indicator: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(10)),
      labelPadding: const EdgeInsets.symmetric(horizontal: 18),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? Z.dBg : Z.bg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titleTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontSize: 20, fontWeight: FontWeight.w800, color: ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? Z.dBg : Z.bg,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF14181F),
      contentTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, color: Colors.white, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      iconColor: scheme.primary,
      titleTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w600, fontSize: 15, color: ink),
      subtitleTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontSize: pc ? 13.5 : 12.5, fontWeight: body, color: muted),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Z.g1 : line),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : null),
    ),
    dataTableTheme: DataTableThemeData(
      headingTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontWeight: FontWeight.w700, fontSize: 12.5, color: muted),
      dataTextStyle: TextStyle(fontFamily: family, fontFamilyFallback: fallback, fontSize: 13.5, fontWeight: body, color: ink),
      headingRowHeight: 44,
      dividerThickness: 1,
    ),
    popupMenuTheme: PopupMenuThemeData(color: card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: radius16)),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(card),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius16)),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: line),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: card),
    tooltipTheme: TooltipThemeData(decoration: BoxDecoration(color: const Color(0xFF14181F), borderRadius: BorderRadius.circular(10))),
  );
}

/// Rounded icon tile: a pale tint with a coloured icon, or a full colour
/// with a white icon ([solid], used for the main buttons).
class Chip3D extends StatelessWidget {
  final IconData? icon;
  final Widget? child;
  final List<Color>? _colors;
  List<Color> get colors => _colors ?? Z.green;
  final double size;
  final double? iconSize;
  final double? radius;
  final bool solid;
  const Chip3D({super.key, this.icon, this.child, List<Color>? colors, this.size = 52, this.iconSize, this.radius, this.solid = false}) : _colors = colors;

  @override
  Widget build(BuildContext context) {
    if (Z.compact) {
      // Flat: icons sit on a pale tint, letters on a plain colour.
      final s = size * .78;
      final base = colors.last;
      return Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius != null ? radius! * .6 : s * .28),
          color: child != null || solid ? base : base.withValues(alpha: Z.isDark(context) ? .25 : .12),
        ),
        child: Center(child: child ?? Icon(icon, color: solid ? Colors.white : Z.isDark(context) ? colors.first : base, size: iconSize != null ? iconSize! * .8 : s * .52)),
      );
    }
    // PC: a clean pale square with a coloured icon; letters on a plain colour.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius ?? size * .26),
        color: child != null || solid ? colors.last : colors.last.withValues(alpha: Z.isDark(context) ? .25 : .12),
      ),
      child: Center(child: child ?? Icon(icon, color: solid ? Colors.white : Z.isDark(context) ? colors.first : colors.last, size: iconSize ?? size * .5)),
    );
  }
}

/// White rounded card with a soft green-tinted shadow.
class ZCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;
  final Gradient? gradient;
  final Color? borderColor;
  const ZCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin, this.onTap, this.color, this.radius = 22, this.gradient, this.borderColor});

  @override
  Widget build(BuildContext context) {
    final c = Z.compact;
    final max = c ? 10.0 : 14.0;
    final r = BorderRadius.circular(radius > max ? max : radius);
    final padding = c ? this.padding.resolve(Directionality.of(context)) * .7 : this.padding;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? Z.card(context)) : null,
        gradient: gradient,
        borderRadius: r,
        boxShadow: Z.shadow(context),
        border: borderColor != null
            ? Border.all(color: borderColor!, width: c ? 1.5 : 2)
            : gradient == null
                ? Border.all(color: Z.lineOf(context))
                : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: r,
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? Padding(padding: padding, child: child) : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Big green (or orange) button with a soft 3D look.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final List<Color>? _colors;
  List<Color> get colors => _colors ?? Z.green;
  final double height;
  final bool expand;
  final Widget? trailing;
  const GradientButton({super.key, required this.label, this.icon, this.onPressed, List<Color>? colors, this.height = 54, this.expand = true, this.trailing}) : _colors = colors;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    final cs = on ? colors : [Colors.grey.shade400, Colors.grey.shade500];
    final r = BorderRadius.circular(12);
    final content = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (icon != null) ...[Icon(icon, color: Colors.white, size: 21), const SizedBox(width: 10)],
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16))),
      if (trailing != null) ...[const SizedBox(width: 10), trailing!],
    ]);
    return Semantics(
      button: true,
      enabled: on,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: r,
          color: cs.last,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: r,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Center(child: content)),
          ),
        ),
      ),
    );
  }
}

/// Small key hint like "F2" shown next to a menu item on Windows.
class KeyHint extends StatelessWidget {
  final String label;
  final Color? color;
  const KeyHint(this.label, {super.key, this.color});
  @override
  Widget build(BuildContext context) {
    final c = color ?? Z.sub(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(border: Border.all(color: c.withValues(alpha: .6)), borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(fontSize: 10.5, color: c, fontWeight: FontWeight.w600)),
    );
  }
}

/// Solid colour card, used for the main figure on a page.
class HeroBanner extends StatelessWidget {
  final String label;
  final String value;
  final List<(String, String)> minis;
  /// What each of [minis] opens when tapped; null = nothing.
  final List<VoidCallback?> taps;
  final List<Color>? _colors;
  List<Color> get colors => _colors ?? Z.green;
  final Widget? badge;
  const HeroBanner({super.key, required this.label, required this.value, this.minis = const [], this.taps = const [], List<Color>? colors, this.badge}) : _colors = colors;

  VoidCallback? _tap(int i) => i < taps.length ? taps[i] : null;

  /// A figure's name; one that opens a page has a small arrow
  /// (not on the phone, where it would cut the name).
  Widget _miniLabel(int i, TextStyle style) => Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(minis[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
        if (_tap(i) != null && !Z.compact) const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 15),
      ]);

  @override
  Widget build(BuildContext context) {
    if (Z.compact) return _compact(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: colors.last,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500))),
              ?badge,
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 31, fontWeight: FontWeight.w800)),
            ),
            if (minis.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(children: [
                for (var i = 0; i < minis.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: _tap(i),
                      child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(14)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _miniLabel(i, const TextStyle(color: Colors.white, fontSize: 11)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(minis[i].$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                        ),
                      ]),
                    )),
                  ),
                ],
              ]),
            ],
          ]),
        ),
      ]),
    );
  }

  /// Phone look: a slim solid strip with small figures.
  Widget _compact(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: colors.last),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5))),
            ?badge,
          ]),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          if (minis.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(children: [
              for (var i = 0; i < minis.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _tap(i),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _miniLabel(i, const TextStyle(color: Colors.white70, fontSize: 10.5)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(minis[i].$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ])),
                ),
            ]),
          ],
        ]),
      );
}

/// Section heading with an optional action on the other side.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          if (action != null) InkWell(onTap: onAction, child: Text(action!, style: TextStyle(color: Z.accent(context), fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
      );
}

/// Rounded filter pill; the selected one is green.
class ZPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? leading;
  const ZPill(this.label, {super.key, this.selected = false, this.onTap, this.leading});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Z.g2 : Z.card(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? Z.g2 : Z.lineOf(context)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: selected ? Colors.white : Z.sub(context)))),
        ]),
      ),
    );
  }
}

/// One choice in a [FitPills] row. A [pinned] one is never put under "More".
class PillItem {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool pinned;
  final Key? key;
  const PillItem(this.label, {this.key, this.selected = false, this.pinned = false, required this.onTap});
}

/// Filter pills that always fit the width (his ask, 1.4.20): they go on to
/// the next line, never off the side. Past [rows] lines the rest waits under a
/// "More" pill; the chosen one always shows.
class FitPills extends StatefulWidget {
  final List<PillItem> items;
  final int rows;
  const FitPills(this.items, {super.key, this.rows = 2});
  @override
  State<FitPills> createState() => _FitPillsState();
}

class _FitPillsState extends State<FitPills> {
  static const gap = 8.0;
  bool all = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final scaler = MediaQuery.textScalerOf(context);
        final base = DefaultTextStyle.of(context).style.merge(const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600));
        double width(String s) {
          final p = TextPainter(text: TextSpan(text: s, style: base), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)..layout();
          final w = p.width + 35; // the pill's own sides and border
          p.dispose();
          return w > c.maxWidth ? c.maxWidth : w;
        }

        bool fits(Iterable<double> widths) {
          var row = 1, x = 0.0;
          for (final w in widths) {
            if (x > 0 && x + gap + w > c.maxWidth) {
              row++;
              x = 0;
            }
            x += (x > 0 ? gap : 0) + w;
          }
          return row <= widget.rows;
        }

        final items = widget.items, w = [for (final i in items) width(i.label)];
        final show = {for (var i = 0; i < items.length; i++) i};
        final long = !fits(w);
        if (long && !all) {
          final more = width('More (${items.length})');
          for (var i = items.length - 1; i >= 0 && !fits([for (final k in show) w[k], more]); i--) {
            if (!items[i].pinned && !items[i].selected) show.remove(i);
          }
        }
        final hidden = items.length - show.length;
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            // Opened with very many: never more than a third of the screen.
            constraints: BoxConstraints(maxHeight: all ? MediaQuery.sizeOf(context).height / 3 : double.infinity),
            child: SingleChildScrollView(
              child: Wrap(spacing: gap, runSpacing: gap, children: [
                for (final i in show) ZPill(items[i].label, key: items[i].key, selected: items[i].selected, onTap: items[i].onTap),
                if (hidden > 0) ZPill('More ($hidden)', key: const Key('pills_more'), onTap: () => setState(() => all = true)),
                if (long && all) ZPill('Less', key: const Key('pills_less'), onTap: () => setState(() => all = false)),
              ]),
            ),
          ),
        );
      });
}

/// The tabs of the nearest DefaultTabController. When they do not all fit on
/// one line they become pills on more lines, so none is hidden at the side.
class FitTabBar extends StatelessWidget {
  final List<String> labels;
  const FitTabBar(this.labels, {super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final style = (TabBarTheme.of(context).labelStyle ?? Theme.of(context).textTheme.titleSmall ?? const TextStyle()).copyWith(fontWeight: FontWeight.w800);
        var need = 8.0;
        for (final l in labels) {
          final p = TextPainter(text: TextSpan(text: l, style: style), textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context), maxLines: 1)..layout();
          need += p.width + 37;
          p.dispose();
        }
        if (need <= c.maxWidth) return TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final l in labels) Tab(text: l)]);
        final ctrl = DefaultTabController.of(context);
        return AnimatedBuilder(
          animation: ctrl,
          builder: (context, _) => FitPills(rows: 99, [
            for (final (i, l) in labels.indexed) PillItem(l, selected: ctrl.index == i, onTap: () => ctrl.animateTo(i)),
          ]),
        );
      });
}

/// Coloured letter avatar for a customer, staff member or supplier.
class LetterAvatar extends StatelessWidget {
  final String name;
  final double size;
  final List<Color>? colors;
  const LetterAvatar(this.name, {super.key, this.size = 46, this.colors});
  @override
  Widget build(BuildContext context) => Chip3D(
        colors: colors ?? Z.chip(Z.hash(name)),
        size: size,
        radius: size * .32,
        child: Text(Z.initials(name), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * .36)),
      );
}

/// Product picture: the saved photo, or a pastel tile with an emoji or
/// the product's initials.
class ProductThumb extends StatelessWidget {
  final String name;
  final String? category;
  final Uint8List? photo;
  final double size;
  final double? height;
  final double radius;
  const ProductThumb({super.key, required this.name, this.category, this.photo, this.size = 52, this.height, this.radius = 16});

  @override
  Widget build(BuildContext context) {
    final h = height ?? size;
    final colors = Z.pastels[Z.hash(name) % Z.pastels.length];
    final emoji = Z.emojiFor(name, category);
    final dim = h < size ? h : size;
    return Container(
      width: size,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: photo == null ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors) : null,
        image: photo == null ? null : DecorationImage(image: MemoryImage(photo!), fit: BoxFit.cover),
      ),
      alignment: Alignment.center,
      child: photo != null
          ? null
          : emoji != null
              ? Text(emoji, style: TextStyle(fontSize: dim * .5, shadows: [Shadow(color: Colors.black.withValues(alpha: .2), blurRadius: 8, offset: const Offset(0, 5))]))
              : Text(Z.initials(name),
                  style: TextStyle(fontSize: dim * .34, fontWeight: FontWeight.w800, color: Color.lerp(colors.last, Colors.black, .55))),
    );
  }
}

/// Minus / number / plus control used in the cart.
class QtyStepper extends StatelessWidget {
  final int qty;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;
  final Widget? middle;
  const QtyStepper({super.key, required this.qty, required this.onMinus, required this.onPlus, this.middle});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Z.bgOf(context), borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _btn(context, Icons.remove, onMinus, false),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: middle ?? Text('$qty', style: const TextStyle(fontWeight: FontWeight.w800))),
        _btn(context, Icons.add, onPlus, true),
      ]),
    );
  }

  Widget _btn(BuildContext context, IconData i, VoidCallback? on, bool primary) => GestureDetector(
        onTap: on,
        child: primary
            ? Chip3D(icon: i, size: 30, iconSize: 18, radius: 10)
            : Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: Z.card(context), borderRadius: BorderRadius.circular(10), boxShadow: Z.shadow(context, strength: .5)),
                child: Icon(i, size: 18, color: on == null ? Z.sub(context).withValues(alpha: .4) : Z.text(context)),
              ),
      );
}

/// Small coloured label such as "Cash", "Udhaar" or "Kam stock".
class StatusBadge extends StatelessWidget {
  final String text;
  final Color? _color;
  Color get color => _color ?? Z.g2;
  final bool solid;
  const StatusBadge(this.text, {super.key, Color? color, this.solid = false}) : _color = color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: solid ? color : color.withValues(alpha: .13), borderRadius: BorderRadius.circular(9)),
        child: Text(text, style: TextStyle(color: solid ? Colors.white : color, fontWeight: FontWeight.w800, fontSize: 11.5)),
      );
}

/// Shown when a list has nothing in it yet.
class EmptyState extends StatelessWidget {
  final String text;
  final IconData icon;
  final Widget? action;
  const EmptyState(this.text, {super.key, this.icon = Icons.inventory_2_outlined, this.action});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Chip3D(icon: icon, colors: Z.chip(7), size: 64),
            const SizedBox(height: 14),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: Z.sub(context), fontWeight: FontWeight.w600)),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ]),
        ),
      );
}

/// One line in a list card: icon chip, title, subtitle and a value.
class ZRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;
  const ZRow({super.key, required this.leading, required this.title, this.subtitle, this.trailing, this.onTap, this.divider = true});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: Z.compact ? 7 : 11),
          decoration: BoxDecoration(border: divider ? Border(bottom: BorderSide(color: Z.lineOf(context))) : null),
          child: Row(children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: Z.compact ? 13.5 : 14.5)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Z.sub(context), fontSize: Z.compact ? 11.5 : 12.5)),
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ]),
        ),
      );
}

/// Simple bar chart for the last days' sales (no extra package needed).
class BarChartZ extends StatelessWidget {
  final List<(String, int)> bars;
  final double height;
  const BarChartZ({super.key, required this.bars, this.height = 180});
  @override
  Widget build(BuildContext context) {
    final max = bars.fold<int>(1, (m, b) => b.$2 > m ? b.$2 : m);
    return SizedBox(
      height: height + 6 + MediaQuery.textScalerOf(context).scale(11) * 1.5, // bars, gap, day name
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < bars.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Tooltip(
                  message: '${bars[i].$1}: Rs ${bars[i].$2 ~/ 100}',
                  child: Container(
                    height: 6 + (height - 6) * bars[i].$2 / max,
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(6), bottom: Radius.circular(2)),
                      color: i == bars.length - 1 ? Z.g2 : Z.g2.withValues(alpha: .35),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(bars[i].$1, style: TextStyle(fontSize: 11, color: Z.sub(context))),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Dialog that looks like a page on phones (full screen, buttons at the
/// bottom) and like a rounded card on Windows. Short messages stay small.
class ZDialog extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final bool compact;
  const ZDialog({super.key, this.title, this.content, this.actions, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final small = compact || content is Text || content == null;
    final acts = actions ?? const <Widget>[];
    if (w < 600 && !small) {
      return Dialog.fullscreen(
        backgroundColor: Z.bgOf(context),
        child: Scaffold(
          backgroundColor: Z.bgOf(context),
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
                child: Row(children: [
                  SquareIconButton(icon: Icons.close, onTap: () => Navigator.of(context).maybePop()),
                  const SizedBox(width: 12),
                  Expanded(child: DefaultTextStyle.merge(style: TextStyle(fontSize: Z.compact ? 17 : 20, fontWeight: FontWeight.w800), child: title ?? const SizedBox())),
                ]),
              ),
              Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: content ?? const SizedBox())),
              if (acts.isNotEmpty) _bar(context, acts),
            ]),
          ),
        ),
      );
    }
    return Dialog(
      backgroundColor: Z.bgOf(context),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null) ...[
              DefaultTextStyle.merge(style: TextStyle(fontSize: Z.compact ? 17 : 20, fontWeight: FontWeight.w800, color: Z.text(context)), child: title!),
              const SizedBox(height: 14),
            ],
            if (content != null) Flexible(child: content!),
            if (acts.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: acts),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, List<Widget> acts) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: Z.card(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          boxShadow: Z.shadow(context),
        ),
        child: Row(children: [
          for (var i = 0; i < acts.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(flex: i == acts.length - 1 ? 2 : 1, child: SizedBox(height: 52, child: acts[i])),
          ],
        ]),
      );
}

/// Square white button used for back, close and small actions in headers.
class SquareIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Widget? badge;
  const SquareIconButton({super.key, required this.icon, this.onTap, this.tooltip, this.badge});
  @override
  Widget build(BuildContext context) {
    final b = ZCard(
      padding: EdgeInsets.zero,
      radius: 14,
      onTap: onTap,
      child: SizedBox(width: 42, height: 42, child: Icon(icon, size: 21, color: Z.text(context))),
    );
    final w = badge == null ? b : Stack(clipBehavior: Clip.none, children: [b, Positioned(top: -4, right: -4, child: badge!)]);
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}


/// Phone version of the theme: NotoSans, smaller text, flat cards and
/// tighter fields/buttons so more fits on one screen.
ThemeData zCompactTheme(ThemeData t, {required bool urdu}) {
  final line = t.brightness == Brightness.dark ? Z.dLine : Z.line;
  final family = urdu ? 'NotoNaskh' : 'NotoSans';
  final tt = t.textTheme.apply(fontFamily: family, fontSizeFactor: .9);
  final r10 = BorderRadius.circular(10);
  OutlineInputBorder ob(Color c, double w) => OutlineInputBorder(borderRadius: r10, borderSide: BorderSide(color: c, width: w));
  return t.copyWith(
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textTheme: tt.copyWith(
      titleLarge: tt.titleLarge?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
      titleMedium: tt.titleMedium?.copyWith(fontSize: 14.5, fontWeight: FontWeight.w700),
      titleSmall: tt.titleSmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w700),
    ),
    appBarTheme: t.appBarTheme.copyWith(
      titleTextStyle: t.appBarTheme.titleTextStyle?.copyWith(fontFamily: family, fontSize: 17, fontWeight: FontWeight.w700),
    ),
    cardTheme: t.cardTheme.copyWith(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: r10, side: BorderSide(color: line)),
    ),
    listTileTheme: const ListTileThemeData(dense: true, visualDensity: VisualDensity.compact, minVerticalPadding: 4),
    inputDecorationTheme: t.inputDecorationTheme.copyWith(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: ob(line, 1),
      enabledBorder: ob(line, 1),
      focusedBorder: ob(t.colorScheme.primary, 1.5),
      errorBorder: ob(Z.red, 1),
      focusedErrorBorder: ob(Z.red, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: t.filledButtonTheme.style?.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(56, 42)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
        elevation: const WidgetStatePropertyAll(0),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: r10)),
        textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: family, fontWeight: FontWeight.w700, fontSize: 14)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: t.elevatedButtonTheme.style?.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(56, 40)),
        elevation: const WidgetStatePropertyAll(0),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: r10, side: BorderSide(color: line))),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: t.outlinedButtonTheme.style?.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(40, 40)),
        side: WidgetStatePropertyAll(BorderSide(color: line)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: r10)),
      ),
    ),
    chipTheme: t.chipTheme.copyWith(labelStyle: TextStyle(fontFamily: family, fontSize: 12), padding: const EdgeInsets.symmetric(horizontal: 4)),
  );
}
