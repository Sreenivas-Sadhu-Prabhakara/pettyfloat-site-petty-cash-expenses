import 'package:flutter/material.dart';

import '../domain/cashbook.dart';
import '../domain/money.dart';
import 'theme.dart';

/// A card with a heading, used for every block on every screen.
class SectionCard extends StatelessWidget {
  const SectionCard({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: scheme.surfaceContainerLow,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// One label-and-amount line. The amount is never abbreviated and never loses
/// its sign.
class MoneyRow extends StatelessWidget {
  const MoneyRow({
    required this.label,
    required this.minor,
    required this.currency,
    this.ink,
    this.strong = false,
    this.note,
    super.key,
  });

  final String label;
  final int minor;
  final Currency currency;
  final Color? ink;
  final bool strong;

  /// A second line under the label, for the thing a figure needs said about
  /// it.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: strong
                      ? text.titleMedium
                      : text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      note!,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatMoney(minor, currency),
            style: (strong ? text.titleMedium : text.bodyLarge)?.copyWith(
              color: ink ?? AppTheme.cashInk(minor, scheme),
              fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything the replay found wrong, shown loudly and never collapsed into a
/// count.
///
/// A problem list that reads as "all clear" when it is empty is the bug class
/// this catalog keeps hitting, so an empty list renders nothing at all and the
/// screens say "no problems found" themselves, next to what was checked.
class ProblemBanner extends StatelessWidget {
  const ProblemBanner({required this.problems, super.key});

  final List<ReconcileProblem> problems;

  @override
  Widget build(BuildContext context) {
    if (problems.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border.all(color: scheme.error, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.report_problem_outlined,
                color: scheme.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  problems.length == 1
                      ? 'This book does not add up'
                      : 'This book does not add up (${problems.length} things)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final p in problems)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                p.message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A muted block of text for the things this tool must say and must not
/// soften.
class DisclosureNote extends StatelessWidget {
  const DisclosureNote(this.text, {this.heading, super.key});

  final String text;
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (heading != null) ...<Widget>[
            Text(
              heading!,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// A short, loud line for a figure that is not an error but must not be quiet:
/// unvouched spend, a low float.
class FlagChip extends StatelessWidget {
  const FlagChip({required this.text, this.ink, super.key});

  final String text;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final colour = ink ?? AppTheme.warnInk;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.14),
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        border: Border.all(color: colour),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: colour,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Shows a message that the user has to dismiss. Used for every refusal, so a
/// refused append is never mistaken for a saved one.
Future<void> showRefusal(BuildContext context, String title, String message) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
