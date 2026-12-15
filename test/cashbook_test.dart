import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/domain/cashbook.dart';
import 'package:pettyfloat/domain/day.dart';
import 'package:pettyfloat/domain/entry.dart';

/// A fixed clock, so a test never depends on when it ran.
DateTime _at(int minutes) =>
    DateTime.utc(2026, 3, 10, 9, 0).add(Duration(minutes: minutes));

const Day _day = Day(2026, 3, 10);
const Site _site = Site(id: 's1', name: 'Tower B', custodian: 'Ramesh');
const Site _other = Site(id: 's2', name: 'Warehouse');

/// A book with one site and a sanctioned float of INR 10,000.
CashBook _openFloat({int floatMinor = 1000000}) => CashBook.empty
    .withSite(_site)
    .append(
      id: 'f1',
      siteId: _site.id,
      kind: EntryKind.floatSet,
      amountMinor: floatMinor,
      recordedAt: _at(0),
      onDate: _day,
    );

VoucherRef _voucher(String seed) =>
    VoucherRef(fileName: '$seed.jpg', sha256Hex: seed);

/// Appends an expense, with a voucher unless told otherwise.
CashBook _spend(
  CashBook book,
  String id,
  int minor, {
  int minute = 10,
  bool vouched = true,
  ExpenseCategory category = ExpenseCategory.tea,
  String siteId = 's1',
  String invoiceNo = '',
  String supplierGstin = '',
}) => book.append(
  id: id,
  siteId: siteId,
  kind: EntryKind.expense,
  amountMinor: minor,
  recordedAt: _at(minute),
  onDate: _day,
  category: category,
  voucher: vouched ? _voucher(id) : null,
  invoiceNo: invoiceNo,
  supplierGstin: supplierGstin,
);

void main() {
  group('the imprest float', () {
    test('opening a float puts exactly that much cash in the box', () {
      final p = _openFloat().positionFor(_site.id);
      expect(p.floatOpened, isTrue);
      expect(p.sanctionedFloatMinor, 1000000);
      expect(p.cashInHandMinor, 1000000);
      expect(p.unreimbursedSpendMinor, 0);
      expect(p.atFloat, isTrue);
      expect(p.problems, isEmpty);
    });

    test('an untouched site reports nothing, not a healthy nothing', () {
      final book = CashBook.empty.withSite(_site);
      final p = book.positionFor(_site.id);
      expect(p.floatOpened, isFalse);
      expect(p.cashInHandMinor, 0);
      expect(p.atFloat, isFalse, reason: 'no float is not "at float"');
    });

    test('raising the float hands over the difference in cash', () {
      final book = _openFloat().append(
        id: 'f2',
        siteId: _site.id,
        kind: EntryKind.floatSet,
        amountMinor: 1500000,
        recordedAt: _at(5),
        onDate: _day,
      );
      final p = book.positionFor(_site.id);
      expect(p.sanctionedFloatMinor, 1500000);
      expect(p.cashInHandMinor, 1500000, reason: 'INR 5,000 more handed over');
      expect(p.problems, isEmpty);
    });

    test('lowering the float takes the difference back out of the box', () {
      final book = _openFloat().append(
        id: 'f2',
        siteId: _site.id,
        kind: EntryKind.floatSet,
        amountMinor: 600000,
        recordedAt: _at(5),
        onDate: _day,
      );
      final p = book.positionFor(_site.id);
      expect(p.sanctionedFloatMinor, 600000);
      expect(p.cashInHandMinor, 600000);
      expect(p.unreimbursedSpendMinor, 0);
      expect(p.problems, isEmpty);
    });

    test('a float change after spending moves only the difference', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 30000); // INR 300 spent
      book = book.append(
        id: 'f2',
        siteId: _site.id,
        kind: EntryKind.floatSet,
        amountMinor: 1500000,
        recordedAt: _at(20),
        onDate: _day,
      );
      final p = book.positionFor(_site.id);
      expect(p.sanctionedFloatMinor, 1500000);
      // 10,000 - 300 + 5,000 handed over = 14,700
      expect(p.cashInHandMinor, 1470000);
      expect(p.unreimbursedSpendMinor, 30000, reason: 'spend still owed back');
      expect(p.problems, isEmpty);
    });
  });

  group('replenishment', () {
    test('paying back exactly what was spent restores the float', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 30000);
      book = _spend(book, 'e2', 12550, minute: 15);
      final before = book.positionFor(_site.id);
      expect(before.unreimbursedSpendMinor, 42550);
      expect(before.cashInHandMinor, 1000000 - 42550);

      book = book.append(
        id: 'r1',
        siteId: _site.id,
        kind: EntryKind.replenishment,
        amountMinor: before.unreimbursedSpendMinor,
        recordedAt: _at(30),
        onDate: _day,
      );

      final after = book.positionFor(_site.id);
      expect(after.cashInHandMinor, 1000000, reason: 'back at the float');
      expect(after.unreimbursedSpendMinor, 0);
      expect(after.unreimbursedUnvouchedMinor, 0);
      expect(after.atFloat, isTrue);
      expect(after.problems, isEmpty);
      expect(after.lastReplenishmentAt, _at(30));
      expect(
        after.lifetimeSpendMinor,
        42550,
        reason: 'reimbursed spend is still spend',
      );
    });

    test('a short replenishment is flagged and the rest stays outstanding', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 50000); // INR 500 spent
      book = book.append(
        id: 'r1',
        siteId: _site.id,
        kind: EntryKind.replenishment,
        amountMinor: 40000, // office paid INR 400
        recordedAt: _at(30),
        onDate: _day,
      );

      final p = book.positionFor(_site.id);
      expect(p.problems.length, 1);
      final problem = p.problems.single;
      expect(problem.kind, ReconcileKind.replenishmentMismatch);
      expect(problem.amountMinor, -10000, reason: 'under by INR 100');
      expect(problem.message, contains('INR 400.00'));
      expect(problem.message, contains('INR 500.00'));
      expect(problem.message, contains('under by INR 100.00'));

      // Not absorbed: the float is untouched and the balance is short.
      expect(p.sanctionedFloatMinor, 1000000);
      expect(p.cashInHandMinor, 1000000 - 50000 + 40000);
      expect(p.unreimbursedSpendMinor, 10000);
      expect(p.atFloat, isFalse);
    });

    test('an over-payment is flagged too and leaves the office ahead', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 50000);
      book = book.append(
        id: 'r1',
        siteId: _site.id,
        kind: EntryKind.replenishment,
        amountMinor: 60000,
        recordedAt: _at(30),
        onDate: _day,
      );
      final p = book.positionFor(_site.id);
      expect(p.problems.single.kind, ReconcileKind.replenishmentMismatch);
      expect(p.problems.single.amountMinor, 10000);
      expect(p.problems.single.message, contains('over by INR 100.00'));
      expect(p.unreimbursedSpendMinor, -10000);
      expect(p.cashInHandMinor, 1000000 + 10000);
      expect(p.atFloat, isFalse);
    });
  });

  group('cash cannot go below zero', () {
    test(
      'an expense past the cash in hand is a named reconciliation error',
      () {
        var book = _openFloat(floatMinor: 50000); // INR 500 float
        book = _spend(book, 'e1', 80000); // INR 800 paid out

        final p = book.positionFor(_site.id);
        final problem = p.problems.singleWhere(
          (x) => x.kind == ReconcileKind.cashShortfall,
        );
        expect(problem.entryId, 'e1');
        expect(problem.amountMinor, 30000, reason: 'short by INR 300');
        expect(problem.message, contains('short by INR 300.00'));
        expect(problem.message, contains('INR 800.00'));
        expect(problem.message, contains('INR 500.00'));
        expect(
          problem.message,
          contains('replenishment is missing or an expense is recorded twice'),
        );

        // The arithmetic truth is reported, not clamped to zero.
        expect(p.cashInHandMinor, -30000);
        expect(p.hasCashShortfall, isTrue);
        expect(p.atFloat, isFalse);
      },
    );

    test('wouldOverdraw names the shortfall before anything is appended', () {
      final book = _openFloat(floatMinor: 50000);
      expect(book.wouldOverdraw(_site.id, 50000), 0);
      expect(book.wouldOverdraw(_site.id, 50001), 1);
      expect(book.wouldOverdraw(_site.id, 80000), 30000);
    });

    test('money paid out before any float is flagged', () {
      final book = CashBook.empty.withSite(_site);
      final p = _spend(book, 'e1', 10000).positionFor(_site.id);
      final problem = p.problems.firstWhere(
        (x) => x.kind == ReconcileKind.expenseBeforeFloat,
      );
      expect(problem.entryId, 'e1');
      expect(problem.message, contains('before any float was sanctioned'));
    });
  });

  group('vouched and unvouched stay apart', () {
    test(
      'an expense with no photo is counted in full and shown separately',
      () {
        var book = _openFloat();
        book = _spend(book, 'e1', 30000); // vouched
        book = _spend(book, 'e2', 20000, minute: 15, vouched: false);
        book = _spend(book, 'e3', 5000, minute: 20, vouched: false);

        final p = book.positionFor(_site.id);
        expect(p.unreimbursedSpendMinor, 55000, reason: 'all of it is spend');
        expect(p.unreimbursedVouchedMinor, 30000);
        expect(p.unreimbursedUnvouchedMinor, 25000);
        expect(p.unvouchedCount, 2);
        expect(p.expenseCount, 3);
        expect(
          p.unreimbursedVouchedMinor + p.unreimbursedUnvouchedMinor,
          p.unreimbursedSpendMinor,
        );
        // No voucher is not a problem; it is a figure. It must not be silently
        // promoted to an error, and it must not be silently hidden either.
        expect(p.problems, isEmpty);
      },
    );

    test('unvouched is reported across sites as its own figure', () {
      var book = _openFloat()
          .withSite(_other)
          .append(
            id: 'f2',
            siteId: _other.id,
            kind: EntryKind.floatSet,
            amountMinor: 500000,
            recordedAt: _at(1),
            onDate: _day,
          );
      book = _spend(book, 'e1', 10000, vouched: false);
      book = _spend(book, 'e2', 7000, minute: 12, vouched: false, siteId: 's2');
      book = _spend(book, 'e3', 9000, minute: 13, siteId: 's2');
      expect(book.unvouchedAcrossSites, 17000);
      expect(book.unreimbursedAcrossSites, 26000);
      expect(book.cashAcrossSites, 1500000 - 26000);
    });

    test('a replenishment clears the unvouched split for the new cycle', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 20000, vouched: false);
      book = book.append(
        id: 'r1',
        siteId: _site.id,
        kind: EntryKind.replenishment,
        amountMinor: 20000,
        recordedAt: _at(30),
        onDate: _day,
      );
      final p = book.positionFor(_site.id);
      expect(p.unreimbursedUnvouchedMinor, 0);
      expect(
        p.lifetimeUnvouchedMinor,
        20000,
        reason: 'the history does not forget it',
      );
    });
  });

  group('paperwork capture is counted, never judged', () {
    test('counts what was typed in and nothing more', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 10000);
      book = _spend(book, 'e2', 10000, minute: 12, invoiceNo: 'B-77');
      book = _spend(
        book,
        'e3',
        10000,
        minute: 13,
        invoiceNo: 'B-78',
        supplierGstin: '29ABCDE1234F1Z5',
      );
      final p = book.positionFor(_site.id);
      expect(p.noInvoiceCount, 1);
      expect(p.invoiceOnlyCount, 1);
      expect(p.invoiceAndGstinCount, 1);
    });

    test('the GSTIN check is shape only', () {
      expect(looksLikeGstin('29ABCDE1234F1Z5'), isTrue);
      expect(looksLikeGstin('29abcde1234f1z5'), isTrue, reason: 'case folded');
      expect(looksLikeGstin('29ABCDE1234F1X5'), isFalse, reason: 'no Z');
      expect(looksLikeGstin('29ABCDE1234F1Z'), isFalse, reason: 'too short');
      expect(looksLikeGstin(''), isFalse);
    });
  });

  group('corrections append, they never edit', () {
    test(
      'a corrected expense drops out of the totals and stays in the book',
      () {
        var book = _openFloat();
        book = _spend(book, 'e1', 50000);
        book = book.append(
          id: 'e2',
          siteId: _site.id,
          kind: EntryKind.expense,
          amountMinor: 40000,
          recordedAt: _at(20),
          onDate: _day,
          category: ExpenseCategory.tea,
          supersedesId: 'e1',
          correctionReason: 'read the slip wrong',
        );

        final p = book.positionFor(_site.id);
        expect(p.unreimbursedSpendMinor, 40000);
        expect(p.cashInHandMinor, 1000000 - 40000);
        expect(p.expenseCount, 1);
        expect(p.supersededCount, 1);
        expect(book.entries.length, 3, reason: 'nothing was removed');
        expect(book.isSuperseded('e1'), isTrue);
        expect(book.supersederOf('e1')?.id, 'e2');
        expect(p.problems, isEmpty);
      },
    );

    test('a reversal cancels an entry and moves no money itself', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 50000);
      book = book.append(
        id: 'x1',
        siteId: _site.id,
        kind: EntryKind.reversal,
        amountMinor: 0,
        recordedAt: _at(20),
        onDate: _day,
        supersedesId: 'e1',
        correctionReason: 'posted twice',
      );
      final p = book.positionFor(_site.id);
      expect(p.cashInHandMinor, 1000000);
      expect(p.unreimbursedSpendMinor, 0);
      expect(p.expenseCount, 0);
      expect(p.supersededCount, 1);
    });

    test('superseding is a fact: a chain of corrections voids all the earlier'
        ' lines', () {
      var book = _openFloat();
      book = _spend(book, 'e1', 50000);
      book = book.append(
        id: 'e2',
        siteId: _site.id,
        kind: EntryKind.expense,
        amountMinor: 40000,
        recordedAt: _at(20),
        onDate: _day,
        category: ExpenseCategory.tea,
        supersedesId: 'e1',
        correctionReason: 'wrong amount',
      );
      book = book.append(
        id: 'e3',
        siteId: _site.id,
        kind: EntryKind.expense,
        amountMinor: 35000,
        recordedAt: _at(30),
        onDate: _day,
        category: ExpenseCategory.transport,
        supersedesId: 'e2',
        correctionReason: 'wrong again, and wrong category',
      );
      final p = book.positionFor(_site.id);
      expect(p.unreimbursedSpendMinor, 35000);
      expect(p.expenseCount, 1);
      expect(p.supersededCount, 2);
      expect(book.isSuperseded('e1'), isTrue);
      expect(book.isSuperseded('e2'), isTrue);
      expect(book.isSuperseded('e3'), isFalse);
    });

    test('a correction pointing at nothing is reported, not ignored', () {
      var book = _openFloat();
      book = book.append(
        id: 'e9',
        siteId: _site.id,
        kind: EntryKind.expense,
        amountMinor: 1000,
        recordedAt: _at(20),
        onDate: _day,
        category: ExpenseCategory.tea,
        supersedesId: 'does-not-exist',
        correctionReason: 'typed the wrong id',
      );
      final p = book.positionFor(_site.id);
      final problem = p.problems.singleWhere(
        (x) => x.kind == ReconcileKind.danglingSupersede,
      );
      expect(problem.message, contains('does-not-exist'));
      expect(problem.message, contains('still being counted'));
    });

    test('an entry cannot supersede itself', () {
      expect(
        () => PettyEntry(
          id: 'e1',
          siteId: 's1',
          kind: EntryKind.expense,
          amountMinor: 100,
          recordedAt: _at(0),
          onDate: _day,
          prevHash: '',
          hash: 'x',
          supersedesId: 'e1',
        ),
        throwsArgumentError,
      );
    });
  });

  group('the balance is derived, and derived the same way every time', () {
    CashBook busyBook() {
      var book = _openFloat();
      book = _spend(book, 'e1', 30000);
      book = _spend(book, 'e2', 12550, minute: 12, vouched: false);
      book = book.append(
        id: 'r1',
        siteId: _site.id,
        kind: EntryKind.replenishment,
        amountMinor: 42550,
        recordedAt: _at(20),
        onDate: _day,
      );
      book = _spend(book, 'e3', 9999, minute: 30);
      book = book.append(
        id: 'f2',
        siteId: _site.id,
        kind: EntryKind.floatSet,
        amountMinor: 1200000,
        recordedAt: _at(40),
        onDate: _day,
      );
      book = _spend(book, 'e4', 500, minute: 50, vouched: false);
      book = book.append(
        id: 'e5',
        siteId: _site.id,
        kind: EntryKind.expense,
        amountMinor: 700,
        recordedAt: _at(60),
        onDate: _day,
        category: ExpenseCategory.tools,
        supersedesId: 'e4',
        correctionReason: 'slip said 7.00 not 5.00',
      );
      return book;
    }

    test('replaying twice gives the same answer', () {
      final book = busyBook();
      final a = book.positionFor(_site.id);
      final b = book.positionFor(_site.id);
      expect(a.cashInHandMinor, b.cashInHandMinor);
      expect(a.unreimbursedSpendMinor, b.unreimbursedSpendMinor);
      expect(a.sanctionedFloatMinor, b.sanctionedFloatMinor);
      expect(a.lifetimeSpendMinor, b.lifetimeSpendMinor);
    });

    test(
      'replaying after a round trip through storage gives the same answer',
      () {
        final book = busyBook();
        final before = book.positionFor(_site.id);
        final reread = CashBook.fromJson(
          jsonDecode(jsonEncode(book.toJson())) as Object?,
        );
        final after = reread.positionFor(_site.id);

        expect(reread.unreadableEntryCount, 0);
        expect(after.cashInHandMinor, before.cashInHandMinor);
        expect(after.sanctionedFloatMinor, before.sanctionedFloatMinor);
        expect(after.unreimbursedSpendMinor, before.unreimbursedSpendMinor);
        expect(
          after.unreimbursedUnvouchedMinor,
          before.unreimbursedUnvouchedMinor,
        );
        expect(after.lifetimeSpendMinor, before.lifetimeSpendMinor);
        expect(after.supersededCount, before.supersededCount);
        expect(after.problems.length, before.problems.length);
        expect(
          reread.verify().intact,
          isTrue,
          reason: 'the chain survives too',
        );
      },
    );

    test('the imprest identity holds after every replay', () {
      // cash in hand == sanctioned float - spend not yet reimbursed.
      // Checked over a growing book so it holds at every point, not just the
      // end.
      var book = _openFloat();
      final steps = <CashBook Function(CashBook)>[
        (b) => _spend(b, 'a', 1234),
        (b) => _spend(b, 'bb', 5000, minute: 12, vouched: false),
        (b) => b.append(
          id: 'r',
          siteId: _site.id,
          kind: EntryKind.replenishment,
          amountMinor: 6234,
          recordedAt: _at(20),
          onDate: _day,
        ),
        (b) => b.append(
          id: 'f9',
          siteId: _site.id,
          kind: EntryKind.floatSet,
          amountMinor: 800000,
          recordedAt: _at(30),
          onDate: _day,
        ),
        (b) => _spend(b, 'c', 777, minute: 40),
        (b) => b.append(
          id: 'r2',
          siteId: _site.id,
          kind: EntryKind.replenishment,
          amountMinor: 700,
          recordedAt: _at(50),
          onDate: _day,
        ),
      ];
      for (final step in steps) {
        book = step(book);
        final p = book.positionFor(_site.id);
        expect(
          p.cashInHandMinor,
          p.sanctionedFloatMinor - p.unreimbursedSpendMinor,
          reason: 'imprest identity after ${book.entries.length} entries',
        );
      }
    });

    test('one site cannot affect another site\'s box', () {
      var book = _openFloat()
          .withSite(_other)
          .append(
            id: 'f2',
            siteId: _other.id,
            kind: EntryKind.floatSet,
            amountMinor: 200000,
            recordedAt: _at(1),
            onDate: _day,
          );
      book = _spend(book, 'e1', 50000);
      expect(book.positionFor(_site.id).cashInHandMinor, 950000);
      expect(book.positionFor(_other.id).cashInHandMinor, 200000);
      expect(book.positionFor(_other.id).unreimbursedSpendMinor, 0);
    });

    test('positions put the sites that need looking at first', () {
      var book = _openFloat()
          .withSite(_other)
          .append(
            id: 'f2',
            siteId: _other.id,
            kind: EntryKind.floatSet,
            amountMinor: 200000,
            recordedAt: _at(1),
            onDate: _day,
          );
      // Warehouse overdraws: a problem. Tower B is merely unvouched.
      book = _spend(book, 'e1', 10000, vouched: false);
      book = _spend(book, 'e2', 300000, minute: 12, siteId: 's2');
      final order = book.positions().map((p) => p.siteId).toList();
      expect(order.first, 's2');
    });
  });

  group('a failure never reads as a success', () {
    test('a line that will not parse is counted, not dropped in silence', () {
      final raw = <String, Object?>{
        'version': 1,
        'currency': 'INR',
        'sites': <Object?>[_site.toJson()],
        'entries': <Object?>[
          _openFloat().entries.single.toJson(),
          <String, Object?>{'id': 'broken', 'kind': 'expense'},
          'not even a map',
        ],
      };
      final book = CashBook.fromJson(raw);
      expect(book.entries.length, 1);
      expect(book.unreadableEntryCount, 2);
      final problem = book.bookProblems().singleWhere(
        (p) => p.kind == ReconcileKind.unreadableEntries,
      );
      expect(problem.message, contains('2 line(s)'));
      expect(problem.message, contains('missing from every total'));
    });

    test('an unknown category code is reported, not bucketed as other', () {
      final entry = _spend(_openFloat(), 'e1', 1000).entries.last;
      final mutated = Map<String, Object?>.of(entry.toJson())
        ..['category'] = 'chai_and_vibes';
      final book = CashBook.fromJson(<String, Object?>{
        'sites': <Object?>[_site.toJson()],
        'entries': <Object?>[_openFloat().entries.single.toJson(), mutated],
      });
      final p = book.positionFor(_site.id);
      final problem = p.problems.singleWhere(
        (x) => x.kind == ReconcileKind.unknownCategory,
      );
      expect(problem.message, contains('chai_and_vibes'));
      expect(
        p.unreimbursedSpendMinor,
        1000,
        reason: 'still counted in the money',
      );
    });

    test('entries for a site that is no longer in the book are reported', () {
      final book = CashBook.fromJson(<String, Object?>{
        'sites': const <Object?>[],
        'entries': <Object?>[_openFloat().entries.single.toJson()],
      });
      expect(book.entries.length, 1, reason: 'the money is not thrown away');
      expect(book.orphanEntrySiteIds, <String>['s1']);
    });

    test('an empty book is not a pass', () {
      expect(CashBook.empty.verify().intact, isTrue);
      expect(CashBook.empty.verify().checkedCount, 0);
      expect(CashBook.empty.bookProblems(), isEmpty);
      // The screens say "nothing to check" from checkedCount; the point of
      // this test is that nobody can read "intact" as "verified non-empty".
    });
  });

  test('a float of zero closes the imprest and is allowed', () {
    var book = _openFloat();
    book = book.append(
      id: 'f2',
      siteId: _site.id,
      kind: EntryKind.floatSet,
      amountMinor: 0,
      recordedAt: _at(5),
      onDate: _day,
    );
    final p = book.positionFor(_site.id);
    expect(p.sanctionedFloatMinor, 0);
    expect(p.cashInHandMinor, 0);
    expect(p.isLowFloat(25), isFalse, reason: 'a closed box is not "low"');
  });

  test('a zero expense or a zero replenishment is a mistake, not a record', () {
    expect(
      () => _openFloat().append(
        id: 'z',
        siteId: _site.id,
        kind: EntryKind.expense,
        amountMinor: 0,
        recordedAt: _at(5),
        onDate: _day,
        category: ExpenseCategory.tea,
      ),
      throwsArgumentError,
    );
    expect(
      () => _openFloat().append(
        id: 'z',
        siteId: _site.id,
        kind: EntryKind.replenishment,
        amountMinor: 0,
        recordedAt: _at(5),
        onDate: _day,
      ),
      throwsArgumentError,
    );
  });

  test('the low-float prompt uses the rounded threshold', () {
    final book = _openFloat(floatMinor: 102);
    // 25% of 1.02 rounds to 26 paise. Cash is 102, well above it.
    expect(book.positionFor(_site.id).isLowFloat(25), isFalse);
    final spent = _spend(book, 'e1', 80); // 22 paise left, at or below 26
    expect(spent.positionFor(_site.id).isLowFloat(25), isTrue);
  });
}
