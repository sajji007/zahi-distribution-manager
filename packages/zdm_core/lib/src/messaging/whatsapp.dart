import '../util/common.dart';

/// WhatsApp messages are prepared here and opened in the user's own
/// WhatsApp (wa.me link or share sheet) for review. ZDM never sends
/// messages by itself and never sends in bulk.
class WhatsApp {
  /// Pakistani mobile to international digits: 0300-1234567 → 923001234567.
  static String? normalize(String? phone) {
    if (phone == null) return null;
    var d = phone.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('0092')) d = d.substring(2);
    if (d.startsWith('03') && d.length == 11) d = '92${d.substring(1)}';
    if (d.startsWith('3') && d.length == 10) d = '92$d';
    if (!RegExp(r'^923\d{9}$').hasMatch(d)) return null;
    return d;
  }

  /// Link that opens a chat with the text filled in; the user taps Send.
  static Uri link(String phone, String text) {
    final n = normalize(phone);
    if (n == null) throw ValidationError('bad_phone', 'Enter a valid Pakistani mobile number');
    return Uri.https('wa.me', '/$n', text.isEmpty ? null : {'text': text});
  }

  /// SMS to the customer's SIM, for shops without WhatsApp: opens the phone's
  /// own message app with the text filled in; the user taps Send.
  static Uri smsLink(String phone, String text) => Uri.parse('sms:+${_mobile(phone)}?body=${Uri.encodeComponent(text)}');

  /// The same as a QR code for the PC: a phone camera reads it and opens the SMS.
  static String smsQr(String phone, String text) => 'SMSTO:+${_mobile(phone)}:$text';

  static String _mobile(String phone) =>
      normalize(phone) ?? (throw ValidationError('bad_phone', 'Enter a valid Pakistani mobile number'));

  static const templates = <String, Map<String, String>>{
    'invoice': {
      'en': 'Assalam-o-Alaikum {customer},\nInvoice {invoice_no} dated {date}\nAmount: {amount}\nPaid: {paid}\nBalance due: {balance}\nThank you — {business}',
      'ur': 'السلام علیکم {customer}،\nبل نمبر {invoice_no} تاریخ {date}\nرقم: {amount}\nادا شدہ: {paid}\nبقایا: {balance}\nشکریہ — {business}',
    },
    'receipt': {
      'en': 'Assalam-o-Alaikum {customer},\nWe received {amount} on {date} (receipt {receipt_no}).\nRemaining balance: {balance}\n— {business}',
      'ur': 'السلام علیکم {customer}،\n{date} کو {amount} وصول ہوئے (رسید {receipt_no})۔\nباقی رقم: {balance}\n— {business}',
    },
    // From a user who may not see the customer's balance.
    'receipt_only': {
      'en': 'Assalam-o-Alaikum {customer},\nWe received {amount} on {date}.\n— {business}',
      'ur': 'السلام علیکم {customer}،\n{date} کو {amount} وصول ہوئے۔\n— {business}',
    },
    'reminder': {
      'en': 'Assalam-o-Alaikum {customer},\nThis is a gentle reminder that your balance with {business} is {balance}. Please arrange payment at your convenience. Thank you.',
      'ur': 'السلام علیکم {customer}،\n{business} کے ساتھ آپ کا بقایا {balance} ہے۔ برائے مہربانی سہولت کے مطابق ادائیگی کر دیں۔ شکریہ۔',
    },
    'monthly_bill': {
      'en': 'Assalam-o-Alaikum {customer},\nYour bill for {month}: {delivered} bottles, amount {amount}.\nPrevious balance: {opening}\nTotal due: {balance}\nBottles with you: {containers}\n— {business}',
      'ur': 'السلام علیکم {customer}،\n{month} کا بل: {delivered} بوتلیں، رقم {amount}۔\nپچھلا بقایا: {opening}\nکل واجب الادا: {balance}\nآپ کے پاس بوتلیں: {containers}\n— {business}',
    },
    'containers': {
      'en': 'Assalam-o-Alaikum {customer},\nOur records show {containers} empty bottles/crates with you. Please return them on the next delivery. — {business}',
      'ur': 'السلام علیکم {customer}،\nہمارے ریکارڈ کے مطابق آپ کے پاس {containers} خالی بوتلیں/کریٹ ہیں۔ اگلی ڈیلیوری پر واپس کر دیں۔ — {business}',
    },
    'order': {
      'en': 'Assalam-o-Alaikum {customer},\nYour order {order_no} is booked for {date}. Amount: {amount}. — {business}',
      'ur': 'السلام علیکم {customer}،\nآپ کا آرڈر {order_no} {date} کے لیے بک ہو گیا۔ رقم: {amount}۔ — {business}',
    },
  };

  /// Fills a template. Money values (int paisa) in [values] are formatted.
  static String render(String template, String lang, Map<String, Object?> values) {
    final t = templates[template]?[lang] ?? templates[template]?['en'] ??
        (throw ValidationError('bad_template', 'Unknown message template'));
    return t.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final v = values[m[1]];
      if (v is int && const {'amount', 'paid', 'balance', 'opening'}.contains(m[1])) return Money.format(v);
      return v?.toString() ?? '';
    });
  }
}
