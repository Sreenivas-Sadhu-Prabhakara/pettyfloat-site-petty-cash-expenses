/// A calendar date with no time and no zone.
///
/// The book keeps two different dates on every entry and never mixes them:
///
/// * `recordedAt` - a full timestamp taken from the device clock when the
///   entry was written. The app sets it; nobody can type it.
/// * `onDate` - a [Day], the date the custodian **asserts** the money was
///   spent or received. The app never checks it against anything, and the
///   screens always label it as asserted.
///
/// Keeping them apart is the point: "I am entering this on Tuesday for a
/// Saturday auto fare" is a normal, honest thing on a site, and the register
/// has to be able to say so without letting anyone back-date the record
/// itself.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// One calendar date, comparable and serialisable as `YYYY-MM-DD`.
class Day implements Comparable<Day> {
  const Day(this.year, this.month, this.dayOfMonth);

  /// The local calendar date of [at].
  factory Day.of(DateTime at) => Day(at.year, at.month, at.day);

  final int year;
  final int month;
  final int dayOfMonth;

  /// `YYYY-MM-DD`.
  String get iso =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${dayOfMonth.toString().padLeft(2, '0')}';

  /// Reads `YYYY-MM-DD`, or `null` when [raw] is not one.
  ///
  /// A date that does not exist (`2026-02-30`) is rejected rather than rolled
  /// forward, because a rolled date in a cash register is a silent edit.
  static Day? parse(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final probe = DateTime(y, mo, d);
    if (probe.year != y || probe.month != mo || probe.day != d) return null;
    return Day(y, mo, d);
  }

  /// `15 Mar 2026` - the form a site supervisor reads at a glance. ASCII only.
  String get display => '$dayOfMonth ${_monthNames[month - 1]} $year';

  static const List<String> _monthNames = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  int compareTo(Day other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return dayOfMonth.compareTo(other.dayOfMonth);
  }

  bool operator >(Day other) => compareTo(other) > 0;
  bool operator <(Day other) => compareTo(other) < 0;
  bool operator >=(Day other) => compareTo(other) >= 0;
  bool operator <=(Day other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) => other is Day && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(year, month, dayOfMonth);

  @override
  String toString() => iso;
}

/// A timestamp as the register stores it: UTC, to the second, `Z`-suffixed.
///
/// Truncated to the second so that the string that goes into the hash chain is
/// exactly the string that comes back out of storage. A microsecond that
/// survives in memory but not in the file would make a freshly written chain
/// verify as broken.
String stampOf(DateTime at) {
  final utc = at.toUtc();
  final whole = DateTime.utc(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
    utc.second,
  );
  return '${whole.toIso8601String().split('.').first}Z';
}

/// Reads a stamp written by [stampOf], or `null`.
DateTime? parseStamp(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toUtc();
}

/// `15 Mar 2026 14:32` in the device's own local time, for the UI.
String displayStamp(DateTime at) {
  final local = at.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${Day.of(local).display} $hh:$mm';
}
