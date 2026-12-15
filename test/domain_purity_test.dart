import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `lib/domain/` is the whole of the imprest arithmetic and must stay runnable
/// without a device, so this test fails the build if a Flutter or platform
/// import ever creeps into it.
///
/// The second test is the one that matters most to the promise on the box:
/// **nothing anywhere in `lib/` opens a socket.**
void main() {
  final domain = Directory('lib/domain');

  List<File> dartFiles(Directory dir) => dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('the domain directory exists and holds the rules', () {
    expect(domain.existsSync(), isTrue);
    expect(dartFiles(domain).length, greaterThanOrEqualTo(6));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:path_provider/',
      'package:image_picker/',
    ];

    final offences = <String>[];
    for (final file in dartFiles(domain)) {
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) offences.add('${file.path}: $trimmed');
        }
      }
    }
    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    // The app has no backend. Nothing should reach for a socket, an HTTP
    // client or a remote font.
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'google_fonts',
      'fonts.googleapis.com',
      'fonts.gstatic.com',
      'NetworkImage',
      'Image.network',
    ];

    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      final source = file.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${file.path}: $needle');
      }
    }
    expect(offences, isEmpty);
  });

  test('nothing in lib writes an identifier to a log', () {
    // Trap 9: a voucher photo can carry a name, a vehicle number or a
    // signature, and petty-cash entries name payees. None of it belongs in a
    // log line, so there are no log lines.
    const banned = <String>['print(', 'debugPrint(', 'developer.log('];
    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      final source = file.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${file.path}: $needle');
      }
    }
    expect(offences, isEmpty);
  });

  test('there is no edit or delete path into the register', () {
    // The book is append-only. `CashBook.append` is the only way an entry
    // reaches it, and no method removes one.
    final cashbook = File('lib/domain/cashbook.dart').readAsStringSync();
    for (final forbidden in const <String>[
      'withoutEntry',
      'deleteEntry',
      'removeEntry',
      'updateEntry',
      'editEntry',
    ]) {
      expect(cashbook.contains(forbidden), isFalse, reason: forbidden);
    }
    // And no stored balance anyone could nudge.
    expect(
      File('lib/domain/entry.dart').readAsStringSync().contains('cashInHand'),
      isFalse,
      reason: 'an entry must not carry a running balance',
    );
  });

  test('every layout the tool emits lives in one file', () {
    // Trap 2. Column lists and slip wording belong in export.dart and nowhere
    // else, so there is one place to check against a real form.
    final offences = <String>[];
    for (final file in dartFiles(Directory('lib'))) {
      if (file.path.endsWith('domain/export.dart')) continue;
      final source = file.readAsStringSync();
      if (source.contains('entry_id') || source.contains('CsvColumns')) {
        offences.add(file.path);
      }
    }
    expect(offences, isEmpty);
  });
}
