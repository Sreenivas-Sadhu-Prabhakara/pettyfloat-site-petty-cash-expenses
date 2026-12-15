import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/cashbook.dart';
import '../domain/disclosures.dart';
import '../domain/export.dart';
import '../domain/hash_chain.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// Settings, the chain check, what is stored, and the exports.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CashScope.of(context);
    final book = store.book;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings and checks')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: <Widget>[
          _VerifyCard(book: book),
          SectionCard(
            title: 'Currency',
            children: <Widget>[
              const Text(
                'One book, one currency. Amounts are held as whole '
                'paise or centavos and only ever added and subtracted, so a '
                'long run of entries cannot drift.',
              ),
              const SizedBox(height: 12),
              SegmentedButton<Currency>(
                segments: <ButtonSegment<Currency>>[
                  for (final c in Currency.values)
                    ButtonSegment<Currency>(
                      value: c,
                      label: Text('${c.code} (${c.minorUnitName})'),
                    ),
                ],
                selected: <Currency>{book.currency},
                onSelectionChanged: (set) =>
                    CashScope.read(context).setCurrency(set.first),
              ),
              const SizedBox(height: 8),
              Text(
                'Figures are shown with the currency code rather than a '
                'currency sign. The app bundles one font and every string it '
                'draws is plain ASCII, so it never has to ask anywhere for a '
                'glyph.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          _LowFloatCard(book: book),
          SectionCard(
            title: 'Export',
            children: <Widget>[
              Text(
                'Text handed to you, to paste wherever you keep records. '
                'Suggested file name for the entry CSV: '
                '${exportFileName('entries', DateTime.now())} - note that it '
                'carries no site name, no payee and no amount, because file '
                'names turn up in share sheets and chat previews.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () =>
                    _showText(context, 'Entry CSV', entriesCsv(book)),
                icon: const Icon(Icons.table_rows_outlined),
                label: const Text('Every entry as CSV'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () =>
                    _showText(context, 'Owner summary', ownerSummaryText(book)),
                icon: const Icon(Icons.summarize_outlined),
                label: const Text('Owner summary'),
              ),
              const DisclosureNote(kLayoutDisclosure, heading: 'On the layout'),
              const DisclosureNote(kNoSyncDisclosure),
            ],
          ),
          SectionCard(
            title: 'What is stored, and who can read it',
            children: <Widget>[
              Text(
                'Book: ${store.storageLocation}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Voucher photos: a vouchers folder beside it, each file named '
                'by the sha256 of its own contents.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const DisclosureNote(kPrivacyDisclosure),
            ],
          ),
          const SectionCard(
            title: 'About',
            children: <Widget>[
              Text(
                'PettyFloat keeps the petty-cash box for a construction site '
                'on an imprest float: a fixed amount of cash with the '
                'custodian, expenses drawn against it, and a replenishment '
                'that pays back exactly what was spent so the box goes back to '
                'the float.',
              ),
              SizedBox(height: 8),
              Text(
                'Part of Open MSME. Labour attendance and wages for the same '
                'site are a separate tool, mustersite-labour-attendance-wages, '
                'and sub-contractor work orders and running balances another, '
                'subledger-sub-contractor-work-order. This tool holds neither; '
                'a labour top-up paid out of the box is petty cash here and a '
                'wage line there, and the two are not reconciled for you.',
              ),
              SizedBox(height: 8),
              Text('MIT licensed. No account, no server, no analytics.'),
              DisclosureNote(kStatutoryNote, heading: 'What it is not'),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showText(BuildContext context, String title, String body) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: SelectableText(
              body,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: body));
                if (!context.mounted) return;
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Copied. Nothing has been sent anywhere - it is on your '
                      'clipboard and nowhere else.',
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

class _VerifyCard extends StatelessWidget {
  const _VerifyCard({required this.book});

  final CashBook book;

  @override
  Widget build(BuildContext context) {
    final chain = book.verify();
    final problems = book.bookProblems();
    return Column(
      children: <Widget>[
        ProblemBanner(problems: problems),
        SectionCard(
          title: 'Hash chain',
          children: <Widget>[
            Text(
              'Checked all ${book.entries.length} entry/entries in this book '
              'against the chain, under canonical form '
              '"$currentCanonicalVersion".',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            if (book.entries.isEmpty)
              const Text(
                'There is nothing in the book to check. That is not a pass.',
              )
            else if (chain.intact)
              FlagChip(
                text:
                    'All ${chain.checkedCount} entries chain correctly. '
                    'Nothing in this file has been altered since it was '
                    'written on this device.',
                ink: AppTheme.inInk,
              )
            else
              FlagChip(
                text:
                    'BROKEN at entry ${chain.brokenAtIndex + 1} of '
                    '${book.entries.length} (${chain.brokenEntryId}): '
                    '${chain.reason}',
                ink: Theme.of(context).colorScheme.error,
              ),
            const DisclosureNote(
              kChainDisclosure,
              heading: 'What the chain does and does not show',
            ),
          ],
        ),
      ],
    );
  }
}

class _LowFloatCard extends StatelessWidget {
  const _LowFloatCard({required this.book});

  final CashBook book;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'When to warn that a box is running low',
      children: <Widget>[
        Text(
          'Warn when cash in hand falls to ${book.lowFloatPercent} per cent of '
          'the sanctioned float or below.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        Slider(
          value: book.lowFloatPercent.toDouble(),
          min: 5,
          max: 75,
          divisions: 14,
          label: '${book.lowFloatPercent} per cent',
          onChanged: (v) =>
              CashScope.read(context).setLowFloatPercent(v.round()),
        ),
        Text(
          'This is this tool\'s own working default, not a rule from anywhere. '
          'It changes nothing in the book and nothing in any total; it only '
          'decides when a prompt appears. The threshold is worked out in whole '
          'paise or centavos, rounded half away from zero.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
