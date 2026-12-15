import 'package:flutter/widgets.dart';

import '../data/cash_store.dart';

/// Hands the book down the widget tree and rebuilds the screens above it when
/// it changes.
///
/// One small [InheritedNotifier] instead of a state-management package: the app
/// has exactly one piece of shared state, and a dependency that has to be
/// justified in the README should buy more than this.
class CashScope extends InheritedNotifier<CashStore> {
  const CashScope({
    required CashStore super.notifier,
    required super.child,
    super.key,
  });

  static CashStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<CashScope>()
        ?.notifier;
    assert(store != null, 'No CashScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static CashStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<CashScope>();
    assert(scope?.notifier != null, 'No CashScope above this widget');
    return scope!.notifier!;
  }
}
