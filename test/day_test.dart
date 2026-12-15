import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/domain/day.dart';

void main() {
  group('Day', () {
    test('formats ISO and a readable ASCII form', () {
      const d = Day(2026, 3, 5);
      expect(d.iso, '2026-03-05');
      expect(d.display, '5 Mar 2026');
      expect(d.display.runes.every((r) => r < 128), isTrue);
    });

    test('parses what it writes', () {
      for (final iso in <String>['2026-01-01', '2026-12-31', '2024-02-29']) {
        expect(Day.parse(iso)?.iso, iso);
      }
    });

    test(
      'rejects a date that does not exist rather than rolling it forward',
      () {
        // A rolled date in a cash register is a silent edit.
        expect(Day.parse('2026-02-30'), isNull);
        expect(Day.parse('2026-13-01'), isNull);
        expect(Day.parse('2026-00-10'), isNull);
        expect(
          Day.parse('2025-02-29'),
          isNull,
          reason: '2025 is not a leap year',
        );
      },
    );

    test('rejects anything that is not YYYY-MM-DD', () {
      expect(Day.parse(null), isNull);
      expect(Day.parse(''), isNull);
      expect(Day.parse('10/03/2026'), isNull);
      expect(Day.parse('2026-3-5'), isNull);
    });

    test('compares and sorts by calendar order', () {
      const a = Day(2026, 3, 5);
      const b = Day(2026, 3, 6);
      const c = Day(2026, 4, 1);
      expect(a < b, isTrue);
      expect(b < c, isTrue);
      expect(a <= const Day(2026, 3, 5), isTrue);
      expect(c > a, isTrue);
      expect(a == const Day(2026, 3, 5), isTrue);
      final list = <Day>[c, a, b]..sort();
      expect(list.map((d) => d.iso).toList(), <String>[
        '2026-03-05',
        '2026-03-06',
        '2026-04-01',
      ]);
    });
  });

  group('recording timestamps', () {
    test(
      'are stored in UTC, to the second, so they survive the round trip',
      () {
        // A microsecond that lives in memory but not in the file would make a
        // freshly written hash chain verify as broken.
        final at = DateTime.utc(2026, 3, 10, 9, 15, 42, 123, 456);
        expect(stampOf(at), '2026-03-10T09:15:42Z');
        expect(parseStamp(stampOf(at)), DateTime.utc(2026, 3, 10, 9, 15, 42));
        expect(stampOf(parseStamp(stampOf(at))!), stampOf(at));
      },
    );

    test('a local time is converted, not relabelled', () {
      final local = DateTime(2026, 3, 10, 9, 15, 42);
      expect(parseStamp(stampOf(local)), local.toUtc());
    });

    test('a missing or unusable stamp reads back as null', () {
      expect(parseStamp(null), isNull);
      expect(parseStamp(''), isNull);
      expect(parseStamp('yesterday'), isNull);
    });

    test('the display form is ASCII', () {
      final s = displayStamp(DateTime.utc(2026, 3, 10, 9, 15));
      expect(s.runes.every((r) => r < 128), isTrue, reason: s);
      expect(s, contains('Mar 2026'));
    });
  });
}
