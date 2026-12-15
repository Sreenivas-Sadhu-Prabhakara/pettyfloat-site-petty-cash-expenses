import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/domain/cashbook.dart';
import 'package:pettyfloat/domain/day.dart';
import 'package:pettyfloat/domain/entry.dart';
import 'package:pettyfloat/domain/hash_chain.dart';

DateTime _at(int minutes) =>
    DateTime.utc(2026, 3, 10, 9, 0).add(Duration(minutes: minutes));

const Day _day = Day(2026, 3, 10);
const Site _site = Site(id: 's1', name: 'Tower B');

/// A book with a float and three expenses, which is enough to break in the
/// middle.
CashBook _chainedBook() {
  var book = CashBook.empty
      .withSite(_site)
      .append(
        id: 'f1',
        siteId: _site.id,
        kind: EntryKind.floatSet,
        amountMinor: 1000000,
        recordedAt: _at(0),
        onDate: _day,
      );
  for (var i = 1; i <= 3; i++) {
    book = book.append(
      id: 'e$i',
      siteId: _site.id,
      kind: EntryKind.expense,
      amountMinor: i * 1000,
      recordedAt: _at(i * 10),
      onDate: _day,
      category: ExpenseCategory.transport,
      payee: 'auto $i',
      voucher: VoucherRef(fileName: '$i.jpg', sha256Hex: 'hash$i'),
    );
  }
  return book;
}

/// Serialises, applies [mutate] to one stored entry, and reads it back - which
/// is how someone with the file would actually tamper with it.
CashBook _reloadWithMutation(
  CashBook book,
  int index,
  void Function(Map<String, Object?>) mutate,
) {
  final json = jsonDecode(jsonEncode(book.toJson())) as Map<String, Object?>;
  final entries = (json['entries']! as List).cast<Map<String, Object?>>();
  mutate(entries[index]);
  return CashBook.fromJson(json);
}

void main() {
  group('canonical form', () {
    test('is version tagged, and the tag is the first field hashed', () {
      final form = canonicalForm(
        version: currentCanonicalVersion,
        prevHash: 'abc',
        fields: const <String>['x', 'y'],
      );
      expect(form.startsWith(currentCanonicalVersion), isTrue);
      expect(form.split(fieldSeparator).first, currentCanonicalVersion);
      expect(form.split(fieldSeparator).length, 4);
    });

    test(
      'a different version tag gives a different hash for the same data',
      () {
        final a = chainHash(
          version: 'pettyfloat-entry-v1',
          prevHash: '',
          fields: const <String>['x'],
        );
        final b = chainHash(
          version: 'pettyfloat-entry-v99',
          prevHash: '',
          fields: const <String>['x'],
        );
        expect(a, isNot(b));
      },
    );

    test('two different field lists cannot collide through the separator', () {
      // Without escaping, ['a\u001fb'] and ['a','b'] would hash the same.
      final a = chainHash(
        version: currentCanonicalVersion,
        prevHash: '',
        fields: <String>['a${fieldSeparator}b'],
      );
      final b = chainHash(
        version: currentCanonicalVersion,
        prevHash: '',
        fields: const <String>['a', 'b'],
      );
      expect(a, isNot(b));
    });

    test('every entry records the version it was written under', () {
      for (final e in _chainedBook().entries) {
        expect(e.canonicalVersion, currentCanonicalVersion);
        expect(canonicalVersions, contains(e.canonicalVersion));
      }
    });
  });

  group('verify', () {
    test('a freshly written book chains correctly end to end', () {
      final book = _chainedBook();
      final result = book.verify();
      expect(result.intact, isTrue);
      expect(result.checkedCount, 4);
      expect(result.brokenAtIndex, -1);
      expect(book.bookProblems(), isEmpty);
    });

    test('it survives a round trip through storage', () {
      final reread = CashBook.fromJson(
        jsonDecode(jsonEncode(_chainedBook().toJson())) as Object?,
      );
      expect(reread.verify().intact, isTrue);
    });

    test(
      'changing an amount in the stored file names the entry it broke at',
      () {
        final tampered = _reloadWithMutation(
          _chainedBook(),
          2, // the second expense, index 2 in the book
          (e) => e['amountMinor'] = 999999,
        );
        final result = tampered.verify();
        expect(result.intact, isFalse);
        expect(result.brokenAtIndex, 2);
        expect(result.brokenEntryId, 'e2');
        expect(result.reason, contains('no longer hash to its stored hash'));

        final problem = tampered.bookProblems().singleWhere(
          (p) => p.kind == ReconcileKind.chainBroken,
        );
        expect(problem.message, contains('entry 3 of 4'));
        expect(problem.message, contains('e2'));
      },
    );

    test('changing a payee name breaks it just the same', () {
      final tampered = _reloadWithMutation(
        _chainedBook(),
        1,
        (e) => e['payee'] = 'somebody else',
      );
      expect(tampered.verify().brokenEntryId, 'e1');
    });

    test('swapping the voucher photo breaks the entry that cited it', () {
      final tampered = _reloadWithMutation(
        _chainedBook(),
        3,
        (e) => (e['voucher']! as Map)['sha256'] = 'a different image',
      );
      expect(tampered.verify().brokenEntryId, 'e3');
    });

    test('deleting a line breaks the chain at the one that followed it', () {
      final json =
          jsonDecode(jsonEncode(_chainedBook().toJson()))
              as Map<String, Object?>;
      (json['entries']! as List).removeAt(1); // drop e1
      final tampered = CashBook.fromJson(json);
      final result = tampered.verify();
      expect(result.intact, isFalse);
      expect(result.brokenAtIndex, 1);
      expect(result.brokenEntryId, 'e2');
      expect(result.reason, contains('inserted, removed or reordered'));
    });

    test('reordering two lines breaks the chain', () {
      final json =
          jsonDecode(jsonEncode(_chainedBook().toJson()))
              as Map<String, Object?>;
      final entries = json['entries']! as List;
      final moved = entries.removeAt(1);
      entries.insert(2, moved);
      expect(CashBook.fromJson(json).verify().intact, isFalse);
    });

    test(
      'an entry written under a version this build cannot rebuild is named',
      () {
        final tampered = _reloadWithMutation(
          _chainedBook(),
          2,
          (e) => e['canonicalVersion'] = 'pettyfloat-entry-v404',
        );
        final result = tampered.verify();
        expect(result.brokenAtIndex, 2);
        expect(result.reason, contains('pettyfloat-entry-v404'));
        expect(result.reason, contains('cannot rebuild'));
      },
    );

    test('recomputing an untouched entry gives back its stored hash', () {
      for (final e in _chainedBook().entries) {
        expect(e.recomputeHash(), e.hash);
      }
    });
  });

  test('sha256 helpers agree with each other', () {
    expect(sha256OfText('abc'), sha256OfBytes(utf8.encode('abc')));
    expect(
      sha256OfText(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
  });
}
