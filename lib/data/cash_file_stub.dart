/// The no-file-system case: a browser, or any platform that gives the app no
/// folder of its own.
library;

import 'cash_file.dart';

Future<CashFile> openCashFile() async => const _NoFile();

class _NoFile implements CashFile {
  const _NoFile();

  @override
  bool get available => false;

  @override
  String get problem =>
      'This platform gives the app no folder of its own, so nothing entered '
      'here can be kept and no voucher photo can be stored. Use the Android or '
      'iOS app for a cash book you keep.';

  @override
  Future<String?> readBook() async => null;

  @override
  Future<bool> writeBook(String json) async => false;

  @override
  Future<String?> saveVoucher(String fileName, List<int> bytes) async => null;

  @override
  String? voucherPath(String fileName) => null;

  @override
  String get location => 'nowhere - nothing is being saved';
}
