import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/auth_frame.dart';
import '../ui/widgets.dart';
import '../ui/zui.dart';
import 'cloud.dart';
import 'sync.dart';

/// First run: business details, type, language and the owner's login.
class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key});
  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  int step = 0;
  final forms = [GlobalKey<FormState>(), GlobalKey<FormState>(), GlobalKey<FormState>()];
  final business = TextEditingController();
  final owner = TextEditingController();
  final phone = TextEditingController();
  final address = TextEditingController();
  final city = TextEditingController();
  final ntn = TextEditingController();
  final username = TextEditingController(text: 'owner');
  final password = TextEditingController();
  final password2 = TextEditingController();
  final pin = TextEditingController();
  final warehouse = TextEditingController(text: 'Main Warehouse');
  String type = 'general';
  String lang = 'en';

  void _finish() {
    if (!forms[2].currentState!.validate()) return;
    final app = AppScope.read(context);
    final r = guarded(context, () => app.core.setup.run(SetupInput(
          businessName: business.text.trim(),
          ownerName: owner.text.trim(),
          phone: phone.text.trim(),
          address: address.text.trim().isEmpty ? null : address.text.trim(),
          city: city.text.trim().isEmpty ? null : city.text.trim(),
          ntn: ntn.text.trim().isEmpty ? null : ntn.text.trim(),
          businessType: type,
          language: lang,
          adminUsername: username.text.trim(),
          adminPassword: password.text,
          adminPin: pin.text.trim().isEmpty ? null : pin.text.trim(),
          warehouseName: warehouse.text.trim(),
        )));
    if (r == null) return;
    app.db.setSetting('ui_lang', lang);
    final code = app.core.backups.recoveryCode();
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => ZDialog(
        compact: true,
        title: Text(S.text(lang, 'recovery_code')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Write this code on paper and keep it safe. You need it to restore a backup on a new computer.'),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Z.softOf(c), borderRadius: BorderRadius.circular(16)),
            child: SelectableText(code, textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: Z.accent(c))),
          ),
        ]),
        actions: [
          FilledButton(
              onPressed: () {
                Navigator.pop(c);
                app.changed();
              },
              child: const Text('I have written it down')),
        ],
      ),
    );
  }

  String? req(String? v) => (v ?? '').trim().isEmpty ? S.text(lang, 'name') : null;

  static const _typeIcons = <String, IconData>{
    'general': Icons.storefront_rounded,
    'fmcg': Icons.shopping_basket_rounded,
    'beverages': Icons.local_drink_rounded,
    'mineral_water': Icons.water_drop_rounded,
    'dairy': Icons.egg_alt_rounded,
    'bakery': Icons.bakery_dining_rounded,
    'pharma': Icons.medication_rounded,
    'gas': Icons.propane_tank_rounded,
    'frozen': Icons.ac_unit_rounded,
    'cosmetics': Icons.spa_rounded,
  };

  void _next() {
    if (!forms[step].currentState!.validate()) return;
    step == 2 ? _finish() : setState(() => step++);
  }

  @override
  Widget build(BuildContext context) {
    String t(String k) => S.text(lang, k);
    final titles = [t('company'), t('business_type'), t('login')];
    final icons = [Icons.storefront_rounded, Icons.category_rounded, Icons.lock_rounded];
    Widget gap() => const SizedBox(height: 12);
    final body = switch (step) {
      0 => Form(
          key: forms[0],
          child: Column(children: [
            TextFormField(key: const Key('business'), controller: business,
                decoration: InputDecoration(labelText: t('business_name'), prefixIcon: const Icon(Icons.storefront_rounded)), validator: req),
            gap(),
            TextFormField(key: const Key('owner'), controller: owner,
                decoration: InputDecoration(labelText: t('owner_name'), prefixIcon: const Icon(Icons.person_rounded)), validator: req),
            gap(),
            TextFormField(key: const Key('phone'), controller: phone,
                decoration: InputDecoration(labelText: t('phone'), prefixIcon: const Icon(Icons.phone_rounded)), validator: req, keyboardType: TextInputType.phone),
            gap(),
            TextFormField(controller: address, decoration: InputDecoration(labelText: t('address'), prefixIcon: const Icon(Icons.location_on_rounded))),
            gap(),
            Row(children: [
              Expanded(child: TextFormField(controller: city, decoration: const InputDecoration(labelText: 'City'))),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: ntn, decoration: const InputDecoration(labelText: 'NTN (optional)'))),
            ]),
            const SizedBox(height: 14),
            ZCard(
              color: Z.softOf(context),
              padding: const EdgeInsets.all(12),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DevicePairScreen())),
              child: Row(children: [
                Chip3D(icon: Icons.phone_android_rounded, colors: Z.chip(1), size: 40),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('Connect this phone to the office (owner, manager or staff phone)',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                ),
                Icon(Icons.chevron_right_rounded, color: Z.sub(context)),
              ]),
            ),
            const SizedBox(height: 10),
            ZCard(
              key: const Key('owner_cloud_entry'),
              color: Z.softOf(context),
              padding: const EdgeInsets.all(12),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OwnerCloudScreen())),
              child: Row(children: [
                Chip3D(icon: Icons.admin_panel_settings_rounded, colors: Z.chip(2), size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(t('owner_login_setup'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                ),
                Icon(Icons.chevron_right_rounded, color: Z.sub(context)),
              ]),
            ),
          ]),
        ),
      1 => Form(
          key: forms[1],
          child: Column(children: [
            for (var i = 0; i < businessPresets.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ZCard(
                  key: Key('type_${businessPresets[i].key}'),
                  padding: const EdgeInsets.all(12),
                  borderColor: type == businessPresets[i].key ? Z.g1 : null,
                  onTap: () => setState(() => type = businessPresets[i].key),
                  child: Row(children: [
                    Chip3D(icon: _typeIcons[businessPresets[i].key] ?? Icons.storefront_rounded, colors: Z.chip(i), size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(lang == 'ur' ? businessPresets[i].nameUr : businessPresets[i].name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(businessPresets[i].units.join(', '), style: TextStyle(color: Z.sub(context), fontSize: 12.5)),
                      ]),
                    ),
                    Icon(type == businessPresets[i].key ? Icons.check_circle_rounded : Icons.circle_outlined,
                        color: type == businessPresets[i].key ? Z.g1 : Z.lineOf(context)),
                  ]),
                ),
              ),
          ]),
        ),
      _ => Form(
          key: forms[2],
          child: Column(children: [
            TextFormField(key: const Key('username'), controller: username,
                decoration: InputDecoration(labelText: t('username'), prefixIcon: const Icon(Icons.person_rounded)),
                validator: (v) => RegExp(r'^[A-Za-z0-9_.-]{3,32}$').hasMatch(v ?? '') ? null : '3 to 32 letters or digits'),
            gap(),
            TextFormField(key: const Key('password'), controller: password, obscureText: true,
                decoration: InputDecoration(labelText: t('password'), prefixIcon: const Icon(Icons.lock_rounded)),
                validator: (v) => (v ?? '').length < 6 ? 'At least 6 characters' : null),
            gap(),
            TextFormField(key: const Key('password2'), controller: password2, obscureText: true,
                decoration: InputDecoration(labelText: '${t('password')} (again)', prefixIcon: const Icon(Icons.lock_outline_rounded)),
                validator: (v) => v != password.text ? 'Passwords do not match' : null),
            gap(),
            TextFormField(controller: pin, obscureText: true, keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '${t('pin')} (4-6 digits, optional)', prefixIcon: const Icon(Icons.dialpad_rounded)),
                validator: (v) => (v ?? '').isEmpty || RegExp(r'^\d{4,6}$').hasMatch(v!) ? null : '4 to 6 digits'),
            gap(),
            TextFormField(controller: warehouse,
                decoration: InputDecoration(labelText: t('warehouse'), prefixIcon: const Icon(Icons.warehouse_rounded)), validator: req),
          ]),
        ),
    };
    return Directionality(
      textDirection: lang == 'ur' ? TextDirection.rtl : TextDirection.ltr,
      child: AuthFrame(
        headline: t('setup_title'),
        subline: t('app_name'),
        child: ZCard(
          radius: 28,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0)
                  Expanded(
                    child: Container(
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(color: i <= step ? Z.g1 : Z.lineOf(context), borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                GestureDetector(
                  onTap: i < step ? () => setState(() => step = i) : null,
                  child: i <= step
                      ? Chip3D(icon: i < step ? Icons.check_rounded : icons[i], size: 40)
                      : Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: Z.bgOf(context), borderRadius: BorderRadius.circular(14)),
                          child: Icon(icons[i], color: Z.sub(context), size: 20),
                        ),
                ),
              ],
            ]),
            const SizedBox(height: 16),
            Text('${step + 1}/3 • ${titles[step]}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
              selected: {lang},
              onSelectionChanged: (s) => setState(() => lang = s.first),
            ),
            const SizedBox(height: 16),
            body,
            const SizedBox(height: 18),
            Row(children: [
              if (step > 0) ...[
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(onPressed: () => setState(() => step--), icon: const Icon(Icons.arrow_back_rounded), label: Text(t('back'))),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: GradientButton(
                  key: Key('wizard_next_$step'),
                  label: step == 2 ? t('finish') : t('next'),
                  icon: step == 2 ? Icons.check_rounded : Icons.arrow_forward_rounded,
                  onPressed: _next,
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
