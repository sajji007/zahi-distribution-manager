import 'package:flutter_test/flutter_test.dart';
import 'package:zdm_app/screens/backup.dart';
import 'package:zdm_core/zdm_core.dart';
import 'package:flutter/foundation.dart';

import 'app_test.dart' show host, newState;

void main() {
  testWidgets('the audit file is offered to the owner, not to the accountant', (t) async {
    final s = await newState(t, setUp: true);
    final o = s.login('owner', 'secret123');
    s.core.users.create(o, username: 'acc', displayName: 'A', role: DefaultRoles.accountant, password: 'secret123');
    await t.pumpWidget(host(s, const BackupScreen()));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('audit_file')), findsOneWidget);
    expect(t.takeException(), isNull);
    s.login('acc', 'secret123');
    await t.pumpWidget(host(s, const BackupScreen(key: Key('again'))));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('audit_file')), findsNothing);
  });
}
