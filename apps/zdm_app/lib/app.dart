import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'screens/login.dart';
import 'screens/setup_wizard.dart';
import 'screens/shell.dart';
import 'screens/sync.dart' show DevicePairScreen;
import 'state.dart';
import 'ui/zui.dart';

/// Kept for older code that still names the brand colour.
Color get zahiBlue => Z.g2;

ThemeData zdmTheme(Brightness b, {required bool urdu}) => zahiTheme(b, urdu: urdu);

/// Same look on a small phone, a tablet and a big desktop screen: the
/// phone's own text size and the app's text size setting, with a little
/// less on very narrow phones and a little more on very wide screens.
double fitTextScale(MediaQueryData mq, double userScale) {
  final w = mq.size.width;
  final auto = w < 360 ? .92 : w >= 2200 ? 1.15 : w >= 1700 ? 1.07 : 1.0;
  // A phone set to very big text squeezed the pages (his ask): the phone's
  // own size counts up to 1.1; Settings > Text size still makes it bigger.
  final own = mq.textScaler.scale(14) / 14;
  // The PC's text is a step bigger (his ask, after 1.4.23), not in a small window.
  final pc = Z.desktop && w >= 600 && mq.size.height >= 680 ? 1.08 : 1.0;
  return ((w < 600 && own > 1.1 ? 1.1 : own) * userScale * auto * pc).clamp(.8, 1.8);
}

class ZdmApp extends StatelessWidget {
  final AppState state;
  const ZdmApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: Builder(builder: (context) {
          final app = AppScope.of(context);
          if (Z.current != app.palette) Z.apply(app.palette);
          final Widget home = !app.isSetUp
              // Deleted on the PC and cleared: straight to the QR scan.
              ? (app.clearedByOffice ? const DevicePairScreen() : const SetupWizard())
              : app.actor == null
                  ? const LoginScreen()
                  : const Shell();
          return MaterialApp(
            key: ValueKey(app.clearedCount),
            title: S.text(app.lang, 'app_name'),
            debugShowCheckedModeBanner: false,
            theme: zdmTheme(Brightness.light, urdu: app.rtl),
            darkTheme: zdmTheme(Brightness.dark, urdu: app.rtl),
            themeMode: app.themeMode,
            builder: (c, child) {
              final mq = MediaQuery.of(c);
              // Phones get the compact look (small text, flat cards).
              Z.compact = mq.size.width < 600 || app.db.setting('ui_look') == 'compact';
              Widget body = Listener(onPointerDown: (_) => app.touch(), child: child!);
              // One plain font everywhere on the phone (buttons and titles too).
              if (Z.compact) {
                final plain = zahiTheme(Theme.of(c).brightness, urdu: app.rtl, font: 'NotoSans');
                final cat = MaterialLocalizations.of(c).scriptCategory;
                body = Theme(data: zCompactTheme(ThemeData.localize(plain, plain.typography.geometryThemeFor(cat)), urdu: app.rtl), child: body);
              }
              return MediaQuery(
                data: mq.copyWith(textScaler: TextScaler.linear(fitTextScale(mq, app.textScale))),
                child: Directionality(
                  textDirection: app.rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: body,
                ),
              );
            },
            home: home,
          );
        }),
      );
}
