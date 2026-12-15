/// Where the book lives on this device.
///
/// One JSON file in the app's own private folder, plus a `vouchers/` folder
/// beside it for the photos. Nothing else touches either: no server, no cloud
/// folder, no analytics. Who can read them is spelled out in the README and on
/// the "what is stored" screen.
///
/// A platform that gives the app no folder of its own - a browser, for one -
/// gets an unavailable handle. The app still runs and still adds up, and the
/// screens say plainly that nothing can be kept, rather than pretending to
/// save.
library;

import 'cash_file_stub.dart' if (dart.library.io) 'cash_file_io.dart' as impl;

/// The book file and the voucher folder beside it.
abstract class CashFile {
  /// Opens the app's own folder, or returns an unavailable handle.
  static Future<CashFile> open() => impl.openCashFile();

  /// False when this device gives the app no folder; nothing can be kept.
  bool get available;

  /// Why it is unavailable, for the banner. Empty when available.
  String get problem;

  /// The book JSON, or null when there is none yet.
  Future<String?> readBook();

  /// Writes the book. Returns false if the write failed, so the caller can say
  /// so instead of assuming it saved.
  Future<bool> writeBook(String json);

  /// Saves voucher bytes under [fileName] and returns it, or null when it
  /// could not be saved. The caller derives the name from the bytes' hash, so
  /// no identifier ever appears in a file name.
  Future<String?> saveVoucher(String fileName, List<int> bytes);

  /// Absolute path of a saved voucher, for showing it. Null when unavailable.
  String? voucherPath(String fileName);

  /// Where the data sits, for the "what is stored" screen.
  String get location;
}
