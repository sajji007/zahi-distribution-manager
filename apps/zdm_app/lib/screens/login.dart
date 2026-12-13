import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final user = TextEditingController();
  final secret = TextEditingController();
  bool pin = false;
  String? error;

  void _go() {
    final app = AppScope.read(context);
    try {
      app.login(user.text.trim(), secret.text, pin: pin);
    } catch (e) {
      setState(() => error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final lic = app.license;
    final company = app.db.setting('business_name') ?? '';
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(Icons.local_shipping, size: 64, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(context.tr('app_name'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
              Text(context.tr('tagline'), textAlign: TextAlign.center),
              if (company.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(company, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
              const SizedBox(height: 24),
              if (lic.readOnly || lic.expiringSoon)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(12), child: Text(lic.message)),
                ),
              TextField(key: const Key('login_user'), controller: user, decoration: InputDecoration(labelText: context.tr('username'), prefixIcon: const Icon(Icons.person))),
              const SizedBox(height: 12),
              TextField(
                key: const Key('login_secret'),
                controller: secret,
                obscureText: true,
                keyboardType: pin ? TextInputType.number : TextInputType.visiblePassword,
                decoration: InputDecoration(labelText: context.tr(pin ? 'pin' : 'password'), prefixIcon: const Icon(Icons.lock)),
                onSubmitted: (_) => _go(),
              ),
              SwitchListTile(value: pin, onChanged: (v) => setState(() => pin = v), title: Text(context.tr('use_pin'))),
              if (error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
              FilledButton(key: const Key('login_button'), onPressed: _go, child: Padding(padding: const EdgeInsets.all(10), child: Text(context.tr('login')))),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                TextButton(onPressed: () => app.setLang('en'), child: const Text('English')),
                TextButton(onPressed: () => app.setLang('ur'), child: const Text('اردو')),
              ]),
              const SizedBox(height: 8),
              Text('Zahi Tech', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      ),
    );
  }
}
