import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/data/cash_store.dart';
import 'package:pettyfloat/data/voucher_camera.dart';
import 'package:pettyfloat/domain/cashbook.dart';
import 'package:pettyfloat/domain/day.dart';
import 'package:pettyfloat/domain/entry.dart';
import 'package:pettyfloat/domain/hash_chain.dart';

import 'support/memory_cash_file.dart';

const Day _today = Day(2026, 3, 10);

Future<(CashStore, String)> _storeWithFloat({
  int floatMinor = 1000000,
  MemoryCashFile? file,
  VoucherPicker? picker,
}) async {
  final store = CashStore(file ?? MemoryCashFile(), picker: picker);
  final site = await store.addSite('Tower B', custodian: 'Ramesh');
  await store.setFloat(
    siteId: site!.id,
    amountMinor: floatMinor,
    onDate: _today,
  );
  return (store, site.id);
}

void main() {
  test('a new site is not created twice under a different spelling', () async {
    final store = CashStore(MemoryCashFile());
    final a = await store.addSite('Tower  B');
    final b = await store.addSite('tower b');
    expect(a!.id, b!.id);
    expect(store.book.sites.length, 1);
  });

  group('an expense the box cannot cover is refused', () {
    test('and the refusal names the shortfall', () async {
      final (store, siteId) = await _storeWithFloat(floatMinor: 50000);
      final result = await store.addExpense(
        siteId: siteId,
        amountMinor: 80000,
        onDate: _today,
        category: ExpenseCategory.tools,
      );
      expect(result, isA<Refused>());
      final refused = result as Refused;
      expect(refused.shortfallMinor, 30000);
      expect(refused.reason, contains('short by INR 300.00'));
      expect(refused.reason, contains('cannot go below zero'));
      // Nothing was appended, so no negative balance was ever recorded.
      expect(store.book.entries.length, 1);
      expect(store.book.positionFor(siteId).cashInHandMinor, 50000);
      expect(store.book.positionFor(siteId).problems, isEmpty);
    });

    test('an expense for exactly the cash in hand is allowed', () async {
      final (store, siteId) = await _storeWithFloat(floatMinor: 50000);
      final result = await store.addExpense(
        siteId: siteId,
        amountMinor: 50000,
        onDate: _today,
        category: ExpenseCategory.tools,
      );
      expect(result, isA<Appended>());
      expect(store.book.positionFor(siteId).cashInHandMinor, 0);
    });

    test('an expense before any float is refused with a reason', () async {
      final store = CashStore(MemoryCashFile());
      final site = await store.addSite('Tower B');
      final result = await store.addExpense(
        siteId: site!.id,
        amountMinor: 100,
        onDate: _today,
        category: ExpenseCategory.tea,
      );
      expect((result as Refused).reason, contains('No float has been'));
      expect(store.book.entries, isEmpty);
    });

    test('a correction releases the cash the wrong line was holding', () async {
      final (store, siteId) = await _storeWithFloat(floatMinor: 50000);
      final first =
          await store.addExpense(
                siteId: siteId,
                amountMinor: 50000,
                onDate: _today,
                category: ExpenseCategory.tools,
              )
              as Appended;
      // The box is empty, but correcting that line down to 400 must work.
      final fixed = await store.addExpense(
        siteId: siteId,
        amountMinor: 40000,
        onDate: _today,
        category: ExpenseCategory.tools,
        supersedesId: first.entry.id,
        correctionReason: 'read the slip wrong',
      );
      expect(fixed, isA<Appended>());
      expect(store.book.positionFor(siteId).cashInHandMinor, 10000);
      expect(store.book.positionFor(siteId).problems, isEmpty);
    });

    test('a correction upwards past the cash is still refused', () async {
      final (store, siteId) = await _storeWithFloat(floatMinor: 50000);
      final first =
          await store.addExpense(
                siteId: siteId,
                amountMinor: 40000,
                onDate: _today,
                category: ExpenseCategory.tools,
              )
              as Appended;
      final result = await store.addExpense(
        siteId: siteId,
        amountMinor: 60000,
        onDate: _today,
        category: ExpenseCategory.tools,
        supersedesId: first.entry.id,
        correctionReason: 'it was 600 not 400',
      );
      expect((result as Refused).shortfallMinor, 10000);
    });
  });

  group('replenishment', () {
    test(
      'is accepted whatever the figure, and a wrong one is flagged',
      () async {
        final (store, siteId) = await _storeWithFloat();
        await store.addExpense(
          siteId: siteId,
          amountMinor: 50000,
          onDate: _today,
          category: ExpenseCategory.tea,
        );
        final result = await store.addReplenishment(
          siteId: siteId,
          amountMinor: 40000,
          onDate: _today,
        );
        expect(result, isA<Appended>(), reason: 'the cash really did arrive');
        final p = store.book.positionFor(siteId);
        expect(p.problems.single.kind, ReconcileKind.replenishmentMismatch);
        expect(p.unreimbursedSpendMinor, 10000, reason: 'not absorbed');
        expect(p.sanctionedFloatMinor, 1000000, reason: 'float untouched');
      },
    );
  });

  group('the float', () {
    test('cannot be cut below the cash the box actually holds', () async {
      final (store, siteId) = await _storeWithFloat();
      await store.addExpense(
        siteId: siteId,
        amountMinor: 900000,
        onDate: _today,
        category: ExpenseCategory.materials,
      );
      // Box holds INR 1,000. Cutting the float from 10,000 to 2,000 means
      // handing back 8,000, which is not there.
      final result = await store.setFloat(
        siteId: siteId,
        amountMinor: 200000,
        onDate: _today,
      );
      expect(result, isA<Refused>());
      expect((result as Refused).reason, contains('handing'));
      expect(store.book.positionFor(siteId).sanctionedFloatMinor, 1000000);
    });

    test('can be raised, and the difference arrives as cash', () async {
      final (store, siteId) = await _storeWithFloat();
      final result = await store.setFloat(
        siteId: siteId,
        amountMinor: 1500000,
        onDate: _today,
      );
      expect(result, isA<Appended>());
      expect(store.book.positionFor(siteId).cashInHandMinor, 1500000);
    });
  });

  group('corrections', () {
    test(
      'cancelling needs a reason and leaves the original in place',
      () async {
        final (store, siteId) = await _storeWithFloat();
        final e =
            await store.addExpense(
                  siteId: siteId,
                  amountMinor: 1000,
                  onDate: _today,
                  category: ExpenseCategory.tea,
                )
                as Appended;

        final noReason = await store.reverseEntry(
          entryId: e.entry.id,
          reason: '   ',
          onDate: _today,
        );
        expect((noReason as Refused).reason, contains('has to say why'));

        final ok = await store.reverseEntry(
          entryId: e.entry.id,
          reason: 'posted twice',
          onDate: _today,
        );
        expect(ok, isA<Appended>());
        expect(store.book.entryById(e.entry.id), isNotNull);
        expect(store.book.isSuperseded(e.entry.id), isTrue);
        expect(store.book.positionFor(siteId).cashInHandMinor, 1000000);
      },
    );

    test('an entry can only be superseded once', () async {
      final (store, siteId) = await _storeWithFloat();
      final e =
          await store.addExpense(
                siteId: siteId,
                amountMinor: 1000,
                onDate: _today,
                category: ExpenseCategory.tea,
              )
              as Appended;
      await store.reverseEntry(
        entryId: e.entry.id,
        reason: 'posted twice',
        onDate: _today,
      );
      final again = await store.reverseEntry(
        entryId: e.entry.id,
        reason: 'again',
        onDate: _today,
      );
      expect((again as Refused).reason, contains('already been replaced'));
    });

    test('cancelling a replenishment whose cash has gone is refused', () async {
      final (store, siteId) = await _storeWithFloat(floatMinor: 10000);
      await store.addExpense(
        siteId: siteId,
        amountMinor: 10000,
        onDate: _today,
        category: ExpenseCategory.tea,
      );
      final r =
          await store.addReplenishment(
                siteId: siteId,
                amountMinor: 10000,
                onDate: _today,
              )
              as Appended;
      await store.addExpense(
        siteId: siteId,
        amountMinor: 10000,
        onDate: _today,
        category: ExpenseCategory.tea,
      );
      final result = await store.reverseEntry(
        entryId: r.entry.id,
        reason: 'the money never came',
        onDate: _today,
      );
      expect((result as Refused).reason, contains('less than nothing'));
    });

    test('a correction cannot jump to another site', () async {
      final (store, siteId) = await _storeWithFloat();
      final other = await store.addSite('Warehouse');
      await store.setFloat(
        siteId: other!.id,
        amountMinor: 100000,
        onDate: _today,
      );
      final e =
          await store.addExpense(
                siteId: siteId,
                amountMinor: 1000,
                onDate: _today,
                category: ExpenseCategory.tea,
              )
              as Appended;
      final result = await store.addExpense(
        siteId: other.id,
        amountMinor: 1000,
        onDate: _today,
        category: ExpenseCategory.tea,
        supersedesId: e.entry.id,
        correctionReason: 'wrong site',
      );
      expect((result as Refused).reason, contains('same site'));
    });
  });

  group('vouchers', () {
    test(
      'are named by the hash of their own bytes, with no identifiers',
      () async {
        final file = MemoryCashFile();
        final (store, siteId) = await _storeWithFloat(
          file: file,
          picker: (source) async => <int>[1, 2, 3, 4],
        );
        final ref = await store.captureVoucher(VoucherSource.camera);
        expect(ref, isNotNull);
        expect(ref!.sha256Hex, sha256OfBytes(<int>[1, 2, 3, 4]));
        expect(ref.fileName, '${ref.sha256Hex}.jpg');
        expect(file.vouchers.keys.single, ref.fileName);
        // No payee, no site, no amount, no date in the name.
        expect(ref.fileName.contains('Tower'), isFalse);
        expect(ref.fileName.contains(siteId), isFalse);
      },
    );

    test('a camera that will not open never loses the expense', () async {
      final (store, siteId) = await _storeWithFloat(
        picker: (source) async => throw StateError('no camera'),
      );
      final ref = await store.captureVoucher(VoucherSource.camera);
      expect(ref, isNull);
      expect(store.saveError, contains('still record the expense'));
      final result = await store.addExpense(
        siteId: siteId,
        amountMinor: 1000,
        onDate: _today,
        category: ExpenseCategory.tea,
      );
      expect(result, isA<Appended>());
      expect(store.book.positionFor(siteId).unvouchedCount, 1);
    });

    test('backing out of the camera is not an error', () async {
      final (store, _) = await _storeWithFloat(picker: (source) async => null);
      expect(await store.captureVoucher(VoucherSource.gallery), isNull);
      expect(store.saveError, isNull);
    });
  });

  group('storage', () {
    test(
      'a device that will not store says so instead of pretending',
      () async {
        final file = MemoryCashFile(writable: false);
        final store = CashStore(file);
        expect(store.isPersistent, isFalse);
        expect(store.storageProblem, isNotEmpty);
        await store.addSite('Tower B');
        expect(store.saveError, contains('NOT saved'));
      },
    );

    test('the book survives a save and a reload', () async {
      final file = MemoryCashFile();
      final (store, siteId) = await _storeWithFloat(file: file);
      await store.addExpense(
        siteId: siteId,
        amountMinor: 12345,
        onDate: _today,
        category: ExpenseCategory.repairs,
        payee: 'Mahesh welding',
      );
      final before = store.book.positionFor(siteId);

      final reopened = CashStore(file);
      await reopened.load();
      final after = reopened.book.positionFor(siteId);
      expect(after.cashInHandMinor, before.cashInHandMinor);
      expect(after.unreimbursedSpendMinor, before.unreimbursedSpendMinor);
      expect(reopened.book.verify().intact, isTrue);
      expect(reopened.saveError, isNull);
    });

    test(
      'a corrupt file is reported, not shown as a fresh empty book',
      () async {
        final file = MemoryCashFile()..book = '{not json at all';
        final store = CashStore(file);
        await store.load();
        expect(store.book.entries, isEmpty);
        expect(store.saveError, contains('could not be read'));
        expect(store.saveError, contains('Do not enter anything'));
      },
    );
  });

  test('the low-float threshold stays inside 1 to 100', () async {
    final store = CashStore(MemoryCashFile());
    await store.setLowFloatPercent(40);
    expect(store.book.lowFloatPercent, 40);
    await store.setLowFloatPercent(0);
    expect(store.book.lowFloatPercent, 40);
    await store.setLowFloatPercent(101);
    expect(store.book.lowFloatPercent, 40);
  });
}
