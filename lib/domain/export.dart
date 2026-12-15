/// **The one file that defines a layout.** Every column order, every header
/// row and every line of the replenishment slip is here and nowhere else.
///
/// None of it is a prescribed form. There is no statutory petty-cash register
/// in either country that this tool reproduces, and the slip is not a voucher
/// anyone's accounts department has published. Every output carries
/// [kLayoutDisclosure] in its own first lines, so the disclaimer travels with
/// the file instead of living only in a README nobody opens.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'cashbook.dart';
import 'day.dart';
import 'disclosures.dart';
import 'entry.dart';
import 'money.dart';

/// Columns of the entry CSV, in order. This tool's own layout.
const List<String> kEntryCsvColumns = <String>[
  'entry_id',
  'site_id',
  'site_name',
  'kind',
  'amount_major', // decimal string, two places, currency in its own column
  'currency',
  'recorded_at_utc', // clock, set by the app
  'asserted_on_date', // typed by the custodian
  'category_code',
  'category_label',
  'payee',
  'note',
  'voucher_photo', // file name only; the photo itself is not exported
  'voucher_sha256',
  'vouched',
  'invoice_no',
  'supplier_gstin',
  'tax_capture', // what was captured. NOT an eligibility verdict.
  'supersedes_entry_id',
  'correction_reason',
  'superseded_by_entry_id',
  'counted_in_balance',
  'canonical_version',
  'prev_hash',
  'hash',
];

String _csvField(Object? value) {
  final s = value?.toString() ?? '';
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String _csvRow(List<Object?> cells) => cells.map(_csvField).join(',');

/// Every entry in the book as CSV, newest last, in append order.
///
/// Superseded lines are **included** and marked, because dropping them would
/// make the export disagree with the book it came from.
String entriesCsv(CashBook book) {
  final void_ = book.supersededIds;
  final out = StringBuffer()
    ..writeln('# PettyFloat entry export. $kLayoutDisclosure')
    ..writeln('# Amounts are in ${book.currency.code}, two decimal places.')
    ..writeln(
      '# "tax_capture" records what was typed in. It is not a statement that '
      'anything is creditable.',
    )
    ..writeln(_csvRow(kEntryCsvColumns));
  for (final e in book.entries) {
    final site = book.siteById(e.siteId);
    final superseder = book.supersederOf(e.id);
    out.writeln(
      _csvRow(<Object?>[
        e.id,
        e.siteId,
        site?.name ?? '(site record missing)',
        e.kind.code,
        minorToDecimalString(e.amountMinor),
        book.currency.code,
        stampOf(e.recordedAt),
        e.onDate.iso,
        e.categoryCode,
        e.category?.label ?? (e.categoryCode.isEmpty ? '' : '(unknown code)'),
        e.payee,
        e.note,
        e.voucher?.fileName ?? '',
        e.voucher?.sha256Hex ?? '',
        e.isVouched ? 'yes' : 'no',
        e.invoiceNo,
        e.supplierGstin,
        e.taxCapture.label,
        e.supersedesId,
        e.correctionReason,
        superseder?.id ?? '',
        void_.contains(e.id) ? 'no' : 'yes',
        e.canonicalVersion,
        e.prevHash,
        e.hash,
      ]),
    );
  }
  return out.toString();
}

/// A plain-text statement of where one site's box stands.
///
/// Written to be read out loud to an owner on the phone, so the problems come
/// first and the unvouched figure is never folded into the spend total.
String sitePositionText(CashBook book, String siteId) {
  final site = book.siteById(siteId);
  final p = book.positionFor(siteId);
  final c = book.currency;
  final out = StringBuffer()
    ..writeln('PettyFloat - site cash position')
    ..writeln('Site: ${site?.name ?? '(site record missing)'}')
    ..writeln(
      site != null && site.custodian.isNotEmpty
          ? 'Custodian: ${site.custodian}'
          : 'Custodian: (not recorded)',
    )
    ..writeln('As at: ${displayStamp(DateTime.now())} (this device clock)')
    ..writeln('');

  if (!p.floatOpened) {
    out
      ..writeln('No float has been sanctioned for this site yet.')
      ..writeln('Nothing can be paid out of a box that was never opened.')
      ..writeln('');
  }

  if (p.hasProblems) {
    out.writeln('PROBLEMS - this book does not add up:');
    for (final problem in p.problems) {
      out.writeln('  - ${problem.message}');
    }
    out.writeln('');
  }

  out
    ..writeln(
      'Sanctioned float:      ${formatMoney(p.sanctionedFloatMinor, c)}',
    )
    ..writeln('Cash in hand:          ${formatMoney(p.cashInHandMinor, c)}')
    ..writeln(
      'Spend to be reimbursed:${formatMoney(p.unreimbursedSpendMinor, c)}',
    )
    ..writeln(
      '  of which vouched:    ${formatMoney(p.unreimbursedVouchedMinor, c)}',
    )
    ..writeln(
      '  of which UNVOUCHED:  ${formatMoney(p.unreimbursedUnvouchedMinor, c)}',
    )
    ..writeln('')
    ..writeln('Live expenses:         ${p.expenseCount}')
    ..writeln('  with no voucher:     ${p.unvouchedCount}')
    ..writeln('Superseded lines:      ${p.supersededCount}')
    ..writeln('')
    ..writeln('Paperwork captured on live expenses:')
    ..writeln('  no invoice number:   ${p.noInvoiceCount}')
    ..writeln('  invoice number only: ${p.invoiceOnlyCount}')
    ..writeln('  invoice and GSTIN:   ${p.invoiceAndGstinCount}')
    ..writeln('  (a count of what was typed in, not of anything creditable)')
    ..writeln('')
    ..writeln('Cash in hand is worked out by replaying every entry. It is not')
    ..writeln('a stored figure. $kLayoutDisclosure');
  return out.toString();
}

/// The replenishment slip: the text a custodian copies and sends to the office.
///
/// **Nothing is sent by this app.** The slip is produced for the custodian to
/// paste into whatever they already use. See [kNoSyncDisclosure].
///
/// The amount asked for is the spend outstanding, which is what restores the
/// float - never a round number and never the float itself.
String replenishmentSlip(CashBook book, String siteId) {
  final site = book.siteById(siteId);
  final p = book.positionFor(siteId);
  final c = book.currency;
  final out = StringBuffer()
    ..writeln('Petty cash replenishment request')
    ..writeln('Site: ${site?.name ?? '(site record missing)'}')
    ..writeln(
      site != null && site.custodian.isNotEmpty
          ? 'Custodian: ${site.custodian}'
          : 'Custodian: (not recorded)',
    )
    ..writeln('Prepared: ${displayStamp(DateTime.now())}')
    ..writeln('');

  if (!p.floatOpened) {
    out
      ..writeln('No float has been sanctioned for this site, so there is')
      ..writeln('nothing to replenish. Record the sanctioned float first.');
    return out.toString();
  }

  out
    ..writeln('Sanctioned float:  ${formatMoney(p.sanctionedFloatMinor, c)}')
    ..writeln('Cash in hand now:  ${formatMoney(p.cashInHandMinor, c)}')
    ..writeln('AMOUNT REQUESTED:  ${formatMoney(p.unreimbursedSpendMinor, c)}')
    ..writeln('  (the spend since the last top-up - paying exactly this')
    ..writeln('   puts the box back at the sanctioned float)')
    ..writeln('');

  if (p.unreimbursedUnvouchedMinor > 0) {
    out
      ..writeln(
        'Of the amount requested, '
        '${formatMoney(p.unreimbursedUnvouchedMinor, c)} across '
        '${p.unvouchedCount} line(s) has NO voucher photo attached.',
      )
      ..writeln('');
  }

  if (p.hasProblems) {
    out.writeln('Before paying this, note:');
    for (final problem in p.problems) {
      out.writeln('  - ${problem.message}');
    }
    out.writeln('');
  }

  out.writeln('Spend being claimed, line by line:');
  final void_ = book.supersededIds;
  for (final e in book.entries) {
    if (e.siteId != siteId) continue;
    if (e.kind != EntryKind.expense) continue;
    if (void_.contains(e.id)) continue;
    out.writeln(
      '  ${e.onDate.iso}  ${minorToDecimalString(e.amountMinor).padLeft(12)}  '
      '${(e.category?.label ?? 'unknown category').padRight(24)}  '
      '${e.isVouched ? 'voucher' : 'NO VOUCHER'}  '
      '${e.payee.isEmpty ? '' : e.payee}',
    );
  }
  out
    ..writeln('')
    ..writeln(kLayoutDisclosure)
    ..writeln(kNoSyncDisclosure);
  return out.toString();
}

/// Everything the owner needs in one text block: every site, worst first.
String ownerSummaryText(CashBook book) {
  final c = book.currency;
  final out = StringBuffer()
    ..writeln('PettyFloat - owner summary')
    ..writeln('As at: ${displayStamp(DateTime.now())} (this device clock)')
    ..writeln('Sites: ${book.sites.length}   Entries: ${book.entries.length}')
    ..writeln('');

  final bookLevel = book.bookProblems();
  if (bookLevel.isNotEmpty) {
    out.writeln('PROBLEMS WITH THE BOOK ITSELF:');
    for (final p in bookLevel) {
      out.writeln('  - ${p.message}');
    }
    out.writeln('');
  }

  out
    ..writeln(
      'Cash in boxes across all sites: ${formatMoney(book.cashAcrossSites, c)}',
    )
    ..writeln(
      'Owed back to custodians:        ${formatMoney(book.unreimbursedAcrossSites, c)}',
    )
    ..writeln(
      'UNVOUCHED, all sites:           ${formatMoney(book.unvouchedAcrossSites, c)}',
    )
    ..writeln('');

  for (final p in book.positions()) {
    final site = book.siteById(p.siteId);
    out
      ..writeln('--- ${site?.name ?? p.siteId} ---')
      ..writeln(
        '  float ${formatMoney(p.sanctionedFloatMinor, c)}'
        '   in hand ${formatMoney(p.cashInHandMinor, c)}'
        '   to reimburse ${formatMoney(p.unreimbursedSpendMinor, c)}',
      )
      ..writeln(
        '  UNVOUCHED ${formatMoney(p.unreimbursedUnvouchedMinor, c)}'
        ' across ${p.unvouchedCount} line(s)',
      );
    if (p.hasProblems) {
      for (final problem in p.problems) {
        out.writeln('  ! ${problem.message}');
      }
    }
    out.writeln('');
  }

  out.writeln(kLayoutDisclosure);
  return out.toString();
}

/// A name for an export file. Deliberately carries **no** site name, no payee
/// and no amount - a file name shows up in share sheets, recent-file lists and
/// chat previews. See [kPrivacyDisclosure].
String exportFileName(String what, DateTime at) {
  final stamp = stampOf(at).replaceAll(RegExp('[:-]'), '').replaceAll('Z', '');
  return 'pettyfloat-$what-$stamp.csv';
}
