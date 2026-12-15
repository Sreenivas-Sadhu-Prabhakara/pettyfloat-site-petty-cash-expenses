import 'package:pettyfloat/data/cash_file.dart';

/// A cash file that lives in a map, so the store and the screens can be
/// exercised without a device.
class MemoryCashFile implements CashFile {
  MemoryCashFile({this.writable = true});

  final bool writable;
  String? book;
  final Map<String, List<int>> vouchers = <String, List<int>>{};

  @override
  bool get available => writable;

  @override
  String get problem => writable ? '' : 'test: nothing can be kept';

  @override
  Future<String?> readBook() async => book;

  @override
  Future<bool> writeBook(String json) async {
    if (!writable) return false;
    book = json;
    return true;
  }

  @override
  Future<String?> saveVoucher(String fileName, List<int> bytes) async {
    if (!writable) return null;
    vouchers[fileName] = bytes;
    return fileName;
  }

  @override
  String? voucherPath(String fileName) => '/memory/$fileName';

  @override
  String get location => '/memory/pettyfloat-book.json';
}
