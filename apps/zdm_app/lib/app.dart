import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'screens/login.dart';
import 'screens/setup_wizard.dart';
import 'screens/shell.dart';
import 'state.dart';

const zahiBlue = Color(0xFF1E5AA8);

ThemeData zdmTheme(Brightness b, {required bool urdu}) {
  final scheme = ColorScheme.fromSeed(seedColor: zahiBlue, brightness: b, primary: b == Brightness.light ? zahiBlue : null);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: urdu ? 'NotoNaskh' : null,
    scaffoldBackgroundColor: b == Brightness.light ? Colors.white : null,
    appBarTheme: AppBarTheme(
      backgroundColor: b == Brightness.light ? zahiBlue : null,
      foregroundColor: b == Brightness.light ? Colors.white : null,
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    visualDensity: VisualDensity.standard,
  );
}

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
