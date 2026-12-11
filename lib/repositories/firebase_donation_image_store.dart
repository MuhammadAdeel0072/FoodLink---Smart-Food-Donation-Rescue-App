import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';

import '../models/local_attachment.dart';
import 'donation_image_store.dart';

/// Firebase Storage [DonationImageStore] (Phase 7).
///
/// Uploads go to `donations/{donorUid}/{donationId}/images/{imageId}`
/// with the validated content type set as object metadata, so
/// `storage.rules` can enforce DEC-19 (image/jpeg|png, ≤5 MB) on the
/// server side as well as here. Ownership and limits are validated
/// before any bytes move (see [validateDonationImageUpload]); the
/// rules repeat the checks for clients that skip this code.
///
/// Storage is resolved lazily so constructing the production
/// [DonorState] never touches Firebase before `main()` initialises
/// it (same pattern as the Firestore repositories).
class FirebaseDonationImageStore implements DonationImageStore {
  FirebaseDonationImageStore({this._storage, this._idGenerator});

  final FirebaseStorage? _storage;
  final String Function()? _idGenerator;

  FirebaseStorage get _store => _storage ?? FirebaseStorage.instance;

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
    final ref = donationImagePath(
      donorUid: donorUid,
      donationId: donationId,
      imageId: _nextId(),
      type: type,
    );
    try {
      final task = _store
          .ref(ref)
          .putData(
            sanitizeDonationImageBytes(bytes, type),
            SettableMetadata(contentType: type.mimeType),
          );
      if (onProgress != null) {
        task.snapshotEvents.listen((snapshot) {
          final total = snapshot.totalBytes;
          if (total > 0) {
            onProgress(snapshot.bytesTransferred / total);
          }
        }, onError: (_) {});
      }
      await task;
    } on FirebaseException catch (e) {
      throw StateError(_friendlyMessage(e));
    }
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
    try {
      await _store.ref(ref).delete();
    } on FirebaseException catch (e) {
      // Cleanup is idempotent: an already-missing object is done.
      if (e.code == 'object-not-found') return;
      throw StateError(_friendlyMessage(e));
    }
  }

  @override
  Future<void> deleteDonationImages({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required List<String> refs,
  }) async {
    // Continue on error so one failure does not strand the rest;
    // the first error surfaces after every ref was attempted.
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
    try {
      // Authenticated byte download (Phase 8): rules are checked
      // on every display and no bearer token URL is minted.
      final bytes = await _store.ref(ref).getData(5 * 1024 * 1024);
      if (bytes == null) {
        throw StateError('That photo could not be found.');
      }
      return bytes;
    } on FirebaseException catch (e) {
      // Collapse not-found/unauthorized into one message so the
      // error is not an existence oracle.
      if (e.code == 'object-not-found' || e.code == 'unauthorized') {
        throw StateError('That photo could not be found.');
      }
      throw StateError(_friendlyMessage(e));
    }
  }

  static String _friendlyMessage(FirebaseException e) {
    switch (e.code) {
      case 'unauthorized':
        return 'You do not have permission to change these photos.';
      case 'object-not-found':
        return 'That photo could not be found.';
      case 'quota-exceeded':
        return 'Photo storage is full. Try again later.';
      case 'retry-limit-exceeded':
      case 'network-request-failed':
        return 'The photo could not be uploaded. Check your '
            'connection and try again.';
      case 'canceled':
        return 'The photo upload was cancelled.';
      default:
        return 'The photo could not be uploaded. Try again.';
    }
  }
}
