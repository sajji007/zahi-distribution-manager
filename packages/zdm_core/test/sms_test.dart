import 'package:test/test.dart';
import 'package:zdm_core/zdm_core.dart';

void main() {
  test('SMS link and QR carry the number and the whole text', () {
    const text = 'Ali & Sons\nBalance: Rs 1,500';
    final u = WhatsApp.smsLink('0300-1234567', text);
    expect(u.toString(), startsWith('sms:+923001234567?body='));
    expect(u.toString(), isNot(contains('+Sons'))); // spaces must be %20, not +
    expect(Uri.decodeComponent(u.query.substring(5)), text);
    expect(WhatsApp.smsQr('03001234567', text), 'SMSTO:+923001234567:$text');
    expect(() => WhatsApp.smsLink('', text), throwsA(isA<ValidationError>()));
  });
}
