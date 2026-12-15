/// One line in the petty-cash book, and the things hanging off it.
///
/// The book is **append-only**. There is no edit path and no delete path in
/// this file or anywhere above it: the only way to change what the book says
/// is to append another entry that names the one it supersedes. The superseded
/// line stays visible for ever, marked, with a pointer to its replacement.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'day.dart';
import 'hash_chain.dart';

/// What a line does to the cash box and to the sanctioned float.
enum EntryKind {
  /// Sets the sanctioned imprest float to [PettyEntry.amountMinor].
  ///
  /// The first one opens the float: the office hands over that much cash. A
  /// later one changes the level, and the difference moves in cash - up means
  /// more cash is handed to the site, down means cash goes back to the office.
  floatSet('float'),

  /// Money paid out of the box against a voucher.
  expense('expense'),

  /// Money put back into the box by the office. In a true imprest system this
  /// equals the spend since the last replenishment, which restores the box to
  /// the sanctioned float. A different figure is flagged, never absorbed.
  replenishment('replenishment'),

  /// Cancels the entry it supersedes, with a stated reason. Amount is zero.
  ///
  /// For "this was never spent" or "this got posted twice". To change an
  /// amount or a category instead, append a corrected entry of the original
  /// kind that supersedes the wrong one.
  reversal('reversal');

  const EntryKind(this.code);

  /// Stable string used in storage, in the hash chain and in exports.
  final String code;

  static EntryKind? fromCode(String? code) {
    for (final k in EntryKind.values) {
      if (k.code == code) return k;
    }
    return null;
  }

  String get label => switch (this) {
    EntryKind.floatSet => 'Float set',
    EntryKind.expense => 'Expense',
    EntryKind.replenishment => 'Replenishment',
    EntryKind.reversal => 'Reversal',
  };
}

/// The spending categories a site actually uses.
///
/// A fixed list, because a free-text category turns a roll-up into noise, and
/// because these are not a statutory classification of any kind - they are the
/// buckets a supervisor already thinks in. All ASCII, like every other string
/// this app shows.
enum ExpenseCategory {
  tea('tea', 'Tea and refreshments'),
  transport('transport', 'Transport and auto fare'),
  tools('tools', 'Tools and consumables'),
  materials('materials', 'Small site materials'),
  labourTopUp('labour_top_up', 'Labour top-up'),
  repairs('repairs', 'Repairs and hire'),
  printing('printing', 'Printing and stationery'),
  other('other', 'Other');

  const ExpenseCategory(this.code, this.label);

  final String code;
  final String label;

  /// Reads a stored code. Returns `null` for an unknown one rather than
  /// quietly bucketing it as `other`: a category this build does not know is a
  /// file written by a different build, and the screens say so.
  static ExpenseCategory? fromCode(String? code) {
    for (final c in ExpenseCategory.values) {
      if (c.code == code) return c;
    }
    return null;
  }
}

/// A photo of a paper voucher, as stored on this device.
///
/// The file name is the sha256 of the bytes, so no payee name, site name,
/// vehicle number or amount ever appears in a file name. The hash is also what
/// lets the chain cover the photo: change the image and the entry's hash stops
/// matching.
class VoucherRef {
  const VoucherRef({required this.fileName, required this.sha256Hex});

  /// `<sha256>.jpg`, relative to the app's private `vouchers/` folder.
  final String fileName;

  /// sha256 of the image bytes, lower-case hex.
  final String sha256Hex;

  Map<String, Object?> toJson() => <String, Object?>{
    'fileName': fileName,
    'sha256': sha256Hex,
  };

  static VoucherRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['fileName'];
    final hash = raw['sha256'];
    if (name is! String || name.isEmpty) return null;
    if (hash is! String || hash.isEmpty) return null;
    return VoucherRef(fileName: name, sha256Hex: hash);
  }
}

/// What the custodian managed to capture about the supplier's paperwork.
///
/// This is a record of **capture**, not of eligibility. See
/// `disclosures.dart`: this tool does not decide whether anything is
/// creditable, and nothing in this enum should ever be read as saying so.
enum TaxCapture {
  /// No invoice number was entered. A hand-written slip or no paper at all.
  nothingCaptured('No invoice number captured'),

  /// An invoice or bill number, but no supplier GSTIN.
  invoiceOnly('Invoice number captured, no supplier GSTIN'),

  /// Both an invoice number and something in the supplier GSTIN field.
  invoiceAndGstin('Invoice number and supplier GSTIN captured');

  const TaxCapture(this.label);

  final String label;
}

/// One line in the book.
///
/// Every field is final. The hash is computed from the fields when the entry is
/// appended and travels with it.
class PettyEntry {
  PettyEntry({
    required this.id,
    required this.siteId,
    required this.kind,
    required this.amountMinor,
    required this.recordedAt,
    required this.onDate,
    required this.prevHash,
    required this.hash,
    this.canonicalVersion = currentCanonicalVersion,
    this.category,
    this.categoryCode = '',
    this.payee = '',
    this.note = '',
    this.voucher,
    this.invoiceNo = '',
    this.supplierGstin = '',
    this.supersedesId = '',
    this.correctionReason = '',
  }) {
    if (id.isEmpty) {
      throw ArgumentError.value(id, 'id', 'must not be empty');
    }
    if (siteId.isEmpty) {
      throw ArgumentError.value(siteId, 'siteId', 'must not be empty');
    }
    if (amountMinor < 0) {
      throw ArgumentError.value(
        amountMinor,
        'amountMinor',
        'must not be negative (direction is carried by kind)',
      );
    }
    if (kind == EntryKind.reversal) {
      if (amountMinor != 0) {
        throw ArgumentError.value(
          amountMinor,
          'amountMinor',
          'a reversal carries no amount',
        );
      }
      if (supersedesId.isEmpty) {
        throw ArgumentError.value(
          supersedesId,
          'supersedesId',
          'a reversal must name the entry it cancels',
        );
      }
    } else if (amountMinor == 0 && kind != EntryKind.floatSet) {
      // A zero float is legitimate: it closes the imprest. A zero expense or a
      // zero replenishment is a mistake, not a record.
      throw ArgumentError.value(
        amountMinor,
        'amountMinor',
        'must be greater than zero for a ${kind.code}',
      );
    }
    if (supersedesId.isNotEmpty && supersedesId == id) {
      throw ArgumentError.value(
        supersedesId,
        'supersedesId',
        'an entry cannot supersede itself',
      );
    }
  }

  final String id;
  final String siteId;
  final EntryKind kind;

  /// Always zero or positive, in minor units. Direction lives in [kind].
  final int amountMinor;

  /// Taken from the device clock when the entry was appended. Not typeable.
  final DateTime recordedAt;

  /// The date the custodian asserts the money moved. Typeable, always labelled
  /// as asserted, never used in place of [recordedAt].
  final Day onDate;

  /// Which canonical form [hash] was computed under.
  final String canonicalVersion;

  /// Hash of the entry before this one in the book, `''` for the first.
  final String prevHash;

  /// sha256 over [canonicalVersion], [prevHash] and [canonicalFields].
  final String hash;

  /// Only meaningful for an expense. `null` when the stored code is one this
  /// build does not know - see [categoryCode].
  final ExpenseCategory? category;

  /// The category code exactly as stored, kept even when [category] is `null`
  /// so the chain still verifies and the screen can name what it found.
  final String categoryCode;

  /// Who the money went to or came from, as the custodian wrote it.
  final String payee;

  /// Free text. What it was for, which block, whose top-up.
  final String note;

  /// The photo of the paper voucher, when one was taken.
  final VoucherRef? voucher;

  /// Supplier's invoice or bill number, as captured. Never parsed.
  final String invoiceNo;

  /// Supplier GSTIN, as captured. Checked for shape only, never against any
  /// registry, and never read as eligibility for anything.
  final String supplierGstin;

  /// The id of the entry this one replaces or cancels. `''` when it is an
  /// ordinary entry.
  final String supersedesId;

  /// Why. Required by the UI whenever [supersedesId] is set.
  final String correctionReason;

  /// True when a photo of the paper voucher is attached.
  ///
  /// A photo is not a verified expense and the absence of one is not the
  /// absence of an expense. Both halves of that are in `disclosures.dart` and
  /// on the screens; this getter only says whether an image is attached.
  bool get isVouched => voucher != null;

  /// What the custodian captured about the supplier's paperwork.
  TaxCapture get taxCapture {
    if (invoiceNo.trim().isEmpty) return TaxCapture.nothingCaptured;
    if (supplierGstin.trim().isEmpty) return TaxCapture.invoiceOnly;
    return TaxCapture.invoiceAndGstin;
  }

  /// What this entry does to cash in hand, given the float level before it.
  ///
  /// A `floatSet` moves cash by the difference between the new level and the
  /// old one. A reversal moves nothing; the replay cancels the entry it names
  /// instead.
  int cashDelta(int previousFloatMinor) => switch (kind) {
    EntryKind.floatSet => amountMinor - previousFloatMinor,
    EntryKind.expense => -amountMinor,
    EntryKind.replenishment => amountMinor,
    EntryKind.reversal => 0,
  };

  /// The fields that go into the hash, in order, for
  /// [currentCanonicalVersion].
  ///
  /// **Do not reorder, remove or insert.** Adding a field means a new version
  /// tag in `hash_chain.dart` and a branch here keyed on
  /// [canonicalVersion], so entries already written keep hashing the way they
  /// were written.
  List<String> get canonicalFields => <String>[
    id,
    siteId,
    kind.code,
    amountMinor.toString(),
    stampOf(recordedAt),
    onDate.iso,
    categoryCode,
    payee,
    note,
    voucher?.sha256Hex ?? '',
    invoiceNo,
    supplierGstin,
    supersedesId,
    correctionReason,
  ];

  /// Recomputes the hash from the stored fields.
  String recomputeHash() => chainHash(
    version: canonicalVersion,
    prevHash: prevHash,
    fields: canonicalFields,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'siteId': siteId,
    'kind': kind.code,
    'amountMinor': amountMinor,
    'recordedAt': stampOf(recordedAt),
    'onDate': onDate.iso,
    'canonicalVersion': canonicalVersion,
    'prevHash': prevHash,
    'hash': hash,
    if (categoryCode.isNotEmpty) 'category': categoryCode,
    if (payee.isNotEmpty) 'payee': payee,
    if (note.isNotEmpty) 'note': note,
    if (voucher != null) 'voucher': voucher!.toJson(),
    if (invoiceNo.isNotEmpty) 'invoiceNo': invoiceNo,
    if (supplierGstin.isNotEmpty) 'supplierGstin': supplierGstin,
    if (supersedesId.isNotEmpty) 'supersedesId': supersedesId,
    if (correctionReason.isNotEmpty) 'correctionReason': correctionReason,
  };

  /// Reads an entry back from storage, or `null` when the record is unusable.
  ///
  /// An unreadable line is **not** dropped silently by the caller: the book
  /// counts what it could not read and the screens say so. A cash register
  /// that quietly loses a line is the failure that looks like a success.
  static PettyEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final siteId = raw['siteId'];
    final kind = EntryKind.fromCode(raw['kind'] as String?);
    final amount = raw['amountMinor'];
    final recordedAt = parseStamp(raw['recordedAt'] as String?);
    final onDate = Day.parse(raw['onDate'] as String?);
    final hash = raw['hash'];
    if (id is! String || id.isEmpty) return null;
    if (siteId is! String || siteId.isEmpty) return null;
    if (kind == null) return null;
    if (amount is! int || amount < 0) return null;
    if (recordedAt == null || onDate == null) return null;
    if (hash is! String || hash.isEmpty) return null;
    final version = raw['canonicalVersion'];
    final categoryCode = raw['category'] is String
        ? raw['category']! as String
        : '';
    try {
      return PettyEntry(
        id: id,
        siteId: siteId,
        kind: kind,
        amountMinor: amount,
        recordedAt: recordedAt,
        onDate: onDate,
        canonicalVersion: version is String && version.isNotEmpty
            ? version
            : currentCanonicalVersion,
        prevHash: raw['prevHash'] is String ? raw['prevHash']! as String : '',
        hash: hash,
        category: ExpenseCategory.fromCode(categoryCode),
        categoryCode: categoryCode,
        payee: raw['payee'] is String ? raw['payee']! as String : '',
        note: raw['note'] is String ? raw['note']! as String : '',
        voucher: VoucherRef.fromJson(raw['voucher']),
        invoiceNo: raw['invoiceNo'] is String
            ? raw['invoiceNo']! as String
            : '',
        supplierGstin: raw['supplierGstin'] is String
            ? raw['supplierGstin']! as String
            : '',
        supersedesId: raw['supersedesId'] is String
            ? raw['supersedesId']! as String
            : '',
        correctionReason: raw['correctionReason'] is String
            ? raw['correctionReason']! as String
            : '',
      );
    } on ArgumentError {
      return null;
    }
  }
}

/// A place the money is spent at: one site, one imprest float, one custodian.
class Site {
  const Site({required this.id, required this.name, this.custodian = ''});

  final String id;

  /// As the office calls it. Not normalised.
  final String name;

  /// Who holds the cash box. A name the office already uses, free text.
  final String custodian;

  Site copyWith({String? name, String? custodian}) => Site(
    id: id,
    name: name ?? this.name,
    custodian: custodian ?? this.custodian,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    if (custodian.isNotEmpty) 'custodian': custodian,
  };

  static Site? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || id.isEmpty) return null;
    if (name is! String || name.trim().isEmpty) return null;
    final custodian = raw['custodian'];
    return Site(
      id: id,
      name: name,
      custodian: custodian is String ? custodian : '',
    );
  }
}

/// Whether [raw] has the shape of a GSTIN: 15 characters, two digits, then ten
/// characters in PAN shape, then an entity digit, then `Z`, then a check
/// character.
///
/// **Shape only.** The check character is not recomputed and no registry is
/// contacted - this app makes no network calls. A `true` here means "this
/// looks like it was copied off an invoice", never "this supplier is
/// registered" and never anything at all about input tax credit.
bool looksLikeGstin(String raw) {
  final s = raw.trim().toUpperCase();
  return RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][0-9A-Z]Z[0-9A-Z]$',
  ).hasMatch(s);
}
