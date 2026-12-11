import 'dart:math';
import 'dart:typed_data';

import '../models/local_attachment.dart';

/// Donation photo storage (Phase 7, SRS FR-13, DEC-19).
///
/// Objects live at `donations/{donorUid}/{donationId}/images/{imageId}`
/// in Firebase Storage. The donor UID segment is deliberate (the
/// implementation plan §5 sketched `donations/{donationId}/images/…`):
/// it lets `storage.rules` prove ownership from the path alone, with
/// no cross-service Firestore read on every write, and it matches the
/// "structured by authenticated UID and donation ID" requirement.
///
/// The donation document's `imageRefs` holds these storage **paths**
/// (references), never image binaries and never download URLs: a
/// download URL carries a token that bypasses Storage rules for
/// anyone holding it (Phase 8), so display downloads the bytes
/// through [DonationImageStore.downloadBytes] under the caller's
/// own auth and no bearer URL ever exists.
///
/// Every write names its [actorUid] and ownership is enforced here,
/// in the repository, as well as in `storage.rules`: only the owning
/// donor uploads, replaces or deletes. DEC-19 limits (JPEG/PNG only,
/// at most 5 MB each, at most 5 per donation) are validated BEFORE
/// upload — content type is sniffed from the bytes, never trusted
/// from a name. Violations throw [ArgumentError] (bad file) or
/// [StateError] (ownership/count) with user-readable messages; they
/// are never silently accepted or truncated.
abstract class DonationImageStore {
  /// Uploads one photo and returns its storage path (the reference
  /// stored in `imageRefs`). [existingCount] is how many images the
  /// donation already has; the DEC-19 maximum is enforced against
  /// it. [onProgress] reports 0.0–1.0 as bytes move.
  Future<String> uploadImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required Uint8List bytes,
    required AttachmentType type,
    required int existingCount,
    void Function(double progress)? onProgress,
  });

  /// Replaces [oldRef] with a new upload and deletes the old object,
  /// so a replace never orphans the previous photo. Returns the new
  /// storage path. The count does not change, so no count check.
  Future<String> replaceImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required String oldRef,
    required Uint8List bytes,
    required AttachmentType type,
    void Function(double progress)? onProgress,
  });

  /// Deletes the object at [ref]. Deleting an already-missing object
  /// succeeds (cleanup is idempotent); deleting another donor's
  /// object throws.
  Future<void> deleteImage({
    required String actorUid,
    required String donorUid,
    required String ref,
  });

  /// Deletes every object in [refs] (donation cancel/delete
  /// cleanup). Each ref must belong to [donorUid]/[donationId].
  Future<void> deleteDonationImages({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required List<String> refs,
  });

  /// Downloads the photo bytes for display under the caller's
  /// auth (Storage rules apply on every display; no token URL).
  Future<Uint8List> downloadBytes(String ref);
}

/// Storage path for one donation image (see the layout note above).
String donationImagePath({
  required String donorUid,
  required String donationId,
  required String imageId,
  required AttachmentType type,
}) =>
    'donations/$donorUid/$donationId/images/$imageId'
    '.${type == AttachmentType.png ? 'png' : 'jpg'}';

/// Whether [ref] is an image path owned by [donorUid] (and, when
/// given, belonging to [donationId]).
bool isOwnedDonationImageRef(
  String ref, {
  required String donorUid,
  String? donationId,
}) {
  final parts = ref.split('/');
  if (parts.length != 5) return false;
  if (parts[0] != 'donations' || parts[3] != 'images') return false;
  if (parts[1] != donorUid || parts[2].isEmpty || parts[4].isEmpty) {
    return false;
  }
  if (donationId != null && parts[2] != donationId) return false;
  return true;
}

/// Strips location-bearing metadata before upload (Phase 8):
/// JPEG APP1 (EXIF/XMP) segments and PNG eXIf chunks are removed
/// so a geotagged donor photo cannot leak the exact pickup
/// location to every verified NGO viewer. Other segments/chunks
/// are preserved byte-for-byte.
Uint8List sanitizeDonationImageBytes(Uint8List bytes, AttachmentType type) {
  if (type == AttachmentType.jpeg &&
      bytes.length > 4 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8) {
    final out = BytesBuilder()..add([0xFF, 0xD8]);
    var i = 2;
    while (i + 4 <= bytes.length && bytes[i] == 0xFF) {
      final marker = bytes[i + 1];
      if (marker == 0xDA) break; // SOS: scan data follows verbatim.
      final length = (bytes[i + 2] << 8) | bytes[i + 3];
      if (length < 2 || i + 2 + length > bytes.length) break;
      if (marker != 0xE1) {
        out.add(bytes.sublist(i, i + 2 + length));
      }
      i += 2 + length;
    }
    out.add(bytes.sublist(i));
    return out.toBytes();
  }
  if (type == AttachmentType.png && bytes.length > 8) {
    final out = BytesBuilder()..add(bytes.sublist(0, 8));
    var i = 8;
    while (i + 12 <= bytes.length) {
      final length =
          (bytes[i] << 24) |
          (bytes[i + 1] << 16) |
          (bytes[i + 2] << 8) |
          bytes[i + 3];
      final chunkType = String.fromCharCodes(bytes.sublist(i + 4, i + 8));
      final total = 12 + length;
      if (length < 0 || i + total > bytes.length) break;
      if (chunkType != 'eXIf') {
        out.add(bytes.sublist(i, i + total));
      }
      i += total;
      if (chunkType == 'IEND') break;
    }
    if (i < bytes.length) out.add(bytes.sublist(i));
    return out.toBytes();
  }
  return bytes;
}

/// Unguessable image ID (Phase 8): 128 bits from Random.secure.
String newDonationImageId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'img-$hex';
}

/// Shared pre-upload validation for every [DonationImageStore]
/// implementation (DEC-19). Throws with a user-readable message.
void validateDonationImageUpload({
  required String actorUid,
  required String donorUid,
  required Uint8List bytes,
  required AttachmentType type,
}) {
  if (actorUid != donorUid) {
    throw StateError(
      'Only the donor who owns this donation can '
      'change its photos.',
    );
  }
  const purpose = AttachmentPurpose.donationPhoto;
  if (!purpose.allowedTypes.contains(type)) {
    throw ArgumentError('Only ${purpose.allowedText} photos are accepted.');
  }
  if (bytes.isEmpty) {
    throw ArgumentError('This photo is empty.');
  }
  if (bytes.length > purpose.maxBytes) {
    throw ArgumentError(
      'This photo is larger than ${purpose.maxSizeText}. '
      'Choose a smaller file.',
    );
  }
  // §13.3: decide the type from the content, never the name. The
  // declared type must match the sniffed type, so a renamed file
  // cannot smuggle another format past the rules' content-type
  // check either.
  final sniffed = sniffAttachmentType(bytes);
  if (sniffed == null || sniffed != type) {
    throw ArgumentError(
      'This file is not a ${purpose.allowedText} photo. Only '
      '${purpose.allowedText} files are accepted.',
    );
  }
}

/// DEC-19 count check for adding one more image.
void validateDonationImageCount(int existingCount) {
  const purpose = AttachmentPurpose.donationPhoto;
  if (existingCount >= purpose.maxCount) {
    throw StateError(
      'You can attach at most ${purpose.maxCount} ${purpose.noun}s. '
      'Remove one to add another.',
    );
  }
}

/// In-memory [DonationImageStore]: the test fake. Holds the uploaded
/// bytes keyed by storage path, reports progress, and can be told to
/// fail the next upload ([failNextUpload]) so failure handling is
/// testable without a network. Never the production store.
class InMemoryDonationImageStore implements DonationImageStore {
  InMemoryDonationImageStore({this._idGenerator});

  final String Function()? _idGenerator;
  final Map<String, Uint8List> objects = {};

  /// When set, the next upload throws this instead of storing.
  Object? failNextUpload;

  String _nextId() => _idGenerator?.call() ?? newDonationImageId();

  @override
  Future<String> uploadImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required Uint8List bytes,
    required AttachmentType type,
    required int existingCount,
    void Function(double progress)? onProgress,
  }) async {
    validateDonationImageUpload(
      actorUid: actorUid,
      donorUid: donorUid,
      bytes: bytes,
      type: type,
    );
    validateDonationImageCount(existingCount);
    final failure = failNextUpload;
    if (failure != null) {
      failNextUpload = null;
      throw failure;
    }
    onProgress?.call(0.5);
    final ref = donationImagePath(
      donorUid: donorUid,
      donationId: donationId,
      imageId: _nextId(),
      type: type,
    );
    objects[ref] = sanitizeDonationImageBytes(bytes, type);
    onProgress?.call(1.0);
    return ref;
  }

  @override
  Future<String> replaceImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required String oldRef,
    required Uint8List bytes,
    required AttachmentType type,
    void Function(double progress)? onProgress,
  }) async {
    if (!isOwnedDonationImageRef(
      oldRef,
      donorUid: donorUid,
      donationId: donationId,
    )) {
      throw StateError('That photo does not belong to this donation.');
    }
    // Upload first, then delete the old object: a failed upload
    // leaves the existing photo (and its reference) untouched.
    final ref = await uploadImage(
      actorUid: actorUid,
      donorUid: donorUid,
      donationId: donationId,
      bytes: bytes,
      type: type,
      existingCount: 0,
      onProgress: onProgress,
    );
    await deleteImage(actorUid: actorUid, donorUid: donorUid, ref: oldRef);
    return ref;
  }

  @override
  Future<void> deleteImage({
    required String actorUid,
    required String donorUid,
    required String ref,
  }) async {
    if (actorUid != donorUid) {
      throw StateError(
        'Only the donor who owns this donation can '
        'change its photos.',
      );
    }
    if (!isOwnedDonationImageRef(ref, donorUid: donorUid)) {
      throw StateError('That photo does not belong to this donor.');
    }
    objects.remove(ref);
  }

  @override
  Future<void> deleteDonationImages({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required List<String> refs,
  }) async {
    Object? firstError;
    for (final ref in refs) {
      try {
        if (!isOwnedDonationImageRef(
          ref,
          donorUid: donorUid,
          donationId: donationId,
        )) {
          throw StateError('That photo does not belong to this donation.');
        }
        await deleteImage(actorUid: actorUid, donorUid: donorUid, ref: ref);
      } catch (e) {
        firstError ??= e;
      }
    }
    if (firstError != null) throw firstError;
  }

  @override
  Future<Uint8List> downloadBytes(String ref) async {
    final bytes = objects[ref];
    if (bytes == null) {
      throw StateError('That photo could not be found.');
    }
    return bytes;
  }
}
