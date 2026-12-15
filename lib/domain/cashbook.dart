/// The petty-cash book and the imprest arithmetic over it.
///
/// ## The imprest system, which is the whole model here
///
/// The office sanctions a **fixed float** for a site - say INR 10,000. That
/// cash sits in a box with the custodian. Every payment out of the box is an
/// expense against a voucher. When the custodian asks for money, the office
/// pays back **exactly what was spent since the last time**, which puts the box
/// back at the float. The float itself never moves unless the office changes
/// the sanctioned level.
///
/// So at any moment:
///
/// ```
/// cash in hand = sanctioned float - spend not yet reimbursed
/// ```
///
/// That identity is not a stored number and not a check this code performs
/// after the fact: it falls out of replaying the entries, and
/// `test/cashbook_test.dart` asserts it holds after every replay.
///
/// ## Cash in hand is derived, always
///
/// There is no `cashInHand` field anywhere in this app. Every balance on every
/// screen comes from [CashBook.positionFor], which walks the entries from the
/// first one each time. The book is append-only, so replaying it twice gives
/// the same answer twice - which is also a test.
///
/// ## Physical cash cannot go negative
///
/// You cannot pay out of an empty box. If the replay drives cash in hand below
/// zero, that is not a negative balance - it is a **missing entry**, either a
/// replenishment that was never recorded or an expense recorded twice. The
/// replay reports it as a [ReconcileKind.cashShortfall] naming the amount, and
/// [CashBook.wouldOverdraw] stops a new expense from being appended at all.
/// Nothing is clamped to zero and nothing is quietly absorbed.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'day.dart';
import 'entry.dart';
import 'hash_chain.dart';
import 'money.dart';

/// What kind of thing the replay found wrong.
enum ReconcileKind {
  /// An expense was paid out of a box that did not hold that much.
  cashShortfall,

  /// A replenishment did not restore the float: it was not equal to the spend
  /// outstanding at that moment.
  replenishmentMismatch,

  /// Money was paid out before any float was sanctioned for the site.
  expenseBeforeFloat,

  /// An entry supersedes something this book does not hold.
  danglingSupersede,

  /// An expense carries a category code this build does not know.
  unknownCategory,

  /// Lines in the stored file could not be read back at all.
  unreadableEntries,

  /// The hash chain does not match the stored entries.
  chainBroken,
}

/// One thing the replay found wrong, in words a site office can act on.
class ReconcileProblem {
  const ReconcileProblem({
    required this.kind,
    required this.message,
    this.entryId = '',
    this.amountMinor = 0,
  });

  final ReconcileKind kind;

  /// Plain ASCII, ready to show. Always names the discrepancy.
  final String message;

  /// The entry it is about, when there is one.
  final String entryId;

  /// The size of the discrepancy in minor units, when there is one.
  final int amountMinor;

  /// Everything in this enum means the book does not add up and someone has to
  /// look. There is no "informational" problem: unvouched spend and a low
  /// float are reported as figures, not as problems.
  @override
  String toString() => message;
}

/// Where one site's cash box stands, derived by replaying the entries.
class CashPosition {
  const CashPosition({
    required this.siteId,
    required this.sanctionedFloatMinor,
    required this.cashInHandMinor,
    required this.unreimbursedSpendMinor,
    required this.unreimbursedVouchedMinor,
    required this.unreimbursedUnvouchedMinor,
    required this.lifetimeSpendMinor,
    required this.lifetimeVouchedMinor,
    required this.lifetimeUnvouchedMinor,
    required this.expenseCount,
    required this.unvouchedCount,
    required this.noInvoiceCount,
    required this.invoiceOnlyCount,
    required this.invoiceAndGstinCount,
    required this.supersededCount,
    required this.floatOpened,
    required this.lastReplenishmentAt,
    required this.problems,
  });

  /// An untouched site: no float, no cash, nothing wrong.
  static const CashPosition empty = CashPosition(
    siteId: '',
    sanctionedFloatMinor: 0,
    cashInHandMinor: 0,
    unreimbursedSpendMinor: 0,
    unreimbursedVouchedMinor: 0,
    unreimbursedUnvouchedMinor: 0,
    lifetimeSpendMinor: 0,
    lifetimeVouchedMinor: 0,
    lifetimeUnvouchedMinor: 0,
    expenseCount: 0,
    unvouchedCount: 0,
    noInvoiceCount: 0,
    invoiceOnlyCount: 0,
    invoiceAndGstinCount: 0,
    supersededCount: 0,
    floatOpened: false,
    lastReplenishmentAt: null,
    problems: <ReconcileProblem>[],
  );

  final String siteId;

  /// The float the office has sanctioned, from the latest live `floatSet`.
  final int sanctionedFloatMinor;

  /// What should be in the box right now, from replaying every live entry.
  ///
  /// Negative means the book does not add up - see
  /// [ReconcileKind.cashShortfall] in [problems]. It is reported as the
  /// arithmetic truth rather than clamped, and the screens show the problem
  /// instead of the figure.
  final int cashInHandMinor;

  /// Spend the office has not paid back yet. **This is the replenishment
  /// amount**: paying exactly this restores the box to the float.
  final int unreimbursedSpendMinor;

  /// The part of [unreimbursedSpendMinor] with a voucher photo attached.
  final int unreimbursedVouchedMinor;

  /// The part of [unreimbursedSpendMinor] with no voucher photo.
  ///
  /// Kept out of any single total on purpose. This is the number the owner
  /// actually needs: money that left the box with nothing to show for it.
  final int unreimbursedUnvouchedMinor;

  final int lifetimeSpendMinor;
  final int lifetimeVouchedMinor;
  final int lifetimeUnvouchedMinor;

  /// Live expenses only; superseded ones are counted in [supersededCount].
  final int expenseCount;
  final int unvouchedCount;

  /// Paperwork capture counts over live expenses. A count of what was
  /// captured, never a count of anything creditable.
  final int noInvoiceCount;
  final int invoiceOnlyCount;
  final int invoiceAndGstinCount;

  /// Entries that a later entry has replaced or cancelled. They stay in the
  /// book and out of every total.
  final int supersededCount;

  /// False until the office sanctions a float for this site.
  final bool floatOpened;

  /// When the box was last topped up, or `null` if it never has been.
  final DateTime? lastReplenishmentAt;

  /// Everything the replay found wrong, oldest entry first.
  final List<ReconcileProblem> problems;

  bool get hasProblems => problems.isNotEmpty;

  /// True when the box holds less than it should according to the entries.
  bool get hasCashShortfall =>
      problems.any((p) => p.kind == ReconcileKind.cashShortfall);

  /// True when the office owes nothing: the box is back at the float.
  bool get atFloat =>
      floatOpened && unreimbursedSpendMinor == 0 && !hasCashShortfall;

  /// Whether cash in hand has dropped to [percent] percent of the float or
  /// below, so the custodian should ask for a top-up before the box runs out.
  ///
  /// Not a problem, just a prompt. A float of zero is never "low".
  bool isLowFloat(int percent) =>
      floatOpened &&
      sanctionedFloatMinor > 0 &&
      cashInHandMinor <= percentOfMinor(sanctionedFloatMinor, percent);
}

/// The result of re-walking the hash chain.
class ChainVerification {
  const ChainVerification({
    required this.checkedCount,
    required this.brokenAtIndex,
    required this.brokenEntryId,
    required this.reason,
  });

  static const ChainVerification intactEmpty = ChainVerification(
    checkedCount: 0,
    brokenAtIndex: -1,
    brokenEntryId: '',
    reason: '',
  );

  final int checkedCount;

  /// Position in the book of the first entry that does not match, or `-1`.
  final int brokenAtIndex;

  /// Id of that entry, or `''`.
  final String brokenEntryId;

  /// Why it does not match, in words. Empty when the chain is intact.
  final String reason;

  bool get intact => brokenAtIndex < 0;
}

/// The whole book: the sites, every entry ever appended, and the currency.
///
/// Immutable. Appending returns a new [CashBook], which keeps the replay pure
/// and makes storing the book a single assignment.
class CashBook {
  const CashBook({
    this.sites = const <Site>[],
    this.entries = const <PettyEntry>[],
    this.currency = Currency.inr,
    this.lowFloatPercent = defaultLowFloatPercent,
    this.unreadableEntryCount = 0,
  });

  static const CashBook empty = CashBook();

  /// Warn the custodian when the box falls to this share of the float.
  ///
  /// A working default, not a rule from anywhere. The user can change it.
  static const int defaultLowFloatPercent = 25;

  final List<Site> sites;

  /// Every entry, in the order they were appended. The order is the chain.
  final List<PettyEntry> entries;

  final Currency currency;

  /// Threshold for [CashPosition.isLowFloat], as a percentage of the float.
  final int lowFloatPercent;

  /// How many stored lines could not be read back. Surfaced loudly by
  /// [bookProblems]; never silently zero.
  final int unreadableEntryCount;

  // ----------------------------------------------------------------- sites

  Site? siteById(String id) {
    for (final s in sites) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Finds a site by name, ignoring case and spacing, so the same site does
  /// not end up with two cash boxes.
  Site? siteByName(String name) {
    final needle = _norm(name);
    if (needle.isEmpty) return null;
    for (final s in sites) {
      if (_norm(s.name) == needle) return s;
    }
    return null;
  }

  static String _norm(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  PettyEntry? entryById(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Every entry for one site, newest first, for the screen.
  List<PettyEntry> entriesFor(String siteId) {
    final mine = entries.where((e) => e.siteId == siteId).toList()
      ..sort((a, b) {
        final byTime = b.recordedAt.compareTo(a.recordedAt);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    return mine;
  }

  // -------------------------------------------------------- superseding

  /// The ids of entries a later entry has replaced or cancelled.
  ///
  /// Superseding is a fact that happened, so it is not undone when the
  /// superseding entry is itself later superseded: if B corrected A and C then
  /// corrected B, A and B are both out and C stands.
  Set<String> get supersededIds {
    final out = <String>{};
    for (final e in entries) {
      if (e.supersedesId.isNotEmpty) out.add(e.supersedesId);
    }
    return out;
  }

  /// True when this entry has been replaced or cancelled by a later one.
  bool isSuperseded(String entryId) => supersededIds.contains(entryId);

  /// The entry that replaced [entryId], or `null`.
  PettyEntry? supersederOf(String entryId) {
    for (final e in entries) {
      if (e.supersedesId == entryId) return e;
    }
    return null;
  }

  // ------------------------------------------------------------ the replay

  /// **The core computation.** Replays every live entry for [siteId] from the
  /// first one and returns where the box stands.
  ///
  /// Nothing here reads a stored balance, because there is not one.
  CashPosition positionFor(String siteId) {
    final void_ = supersededIds;
    final known = entries.map((e) => e.id).toSet();
    final problems = <ReconcileProblem>[];

    var floatLevel = 0;
    var cash = 0;
    var unreimbursed = 0;
    var unreimbursedVouched = 0;
    var unreimbursedUnvouched = 0;
    var lifetimeSpend = 0;
    var lifetimeVouched = 0;
    var lifetimeUnvouched = 0;
    var expenseCount = 0;
    var unvouchedCount = 0;
    var noInvoice = 0;
    var invoiceOnly = 0;
    var invoiceAndGstin = 0;
    var superseded = 0;
    var floatOpened = false;
    DateTime? lastReplenishment;

    for (final e in entries) {
      if (e.siteId != siteId) continue;

      // A correction has to point at something the book actually holds, or the
      // replay would silently keep counting the line it meant to cancel.
      if (e.supersedesId.isNotEmpty && !known.contains(e.supersedesId)) {
        problems.add(
          ReconcileProblem(
            kind: ReconcileKind.danglingSupersede,
            entryId: e.id,
            message:
                'Entry ${e.id} says it replaces ${e.supersedesId}, which is '
                'not in this book. The line it meant to cancel is still '
                'being counted.',
          ),
        );
      }

      if (void_.contains(e.id)) {
        superseded++;
        continue;
      }

      switch (e.kind) {
        case EntryKind.floatSet:
          cash += e.cashDelta(floatLevel);
          floatLevel = e.amountMinor;
          floatOpened = true;

        case EntryKind.expense:
          if (!floatOpened) {
            problems.add(
              ReconcileProblem(
                kind: ReconcileKind.expenseBeforeFloat,
                entryId: e.id,
                amountMinor: e.amountMinor,
                message:
                    'Entry ${e.id} pays out '
                    '${formatMoney(e.amountMinor, currency)} before any float '
                    'was sanctioned for this site. Either the float was never '
                    'recorded or this expense belongs to another site.',
              ),
            );
          }
          if (e.category == null) {
            problems.add(
              ReconcileProblem(
                kind: ReconcileKind.unknownCategory,
                entryId: e.id,
                message:
                    'Entry ${e.id} has category code '
                    '"${e.categoryCode.isEmpty ? '(none)' : e.categoryCode}", '
                    'which this version does not know. It is counted in the '
                    'totals but cannot be put in a bucket.',
              ),
            );
          }
          final after = cash - e.amountMinor;
          if (after < 0) {
            problems.add(
              ReconcileProblem(
                kind: ReconcileKind.cashShortfall,
                entryId: e.id,
                amountMinor: -after,
                message:
                    'Entry ${e.id} pays out '
                    '${formatMoney(e.amountMinor, currency)} when the box held '
                    'only ${formatMoney(cash, currency)} - short by '
                    '${formatMoneyAbs(after, currency)}. Cash cannot go '
                    'negative, so a replenishment is missing or an expense is '
                    'recorded twice. Find it before you trust this balance.',
              ),
            );
          }
          cash = after;
          unreimbursed += e.amountMinor;
          lifetimeSpend += e.amountMinor;
          expenseCount++;
          if (e.isVouched) {
            unreimbursedVouched += e.amountMinor;
            lifetimeVouched += e.amountMinor;
          } else {
            unreimbursedUnvouched += e.amountMinor;
            lifetimeUnvouched += e.amountMinor;
            unvouchedCount++;
          }
          switch (e.taxCapture) {
            case TaxCapture.nothingCaptured:
              noInvoice++;
            case TaxCapture.invoiceOnly:
              invoiceOnly++;
            case TaxCapture.invoiceAndGstin:
              invoiceAndGstin++;
          }

        case EntryKind.replenishment:
          final expected = unreimbursed;
          if (e.amountMinor != expected) {
            final diff = e.amountMinor - expected;
            problems.add(
              ReconcileProblem(
                kind: ReconcileKind.replenishmentMismatch,
                entryId: e.id,
                amountMinor: diff,
                message:
                    'Replenishment ${e.id} brought in '
                    '${formatMoney(e.amountMinor, currency)} when the spend '
                    'outstanding was ${formatMoney(expected, currency)} - '
                    '${diff > 0 ? 'over' : 'under'} by '
                    '${formatMoneyAbs(diff, currency)}. The box is '
                    'therefore not back at the float. This is recorded as it '
                    'happened and left outstanding; it is not absorbed.',
              ),
            );
          }
          cash += e.amountMinor;
          // Subtracted rather than zeroed: a short payment leaves the rest
          // outstanding, an over-payment shows as the office being ahead.
          unreimbursed -= e.amountMinor;
          unreimbursedVouched = 0;
          unreimbursedUnvouched = 0;
          lastReplenishment = e.recordedAt;

        case EntryKind.reversal:
          // Moves nothing. Its effect is that the entry it names is void,
          // which the `supersededIds` pass above has already applied.
          break;
      }
    }

    return CashPosition(
      siteId: siteId,
      sanctionedFloatMinor: floatLevel,
      cashInHandMinor: cash,
      unreimbursedSpendMinor: unreimbursed,
      unreimbursedVouchedMinor: unreimbursedVouched,
      unreimbursedUnvouchedMinor: unreimbursedUnvouched,
      lifetimeSpendMinor: lifetimeSpend,
      lifetimeVouchedMinor: lifetimeVouched,
      lifetimeUnvouchedMinor: lifetimeUnvouched,
      expenseCount: expenseCount,
      unvouchedCount: unvouchedCount,
      noInvoiceCount: noInvoice,
      invoiceOnlyCount: invoiceOnly,
      invoiceAndGstinCount: invoiceAndGstin,
      supersededCount: superseded,
      floatOpened: floatOpened,
      lastReplenishmentAt: lastReplenishment,
      problems: List<ReconcileProblem>.unmodifiable(problems),
    );
  }

  /// Every site's position, worst first: sites with problems at the top, then
  /// the ones holding the least cash against their float.
  List<CashPosition> positions() {
    final out = sites.map((s) => positionFor(s.id)).toList();
    out.sort((a, b) {
      if (a.hasProblems != b.hasProblems) return a.hasProblems ? -1 : 1;
      final byUnvouched = b.unreimbursedUnvouchedMinor.compareTo(
        a.unreimbursedUnvouchedMinor,
      );
      if (byUnvouched != 0) return byUnvouched;
      return a.cashInHandMinor.compareTo(b.cashInHandMinor);
    });
    return out;
  }

  /// Problems with the book itself, as opposed to one site's arithmetic.
  ///
  /// A file that would not read back is reported here, loudly, because an
  /// entry this app could not parse is money it cannot account for.
  List<ReconcileProblem> bookProblems() {
    final out = <ReconcileProblem>[];
    if (unreadableEntryCount > 0) {
      out.add(
        ReconcileProblem(
          kind: ReconcileKind.unreadableEntries,
          message:
              '$unreadableEntryCount line(s) in the stored book could not be '
              'read and are missing from every total on every screen. Do not '
              'reconcile against these figures until that is explained.',
        ),
      );
    }
    final chain = verify();
    if (!chain.intact) {
      out.add(
        ReconcileProblem(
          kind: ReconcileKind.chainBroken,
          entryId: chain.brokenEntryId,
          message:
              'The hash chain breaks at entry ${chain.brokenAtIndex + 1} of '
              '${entries.length} (${chain.brokenEntryId}): ${chain.reason}',
        ),
      );
    }
    return out;
  }

  /// Every site's problems plus the book's own, for the owner dashboard.
  List<ReconcileProblem> allProblems() => <ReconcileProblem>[
    ...bookProblems(),
    for (final p in positions()) ...p.problems,
  ];

  /// The unvouched spend across every site, as its own figure.
  int get unvouchedAcrossSites {
    var total = 0;
    for (final s in sites) {
      total += positionFor(s.id).unreimbursedUnvouchedMinor;
    }
    return total;
  }

  /// Cash this office has sitting in boxes across every site.
  int get cashAcrossSites {
    var total = 0;
    for (final s in sites) {
      total += positionFor(s.id).cashInHandMinor;
    }
    return total;
  }

  /// What every site put together is waiting to be reimbursed.
  int get unreimbursedAcrossSites {
    var total = 0;
    for (final s in sites) {
      total += positionFor(s.id).unreimbursedSpendMinor;
    }
    return total;
  }

  // ------------------------------------------------------------ the chain

  /// Re-walks the chain and names the first entry that does not match.
  ///
  /// Covers the whole book in append order, across all sites: that is what the
  /// chain is over, so reordering entries between sites breaks it too.
  ChainVerification verify() {
    var prev = '';
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (!canonicalVersions.contains(e.canonicalVersion)) {
        return ChainVerification(
          checkedCount: i,
          brokenAtIndex: i,
          brokenEntryId: e.id,
          reason:
              'it was written under canonical form '
              '"${e.canonicalVersion}", which this version cannot rebuild.',
        );
      }
      if (e.prevHash != prev) {
        return ChainVerification(
          checkedCount: i,
          brokenAtIndex: i,
          brokenEntryId: e.id,
          reason:
              'it points back to a different entry than the one before it, so '
              'a line has been inserted, removed or reordered.',
        );
      }
      final recomputed = e.recomputeHash();
      if (recomputed != e.hash) {
        return ChainVerification(
          checkedCount: i,
          brokenAtIndex: i,
          brokenEntryId: e.id,
          reason: 'its stored contents no longer hash to its stored hash.',
        );
      }
      prev = e.hash;
    }
    return ChainVerification(
      checkedCount: entries.length,
      brokenAtIndex: -1,
      brokenEntryId: '',
      reason: '',
    );
  }

  /// The hash the next appended entry must chain onto.
  String get headHash => entries.isEmpty ? '' : entries.last.hash;

  // ----------------------------------------------------------- appending

  /// Whether paying [amountMinor] out of [siteId] would empty the box past
  /// zero, and by how much. Returns `0` when there is enough.
  ///
  /// The caller must refuse the expense rather than record a negative box.
  int wouldOverdraw(String siteId, int amountMinor) {
    final short = positionFor(siteId).cashInHandMinor - amountMinor;
    return short < 0 ? -short : 0;
  }

  /// Appends one entry, sealing it into the chain.
  ///
  /// This is the **only** way the book changes. Pass the entry with its hash
  /// fields left at the defaults; this method fills in `prevHash`, the
  /// canonical version and the hash.
  CashBook append({
    required String id,
    required String siteId,
    required EntryKind kind,
    required int amountMinor,
    required DateTime recordedAt,
    required Day onDate,
    ExpenseCategory? category,
    String payee = '',
    String note = '',
    VoucherRef? voucher,
    String invoiceNo = '',
    String supplierGstin = '',
    String supersedesId = '',
    String correctionReason = '',
  }) {
    final prev = headHash;
    final draft = PettyEntry(
      id: id,
      siteId: siteId,
      kind: kind,
      amountMinor: amountMinor,
      recordedAt: recordedAt,
      onDate: onDate,
      canonicalVersion: currentCanonicalVersion,
      prevHash: prev,
      hash: '',
      category: category,
      categoryCode: category?.code ?? '',
      payee: payee,
      note: note,
      voucher: voucher,
      invoiceNo: invoiceNo,
      supplierGstin: supplierGstin,
      supersedesId: supersedesId,
      correctionReason: correctionReason,
    );
    final sealed = PettyEntry(
      id: draft.id,
      siteId: draft.siteId,
      kind: draft.kind,
      amountMinor: draft.amountMinor,
      recordedAt: draft.recordedAt,
      onDate: draft.onDate,
      canonicalVersion: draft.canonicalVersion,
      prevHash: prev,
      hash: draft.recomputeHash(),
      category: draft.category,
      categoryCode: draft.categoryCode,
      payee: draft.payee,
      note: draft.note,
      voucher: draft.voucher,
      invoiceNo: draft.invoiceNo,
      supplierGstin: draft.supplierGstin,
      supersedesId: draft.supersedesId,
      correctionReason: draft.correctionReason,
    );
    return copyWith(entries: <PettyEntry>[...entries, sealed]);
  }

  /// Adds a site, or replaces the record with the same id.
  ///
  /// Sites are reference data, not the register: a site may be renamed and its
  /// custodian may change. The entries are what is append-only, and each one
  /// carries its own site id.
  CashBook withSite(Site site) {
    final next = sites.where((s) => s.id != site.id).toList()..add(site);
    return copyWith(sites: next);
  }

  CashBook copyWith({
    List<Site>? sites,
    List<PettyEntry>? entries,
    Currency? currency,
    int? lowFloatPercent,
    int? unreadableEntryCount,
  }) => CashBook(
    sites: sites ?? this.sites,
    entries: entries ?? this.entries,
    currency: currency ?? this.currency,
    lowFloatPercent: lowFloatPercent ?? this.lowFloatPercent,
    unreadableEntryCount: unreadableEntryCount ?? this.unreadableEntryCount,
  );

  // -------------------------------------------------------------- storage

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'currency': currency.code,
    'lowFloatPercent': lowFloatPercent,
    'sites': sites.map((s) => s.toJson()).toList(),
    'entries': entries.map((e) => e.toJson()).toList(),
  };

  /// Reads the book back from storage.
  ///
  /// Lines that cannot be read are **counted**, not dropped in silence - see
  /// [unreadableEntryCount] and [bookProblems]. Entries pointing at a site
  /// that is not in the file keep their own site id and are reported by
  /// [orphanEntrySiteIds] rather than being thrown away, because an expense is
  /// still an expense when the site record goes missing.
  static CashBook fromJson(Object? raw) {
    if (raw is! Map) return CashBook.empty;
    final sites = <Site>[];
    final rawSites = raw['sites'];
    if (rawSites is List) {
      for (final item in rawSites) {
        final s = Site.fromJson(item);
        if (s != null && sites.every((x) => x.id != s.id)) sites.add(s);
      }
    }
    final entries = <PettyEntry>[];
    var unreadable = 0;
    final rawEntries = raw['entries'];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        final e = PettyEntry.fromJson(item);
        if (e == null) {
          unreadable++;
        } else {
          entries.add(e);
        }
      }
    }
    final percent = raw['lowFloatPercent'];
    return CashBook(
      sites: sites,
      entries: entries,
      currency: Currency.fromCode(raw['currency'] as String?),
      lowFloatPercent: percent is int && percent > 0 && percent <= 100
          ? percent
          : defaultLowFloatPercent,
      unreadableEntryCount: unreadable,
    );
  }

  /// Site ids that entries refer to but [sites] does not hold.
  List<String> get orphanEntrySiteIds {
    final known = sites.map((s) => s.id).toSet();
    final out = <String>{};
    for (final e in entries) {
      if (!known.contains(e.siteId)) out.add(e.siteId);
    }
    return out.toList()..sort();
  }
}
