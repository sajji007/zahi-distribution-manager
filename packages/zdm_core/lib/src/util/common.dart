import 'dart:math' as math;
import 'dart:convert';

import 'package:crypto/crypto.dart' as c;
import 'package:uuid/uuid.dart';

/// Stable unique id generator. All records use UUIDs so data created on
/// different devices never collides.
class Ids {
  static const _uuid = Uuid();
  static String newId() => _uuid.v4();
}

/// Clock abstraction so business logic and tests use the same time source.
abstract class Clock {
  DateTime nowUtc();

  /// Pakistan Standard Time is a fixed UTC+05:00 (no daylight saving).
  static const pktOffset = Duration(hours: 5);

  DateTime nowPkt() => nowUtc().add(pktOffset);

  /// Business date (YYYY-MM-DD) in Asia/Karachi.
  String today() => dateKey(nowPkt());

  String nowIso() => nowUtc().toIso8601String();

  static String dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class SystemClock extends Clock {
  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}

/// A clock that tests can move.
class FixedClock extends Clock {
  DateTime _now;
  FixedClock(DateTime nowUtc) : _now = nowUtc.toUtc();
  @override
  DateTime nowUtc() => _now;
  void set(DateTime utc) => _now = utc.toUtc();
  void advance(Duration d) => _now = _now.add(d);
}

/// Money is always integer paisa (1 PKR = 100 paisa). Never use doubles for
/// stored amounts.
class Money {
  static int fromRupees(num rupees) => (rupees * 100).round();

  /// Parses user input like "1,250.50" into paisa. Returns null if invalid.
  static int? parse(String input) {
    final s = input.replaceAll(',', '').trim();
    if (s.isEmpty) return null;
    final m = RegExp(r'^(-)?(\d+)(?:\.(\d{1,2}))?$').firstMatch(s);
    if (m == null) return null;
    final neg = m.group(1) != null;
    final whole = int.parse(m.group(2)!);
    final fracStr = (m.group(3) ?? '').padRight(2, '0');
    final frac = fracStr.isEmpty ? 0 : int.parse(fracStr);
    final v = whole * 100 + frac;
    return neg ? -v : v;
  }

  static String format(int paisa, {bool symbol = true}) {
    final neg = paisa < 0;
    final abs = paisa.abs();
    final rupees = abs ~/ 100;
    final p = abs % 100;
    final digits = rupees.toString();
    // Pakistani grouping uses thousands separators (1,234,567).
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    final body = p == 0 ? buf.toString() : '$buf.${p.toString().padLeft(2, '0')}';
    return '${neg ? '-' : ''}${symbol ? 'Rs ' : ''}$body';
  }

  /// value * num / den rounded half away from zero, integer only.
  static int mulDiv(int value, int num, int den) {
    if (den == 0) return 0;
    final n = value * num;
    final q = n ~/ den;
    final r = n.remainder(den);
    if ((r.abs() * 2) >= den.abs()) {
      return q + ((n < 0) != (den < 0) ? -1 : 1);
    }
    return q;
  }

  /// Splits [total] across [weights] proportionally, so parts always sum
  /// exactly to total (largest remainder method).
  static List<int> allocate(int total, List<int> weights) {
    final sum = weights.fold<int>(0, (a, b) => a + b);
    if (weights.isEmpty) return [];
    if (sum == 0) {
      final base = total ~/ weights.length;
      final out = List<int>.filled(weights.length, base);
      var rem = total - base * weights.length;
      for (var i = 0; rem > 0; i++, rem--) {
        out[i % out.length]++;
      }
      return out;
    }
    final out = <int>[];
    final rems = <MapEntry<int, int>>[];
    var used = 0;
    for (var i = 0; i < weights.length; i++) {
      final n = total * weights[i];
      out.add(n ~/ sum);
      used += n ~/ sum;
      rems.add(MapEntry(i, n.remainder(sum)));
    }
    rems.sort((a, b) => b.value.compareTo(a.value));
    var left = total - used;
    for (var k = 0; left > 0; k++, left--) {
      out[rems[k % rems.length].key]++;
    }
    return out;
  }
}

/// Domain error shown to the user. [code] is stable for translation/tests.
class ZdmException implements Exception {
  final String code;
  final String message;
  ZdmException(this.code, this.message);
  @override
  String toString() => 'ZdmException($code): $message';
}

class PermissionDenied extends ZdmException {
  PermissionDenied(String perm) : super('permission_denied', 'Permission required: $perm');
}

class ValidationError extends ZdmException {
  ValidationError(String code, String message) : super(code, message);
}

class ReadOnlyMode extends ZdmException {
  ReadOnlyMode(String why) : super('read_only', why);
}

String sha256Hex(List<int> bytes) => c.sha256.convert(bytes).toString();

/// Canonical JSON (sorted keys) for hashing and signing.
String canonicalJson(Object? v) => jsonEncode(_canon(v));

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((e) => e.toString()).toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return v.map(_canon).toList();
  return v;
}

void require(bool cond, String code, String message) {
  if (!cond) throw ValidationError(code, message);
}


/// Straight-line distance between two map points, in metres.
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(a));
}
