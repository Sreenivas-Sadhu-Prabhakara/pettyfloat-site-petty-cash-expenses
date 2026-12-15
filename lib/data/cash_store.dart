/// Holds the one book the app is showing and writes every change to the
/// device.
///
/// All the arithmetic lives in `lib/domain/`; this class only decides *when* to
/// save, where new ids come from, and which appends to refuse.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../domain/cashbook.dart';
import '../domain/day.dart';
import '../domain/entry.dart';
import '../domain/hash_chain.dart';
import '../domain/money.dart';
import 'cash_file.dart';
import 'voucher_camera.dart';

/// What happened when something tried to append to the book.
sealed class AppendResult {
  const AppendResult();
}

/// The entry is in the book and the book is on the device.
class Appended extends AppendResult {
  const Appended(this.entry);

  final PettyEntry entry;
}

/// Nothing was appended, and why. Shown to the user as given.
class Refused extends AppendResult {
  const Refused(this.reason, {this.shortfallMinor = 0});

  final String reason;

  /// For an overdraw, how much the box was short. Zero otherwise.
  final int shortfallMinor;
}

/// The book, live.
class CashStore extends ChangeNotifier {
  CashStore(this._file, {VoucherPicker? picker})
    : _picker = picker ?? pickVoucherImage;

  final CashFile _file;
  final VoucherPicker _picker;

  CashBook _book = CashBook.empty;
  CashBook get book => _book;

  /// False when this device gave the app nowhere to keep the book.
  bool get isPersistent => _file.available;

  /// Why nothing can be kept, for the banner. Empty when all is well.
  String get storageProblem => _file.problem;

  /// Where the book sits, for the "what is stored" screen.
  String get storageLocation => _file.location;

  /// Set when the last write could not be stored, so the UI can say so instead
  /// of pretending the entry is safe.
  String? _saveError;
  String? get saveError => _saveError;

  int _sequence = 0;

  /// Reads the book off the device. Called once at start-up.
  ///
  /// A file that will not parse at all comes back as an empty book **with the
  /// problem on screen** - never as a clean slate that looks like a new site.
  Future<void> load() async {
    final raw = await _file.readBook();
    if (raw == null || raw.isEmpty) {
      _book = CashBook.empty;
      notifyListeners();
      return;
    }
    try {
      _book = CashBook.fromJson(jsonDecode(raw) as Object?);
    } on FormatException catch (e) {
      _book = CashBook.empty;
      _saveError =
          'The stored book could not be read ($e). Nothing has been lost from '
          'the file, but this screen is showing an empty book. Do not enter '
          'anything until it is sorted out.';
    }
    notifyListeners();
  }

  /// Ids only have to be unique inside one device's book, so the clock plus a
  /// counter is enough and keeps the app free of another dependency.
  String _newId(String prefix) {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  Future<void> _commit(CashBook next) async {
    _book = next;
    notifyListeners();
    final ok = await _file.writeBook(jsonEncode(next.toJson()));
    final error = ok
        ? null
        : 'This device would not store the last change. The entry is on screen '
              'but it is NOT saved.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------- sites

  /// Adds a site, or returns the existing one with the same name.
  Site findOrCreateSite(String name, {String custodian = ''}) {
    final existing = _book.siteByName(name);
    if (existing != null) return existing;
    return Site(
      id: _newId('s'),
      name: name.trim(),
      custodian: custodian.trim(),
    );
  }

  Future<Site?> addSite(String name, {String custodian = ''}) async {
    if (name.trim().isEmpty) return null;
    final existing = _book.siteByName(name);
    if (existing != null) return existing;
    final site = findOrCreateSite(name, custodian: custodian);
    await _commit(_book.withSite(site));
    return site;
  }

  Future<void> updateSite(String siteId, {String? name, String? custodian}) {
    final site = _book.siteById(siteId);
    if (site == null) return Future<void>.value();
    if (name != null && name.trim().isEmpty) return Future<void>.value();
    return _commit(
      _book.withSite(
        site.copyWith(name: name?.trim(), custodian: custodian?.trim()),
      ),
    );
  }

  // ----------------------------------------------------------- the float

  /// Records the float the office has sanctioned for a site.
  ///
  /// The first one opens the box; a later one changes the level and the
  /// difference moves in cash. A float **decrease** that would leave the box
  /// holding less than nothing is refused, for the same reason an overdrawn
  /// expense is: the cash does not exist.
  Future<AppendResult> setFloat({
    required String siteId,
    required int amountMinor,
    required Day onDate,
    String note = '',
    String supersedesId = '',
    String correctionReason = '',
  }) async {
    if (_book.siteById(siteId) == null) {
      return const Refused('That site is not in this book.');
    }
    if (amountMinor < 0 || amountMinor > maxAmountMinor) {
      return const Refused('That float is not a usable amount.');
    }
    final position = _book.positionFor(siteId);
    final delta = amountMinor - position.sanctionedFloatMinor;
    final after = position.cashInHandMinor + delta;
    if (after < 0) {
      return Refused(
        'Reducing the float to ${formatMoney(amountMinor, _book.currency)} '
        'means handing ${formatMoneyAbs(delta, _book.currency)} back to the '
        'office, and the box holds only '
        '${formatMoney(position.cashInHandMinor, _book.currency)}. Record the '
        'spend and get the box replenished first.',
        shortfallMinor: -after,
      );
    }
    return _appendChecked(
      siteId: siteId,
      kind: EntryKind.floatSet,
      amountMinor: amountMinor,
      onDate: onDate,
      note: note,
      supersedesId: supersedesId,
      correctionReason: correctionReason,
    );
  }

  // --------------------------------------------------------- the expense

  /// Pays money out of the box.
  ///
  /// **Refused** when the box does not hold that much. An overdrawn petty-cash
  /// box is not a state that exists: either a replenishment was never recorded
  /// or an expense is in twice, and the custodian has to find which before the
  /// book is worth anything. The refusal names the shortfall.
  Future<AppendResult> addExpense({
    required String siteId,
    required int amountMinor,
    required Day onDate,
    required ExpenseCategory category,
    String payee = '',
    String note = '',
    VoucherRef? voucher,
    String invoiceNo = '',
    String supplierGstin = '',
    String supersedesId = '',
    String correctionReason = '',
  }) async {
    if (_book.siteById(siteId) == null) {
      return const Refused('That site is not in this book.');
    }
    if (amountMinor <= 0 || amountMinor > maxAmountMinor) {
      return const Refused('That is not a usable amount.');
    }
    final position = _book.positionFor(siteId);
    if (!position.floatOpened) {
      return const Refused(
        'No float has been sanctioned for this site yet. Record the float the '
        'office has given you before paying anything out of it.',
      );
    }
    // A correction releases the amount of the line it replaces before the new
    // one is charged, so fixing 500 down to 400 is never refused for want of
    // cash the wrong line is still holding.
    final released = supersedesId.isEmpty
        ? 0
        : _releasedBySuperseding(siteId, supersedesId);
    final short = position.cashInHandMinor + released - amountMinor;
    if (short < 0) {
      return Refused(
        'The box holds ${formatMoney(position.cashInHandMinor, _book.currency)}'
        ' and this pays out ${formatMoney(amountMinor, _book.currency)} - '
        'short by ${formatMoneyAbs(short, _book.currency)}. Cash cannot go '
        'below zero, so either a replenishment has not been recorded or an '
        'expense is in the book twice. Find it, record it, then enter this.',
        shortfallMinor: -short,
      );
    }
    return _appendChecked(
      siteId: siteId,
      kind: EntryKind.expense,
      amountMinor: amountMinor,
      onDate: onDate,
      category: category,
      payee: payee,
      note: note,
      voucher: voucher,
      invoiceNo: invoiceNo,
      supplierGstin: supplierGstin,
      supersedesId: supersedesId,
      correctionReason: correctionReason,
    );
  }

  /// How much cash superseding [supersedesId] gives back to the box.
  int _releasedBySuperseding(String siteId, String supersedesId) {
    final target = _book.entryById(supersedesId);
    if (target == null || target.siteId != siteId) return 0;
    if (_book.isSuperseded(target.id)) return 0;
    return target.kind == EntryKind.expense ? target.amountMinor : 0;
  }

  // --------------------------------------------------- the replenishment

  /// Records money the office put back into the box.
  ///
  /// Accepted whatever the figure, because the cash really did arrive. If it
  /// is not the amount outstanding, the replay flags it for ever and the box
  /// is simply not back at the float - the difference stays outstanding and is
  /// never absorbed into the float.
  Future<AppendResult> addReplenishment({
    required String siteId,
    required int amountMinor,
    required Day onDate,
    String payee = '',
    String note = '',
    VoucherRef? voucher,
    String supersedesId = '',
    String correctionReason = '',
  }) async {
    if (_book.siteById(siteId) == null) {
      return const Refused('That site is not in this book.');
    }
    if (amountMinor <= 0 || amountMinor > maxAmountMinor) {
      return const Refused('That is not a usable amount.');
    }
    return _appendChecked(
      siteId: siteId,
      kind: EntryKind.replenishment,
      amountMinor: amountMinor,
      onDate: onDate,
      payee: payee,
      note: note,
      voucher: voucher,
      supersedesId: supersedesId,
      correctionReason: correctionReason,
    );
  }

  // ------------------------------------------------------- corrections

  /// Cancels an entry by appending a reversal that names it.
  ///
  /// Nothing is edited and nothing is deleted. The cancelled line stays in the
  /// book, struck through, pointing at this reversal.
  Future<AppendResult> reverseEntry({
    required String entryId,
    required String reason,
    required Day onDate,
  }) async {
    final target = _book.entryById(entryId);
    if (target == null) {
      return const Refused('That entry is not in this book.');
    }
    if (_book.isSuperseded(entryId)) {
      return const Refused(
        'That entry has already been replaced or cancelled. Act on the entry '
        'that replaced it instead.',
      );
    }
    if (reason.trim().isEmpty) {
      return const Refused(
        'A correction has to say why. The reason goes into the book beside it '
        'and stays there.',
      );
    }
    // Cancelling a replenishment takes that cash back out of the box. If the
    // box has since paid it away, the cancellation would drive cash negative,
    // which is exactly the state this tool refuses to record.
    if (target.kind == EntryKind.replenishment) {
      final after =
          _book.positionFor(target.siteId).cashInHandMinor - target.amountMinor;
      if (after < 0) {
        return Refused(
          'Cancelling that replenishment takes '
          '${formatMoney(target.amountMinor, _book.currency)} back out of a '
          'box that would then hold less than nothing. The money has been '
          'spent since. Record what actually happened instead.',
          shortfallMinor: -after,
        );
      }
    }
    return _appendChecked(
      siteId: target.siteId,
      kind: EntryKind.reversal,
      amountMinor: 0,
      onDate: onDate,
      supersedesId: entryId,
      correctionReason: reason.trim(),
    );
  }

  // ------------------------------------------------------------ vouchers

  /// Takes a photo of a paper voucher and stores it.
  ///
  /// The file is named by the sha256 of its own bytes, so nothing identifying
  /// is in the name, and the same hash goes into the entry's chain - swap the
  /// image later and the entry stops verifying.
  ///
  /// Returns null when the user backed out, and throws nothing: a camera that
  /// will not open is reported through [saveError] so the screen can offer to
  /// save the expense unvouched rather than losing it.
  Future<VoucherRef?> captureVoucher(VoucherSource source) async {
    List<int>? bytes;
    try {
      bytes = await _picker(source);
    } on Object catch (e) {
      _saveError =
          'The camera could not be opened ($e). You can still record the '
          'expense; it will be counted as unvouched.';
      notifyListeners();
      return null;
    }
    if (bytes == null || bytes.isEmpty) return null;
    final hash = sha256OfBytes(bytes);
    final name = '$hash.jpg';
    final saved = await _file.saveVoucher(name, bytes);
    if (saved == null) {
      _saveError =
          'The voucher photo could not be stored on this device. You can still '
          'record the expense; it will be counted as unvouched.';
      notifyListeners();
      return null;
    }
    return VoucherRef(fileName: saved, sha256Hex: hash);
  }

  /// Absolute path of a stored voucher, or null when there is none to show.
  String? voucherPath(VoucherRef? ref) =>
      ref == null ? null : _file.voucherPath(ref.fileName);

  // ------------------------------------------------------------ settings

  Future<void> setCurrency(Currency currency) =>
      _commit(_book.copyWith(currency: currency));

  Future<void> setLowFloatPercent(int percent) {
    if (percent < 1 || percent > 100) return Future<void>.value();
    return _commit(_book.copyWith(lowFloatPercent: percent));
  }

  /// Clears the save-error banner once the user has read it.
  void clearSaveError() {
    if (_saveError == null) return;
    _saveError = null;
    notifyListeners();
  }

  // ------------------------------------------------------------ internal

  Future<AppendResult> _appendChecked({
    required String siteId,
    required EntryKind kind,
    required int amountMinor,
    required Day onDate,
    ExpenseCategory? category,
    String payee = '',
    String note = '',
    VoucherRef? voucher,
    String invoiceNo = '',
    String supplierGstin = '',
    String supersedesId = '',
    String correctionReason = '',
  }) async {
    if (supersedesId.isNotEmpty) {
      final target = _book.entryById(supersedesId);
      if (target == null) {
        return const Refused(
          'The entry this correction replaces is not in this book.',
        );
      }
      if (target.siteId != siteId) {
        return const Refused(
          'A correction has to stay on the same site as the entry it replaces.',
        );
      }
      if (_book.isSuperseded(supersedesId)) {
        return const Refused(
          'That entry has already been replaced. Correct the entry that '
          'replaced it instead.',
        );
      }
      if (correctionReason.trim().isEmpty) {
        return const Refused('A correction has to say why.');
      }
    }
    final next = _book.append(
      id: _newId('e'),
      siteId: siteId,
      kind: kind,
      amountMinor: amountMinor,
      recordedAt: DateTime.now(),
      onDate: onDate,
      category: category,
      payee: payee.trim(),
      note: note.trim(),
      voucher: voucher,
      invoiceNo: invoiceNo.trim(),
      supplierGstin: supplierGstin.trim().toUpperCase(),
      supersedesId: supersedesId,
      correctionReason: correctionReason.trim(),
    );
    await _commit(next);
    return Appended(next.entries.last);
  }
}
