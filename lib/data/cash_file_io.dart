/// The phone case: the app's own documents folder.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'cash_file.dart';

Future<CashFile> openCashFile() async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final vouchers = Directory('${dir.path}/vouchers');
    if (!vouchers.existsSync()) vouchers.createSync(recursive: true);
    return _IoFile(dir.path);
  } on Object catch (e) {
    return _BrokenFile('$e');
  }
}

class _IoFile implements CashFile {
  _IoFile(this.root);

  final String root;

  String get _bookPath => '$root/pettyfloat-book.json';

  @override
  bool get available => true;

  @override
  String get problem => '';

  @override
  Future<String?> readBook() async {
    final f = File(_bookPath);
    if (!f.existsSync()) return null;
    return f.readAsString();
  }

  @override
  Future<bool> writeBook(String json) async {
    try {
      // Written beside the real file and renamed over it, so a phone that dies
      // mid-write leaves the previous book intact rather than half of one.
      final tmp = File('$_bookPath.writing');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(_bookPath);
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<String?> saveVoucher(String fileName, List<int> bytes) async {
    try {
      final f = File('$root/vouchers/$fileName');
      // The name is the hash of the bytes, so an identical photo saved twice
      // is the same file. Rewriting it would be a no-op either way.
      if (!f.existsSync()) await f.writeAsBytes(bytes, flush: true);
      return fileName;
    } on Object {
      return null;
    }
  }

  @override
  String? voucherPath(String fileName) =>
      fileName.isEmpty ? null : '$root/vouchers/$fileName';

  @override
  String get location => _bookPath;
}

class _BrokenFile implements CashFile {
  _BrokenFile(this.reason);

  final String reason;

  @override
  bool get available => false;

  @override
  String get problem =>
      'This device would not give the app its own folder ($reason), so nothing '
      'entered here can be kept and no voucher photo can be stored. Do not use '
      'it for a cash book you need.';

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
