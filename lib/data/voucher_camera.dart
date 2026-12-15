/// The camera, for photographing a paper voucher.
///
/// A thin wrapper over `image_picker` so that everything above it depends on a
/// function returning bytes, not on a plugin. The widget tests pass their own
/// function; nothing in a test ever reaches for a real camera.
library;

import 'package:image_picker/image_picker.dart';

/// Where the voucher image came from.
enum VoucherSource { camera, gallery }

/// Returns the bytes of a voucher image, or null if the user backed out.
typedef VoucherPicker = Future<List<int>?> Function(VoucherSource source);

/// The real picker: the device camera or its gallery.
///
/// The image is capped at 1600px on the long edge and re-encoded at quality
/// 70. A voucher is a scrap of paper with a few numbers on it; a full-size
/// phone photo of one costs megabytes of the site phone's storage for nothing.
/// The hash in the chain is taken over the bytes that are actually stored, so
/// the compression happens before anything is sealed.
Future<List<int>?> pickVoucherImage(VoucherSource source) async {
  final picker = ImagePicker();
  final file = await picker.pickImage(
    source: source == VoucherSource.camera
        ? ImageSource.camera
        : ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 70,
  );
  if (file == null) return null;
  return file.readAsBytes();
}
