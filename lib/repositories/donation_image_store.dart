import 'dart:typed_data';

import '../models/local_attachment.dart';

/// Donation photo storage on the Firebase Spark plan (no Storage
/// bucket, which requires Blaze): photos live as base64 in one
/// Firestore document per donation, `donationImages/{donationId}`,
/// with fixed slots `data1..data5` / `type1..type5` (see
/// `firestore.rules`). The donation document's `imageRefs` holds
/// slot references `donationImages/{donationId}/imageN` (N=1..5),
/// never binaries and never download URLs: display reads the bytes
/// through [DonationImageStore.downloadBytes] under the caller's
/// own auth, so the rules (owner / admin / verified NGO while the
/// donation is open or locked) apply on every display.
///
/// Slots fill contiguously from slot 1 and deletions compact the
/// remaining slots down, so a reference names a position, not a
/// permanent identity: after a deletion, later photos move to
/// lower slot numbers and the caller must rewrite `imageRefs` to
/// `image1..imageK` for the K remaining photos (DonorState's image
/// sync does exactly that).
///
/// Caps (DEC-19, Spark revision): JPEG/PNG only, at most 5 photos,
/// each at most [maxDonationImageBytes] binary bytes
/// ([maxDonationImageBase64Chars] base64 chars, the rules cap),
/// and at most [maxDonationImagesTotalBase64Chars] base64 chars
/// across all slots of one donation. The total cap is the app's:
/// 5 slots at the per-slot rules cap would be 1,200,000 chars,
/// over Firestore's 1 MiB document limit, so the write would fail
/// server-side; 900,000 chars leaves headroom for the other
/// fields. The picker compresses to 1280px / quality 70 first
/// (see attachment_picker.dart); anything still over a cap is
/// refused with a clear message, never silently truncated.
///
/// Every write names its [actorUid] and ownership is enforced
/// here, in the repository, as well as in `firestore.rules`:
/// only the owning donor uploads, replaces or deletes. Violations
/// throw [ArgumentError] (bad/oversized file) or [StateError]
/// (ownership/count) with user-readable messages.
abstract class DonationImageStore {
  /// Appends one photo in the next free slot and returns its slot
  /// reference (the value stored in `imageRefs`). [existingCount]
  /// is how many images the donation already references; the
  /// 5-photo maximum is enforced against it and against the
  /// slots actually stored. [onProgress] reports 0.0–1.0.
  Future<String> uploadImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required Uint8List bytes,
    required AttachmentType type,
    required int existingCount,
    void Function(double progress)? onProgress,
  });

  /// Replaces the photo in [oldRef]'s slot in place and returns
  /// the same reference. The count does not change.
  Future<String> replaceImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required String oldRef,
    required Uint8List bytes,
    required AttachmentType type,
    void Function(double progress)? onProgress,
  });

  /// Deletes the photo at [ref] and compacts the later slots
  /// down. Deleting an already-missing photo succeeds (cleanup
  /// is idempotent); deleting another donor's photo throws.
  Future<void> deleteImage({
    required String actorUid,
    required String donorUid,
    required String ref,
  });

  /// Deletes every slot in [refs] in one batch (compaction is
  /// computed once, so the refs are read against the slots as
  /// they are before the call). Each ref must belong to
  /// [donationId]; invalid refs are reported after the valid
  /// ones were still deleted. When no slot remains, the whole
  /// `donationImages/{donationId}` document is deleted.
  Future<void> deleteDonationImages({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required List<String> refs,
  });

  /// Reads the photo bytes for display under the caller's auth
  /// (Firestore rules apply on every display; no token URL).
  Future<Uint8List> downloadBytes(String ref);
}

/// Per-slot binary cap: 180,000 bytes encode to exactly
/// [maxDonationImageBase64Chars] base64 chars.
const int maxDonationImageBytes = 180000;

/// Per-slot base64 cap enforced by `firestore.rules`.
const int maxDonationImageBase64Chars = 240000;

/// Total base64 cap across all slots of one donation, enforced
/// by the app (the rules cap each slot only; 5 full slots would
/// exceed Firestore's 1 MiB document limit).
const int maxDonationImagesTotalBase64Chars = 900000;

/// DEC-19 maximum photos per donation (also the slot count).
const int maxDonationImages = 5;

/// Base64 length of [byteCount] binary bytes, without encoding.
int donationImageBase64Length(int byteCount) => ((byteCount + 2) ~/ 3) * 4;

/// Slot reference for [slot] (1..5) of [donationId].
String donationImageRef({required String donationId, required int slot}) =>
    'donationImages/$donationId/image$slot';

/// The first [count] slot references of [donationId], in order:
/// the coherent `imageRefs` value for a donation whose stored
/// slots are exactly its referenced photos.
List<String> donationImageRefs({
  required String donationId,
  required int count,
}) => [
  for (var slot = 1; slot <= count; slot++)
    donationImageRef(donationId: donationId, slot: slot),
];

/// Parses a slot reference into its donation ID and slot number
/// (1..5), or null when [ref] is not a slot reference.
({String donationId, int slot})? parseDonationImageRef(String ref) {
  final parts = ref.split('/');
  if (parts.length != 3 || parts[0] != 'donationImages') return null;
  if (parts[1].isEmpty) return null;
  final match = RegExp(r'^image([1-5])$').firstMatch(parts[2]);
  if (match == null) return null;
  return (donationId: parts[1], slot: int.parse(match.group(1)!));
}

/// Whether [ref] is a slot reference for [donationId] (any
/// donation when omitted). The donor UID is not part of a slot
/// reference; ownership is proven by the rules against the
/// donation document, and write paths check `actorUid` here.
bool isDonationImageRef(String ref, {String? donationId}) {
  final parsed = parseDonationImageRef(ref);
  if (parsed == null) return false;
  return donationId == null || parsed.donationId == donationId;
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

/// Shared pre-upload validation for every [DonationImageStore]
/// implementation. [bytes] must already be sanitized, so the
/// per-slot cap is measured on exactly what will be stored.
/// Throws with a user-readable message.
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
  if (bytes.length > maxDonationImageBytes ||
      donationImageBase64Length(bytes.length) > maxDonationImageBase64Chars) {
    throw ArgumentError(
      'This photo is too large after compression. '
      'Choose a smaller photo.',
    );
  }
  // §13.3: decide the type from the content, never the name. The
  // declared type must match the sniffed type, so a renamed file
  // cannot smuggle another format past the rules' type check.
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
  if (existingCount >= maxDonationImages) {
    throw StateError(
      'You can attach at most $maxDonationImages photos. '
      'Remove one to add another.',
    );
  }
}

/// Total-cap check: [existingBase64Chars] already stored (minus
/// [replacedBase64Chars] when a slot is being replaced) plus the
/// new photo must stay within
/// [maxDonationImagesTotalBase64Chars].
void validateDonationImagesTotal({
  required int existingBase64Chars,
  required int newByteCount,
  int replacedBase64Chars = 0,
}) {
  final total =
      existingBase64Chars -
      replacedBase64Chars +
      donationImageBase64Length(newByteCount);
  if (total > maxDonationImagesTotalBase64Chars) {
    throw ArgumentError(
      'These photos are too large together after compression. '
      'Remove a photo or choose smaller photos.',
    );
  }
}

/// One stored photo slot: sanitized bytes plus their type.
typedef DonationImageSlot = ({Uint8List bytes, AttachmentType type});

/// Bounded in-memory cache of downloaded photo bytes, keyed by
/// slot reference (Phase 4 performance).
///
/// A slot reference names a position, not an identity: replacing
/// a photo or compacting after a deletion changes what
/// `imageN` holds. Stores therefore [invalidateDonation] on
/// every mutation of that donation, so a cached entry can never
/// outlive the write that changed its meaning. Within one
/// unchanged donation, repeated displays (list rebuilds, the
/// same photo on two screens, several widgets for one ref)
/// share one fetch: the in-flight [Future] itself is cached, so
/// concurrent first displays also coalesce.
///
/// Bounded to [capacity] entries with least-recently-used
/// eviction; at the 180,000-byte per-slot cap the default holds
/// at most ~5.4 MB. A failed fetch is evicted immediately, so a
/// transient error never poisons later displays.
class DonationImageBytesCache {
  DonationImageBytesCache({this.capacity = 30});

  final int capacity;

  /// Insertion-ordered (Dart maps preserve it); a hit re-inserts
  /// its entry so iteration order is least- to most-recently used.
  final Map<String, Future<Uint8List>> _entries = {};

  int get length => _entries.length;

  /// Returns the cached fetch for [ref], or starts [fetch] once
  /// and caches it for every later caller.
  Future<Uint8List> fetch(String ref, Future<Uint8List> Function() fetch) {
    final hit = _entries.remove(ref);
    if (hit != null) {
      _entries[ref] = hit;
      return hit;
    }
    final future = fetch();
    _entries[ref] = future;
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
    // Evict failures (only if this exact future is still the
    // cached one — a mutation may have invalidated it already).
    future.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_entries[ref], future)) _entries.remove(ref);
      },
    );
    return future;
  }

  /// Drops every cached slot of [donationId]; called by stores
  /// after any upload/replace/delete touching that donation.
  void invalidateDonation(String donationId) {
    _entries.removeWhere(
      (ref, _) => parseDonationImageRef(ref)?.donationId == donationId,
    );
  }

  void clear() => _entries.clear();
}

/// Total base64 chars of [slots].
int donationImageSlotsBase64Chars(List<DonationImageSlot> slots) => slots.fold(
  0,
  (sum, slot) => sum + donationImageBase64Length(slot.bytes.length),
);

/// In-memory [DonationImageStore]: the test fake. Holds the same
/// slot layout, reference format and caps as the Firestore store
/// and can be told to fail the next upload ([failNextUpload]) so
/// failure handling is testable without a network. Never the
/// production store.
class InMemoryDonationImageStore implements DonationImageStore {
  final Map<String, List<DonationImageSlot>> _slotsByDonation = {};
  final Map<String, String> _donorByDonation = {};

  /// Same bounded download cache as the Firestore store, so
  /// widget/state tests exercise the production caching
  /// behaviour (one fetch per ref until a mutation).
  final DonationImageBytesCache _bytesCache = DonationImageBytesCache();

  /// When set, the next upload throws this instead of storing.
  Object? failNextUpload;

  /// Stored photos keyed by slot reference, as the donation's
  /// `imageRefs` would name them.
  Map<String, Uint8List> get objects => {
    for (final entry in _slotsByDonation.entries)
      for (var i = 0; i < entry.value.length; i++)
        donationImageRef(donationId: entry.key, slot: i + 1):
            entry.value[i].bytes,
  };

  List<DonationImageSlot> _slots(String donationId) =>
      _slotsByDonation[donationId] ?? const [];

  void _checkOwner(String donationId, String donorUid) {
    final owner = _donorByDonation[donationId];
    if (owner != null && owner != donorUid) {
      throw StateError(
        'Only the donor who owns this donation can '
        'change its photos.',
      );
    }
  }

  void _store(
    String donationId,
    String donorUid,
    List<DonationImageSlot> slots,
  ) {
    // Slot positions may have changed meaning (replace/compaction).
    _bytesCache.invalidateDonation(donationId);
    if (slots.isEmpty) {
      _slotsByDonation.remove(donationId);
      _donorByDonation.remove(donationId);
    } else {
      _slotsByDonation[donationId] = slots;
      _donorByDonation[donationId] = donorUid;
    }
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
    _checkOwner(donationId, donorUid);
    final slots = List<DonationImageSlot>.of(_slots(donationId));
    validateDonationImageCount(slots.length);
    validateDonationImagesTotal(
      existingBase64Chars: donationImageSlotsBase64Chars(slots),
      newByteCount: sanitized.length,
    );
    final failure = failNextUpload;
    if (failure != null) {
      failNextUpload = null;
      throw failure;
    }
    onProgress?.call(0.5);
    slots.add((bytes: sanitized, type: type));
    _store(donationId, donorUid, slots);
    onProgress?.call(1.0);
    return donationImageRef(donationId: donationId, slot: slots.length);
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
    _checkOwner(donationId, donorUid);
    final slots = List<DonationImageSlot>.of(_slots(donationId));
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
    slots[parsed.slot - 1] = (bytes: sanitized, type: type);
    _store(donationId, donorUid, slots);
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
    _checkOwner(donationId, donorUid);
    // Batch semantics: refs name slots as they are before the
    // call; compaction happens once, after every listed slot is
    // removed. Invalid refs are reported only after the valid
    // ones were deleted.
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
    final slots = _slots(donationId);
    final kept = <DonationImageSlot>[
      for (var i = 0; i < slots.length; i++)
        if (!removeSlots.contains(i + 1)) slots[i],
    ];
    if (kept.length != slots.length) {
      _store(donationId, donorUid, kept);
    }
    if (firstError != null) throw firstError;
  }

  @override
  Future<Uint8List> downloadBytes(String ref) {
    return _bytesCache.fetch(ref, () async {
      final parsed = parseDonationImageRef(ref);
      final slots = parsed == null
          ? const <DonationImageSlot>[]
          : _slots(parsed.donationId);
      if (parsed == null || parsed.slot > slots.length) {
        throw StateError('That photo could not be found.');
      }
      return slots[parsed.slot - 1].bytes;
    });
  }
}
