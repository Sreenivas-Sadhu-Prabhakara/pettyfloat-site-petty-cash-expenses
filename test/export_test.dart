import 'package:flutter_test/flutter_test.dart';
import 'package:pettyfloat/domain/cashbook.dart';
import 'package:pettyfloat/domain/day.dart';
import 'package:pettyfloat/domain/entry.dart';
import 'package:pettyfloat/domain/export.dart';

DateTime _at(int minutes) =>
    DateTime.utc(2026, 3, 10, 9, 0).add(Duration(minutes: minutes));

const Day _day = Day(2026, 3, 10);
const Site _site = Site(
  id: 's1',
  name: 'Tower B, Phase 2',
  custodian: 'Ramesh',
);

/// Splits one CSV row into its cells, honouring quotes.
///
/// The rows deliberately contain commas and quotes inside fields, so a test
/// that split on every comma would be checking the wrong columns.
List<String> _cells(String row) {
  final out = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < row.length; i++) {
    final ch = row[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < row.length && row[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      out.add(cell.toString());
      cell.clear();
    } else {
      cell.write(ch);
    }
  }
  out.add(cell.toString());
  return out;
}

String _cell(String row, String column) =>
    _cells(row)[kEntryCsvColumns.indexOf(column)];

CashBook _book() {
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
  book = book.append(
    id: 'e1',
    siteId: _site.id,
    kind: EntryKind.expense,
    amountMinor: 25000,
    recordedAt: _at(10),
    onDate: const Day(2026, 3, 8),
    category: ExpenseCategory.transport,
    payee: 'Auto, "Mani", gate 2',
    note: 'cement bags to block C',
    voucher: const VoucherRef(fileName: 'aa.jpg', sha256Hex: 'aa'),
    invoiceNo: 'B-77',
    supplierGstin: '29ABCDE1234F1Z5',
  );
  book = book.append(
    id: 'e2',
    siteId: _site.id,
    kind: EntryKind.expense,
    amountMinor: 9000,
    recordedAt: _at(20),
    onDate: _day,
    category: ExpenseCategory.tea,
  );
  book = book.append(
    id: 'e3',
    siteId: _site.id,
    kind: EntryKind.expense,
    amountMinor: 8000,
    recordedAt: _at(30),
    onDate: _day,
    category: ExpenseCategory.tea,
    supersedesId: 'e2',
    correctionReason: 'slip said 80 not 90',
  );
  return book;
}

void main() {
  group('the entry CSV', () {
    test('has a header row matching the one declared column list', () {
      final lines = entriesCsv(_book()).trim().split('\n');
      final header = lines.firstWhere((l) => !l.startsWith('#'));
      expect(header, kEntryCsvColumns.join(','));
    });

    test('carries the layout disclaimer in the file itself', () {
      final csv = entriesCsv(_book());
      expect(csv, startsWith('# PettyFloat entry export.'));
      expect(csv, contains("this tool's own working layout"));
      expect(csv, contains('not a statement that anything is creditable'));
    });

    test('includes superseded lines and marks them out of the balance', () {
      final csv = entriesCsv(_book());
      final rows = csv
          .split('\n')
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .skip(1)
          .toList();
      expect(rows.length, 4, reason: 'nothing is dropped from the export');

      final e2 = rows.firstWhere((r) => r.startsWith('e2,'));
      expect(_cell(e2, 'counted_in_balance'), 'no');
      expect(_cell(e2, 'superseded_by_entry_id'), 'e3');

      final e3 = rows.firstWhere((r) => r.startsWith('e3,'));
      expect(_cell(e3, 'counted_in_balance'), 'yes');
      expect(_cell(e3, 'supersedes_entry_id'), 'e2');
      expect(_cell(e3, 'correction_reason'), 'slip said 80 not 90');
    });

    test('quotes a field containing a comma or a quote', () {
      final csv = entriesCsv(_book());
      expect(csv, contains('"Auto, ""Mani"", gate 2"'));
      expect(csv, contains('"Tower B, Phase 2"'));
    });

    test('keeps the two dates apart and in their own columns', () {
      final row = entriesCsv(
        _book(),
      ).split('\n').where((l) => l.startsWith('e1,')).single;
      // The clock stamp is the app's; the date is what the custodian asserted,
      // and here they are deliberately two different days.
      expect(_cell(row, 'recorded_at_utc'), '2026-03-10T09:10:00Z');
      expect(_cell(row, 'asserted_on_date'), '2026-03-08');
    });

    test('writes amounts as a plain two-decimal number, no currency sign', () {
      final row = entriesCsv(
        _book(),
      ).split('\n').firstWhere((l) => l.startsWith('e1,'));
      expect(_cell(row, 'amount_major'), '250.00');
      expect(_cell(row, 'currency'), 'INR');
      expect(_cell(row, 'tax_capture'), TaxCapture.invoiceAndGstin.label);
      expect(_cell(row, 'vouched'), 'yes');
      expect(_cell(row, 'payee'), 'Auto, "Mani", gate 2');
    });

    test('carries the hash, the previous hash and the canonical version', () {
      final csv = entriesCsv(_book());
      for (final e in _book().entries) {
        expect(csv, contains(e.hash));
      }
      expect(csv, contains('pettyfloat-entry-v1'));
    });
  });

  group('the site position text', () {
    test('shows unvouched on its own line, not inside a total', () {
      final text = sitePositionText(_book(), _site.id);
      expect(text, contains('Cash in hand:'));
      expect(text, contains('of which UNVOUCHED:'));
      expect(text, contains('with no voucher:'));
    });

    test('says the paperwork counts are not a creditability count', () {
      expect(
        sitePositionText(_book(), _site.id),
        contains('not of anything creditable'),
      );
    });

    test('leads with the problems when the book does not add up', () {
      final broken = CashBook.empty
          .withSite(_site)
          .append(
            id: 'x',
            siteId: _site.id,
            kind: EntryKind.expense,
            amountMinor: 100,
            recordedAt: _at(0),
            onDate: _day,
            category: ExpenseCategory.tea,
          );
      final text = sitePositionText(broken, _site.id);
      expect(text, contains('PROBLEMS'));
      expect(text, contains('No float has been sanctioned'));
      expect(text.indexOf('PROBLEMS'), lessThan(text.indexOf('Cash in hand')));
    });
  });

  group('the replenishment slip', () {
    test('asks for exactly the spend outstanding, not a round number', () {
      final book = _book();
      final slip = replenishmentSlip(book, _site.id);
      final outstanding = book.positionFor(_site.id).unreimbursedSpendMinor;
      expect(outstanding, 33000, reason: '250.00 + 80.00');
      expect(slip, contains('AMOUNT REQUESTED:  INR 330.00'));
      expect(slip, contains('puts the box back at the sanctioned float'));
    });

    test('lists the live lines and leaves the superseded one out', () {
      final slip = replenishmentSlip(_book(), _site.id);
      expect(slip, contains('250.00'));
      expect(slip, contains('80.00'));
      expect(slip.contains('90.00'), isFalse);
    });

    test('names the unvouched part of what it is asking for', () {
      final slip = replenishmentSlip(_book(), _site.id);
      expect(slip, contains('INR 80.00 across 1 line(s) has NO voucher photo'));
      expect(slip, contains('NO VOUCHER'));
    });

    test('says plainly that nothing has been sent', () {
      final slip = replenishmentSlip(_book(), _site.id);
      expect(slip, contains('nothing is sent by this app'));
      expect(slip, contains("this tool's own working layout"));
    });

    test('refuses to ask for anything when no float was ever opened', () {
      final slip = replenishmentSlip(CashBook.empty.withSite(_site), _site.id);
      expect(slip, contains('nothing to replenish'));
      expect(slip.contains('AMOUNT REQUESTED'), isFalse);
    });
  });

  group('the owner summary', () {
    test('names unvouched across all sites as its own figure', () {
      final text = ownerSummaryText(_book());
      expect(text, contains('UNVOUCHED, all sites:'));
      expect(text, contains('INR 80.00'));
    });

    test('puts book-level problems above the figures', () {
      final broken = CashBook.fromJson(<String, Object?>{
        'sites': <Object?>[_site.toJson()],
        'entries': <Object?>[
          <String, Object?>{'id': 'junk'},
        ],
      });
      final text = ownerSummaryText(broken);
      expect(text, contains('PROBLEMS WITH THE BOOK ITSELF'));
      expect(text, contains('1 line(s)'));
    });
  });

  test('an export file name carries no identifier', () {
    final name = exportFileName('entries', DateTime.utc(2026, 3, 10, 9, 15));
    expect(name, 'pettyfloat-entries-20260310T091500.csv');
    expect(name.contains('Tower'), isFalse);
    expect(name.contains('Ramesh'), isFalse);
    expect(name.runes.every((r) => r < 128), isTrue);
  });
}
