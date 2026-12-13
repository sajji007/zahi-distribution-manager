import 'package:material_ui/material_ui.dart';
import 'package:zdm_core/zdm_core.dart' hide Row;

import '../i18n.dart';
import '../state.dart';
import '../ui/widgets.dart';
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
      builder: (c) => AlertDialog(
        title: Text(S.text(lang, 'recovery_code')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Write this code on paper and keep it safe. You need it to restore a backup on a new computer.'),
          const SizedBox(height: 12),
          SelectableText(code, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 1.5)),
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

  @override
  Widget build(BuildContext context) {
    String t(String k) => S.text(lang, k);
    return Directionality(
      textDirection: lang == 'ur' ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: Text('${t('app_name')} — ${t('setup_title')}')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Stepper(
              currentStep: step,
              onStepTapped: (s) => s < step ? setState(() => step = s) : null,
              onStepCancel: step == 0 ? null : () => setState(() => step--),
              onStepContinue: () {
                if (!forms[step].currentState!.validate()) return;
                step == 2 ? _finish() : setState(() => step++);
              },
              controlsBuilder: (c, d) => Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(children: [
                  FilledButton(key: Key('wizard_next_${d.stepIndex}'), onPressed: d.onStepContinue, child: Text(step == 2 ? t('finish') : t('next'))),
                  const SizedBox(width: 8),
                  if (step > 0) TextButton(onPressed: d.onStepCancel, child: Text(t('back'))),
                ]),
              ),
              steps: [
                Step(
                  title: Text(t('company')),
                  isActive: step >= 0,
                  content: Form(
                    key: forms[0],
                    child: Column(children: [
                      SegmentedButton<String>(
                        segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
                        selected: {lang},
                        onSelectionChanged: (s) => setState(() => lang = s.first),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(key: const Key('business'), controller: business, decoration: InputDecoration(labelText: t('business_name')), validator: req),
                      const SizedBox(height: 8),
                      TextFormField(key: const Key('owner'), controller: owner, decoration: InputDecoration(labelText: t('owner_name')), validator: req),
                      const SizedBox(height: 8),
                      TextFormField(key: const Key('phone'), controller: phone, decoration: InputDecoration(labelText: t('phone')), validator: req, keyboardType: TextInputType.phone),
                      const SizedBox(height: 8),
                      TextFormField(controller: address, decoration: InputDecoration(labelText: t('address'))),
                      const SizedBox(height: 8),
                      TextFormField(controller: city, decoration: const InputDecoration(labelText: 'City')),
                      const SizedBox(height: 8),
                      TextFormField(controller: ntn, decoration: const InputDecoration(labelText: 'NTN (optional)')),
                      const SizedBox(height: 16),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          icon: const Icon(Icons.phone_android),
                          label: const Text('This is a salesman or driver phone: connect it to the office'),
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DevicePairScreen())),
                        ),
                      ),
                    ]),
                  ),
                ),
                Step(
                  title: Text(t('business_type')),
                  isActive: step >= 1,
                  content: Form(
                    key: forms[1],
                    child: Column(children: [
                      for (final p in businessPresets)
                        RadioListTile<String>(
                          value: p.key,
                          groupValue: type,
                          onChanged: (v) => setState(() => type = v!),
                          title: Text(lang == 'ur' ? p.nameUr : p.name),
                          subtitle: Text(p.units.join(', ')),
                        ),
                    ]),
                  ),
                ),
                Step(
                  title: Text(t('login')),
                  isActive: step >= 2,
                  content: Form(
                    key: forms[2],
                    child: Column(children: [
                      TextFormField(key: const Key('username'), controller: username, decoration: InputDecoration(labelText: t('username')),
                          validator: (v) => RegExp(r'^[A-Za-z0-9_.-]{3,32}$').hasMatch(v ?? '') ? null : '3 to 32 letters or digits'),
                      const SizedBox(height: 8),
                      TextFormField(key: const Key('password'), controller: password, obscureText: true, decoration: InputDecoration(labelText: t('password')),
                          validator: (v) => (v ?? '').length < 6 ? 'At least 6 characters' : null),
                      const SizedBox(height: 8),
                      TextFormField(key: const Key('password2'), controller: password2, obscureText: true, decoration: InputDecoration(labelText: '${t('password')} (again)'),
                          validator: (v) => v != password.text ? 'Passwords do not match' : null),
                      const SizedBox(height: 8),
                      TextFormField(controller: pin, obscureText: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: '${t('pin')} (4-6 digits, optional)'),
                          validator: (v) => (v ?? '').isEmpty || RegExp(r'^\d{4,6}$').hasMatch(v!) ? null : '4 to 6 digits'),
                      const SizedBox(height: 8),
                      TextFormField(controller: warehouse, decoration: InputDecoration(labelText: t('warehouse')), validator: req),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
