import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/local_attachment.dart';
import 'donation_image_store.dart';

/// Firestore base64 [DonationImageStore] (Spark plan: no Storage
/// bucket). One document per donation at
/// `donationImages/{donationId}` with exactly the keys the rules
/// allow: `donorUid`, `count`, `data1..data5` (base64, '' when
/// empty), `type1..type5` (`image/jpeg`/`image/png`, '' iff
/// empty) and a server `updatedAt`. Slots are contiguous from
/// slot 1; deletions compact.
///
/// Every mutation is a read-modify-write inside a transaction, so
/// two devices editing the same donation's photos cannot lose a
/// slot to a stale read. When the last slot is removed the
/// document itself is deleted rather than left as a count-0
/// shell. A missing document is a normal state (donation without
/// photos): uploads create it, deletes are no-ops, downloads
/// report "could not be found".
///
/// Caps are validated before any write (see
/// [validateDonationImageUpload] and [validateDonationImagesTotal]):
/// per slot 180,000 binary bytes / 240,000 base64 chars (the
/// rules cap) and 900,000 base64 chars total across slots (the
/// app cap that keeps the document under Firestore's 1 MiB
/// limit). Ownership is checked here and again in the rules,
/// which also require the donation to exist and belong to the
/// caller.
///
/// Firestore is resolved lazily so constructing the production
/// [DonorState] never touches Firebase before `main()`
/// initialises it (same pattern as the other repositories).
class FirestoreDonationImageStore implements DonationImageStore {
  FirestoreDonationImageStore({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  /// Bounded download cache (Phase 4 performance): one document
  /// read per slot reference until that donation's photos are
  /// mutated through this store, which invalidates its entries
  /// (slot positions change meaning on replace/compaction).
  final DonationImageBytesCache _bytesCache = DonationImageBytesCache();

  static const String imagesCollection = 'donationImages';

  DocumentReference<Map<String, dynamic>> _doc(String donationId) =>
      _firestore.collection(imagesCollection).doc(donationId);

  /// Slots from a document snapshot: the contiguous non-empty
  /// prefix of `data1..data5`. Malformed data (non-string,
  /// undecodable, unknown type) ends the prefix, so a corrupt
  /// document degrades to "photo unavailable" instead of
  /// crashing display; the next owner write rewrites a clean
  /// document.
  List<DonationImageSlot> _slotsFrom(Map<String, dynamic>? data) {
    if (data == null) return const [];
    final slots = <DonationImageSlot>[];
    for (var i = 1; i <= maxDonationImages; i++) {
      final encoded = data['data$i'];
      final mime = data['type$i'];
      if (encoded is! String || encoded.isEmpty) break;
      final type = switch (mime) {
        'image/jpeg' => AttachmentType.jpeg,
        'image/png' => AttachmentType.png,
        _ => null,
      };
      if (type == null) break;
      try {
        slots.add((bytes: base64Decode(encoded), type: type));
      } on FormatException {
        break;
      }
    }
    return slots;
  }

  Map<String, dynamic> _document(
    String donorUid,
    List<DonationImageSlot> slots,
  ) => {
    'donorUid': donorUid,
    'count': slots.length,
    for (var i = 1; i <= maxDonationImages; i++) ...{
      'data$i': i <= slots.length ? base64Encode(slots[i - 1].bytes) : '',
      'type$i': i <= slots.length ? slots[i - 1].type.mimeType : '',
    },
    'updatedAt': FieldValue.serverTimestamp(),
  };

  void _checkDocumentOwner(Map<String, dynamic>? data, String donorUid) {
    final owner = data?['donorUid'];
    if (data != null && owner != donorUid) {
      throw StateError(
        'Only the donor who owns this donation can '
        'change its photos.',
      );
    }
  }

  /// Runs [mutate] against the current slots in a transaction
  /// and writes back the result (or deletes the document when no
  /// slot remains). [mutate] returns the new slot list, or null
  /// for "no write needed" (idempotent cleanup). Validation
  /// errors thrown by [mutate] abort the transaction.
  Future<void> _mutate(
    String donationId,
    String donorUid,
    List<DonationImageSlot>? Function(List<DonationImageSlot> slots) mutate,
  ) async {
    final ref = _doc(donationId);
    var wrote = false;
    try {
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(ref);
        final data = snapshot.data();
        _checkDocumentOwner(data, donorUid);
        final next = mutate(_slotsFrom(data));
        if (next == null) return;
        wrote = true;
        if (next.isEmpty) {
          if (snapshot.exists) transaction.delete(ref);
        } else {
          transaction.set(ref, _document(donorUid, next));
        }
      });
    } on FirebaseException catch (e) {
      throw StateError(_friendlyMessage(e));
    }
    if (wrote) _bytesCache.invalidateDonation(donationId);
  }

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
    final sanitized = sanitizeDonationImageBytes(bytes, type);
    validateDonationImageUpload(
      actorUid: actorUid,
      donorUid: donorUid,
      bytes: sanitized,
      type: type,
    );
    validateDonationImageCount(existingCount);
    onProgress?.call(0.5);
    late int slot;
    await _mutate(donationId, donorUid, (slots) {
      validateDonationImageCount(slots.length);
      validateDonationImagesTotal(
        existingBase64Chars: donationImageSlotsBase64Chars(slots),
        newByteCount: sanitized.length,
      );
      slot = slots.length + 1;
      return [...slots, (bytes: sanitized, type: type)];
    });
    onProgress?.call(1.0);
    return donationImageRef(donationId: donationId, slot: slot);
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
    final parsed = parseDonationImageRef(oldRef);
    if (parsed == null || parsed.donationId != donationId) {
      throw StateError('That photo does not belong to this donation.');
    }
    final sanitized = sanitizeDonationImageBytes(bytes, type);
    validateDonationImageUpload(
      actorUid: actorUid,
      donorUid: donorUid,
      bytes: sanitized,
      type: type,
    );
    await _mutate(donationId, donorUid, (slots) {
      if (parsed.slot > slots.length) {
        throw StateError('That photo could not be found.');
      }
      validateDonationImagesTotal(
        existingBase64Chars: donationImageSlotsBase64Chars(slots),
        newByteCount: sanitized.length,
        replacedBase64Chars: donationImageBase64Length(
          slots[parsed.slot - 1].bytes.length,
        ),
      );
      final next = List<DonationImageSlot>.of(slots);
      next[parsed.slot - 1] = (bytes: sanitized, type: type);
      return next;
    });
    onProgress?.call(1.0);
    return oldRef;
  }

  @override
  Future<void> deleteImage({
    required String actorUid,
    required String donorUid,
    required String ref,
  }) async {
    final parsed = parseDonationImageRef(ref);
    if (parsed == null) {
      throw StateError('That photo does not belong to this donor.');
    }
    await deleteDonationImages(
      actorUid: actorUid,
      donorUid: donorUid,
      donationId: parsed.donationId,
      refs: [ref],
    );
  }

  @override
  Future<void> deleteDonationImages({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required List<String> refs,
  }) async {
    if (actorUid != donorUid) {
      throw StateError(
        'Only the donor who owns this donation can '
        'change its photos.',
      );
    }
    // Batch semantics: refs name slots as they are before the
    // call; compaction happens once. Invalid refs are reported
    // only after the valid ones were deleted.
    final removeSlots = <int>{};
    Object? firstError;
    for (final ref in refs) {
      final parsed = parseDonationImageRef(ref);
      if (parsed == null || parsed.donationId != donationId) {
        firstError ??= StateError(
          'That photo does not belong to this donation.',
        );
      } else {
        removeSlots.add(parsed.slot);
      }
    }
    if (removeSlots.isNotEmpty) {
      await _mutate(donationId, donorUid, (slots) {
        final kept = <DonationImageSlot>[
          for (var i = 0; i < slots.length; i++)
            if (!removeSlots.contains(i + 1)) slots[i],
        ];
        // Nothing actually removed (missing document/slots):
        // idempotent cleanup, no write.
        return kept.length == slots.length ? null : kept;
      });
    }
    if (firstError != null) throw firstError;
  }

  @override
  Future<Uint8List> downloadBytes(String ref) {
    // Cached per reference (see [_bytesCache]): rebuilds and
    // repeat displays share one document read. The fetch itself
    // decodes only the requested slot — the whole document
    // still arrives (one document per donation), but the other
    // slots' base64 is no longer decoded just to show one photo.
    return _bytesCache.fetch(ref, () async {
      final parsed = parseDonationImageRef(ref);
      if (parsed == null) {
        throw StateError('That photo could not be found.');
      }
      try {
        final snapshot = await _doc(parsed.donationId).get();
        final bytes = _slotBytesFrom(snapshot.data(), parsed.slot);
        if (bytes == null) {
          throw StateError('That photo could not be found.');
        }
        return bytes;
      } on FirebaseException catch (e) {
        // Collapse not-found/permission into one message so the
        // error is not an existence oracle.
        if (e.code == 'permission-denied' || e.code == 'not-found') {
          throw StateError('That photo could not be found.');
        }
        throw StateError(_friendlyMessage(e));
      }
    });
  }

  /// Bytes of slot [slot] only, or null when it is absent or
  /// malformed. Slots are contiguous from slot 1, so every slot
  /// up to the requested one must be present with a known type;
  /// earlier slots are checked for presence/type without being
  /// base64-decoded.
  Uint8List? _slotBytesFrom(Map<String, dynamic>? data, int slot) {
    if (data == null) return null;
    for (var i = 1; i <= slot; i++) {
      final encoded = data['data$i'];
      final mime = data['type$i'];
      if (encoded is! String || encoded.isEmpty) return null;
      if (mime != 'image/jpeg' && mime != 'image/png') return null;
      if (i == slot) {
        try {
          return base64Decode(encoded);
        } on FormatException {
          return null;
        }
      }
    }
    return null;
  }

  static String _friendlyMessage(FirebaseException e) {
    switch (e.code) {
      case 'permission-denied':
        return 'You do not have permission to change these photos.';
      case 'not-found':
        return 'That photo could not be found.';
      case 'resource-exhausted':
        return 'Photo storage is full. Try again later.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'The photo could not be uploaded. Check your '
            'connection and try again.';
      case 'cancelled':
        return 'The photo upload was cancelled.';
      default:
        return 'The photo could not be uploaded. Try again.';
    }
  }
}
