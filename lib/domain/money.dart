/// Money for the petty-cash book.
///
/// Every amount in this app is a whole number of **minor units** held in an
/// `int` - paise for Indian rupees, centavos for Philippine pesos. Integers
/// are used instead of `double` because the whole point of an imprest book is
/// that the float, the vouchers and the replenishment add up to the same
/// number every time it is replayed. A binary float cannot promise that.
///
/// Rounding: the only place this app divides is [percentOfMinor], used for the
/// "warn me when the float drops below N percent" threshold. It rounds
/// **half away from zero** to the nearest minor unit. Nothing else rounds -
/// amounts are entered in minor units and only ever added and subtracted, and
/// an amount typed with more than two decimal places is **rejected**, never
/// rounded into something the user did not type.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How a currency groups the digits to the left of the decimal point.
enum DigitGrouping {
  /// Last three digits, then groups of two: `12,34,567`.
  indian,

  /// Groups of three: `1,234,567`.
  western,
}

/// The two currencies this book supports.
///
/// The display prefix is the ISO 4217 code, not the currency sign. A site
/// phone has to draw whatever is on screen from the one font this app bundles,
/// and the app would rather print `INR 1,200` than ask a font server for a
/// glyph. See the README.
enum Currency {
  inr('INR', DigitGrouping.indian, 'paise'),
  php('PHP', DigitGrouping.western, 'centavos');

  const Currency(this.code, this.grouping, this.minorUnitName);

  /// ISO 4217 code, e.g. `INR`. Also what is shown on screen.
  final String code;

  /// Digit grouping convention used when formatting.
  final DigitGrouping grouping;

  /// What one hundredth of this currency is called, for the UI.
  final String minorUnitName;

  /// Minor units in one major unit. 100 for both supported currencies.
  static const int minorUnitsPerMajor = 100;

  /// Parses a stored currency code, falling back to [Currency.inr].
  static Currency fromCode(String? code) {
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    return Currency.inr;
  }
}

/// Groups [digits] (a string of `0`-`9` only) according to [grouping].
String groupDigits(String digits, DigitGrouping grouping) {
  if (digits.length <= 3) return digits;
  switch (grouping) {
    case DigitGrouping.western:
      return _groupFromRight(digits, 3);
    case DigitGrouping.indian:
      final last3 = digits.substring(digits.length - 3);
      final rest = digits.substring(0, digits.length - 3);
      return '${_groupFromRight(rest, 2)},$last3';
  }
}

String _groupFromRight(String digits, int size) {
  final out = <String>[];
  var end = digits.length;
  while (end > size) {
    out.insert(0, digits.substring(end - size, end));
    end -= size;
  }
  out.insert(0, digits.substring(0, end));
  return out.join(',');
}

/// Formats [minor] minor units with the currency code, e.g. `INR 1,200.50`.
///
/// Petty cash is counted to the paise when a voucher says so, so the
/// fractional part is always shown: a cash tally that silently drops 50 paise
/// is the bug this book exists to catch. A negative amount keeps its minus
/// sign - this app never hides the sign of a cash balance.
String formatMoney(int minor, Currency currency, {bool withCode = true}) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = (abs % Currency.minorUnitsPerMajor).toString().padLeft(2, '0');
  final body = '${groupDigits(major.toString(), currency.grouping)}.$frac';
  final prefix = withCode ? '${currency.code} ' : '';
  return '${negative ? '-' : ''}$prefix$body';
}

/// Formats the size of [minor] without a sign, for a sentence that carries the
/// direction in words ("short by INR 300.00").
String formatMoneyAbs(int minor, Currency currency, {bool withCode = true}) =>
    formatMoney(minor < 0 ? -minor : minor, currency, withCode: withCode);

/// Renders [minor] as a plain decimal string such as `200.00`, for a text
/// field the user is about to edit and for export files a spreadsheet has to
/// read back as a number. No code, no grouping, always two decimals.
String minorToDecimalString(int minor) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = (abs % Currency.minorUnitsPerMajor).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$major.$frac';
}

/// The largest amount a single petty-cash line may hold: 10,00,00,000 major
/// units in minor units.
///
/// Petty cash is tea, autos, a bag of cement and a labour top-up. Anything
/// above this cap is a slipped finger or a figure meant for the main account,
/// not petty cash, and the cap keeps a long digit run from overflowing an
/// `int` when it is multiplied up to minor units.
const int maxAmountMinor = 100000000000;

/// Reads an amount typed into a form and returns it in minor units, or `null`
/// if [raw] is not a usable number.
///
/// Accepts `200`, `1,200`, `200.50`, `200.5`, and a leading currency code or
/// `Rs`. Rejects a third decimal place rather than rounding it away, rejects
/// a negative (direction is carried by the entry kind, never by the amount),
/// and rejects anything over [maxAmountMinor].
int? parseMoney(String raw) {
  var s = raw.trim().toLowerCase();
  if (s.isEmpty) return null;
  for (final marker in const <String>['inr', 'php', 'rs.', 'rs']) {
    if (s.startsWith(marker)) {
      s = s.substring(marker.length).trim();
      break;
    }
  }
  if (s.endsWith('/-')) s = s.substring(0, s.length - 2);
  s = s.replaceAll(',', '').trim();
  if (s.isEmpty) return null;

  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(s);
  if (match == null) return null;
  final major = int.tryParse(match.group(1)!);
  if (major == null) return null; // absurdly long digit run
  if (major > maxAmountMinor ~/ Currency.minorUnitsPerMajor) return null;
  final fracText = match.group(2);
  final frac = fracText == null ? 0 : int.parse(fracText.padRight(2, '0'));
  return major * Currency.minorUnitsPerMajor + frac;
}

/// [percent] percent of [minor], rounded **half away from zero** to the
/// nearest minor unit.
///
/// Used only for the low-float warning threshold. Stated and tested because a
/// threshold that rounds the other way would warn a day late, and because the
/// rule has to be written down somewhere a reader can check it.
int percentOfMinor(int minor, int percent) {
  final product = minor * percent;
  final negative = product < 0;
  final abs = negative ? -product : product;
  final rounded = (abs + 50) ~/ 100;
  return negative ? -rounded : rounded;
}
