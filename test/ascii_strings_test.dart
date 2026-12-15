import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/domain/disclosures.dart';
import 'package:pettyfloat/domain/entry.dart';

/// The app bundles exactly one font (Roboto, in `fonts/`) and makes no network
/// calls, so every character it draws has to be one that font covers.
///
/// Bundling the font is not enough on its own. Flutter web asks Google's font
/// server for a Noto fallback **per character** for things like an em dash, a
/// middle dot or a curly apostrophe, even when the bundled family declares
/// them. One stray typographic character in one label is one outbound request
/// from an app that promises none. (The measured web run is written up in the
/// README; it is also why no web build ships from this repo.)
///
/// So the rule is simpler and checkable: **every character in `lib/` is ASCII**.
/// Write `-` not an en dash, `"` not curly quotes, `Rs`/`INR` not a currency
/// sign. The allow-list below is deliberately empty; adding to it means
/// accepting a character the bundled font has to cover, and saying so here.
void main() {
  /// Code points above 127 that are allowed in `lib/`, each with the reason.
  ///
  /// Empty on purpose. Add nothing without checking that `fonts/Roboto-*.ttf`
  /// draws it and that no fallback is fetched for it.
  const Map<int, String> allowList = <int, String>{};

  List<File> dartFiles(String dir) => Directory(dir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('there is something to check', () {
    expect(dartFiles('lib').length, greaterThanOrEqualTo(10));
  });

  test('every character in lib/ is ASCII or on the pinned allow-list', () {
    final offences = <String>[];
    for (final file in dartFiles('lib')) {
      final source = file.readAsStringSync();
      var line = 1;
      for (final rune in source.runes) {
        if (rune == 0x0A) line++;
        if (rune < 128) continue;
        if (allowList.containsKey(rune)) continue;
        offences.add(
          '${file.path}:$line uses U+${rune.toRadixString(16).toUpperCase()} '
          '("${String.fromCharCode(rune)}")',
        );
      }
    }
    expect(
      offences,
      isEmpty,
      reason:
          'Non-ASCII in lib/ means the bundled font may be asked for a glyph '
          'it cannot draw, and on Flutter web means an outbound font request. '
          'Rewrite it in ASCII, or add the code point to allowList with a '
          'reason.',
    );
  });

  test('the sentences this tool must say are ASCII', () {
    final sentences = <String, String>{
      'kLayoutDisclosure': kLayoutDisclosure,
      'kVoucherEvidence': kVoucherEvidence,
      'kUnvouchedMeaning': kUnvouchedMeaning,
      'kTaxCaptureDisclosure': kTaxCaptureDisclosure,
      'kChainDisclosure': kChainDisclosure,
      'kAppendOnlyDisclosure': kAppendOnlyDisclosure,
      'kNegativeCashDisclosure': kNegativeCashDisclosure,
      'kReplenishmentDisclosure': kReplenishmentDisclosure,
      'kNoSyncDisclosure': kNoSyncDisclosure,
      'kPrivacyDisclosure': kPrivacyDisclosure,
      'kStatutoryNote': kStatutoryNote,
    };
    for (final entry in sentences.entries) {
      expect(entry.value, isNotEmpty, reason: entry.key);
      expect(
        entry.value.runes.every((r) => r < 128),
        isTrue,
        reason: '${entry.key} is not ASCII',
      );
    }
  });

  test('every label the app can show from an enum is ASCII', () {
    final labels = <String>[
      for (final c in ExpenseCategory.values) c.label,
      for (final k in EntryKind.values) k.label,
      for (final t in TaxCapture.values) t.label,
    ];
    for (final label in labels) {
      expect(label.runes.every((r) => r < 128), isTrue, reason: label);
      expect(label.trim(), label);
      expect(label, isNotEmpty);
    }
  });

  test('the tax-capture wording never claims anything is creditable', () {
    // Trap 3 and trap 10: capture is not eligibility. If someone softens these
    // sentences into a verdict, this fails.
    const forbidden = <String>[
      'eligible',
      'creditable for',
      'you can claim',
      'claimable',
      'qualifies for input',
    ];
    final text = '$kTaxCaptureDisclosure $kStatutoryNote'.toLowerCase();
    for (final phrase in forbidden) {
      expect(text.contains(phrase), isFalse, reason: 'says "$phrase"');
    }
    expect(text, contains('does not decide input tax credit'));
    expect(text, contains('check current rules'));
  });

  test('the font the theme asks for is the one bundled in the repo', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: SiteSans'));
    for (final asset in const <String>[
      'fonts/Roboto-Regular.ttf',
      'fonts/Roboto-Medium.ttf',
      'fonts/Roboto-Bold.ttf',
    ]) {
      expect(pubspec, contains(asset));
      expect(File(asset).existsSync(), isTrue, reason: '$asset is missing');
    }
    expect(
      File('fonts/LICENSE-Roboto.txt').existsSync(),
      isTrue,
      reason: 'the bundled font ships without its licence',
    );
  });
}
