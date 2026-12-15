/// The hash chain behind this book's tamper-evidence claim.
///
/// Each entry hashes the previous entry's hash together with its own contents,
/// so altering any stored field, or dropping or reordering an entry, breaks the
/// chain from that point on and the verify pass can name the entry where it
/// breaks.
///
/// **What this does and does not give you**, said plainly here, in the UI and
/// in the README: it shows that the file has not been altered since it was
/// written on this device. It does not show that an entry was true when it was
/// written, and it does not stop whoever holds the phone from writing a false
/// voucher in the first place. There is no signature and no second party.
///
/// ## The canonical form is version tagged
///
/// The first field of every hashed record is a version tag, and each entry
/// stores the tag it was written under. Adding a field to the entry in a later
/// release means adding a new tag and leaving old entries hashing under their
/// original one - otherwise every chain already on a site phone would verify
/// as broken on the day of the update. See [canonicalVersions].
///
/// Pure Dart: `package:crypto` is a plain Dart package, no Flutter in here.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The canonical form new entries are written under.
///
/// Bump this (and add the old value to [canonicalVersions]) only together with
/// a change to the field list in `PettyEntry.canonicalFields`.
const String currentCanonicalVersion = 'pettyfloat-entry-v1';

/// Every canonical form this build can still verify. Newest last.
const List<String> canonicalVersions = <String>[currentCanonicalVersion];

/// Separator between fields of a hashed record. A unit separator, so it cannot
/// occur in text anyone types into a form.
const String fieldSeparator = '\u001f';

/// Escapes a field so two different field lists can never produce the same
/// hashed string.
String _escape(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll(fieldSeparator, r'\u001f')
    .replaceAll('\n', r'\n');

/// The canonical string for one record: version tag, previous hash, then the
/// record's own fields in the order the caller gives them.
///
/// Exposed so a test, or anyone auditing an exported book, can rebuild exactly
/// what was hashed without re-reading this file.
String canonicalForm({
  required String version,
  required String prevHash,
  required List<String> fields,
}) {
  final buffer = StringBuffer(_escape(version))
    ..write(fieldSeparator)
    ..write(_escape(prevHash));
  for (final field in fields) {
    buffer
      ..write(fieldSeparator)
      ..write(_escape(field));
  }
  return buffer.toString();
}

/// The hash for one record. [prevHash] is the empty string for the first entry
/// in a book.
String chainHash({
  required String version,
  required String prevHash,
  required List<String> fields,
}) => sha256
    .convert(
      utf8.encode(
        canonicalForm(version: version, prevHash: prevHash, fields: fields),
      ),
    )
    .toString();

/// sha256 of arbitrary bytes, used to name and fingerprint a voucher photo.
String sha256OfBytes(List<int> bytes) => sha256.convert(bytes).toString();

/// sha256 of a string, used to fingerprint an export file.
String sha256OfText(String text) => sha256OfBytes(utf8.encode(text));
