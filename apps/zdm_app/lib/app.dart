import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'screens/login.dart';
import 'screens/setup_wizard.dart';
import 'screens/shell.dart';
import 'state.dart';
import 'ui/zui.dart';

/// Kept for older code that still names the brand colour.
const zahiBlue = Z.g2;

ThemeData zdmTheme(Brightness b, {required bool urdu}) => zahiTheme(b, urdu: urdu);

class ZdmApp extends StatelessWidget {
  final AppState state;
  const ZdmApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: Builder(builder: (context) {
          final app = AppScope.of(context);
          final Widget home = !app.isSetUp
              ? const SetupWizard()
              : app.actor == null
                  ? const LoginScreen()
                  : const Shell();
          return MaterialApp(
            title: S.text(app.lang, 'app_name'),
            debugShowCheckedModeBanner: false,
            theme: zdmTheme(Brightness.light, urdu: app.rtl),
            darkTheme: zdmTheme(Brightness.dark, urdu: app.rtl),
            themeMode: app.themeMode,
            builder: (c, child) => Directionality(
              textDirection: app.rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Listener(onPointerDown: (_) => app.touch(), child: child!),
            ),
            home: home,
          );
        }),
      );
}
