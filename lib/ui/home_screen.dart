import 'package:flutter/material.dart';

import '../domain/cashbook.dart';
import '../domain/disclosures.dart';
import '../domain/entry.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'settings_screen.dart';
import 'site_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The owner dashboard: every site's box on one screen, worst first.
///
/// Unvouched spend has its own line in the totals and its own chip on every
/// site. It is deliberately not folded into a spend total, because that total
/// is the number an owner glances at and the unvouched part is the number they
/// need.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CashScope.of(context);
    final book = store.book;
    final currency = book.currency;
    final bookProblems = book.bookProblems();

    return Scaffold(
      appBar: AppBar(
        title: const Text('PettyFloat'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Settings, verify and export',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addSite(context),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Add site'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: <Widget>[
          if (!store.isPersistent)
            ProblemBanner(
              problems: <ReconcileProblem>[
                ReconcileProblem(
                  kind: ReconcileKind.unreadableEntries,
                  message: store.storageProblem,
                ),
              ],
            ),
          if (store.saveError != null)
            ProblemBanner(
              problems: <ReconcileProblem>[
                ReconcileProblem(
                  kind: ReconcileKind.unreadableEntries,
                  message: store.saveError!,
                ),
              ],
            ),
          ProblemBanner(problems: bookProblems),
          _TotalsCard(book: book),
          if (book.sites.isEmpty)
            const _NoSitesYet()
          else
            for (final position in book.positions())
              _SiteCard(
                site: book.siteById(position.siteId)!,
                position: position,
                currency: currency,
                lowFloatPercent: book.lowFloatPercent,
              ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: DisclosureNote(
              kUnvouchedMeaning,
              heading: 'Why unvouched spend has its own line',
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: DisclosureNote(
              kStatutoryNote,
              heading: 'What this tool is not',
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: DisclosureNote(
              'Part of Open MSME. Wages and attendance for the same site are a '
              'separate tool (mustersite-labour-attendance-wages), and '
              'sub-contractor running balances another '
              '(subledger-sub-contractor-work-order). This one is only the '
              'petty-cash box and the imprest float; it does not hold wages, '
              'measured work or sub-contractor accounts.',
              heading: 'Where this sits',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addSite(BuildContext context) async {
    final store = CashScope.read(context);
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => const _AddSiteDialog(),
    );
    if (result == null) return;
    await store.addSite(result.$1, custodian: result.$2);
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.book});

  final CashBook book;

  @override
  Widget build(BuildContext context) {
    final c = book.currency;
    final unvouched = book.unvouchedAcrossSites;
    return SectionCard(
      title: 'Across ${book.sites.length} site(s)',
      children: <Widget>[
        MoneyRow(
          label: 'Cash in the boxes',
          minor: book.cashAcrossSites,
          currency: c,
          strong: true,
          note: 'worked out by replaying every entry, not a stored figure',
        ),
        MoneyRow(
          label: 'Owed back to custodians',
          minor: book.unreimbursedAcrossSites,
          currency: c,
          note: 'spend since the last top-up at each site',
        ),
        MoneyRow(
          label: 'Of that, UNVOUCHED',
          minor: unvouched,
          currency: c,
          ink: unvouched > 0 ? AppTheme.warnInk : null,
          note: 'money out of the box with no voucher photo behind it',
        ),
        if (unvouched > 0)
          FlagChip(
            text:
                '${formatMoney(unvouched, c)} has no voucher. Chase the paper.',
          ),
      ],
    );
  }
}

class _SiteCard extends StatelessWidget {
  const _SiteCard({
    required this.site,
    required this.position,
    required this.currency,
    required this.lowFloatPercent,
  });

  final Site site;
  final CashPosition position;
  final Currency currency;
  final int lowFloatPercent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      elevation: 0,
      color: position.hasProblems
          ? scheme.errorContainer
          : scheme.surfaceContainerLow,
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => SiteScreen(siteId: site.id)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(site.name, style: text.titleMedium)),
                  const Icon(Icons.chevron_right),
                ],
              ),
              if (site.custodian.isNotEmpty)
                Text(
                  'Custodian: ${site.custodian}',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 8),
              if (!position.floatOpened)
                FlagChip(
                  text: 'No float sanctioned yet. Nothing can be paid out.',
                  ink: scheme.primary,
                )
              else ...<Widget>[
                MoneyRow(
                  label: 'Cash in hand',
                  minor: position.cashInHandMinor,
                  currency: currency,
                  strong: true,
                ),
                MoneyRow(
                  label: 'Sanctioned float',
                  minor: position.sanctionedFloatMinor,
                  currency: currency,
                ),
                MoneyRow(
                  label: 'To be reimbursed',
                  minor: position.unreimbursedSpendMinor,
                  currency: currency,
                ),
                MoneyRow(
                  label: 'UNVOUCHED of that',
                  minor: position.unreimbursedUnvouchedMinor,
                  currency: currency,
                  ink: position.unreimbursedUnvouchedMinor > 0
                      ? AppTheme.warnInk
                      : null,
                ),
                if (position.unvouchedCount > 0)
                  FlagChip(
                    text:
                        '${position.unvouchedCount} expense(s) with no voucher '
                        'photo',
                  ),
                if (position.atFloat)
                  FlagChip(
                    text: 'Box is back at its float. Nothing outstanding.',
                    ink: AppTheme.inInk,
                  ),
                if (position.isLowFloat(lowFloatPercent) && !position.atFloat)
                  FlagChip(
                    text:
                        'Cash in hand is at or below $lowFloatPercent per cent '
                        'of the float. Ask for a top-up.',
                  ),
              ],
              if (position.hasProblems)
                FlagChip(
                  text:
                      '${position.problems.length} problem(s) - open the site '
                      'to read them',
                  ink: scheme.error,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The empty state. It says there is nothing here, not that everything is
/// fine.
class _NoSitesYet extends StatelessWidget {
  const _NoSitesYet();

  @override
  Widget build(BuildContext context) {
    return const SectionCard(
      title: 'No sites in this book yet',
      children: <Widget>[
        Text(
          'This is an empty book, not a clean bill of health. Add a site, '
          'record the float the office has sanctioned for it, and start '
          'logging what leaves the box.',
        ),
        SizedBox(height: 12),
        DisclosureNote(kAppendOnlyDisclosure, heading: 'Before you start'),
      ],
    );
  }
}

class _AddSiteDialog extends StatefulWidget {
  const _AddSiteDialog();

  @override
  State<_AddSiteDialog> createState() => _AddSiteDialogState();
}

class _AddSiteDialogState extends State<_AddSiteDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _custodian = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _custodian.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a site'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Site name',
              helperText: 'As the office calls it',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _custodian,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Who holds the cash box (optional)',
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) return;
            Navigator.of(
              context,
            ).pop((_name.text.trim(), _custodian.text.trim()));
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
