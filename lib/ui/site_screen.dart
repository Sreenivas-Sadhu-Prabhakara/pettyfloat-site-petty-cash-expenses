import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/cashbook.dart';
import '../domain/day.dart';
import '../domain/disclosures.dart';
import '../domain/entry.dart';
import '../domain/export.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'entry_sheets.dart';
import 'theme.dart';
import 'widgets.dart';

/// One site's cash box: where it stands, what went through it, and the four
/// things you can append to it.
class SiteScreen extends StatelessWidget {
  const SiteScreen({required this.siteId, super.key});

  final String siteId;

  @override
  Widget build(BuildContext context) {
    final store = CashScope.of(context);
    final book = store.book;
    final site = book.siteById(siteId);
    if (site == null) {
      // The site record is gone but its entries may not be. Say so rather than
      // showing an empty, reassuring screen.
      return Scaffold(
        appBar: AppBar(title: const Text('Site not found')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'This book no longer holds a site record with that id. Any entries '
            'against it are still in the book and still counted; the name is '
            'what is missing.',
          ),
        ),
      );
    }

    final position = book.positionFor(siteId);
    final entries = book.entriesFor(siteId);
    final void_ = book.supersededIds;
    final c = book.currency;

    return Scaffold(
      appBar: AppBar(
        title: Text(site.name),
        actions: <Widget>[
          IconButton(
            tooltip: 'Replenishment slip',
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => _showSlip(context, book, siteId),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          ProblemBanner(problems: position.problems),
          if (position.hasCashShortfall)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: DisclosureNote(
                kNegativeCashDisclosure,
                heading: 'Cash below zero means an entry is missing',
              ),
            ),
          _PositionCard(position: position, book: book),
          _ActionsCard(siteId: siteId, position: position),
          SectionCard(
            title: entries.isEmpty
                ? 'Nothing has gone through this box yet'
                : '${entries.length} entries, newest first',
            children: <Widget>[
              if (entries.isEmpty)
                const Text(
                  'An empty list means nothing has been recorded, not that '
                  'nothing has been spent. If cash has left this box, it '
                  'belongs in here.',
                )
              else
                for (final e in entries)
                  _EntryTile(
                    entry: e,
                    currency: c,
                    superseded: void_.contains(e.id),
                    supersededBy: book.supersederOf(e.id),
                    replaces: e.supersedesId.isEmpty
                        ? null
                        : book.entryById(e.supersedesId),
                    voucherPath: store.voucherPath(e.voucher),
                  ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: DisclosureNote(
              kAppendOnlyDisclosure,
              heading: 'Nothing here can be edited or deleted',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSlip(
    BuildContext context,
    CashBook book,
    String siteId,
  ) async {
    final slip = replenishmentSlip(book, siteId);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replenishment slip'),
        content: SingleChildScrollView(
          child: SelectableText(
            slip,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: slip));
              if (!context.mounted) return;
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Copied. Nothing has been sent - paste it into whatever '
                    'you use and send it yourself.',
                  ),
                ),
              );
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _PositionCard extends StatelessWidget {
  const _PositionCard({required this.position, required this.book});

  final CashPosition position;
  final CashBook book;

  @override
  Widget build(BuildContext context) {
    final c = book.currency;
    if (!position.floatOpened) {
      return const SectionCard(
        title: 'No float sanctioned yet',
        children: <Widget>[
          Text(
            'Record the float the office has sanctioned for this site before '
            'anything is paid out of it. In an imprest system the float is a '
            'fixed amount of cash handed to the custodian; expenses are drawn '
            'against it and the office pays back exactly what was spent, which '
            'puts the box back at the float.',
          ),
        ],
      );
    }
    return SectionCard(
      title: 'Where the box stands',
      children: <Widget>[
        MoneyRow(
          label: 'Cash in hand',
          minor: position.cashInHandMinor,
          currency: c,
          strong: true,
          note: 'replayed from every entry each time this screen is drawn',
        ),
        MoneyRow(
          label: 'Sanctioned float',
          minor: position.sanctionedFloatMinor,
          currency: c,
        ),
        MoneyRow(
          label: 'Spend to be reimbursed',
          minor: position.unreimbursedSpendMinor,
          currency: c,
          note: 'pay exactly this and the box is back at the float',
        ),
        MoneyRow(
          label: 'Of that, vouched',
          minor: position.unreimbursedVouchedMinor,
          currency: c,
        ),
        MoneyRow(
          label: 'Of that, UNVOUCHED',
          minor: position.unreimbursedUnvouchedMinor,
          currency: c,
          ink: position.unreimbursedUnvouchedMinor > 0
              ? AppTheme.warnInk
              : null,
        ),
        if (position.atFloat)
          FlagChip(
            text: 'Back at the float. The office owes nothing.',
            ink: AppTheme.inInk,
          ),
        if (position.isLowFloat(book.lowFloatPercent) && !position.atFloat)
          FlagChip(
            text:
                'At or below ${book.lowFloatPercent} per cent of the float. '
                'Ask for a top-up before the box runs out.',
          ),
        const SizedBox(height: 8),
        Text(
          'Paperwork captured on ${position.expenseCount} live expense(s): '
          '${position.noInvoiceCount} with no invoice number, '
          '${position.invoiceOnlyCount} with an invoice number only, '
          '${position.invoiceAndGstinCount} with an invoice number and a '
          'supplier GSTIN. This is a count of what was typed in. It is not a '
          'count of anything creditable.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (position.supersededCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${position.supersededCount} line(s) have been replaced or '
              'cancelled by a later entry. They stay in the book and are out '
              'of every total above.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const DisclosureNote(kTaxCaptureDisclosure, heading: 'On tax'),
      ],
    );
  }
}

class _ActionsCard extends StatelessWidget {
  const _ActionsCard({required this.siteId, required this.position});

  final String siteId;
  final CashPosition position;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Append to the book',
      children: <Widget>[
        FilledButton.icon(
          onPressed: () => showExpenseSheet(context, siteId: siteId),
          icon: const Icon(Icons.payments_outlined),
          label: const Text('Record an expense'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => showReplenishSheet(context, siteId: siteId),
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: const Text('Record a replenishment'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => showFloatSheet(context, siteId: siteId),
          icon: const Icon(Icons.tune_outlined),
          label: Text(
            position.floatOpened
                ? 'Change the sanctioned float'
                : 'Record the sanctioned float',
          ),
        ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.currency,
    required this.superseded,
    required this.supersededBy,
    required this.replaces,
    required this.voucherPath,
  });

  final PettyEntry entry;
  final Currency currency;
  final bool superseded;
  final PettyEntry? supersededBy;
  final PettyEntry? replaces;
  final String? voucherPath;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final strike = superseded ? TextDecoration.lineThrough : null;
    final signed = switch (entry.kind) {
      EntryKind.expense => -entry.amountMinor,
      EntryKind.replenishment => entry.amountMinor,
      EntryKind.floatSet => entry.amountMinor,
      EntryKind.reversal => 0,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: superseded
            ? scheme.surfaceContainerHighest
            : scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(Radius.circular(10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Text(
                  '${entry.kind.label}'
                  '${entry.category != null ? ' - ${entry.category!.label}' : ''}',
                  style: text.titleSmall?.copyWith(decoration: strike),
                ),
              ),
              if (entry.kind != EntryKind.reversal)
                Text(
                  entry.kind == EntryKind.floatSet
                      ? 'float ${formatMoney(entry.amountMinor, currency)}'
                      : formatMoney(signed, currency),
                  style: text.bodyLarge?.copyWith(
                    decoration: strike,
                    fontWeight: FontWeight.w700,
                    color: entry.kind == EntryKind.expense
                        ? AppTheme.outInk
                        : AppTheme.inInk,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Spent or received on ${entry.onDate.display} (as stated)   -   '
            'written into the book ${displayStamp(entry.recordedAt)}',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (entry.payee.isNotEmpty)
            Text('Paid to / from: ${entry.payee}', style: text.bodySmall),
          if (entry.note.isNotEmpty) Text(entry.note, style: text.bodySmall),
          if (entry.kind == EntryKind.expense)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  _Tag(
                    text: entry.isVouched ? 'voucher photo' : 'NO VOUCHER',
                    ink: entry.isVouched ? AppTheme.inInk : AppTheme.warnInk,
                  ),
                  _Tag(text: entry.taxCapture.label, ink: scheme.outline),
                  if (entry.invoiceNo.isNotEmpty)
                    _Tag(
                      text: 'invoice ${entry.invoiceNo}',
                      ink: scheme.outline,
                    ),
                  if (entry.supplierGstin.isNotEmpty)
                    _Tag(
                      text:
                          'GSTIN ${entry.supplierGstin}'
                          '${looksLikeGstin(entry.supplierGstin) ? '' : ' (not in GSTIN shape)'}',
                      ink: looksLikeGstin(entry.supplierGstin)
                          ? scheme.outline
                          : AppTheme.warnInk,
                    ),
                ],
              ),
            ),
          if (voucherPath != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: GestureDetector(
                onTap: () => _showVoucher(context, voucherPath!),
                child: ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                  child: Image.file(
                    File(voucherPath!),
                    height: 110,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => Text(
                      'The voucher photo for this entry is not on this device '
                      'any more. The entry still stands and still counts.',
                      style: text.bodySmall?.copyWith(color: scheme.error),
                    ),
                  ),
                ),
              ),
            ),
          if (replaces != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Replaces ${replaces!.id}: ${entry.correctionReason}',
                style: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          if (superseded)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                supersededBy == null
                    ? 'SUPERSEDED'
                    : 'SUPERSEDED by ${supersededBy!.id}'
                          '${supersededBy!.correctionReason.isEmpty ? '' : ': ${supersededBy!.correctionReason}'}'
                          '. Out of every total.',
                style: text.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.error,
                ),
              ),
            ),
          if (!superseded)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => showCorrectionSheet(context, entry: entry),
                icon: const Icon(Icons.edit_note_outlined, size: 20),
                label: const Text('Correct'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showVoucher(BuildContext context, String path) =>
      showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(child: InteractiveViewer(child: Image.file(File(path)))),
              const Padding(
                padding: EdgeInsets.all(12),
                child: DisclosureNote(kVoucherEvidence),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.ink});

  final String text;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      border: Border.all(color: ink),
      borderRadius: const BorderRadius.all(Radius.circular(6)),
    ),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: ink, fontWeight: FontWeight.w600),
    ),
  );
}
