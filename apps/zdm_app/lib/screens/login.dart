import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../state.dart';
import '../ui/auth_frame.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'sync.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final user = TextEditingController();
  final secret = TextEditingController();
  bool pin = false;
  bool show = false;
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
    final company = app.businessName;
    return AuthFrame(
      topActions: [
        _LangPill(label: 'English', on: app.lang != 'ur', onTap: () => app.setLang('en'), light: MediaQuery.sizeOf(context).width < 900),
        const SizedBox(width: 6),
        _LangPill(label: 'اردو', on: app.lang == 'ur', onTap: () => app.setLang('ur'), light: MediaQuery.sizeOf(context).width < 900),
      ],
      child: ZCard(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
        radius: 28,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('welcome_back'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(company.isNotEmpty ? company : context.tr('login_hint'), style: TextStyle(color: Z.sub(context), fontWeight: FontWeight.w500)),
          if (app.businesses.list.length > 1) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: const Key('login_business'),
              initialValue: app.businesses.current,
              decoration: const InputDecoration(labelText: 'Business'),
              items: [
                for (final b in app.businesses.list)
                  DropdownMenuItem(value: b['id'] as String,
                      child: Text(b['id'] == app.businesses.current && company.isNotEmpty ? company : app.businesses.nameOf(b))),
              ],
              onChanged: (v) {
                if (v != null && v != app.businesses.current) app.switchBusiness(v);
              },
            ),
          ],
          const SizedBox(height: 18),
          if (lic.readOnly || lic.expiringSoon)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Icon(Icons.info_outline, color: Z.o2, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(lic.message, style: const TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w600))),
              ]),
            ),
          Row(children: [
            Expanded(child: _ModeTab(label: context.tr('password'), icon: Icons.password_rounded, on: !pin, onTap: () => setState(() => pin = false))),
            const SizedBox(width: 8),
            Expanded(child: _ModeTab(label: context.tr('pin'), icon: Icons.dialpad_rounded, on: pin, onTap: () => setState(() => pin = true))),
          ]),
          const SizedBox(height: 16),
          TextField(
            key: const Key('login_user'),
            controller: user,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: context.tr('username'), prefixIcon: const Icon(Icons.person_rounded)),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('login_secret'),
            controller: secret,
            obscureText: !show,
            keyboardType: pin ? TextInputType.number : TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: context.tr(pin ? 'pin' : 'password'),
              prefixIcon: Icon(pin ? Icons.dialpad_rounded : Icons.lock_rounded),
              suffixIcon: IconButton(
                tooltip: show ? 'Hide' : 'Show',
                icon: Icon(show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                onPressed: () => setState(() => show = !show),
              ),
            ),
            onSubmitted: (_) => _go(),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                const Icon(Icons.error_outline, color: Z.red, size: 18),
                const SizedBox(width: 6),
                Expanded(child: Text(error!, style: const TextStyle(color: Z.red, fontWeight: FontWeight.w600))),
              ]),
            ),
          const SizedBox(height: 20),
          GradientButton(
            key: const Key('login_button'),
            label: context.tr('login'),
            icon: Icons.login_rounded,
            onPressed: _go,
          ),
          if (app.isFieldDevice) ...[
            const SizedBox(height: 8),
            if (app.refusedByOffice || app.clearedByOffice)
              Text(
                app.refusedByOffice
                    ? 'The office computer no longer accepts this phone. Make a new QR code there and scan it here.'
                    : AppState.removedText,
                key: const Key('phone_refused'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            TextButton.icon(
              key: const Key('pair_another'),
              onPressed: () => DevicePairScreen.another(context),
              icon: const Icon(Icons.add_business_rounded, size: 20),
              label: Text(context.tr('pair_another')),
            ),
          ],
          const SizedBox(height: 14),
          Text('Zahi Distribution Manager • Zahi Tech', textAlign: TextAlign.center, style: TextStyle(color: Z.sub(context), fontSize: 12)),
        ]),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;
  const _ModeTab({required this.label, required this.icon, required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: on ? Z.softOf(context) : Z.bgOf(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? Z.g1 : Colors.transparent, width: 1.5),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: on ? Z.accent(context) : Z.sub(context)),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: on ? Z.accent(context) : Z.sub(context))),
          ]),
        ),
      );
}

class _LangPill extends StatelessWidget {
  final String label;
  final bool on;
  final bool light;
  final VoidCallback onTap;
  const _LangPill({required this.label, required this.on, required this.onTap, this.light = false});
  @override
  Widget build(BuildContext context) {
    final fg = light ? (on ? Z.g2 : Colors.white) : (on ? Colors.white : Z.sub(context));
    final bg = light ? (on ? Colors.white : Colors.white.withValues(alpha: .2)) : null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: bg ?? (on ? null : Z.card(context)),
          gradient: !light && on ? Z.grad(Z.green) : null,
          borderRadius: BorderRadius.circular(999),
          boxShadow: light ? null : Z.shadow(context, strength: .5),
        ),
        child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }
}
