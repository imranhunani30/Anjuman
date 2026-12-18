import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';

class AppFormatters {
  static final _currencyWhole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static final _currencyDecimal = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static String currency(num amount) {
    final d = amount.toDouble();
    if (d == d.roundToDouble()) {
      return _currencyWhole.format(d);
    }
    return _currencyDecimal.format(d);
  }

  static String monthKey(DateTime dt) => DateFormat('yyyy-MM').format(dt);

  static String monthYearLabel(DateTime dt) => DateFormat('MMM-yyyy').format(dt);

  static String fullMonthYear(DateTime dt) => DateFormat('MMMM yyyy').format(dt);

  static String dateShort(DateTime dt) => DateFormat('dd MMM yyyy').format(dt);

  static String dateTimeShort(DateTime dt) => DateFormat('dd MMM yyyy, hh:mm a').format(dt);

  /// Matches both normalized keys ('2026-11') and legacy labels ('Nov-2026').
  static bool matchesMonth(
    String? storedMonthKey,
    String? storedMonthYear,
    DateTime targetMonth,
  ) {
    final targetKey = monthKey(targetMonth);
    final targetLabel = monthYearLabel(targetMonth).toLowerCase();
    if (storedMonthKey != null && storedMonthKey.trim() == targetKey) {
      return true;
    }
    if (storedMonthYear != null &&
        storedMonthYear.trim().toLowerCase() == targetLabel) {
      return true;
    }
    return false;
  }

  /// Parses 'yyyy-MM' or 'MMM-yyyy' into the first day of that month.
  static DateTime parseMonthDate(
    String? storedMonthKey,
    String? storedMonthYear,
    DateTime fallback,
  ) {
    if (storedMonthKey != null &&
        RegExp(r'^\d{4}-\d{2}$').hasMatch(storedMonthKey.trim())) {
      final parts = storedMonthKey.trim().split('-');
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) {
        return DateTime(y, m, 1);
      }
    }
    if (storedMonthYear != null && storedMonthYear.trim().isNotEmpty) {
      try {
        final dt = DateFormat('MMM-yyyy').parseStrict(storedMonthYear.trim());
        return DateTime(dt.year, dt.month, 1);
      } catch (_) {}
    }
    return DateTime(fallback.year, fallback.month, 1);
  }

  static String generateTransactionRef(String prefix) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rnd = Random.secure().nextInt(9000) + 1000;
    return '${prefix.toUpperCase()}-$now-$rnd';
  }
}

class UsernameGenerator {
  /// Generates a consistent uppercase abbreviation from an Anjuman name.
  /// Example: "Anjuman-e-Amanat Bilasudi" -> "AEAB".
  static String buildAbbreviation(String anjumanName) {
    final cleaned = anjumanName.replaceAll(RegExp(r'[^a-zA-Z0-9\s\-_]'), ' ');
    final words = cleaned
        .split(RegExp(r'[\s\-_]+'))
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toList();

    if (words.isEmpty) return 'ANJ';
    if (words.length == 1) {
      final w = words.first.toUpperCase();
      return w.length >= 3 ? w.substring(0, min(4, w.length)) : w.padRight(3, 'X');
    }

    final buffer = StringBuffer();
    for (final word in words) {
      buffer.write(word[0].toUpperCase());
      if (buffer.length >= 6) break;
    }
    return buffer.toString();
  }

  static String formatAdminUsername(String abbreviation, int numericSuffix) {
    return 'Admin${abbreviation.toUpperCase()}${numericSuffix.toString().padLeft(4, '0')}';
  }

  static String formatMemberUsername(String abbreviation, int memberNumber) {
    return '${abbreviation.toUpperCase()}${memberNumber.toString().padLeft(4, '0')}';
  }

  /// Generates a secure temporary password containing letters, digits, and a symbol.
  static String generateTemporaryPassword({int length = 10}) {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghijkmnopqrstuvwxyz';
    const digits = '23456789';
    const symbols = '@#\$%';
    const all = '$upper$lower$digits$symbols';
    final rand = Random.secure();

    final chars = <String>[
      upper[rand.nextInt(upper.length)],
      lower[rand.nextInt(lower.length)],
      digits[rand.nextInt(digits.length)],
      symbols[rand.nextInt(symbols.length)],
    ];
    while (chars.length < length) {
      chars.add(all[rand.nextInt(all.length)]);
    }
    chars.shuffle(rand);
    return chars.join();
  }
}

class PasswordSecurity {
  static String generateSalt([int bytesLength = 16]) {
    final rand = Random.secure();
    final bytes = List<int>.generate(bytesLength, (_) => rand.nextInt(256));
    return base64Url.encode(bytes);
  }

  /// Key-stretched salted SHA-256 hash (10,000 iterations) for storing verification hashes.
  static String hashPassword(String password, String salt) {
    List<int> digest = utf8.encode('$salt:$password');
    for (var i = 0; i < 10000; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return base64Url.encode(digest);
  }

  static bool verifyPassword(String password, String salt, String expectedHash) {
    return hashPassword(password, salt) == expectedHash;
  }
}
