import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/domain/money.dart';

void main() {
  group('parseMoney', () {
    test('reads whole and decimal amounts into minor units', () {
      expect(parseMoney('200'), 20000);
      expect(parseMoney('200.50'), 20050);
      expect(parseMoney('200.5'), 20050);
      expect(parseMoney('0.01'), 1);
      expect(parseMoney('1,200'), 120000);
      expect(parseMoney('  350  '), 35000);
    });

    test('strips a leading currency code or Rs, and a trailing /-', () {
      expect(parseMoney('INR 200'), 20000);
      expect(parseMoney('PHP200'), 20000);
      expect(parseMoney('Rs 200'), 20000);
      expect(parseMoney('Rs.200'), 20000);
      expect(parseMoney('200/-'), 20000);
    });

    test('rejects a third decimal place instead of rounding it away', () {
      // The whole reason for integer minor units: nothing is silently
      // rounded into a figure the custodian did not type.
      expect(parseMoney('200.505'), isNull);
      expect(parseMoney('0.001'), isNull);
    });

    test('rejects what is not a positive number', () {
      expect(parseMoney(''), isNull);
      expect(parseMoney('abc'), isNull);
      expect(parseMoney('-200'), isNull);
      expect(parseMoney('2 0 0'), isNull);
      expect(parseMoney('.50'), isNull);
    });

    test('rejects an amount past the cap rather than overflowing', () {
      expect(parseMoney('1000000000'), maxAmountMinor);
      expect(parseMoney('1000000001'), isNull);
      expect(parseMoney('9' * 40), isNull);
    });
  });

  group('formatting', () {
    test('always shows two decimals and the currency code', () {
      expect(formatMoney(20000, Currency.inr), 'INR 200.00');
      expect(formatMoney(20050, Currency.php), 'PHP 200.50');
      expect(formatMoney(5, Currency.inr), 'INR 0.05');
    });

    test('keeps the minus sign on a negative cash figure', () {
      // A negative box is a missing entry, and hiding the sign would hide it.
      expect(formatMoney(-30000, Currency.inr), '-INR 300.00');
      expect(formatMoneyAbs(-30000, Currency.inr), 'INR 300.00');
    });

    test('groups digits the Indian way for INR and in threes for PHP', () {
      expect(formatMoney(123456700, Currency.inr), 'INR 12,34,567.00');
      expect(formatMoney(123456700, Currency.php), 'PHP 1,234,567.00');
    });

    test('is ASCII only, so one bundled font covers it', () {
      for (final c in Currency.values) {
        final s = formatMoney(123456789, c);
        expect(s.runes.every((r) => r < 128), isTrue, reason: s);
      }
    });

    test('decimal string round-trips through parseMoney', () {
      for (final minor in <int>[0, 1, 99, 100, 20050, 123456789]) {
        expect(parseMoney(minorToDecimalString(minor)), minor);
      }
    });
  });

  group('percentOfMinor rounds half away from zero', () {
    test('rounds a half up', () {
      // 25% of 1.02 is 0.255 -> 26 paise, not 25.
      expect(percentOfMinor(102, 25), 26);
      // 50% of 0.01 is 0.005 -> 1 paise.
      expect(percentOfMinor(1, 50), 1);
    });

    test('leaves exact figures alone', () {
      expect(percentOfMinor(100000, 25), 25000);
      expect(percentOfMinor(0, 25), 0);
      expect(percentOfMinor(100000, 100), 100000);
    });

    test('rounds below a half down', () {
      // 25% of 1.01 is 0.2525 -> 25 paise.
      expect(percentOfMinor(101, 25), 25);
    });

    test('is symmetric about zero', () {
      expect(percentOfMinor(-102, 25), -26);
    });
  });

  test('currency codes round-trip and an unknown one falls back to INR', () {
    expect(Currency.fromCode('PHP'), Currency.php);
    expect(Currency.fromCode('INR'), Currency.inr);
    expect(Currency.fromCode('XXX'), Currency.inr);
    expect(Currency.fromCode(null), Currency.inr);
  });
}
