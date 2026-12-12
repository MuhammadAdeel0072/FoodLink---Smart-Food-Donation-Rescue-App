import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/donation_model.dart';
import '../models/food_info.dart';
import 'donation_repository.dart';

/// Donations persisted in Cloud Firestore (Phase 5).
///
/// Collection: `donations/{donationId}` (implementation plan §3).
/// Field names follow the plan/SRS where they differ from the model:
/// `donorUid` (model `donorId`), `totalQuantity` (`quantity`),
/// `generalArea` (`pickupArea`), `description` (`notes`).
///
/// Privacy: the document holds only the general pickup area. No
/// exact address or donor contact is collected at donation creation
/// (the form asks for the general area only; the exact address is
/// shared privately after approval through pickup coordination,
/// Phase 6), so nothing in this collection can leak it to browse
/// reads. The plan's `donationPrivate/{donationId}` document is
/// therefore not created yet — there is no private donation field to
/// put in it; it lands with the Phase 6 coordination data.
///
/// Deviation from the plan, recorded: the plan routes donation
/// writes through callable Cloud Functions (`createDonation` etc.).
/// Functions are not deployed (Blaze/DEC-09 pending, DEC-05), so
/// Phase 5 writes directly from the client under `firestore.rules`
/// ownership rules — the same boundary Phase 4 used for profile
/// client fields. Allocation-driven status transitions stay
/// server-only: owner writes may only edit a draft/available
/// listing, publish a draft, or cancel it (see
/// [isOwnerDonationTransition]); the rules enforce the same set.
///
/// Timestamps: `createdAt`/`updatedAt` are server timestamps on
/// every write. Deadline/window fields are client-chosen instants,
/// stored as Firestore timestamps.
///
/// The [FirebaseFirestore] instance is injectable so tests pass a
/// `FakeFirebaseFirestore`: no test touches a live project.
class FirestoreDonationRepository implements DonationStore {
  FirestoreDonationRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  static const String donationsCollection = 'donations';

  CollectionReference<Map<String, dynamic>> get _donations =>
      _firestore.collection(donationsCollection);

  /// Phase 8 content validation mirroring firestore.rules, so an
  /// invalid listing is refused in the repository before any write.
  void _validateContent(DonationModel d, {required bool strict}) {
    void cap(String v, int max, String label) {
      if (v.length > max) {
        throw ArgumentError('$label must be $max characters or fewer.');
      }
    }

    if (d.foodName.trim().isEmpty) {
      throw ArgumentError('Food name is required.');
    }
    cap(d.donorName, 100, 'Donor name');
    cap(d.foodName, 120, 'Food name');
    cap(d.notes, 1000, 'Description');
    cap(d.pickupArea, 200, 'Pickup area');
    cap(d.cancellationReason, 300, 'Cancellation reason');
    if (d.quantity <= 0 || d.quantity > 1000000) {
      throw ArgumentError('Quantity must be between 0 and 1,000,000.');
    }
    if (!d.pickupEnd.isAfter(d.pickupStart)) {
      throw ArgumentError('Pickup end must be after pickup start.');
    }
    if (strict) {
      if (!d.declarationAccepted) {
        throw ArgumentError('The food-safety declaration is required.');
      }
      final now = DateTime.now();
      if (!d.safeUseDeadline.isAfter(now) || !d.pickupEnd.isAfter(now)) {
        throw ArgumentError('Deadline and pickup window must be future.');
      }
    }
    if (d.imageRefs.length > 5) {
      throw ArgumentError('At most 5 photos per donation (DEC-19).');
    }
    // Slot references only (Spark base64 images): each ref must
    // name a slot of THIS donation and no slot may repeat — the
    // same coherence firestore.rules' validImageRefs requires.
    // (Contiguity from image1 is the image sync's job; an edit
    // transiently persists the kept refs before compaction.)
    final refPattern = RegExp(
      '^donationImages/${RegExp.escape(d.id)}/image[1-5]\$',
    );
    if (d.imageRefs.toSet().length != d.imageRefs.length) {
      throw ArgumentError(
        'A photo reference does not belong to '
        'this donation.',
      );
    }
    for (final ref in d.imageRefs) {
      if (!refPattern.hasMatch(ref)) {
        throw ArgumentError(
          'A photo reference does not belong to '
          'this donation.',
        );
      }
    }
  }

  @override
  Future<DonationModel> createDonation(
    DonationModel donation, {
    required String actorUid,
  }) async {
    if (donation.donorId != actorUid) {
      throw StateError('A donor can only create donations as themselves.');
    }
    if (donation.status != DonationStatus.draft &&
        donation.status != DonationStatus.available) {
      throw StateError('A new donation must start as a draft or available.');
    }
    _validateContent(donation, strict: true);
    final ref = _donations.doc(donation.id);
    // Transactional create (Phase 8): a racing create cannot
    // overwrite an existing document through the update branch.
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (existing.exists) {
        throw StateError('A donation with this ID already exists.');
      }
      transaction.set(ref, {
        ..._toDocument(donation),
        // Phase 6 workflow counters/moderation start clean.
        'allocatedQuantity': 0,
        'reservedQuantity': 0,
        'collectedQuantity': 0,
        'remainingQuantity': donation.quantity,
        'expiredAt': null,
        'moderationReason': '',
        'statusBeforeReview': null,
        'cancelledByAdmin': false,
        'lastWorkflowRequestId': null,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return donation.copyWith(
      allocatedQuantity: 0,
      reservedQuantity: 0,
      collectedQuantity: 0,
      remainingQuantity: donation.quantity,
      clearExpiredAt: true,
      moderationReason: '',
      clearStatusBeforeReview: true,
      cancelledByAdmin: false,
    );
  }

  @override
  Future<DonationModel> updateDonation(
    DonationModel donation, {
    required String actorUid,
  }) async {
    final ref = _donations.doc(donation.id);
    final snapshot = await ref.get();
    final data = snapshot.data();
    if (data == null) throw StateError('Donation not found.');
    final existing = _fromDocument(donation.id, data);
    if (existing.donorId != actorUid || donation.donorId != actorUid) {
      throw StateError('Only the donor who owns this donation can edit it.');
    }
    if (!isOwnerDonationTransition(existing.status, donation.status)) {
      throw StateError(
        'This donation cannot be changed from '
        '${existing.status.label} to ${donation.status.label}.',
      );
    }
    // Phase 6: workflow counters and moderation state are preserved
    // from the stored document, never overwritten with model
    // defaults. Remaining is recomputed from the (possibly edited)
    // total minus what is already allocated.
    _validateContent(
      donation,
      strict: donation.status != DonationStatus.cancelled,
    );
    if (existing.allocatedQuantity > 0 &&
        (donation.quantity != existing.quantity ||
            donation.unit != existing.unit ||
            donation.divisible != existing.divisible)) {
      throw StateError(
        'Quantity, unit and divisibility are frozen once quantity '
        'is allocated.',
      );
    }
    if (donation.quantity < existing.allocatedQuantity) {
      throw StateError(
        'The quantity cannot be less than the quantity already '
        'allocated to pickup requests.',
      );
    }
    final remaining = donation.quantity - existing.allocatedQuantity;
    final preserved = donation.copyWith(
      allocatedQuantity: existing.allocatedQuantity,
      reservedQuantity: existing.reservedQuantity,
      collectedQuantity: existing.collectedQuantity,
      remainingQuantity: remaining < 0 ? 0 : remaining,
      expiredAt: existing.expiredAt,
      clearExpiredAt: existing.expiredAt == null,
      moderationReason: existing.moderationReason,
      statusBeforeReview: existing.statusBeforeReview,
      clearStatusBeforeReview: existing.statusBeforeReview == null,
      cancelledByAdmin: existing.cancelledByAdmin,
    );
    await ref.update({
      ..._toDocument(donation),
      'allocatedQuantity': preserved.allocatedQuantity,
      'reservedQuantity': preserved.reservedQuantity,
      'collectedQuantity': preserved.collectedQuantity,
      'remainingQuantity': preserved.remainingQuantity,
      // createdAt is immutable and moderation fields are not the
      // owner's to write; neither is in the update map.
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return preserved;
  }

  @override
  Future<DonationModel> cancelDonation(
    String donationId, {
    required String actorUid,
    required String reason,
  }) async {
    final ref = _donations.doc(donationId);
    final snapshot = await ref.get();
    final data = snapshot.data();
    if (data == null) throw StateError('Donation not found.');
    final existing = _fromDocument(donationId, data);
    if (existing.donorId != actorUid) {
      throw StateError('Only the donor who owns this donation can cancel it.');
    }
    if (!existing.status.isEditable) {
      throw StateError(
        'This donation cannot be cancelled because it is '
        '${existing.status.label}.',
      );
    }
    if (reason.trim().isEmpty || reason.length > 300) {
      throw ArgumentError(
        'A cancellation reason of 300 characters or fewer is required.',
      );
    }
    await ref.update({
      'status': DonationStatus.cancelled.name,
      'cancellationReason': reason,
      // Phase 7: references cleared with the cancel; the objects
      // are deleted by the image store on the same chain.
      'imageRefs': <String>[],
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return existing.copyWith(
      status: DonationStatus.cancelled,
      cancellationReason: reason,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<List<DonationModel>> listByDonor(String donorUid) async {
    final snapshot = await _donations
        .where('donorUid', isEqualTo: donorUid)
        .get();
    return [for (final doc in snapshot.docs) _fromDocument(doc.id, doc.data())];
  }

  @override
  Future<List<DonationModel>> listAvailable() async {
    final snapshot = await _donations
        .where(
          'status',
          whereIn: [
            DonationStatus.available.name,
            DonationStatus.partiallyReserved.name,
            DonationStatus.partiallyCollected.name,
          ],
        )
        .get();
    return [for (final doc in snapshot.docs) _fromDocument(doc.id, doc.data())];
  }

  @override
  Future<List<DonationModel>> listAll() async {
    final snapshot = await _donations.get();
    return [for (final doc in snapshot.docs) _fromDocument(doc.id, doc.data())];
  }

  @override
  Future<DonationModel?> getDonationById(String id) async {
    final snapshot = await _donations.doc(id).get();
    final data = snapshot.data();
    return data == null ? null : _fromDocument(id, data);
  }

  @override
  Stream<List<DonationModel>> watchByDonor(String donorUid) {
    return _donations
        .where('donorUid', isEqualTo: donorUid)
        .snapshots()
        .map(
          (s) => [for (final doc in s.docs) _fromDocument(doc.id, doc.data())],
        );
  }

  @override
  Stream<List<DonationModel>> watchAvailable() {
    return _donations
        .where(
          'status',
          whereIn: [
            DonationStatus.available.name,
            DonationStatus.partiallyReserved.name,
            DonationStatus.partiallyCollected.name,
          ],
        )
        .snapshots()
        .map(
          (s) => [for (final doc in s.docs) _fromDocument(doc.id, doc.data())],
        );
  }

  /// The client-writable document fields. No exact address, no donor
  /// contact, no image binaries: `imageRefs` holds references only
  /// (upload is Phase 7), and device photo paths are never persisted.
  Map<String, dynamic> _toDocument(DonationModel d) {
    return {
      'donorUid': d.donorId,
      'donorName': d.donorName,
      'foodName': d.foodName,
      'description': d.notes,
      'category': d.category,
      'totalQuantity': d.quantity,
      'unit': d.unit,
      'divisible': d.divisible,
      'safeUseDeadline': Timestamp.fromDate(d.safeUseDeadline),
      'pickupStart': Timestamp.fromDate(d.pickupStart),
      'pickupEnd': Timestamp.fromDate(d.pickupEnd),
      'generalArea': d.pickupArea,
      'foodType': d.foodInfo?.foodTypeState ?? '',
      'storageMethod': d.foodInfo?.storageMethod ?? '',
      'packagingCondition': d.foodInfo?.packagingCondition ?? '',
      'preparedOrPackedAt': d.foodInfo?.preparedOrPackedAt == null
          ? null
          : Timestamp.fromDate(d.foodInfo!.preparedOrPackedAt!),
      'ingredients': d.foodInfo?.ingredients ?? '',
      'allergens': d.foodInfo?.allergens ?? '',
      'declarationAccepted': d.declarationAccepted,
      'imageRefs': d.imageRefs,
      'status': d.status.name,
      'cancellationReason': d.cancellationReason,
    };
  }

  DonationModel _fromDocument(String id, Map<String, dynamic> data) =>
      donationModelFromFirestoreDocument(id, data);
}

/// Parses a `donations/{id}` document (Phase 5 fields plus the
/// Phase 6 workflow counters, moderation and expiry fields).
/// Shared with the Phase 6 pickup-request repository, which reads
/// donation documents inside its transactions. A document written
/// before the counters existed reads as allocated/reserved/collected
/// 0 with the full quantity remaining.
DonationModel donationModelFromFirestoreDocument(
  String id,
  Map<String, dynamic> data,
) {
  DateTime readDate(String key) {
    final value = data[key];
    if (value is Timestamp) return value.toDate();
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }

  DateTime? readOptionalDate(String key) {
    final value = data[key];
    if (value is Timestamp) return value.toDate();
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }

  final prepared = readOptionalDate('preparedOrPackedAt');
  final foodType = data['foodType'] as String? ?? '';
  final storage = data['storageMethod'] as String? ?? '';
  final packaging = data['packagingCondition'] as String? ?? '';
  return DonationModel(
    id: id,
    donorId: data['donorUid'] as String? ?? '',
    donorName: data['donorName'] as String? ?? '',
    foodName: data['foodName'] as String? ?? '',
    category: data['category'] as String? ?? 'Other',
    quantity: (data['totalQuantity'] as num?)?.toDouble() ?? 0,
    unit: data['unit'] as String? ?? 'portions',
    safeUseDeadline: readDate('safeUseDeadline'),
    pickupStart: readDate('pickupStart'),
    pickupEnd: readDate('pickupEnd'),
    pickupArea: data['generalArea'] as String? ?? '',
    notes: data['description'] as String? ?? '',
    status: DonationStatusX.parse(data['status']),
    createdAt: readDate('createdAt'),
    updatedAt: readDate('updatedAt'),
    divisible: data['divisible'] as bool? ?? false,
    foodInfo: (foodType.isEmpty && storage.isEmpty && packaging.isEmpty)
        ? null
        : FoodInfo(
            foodTypeState: foodType,
            storageMethod: storage,
            packagingCondition: packaging,
            preparedOrPackedAt: prepared,
            ingredients: data['ingredients'] as String? ?? '',
            allergens: data['allergens'] as String? ?? '',
          ),
    declarationAccepted: data['declarationAccepted'] as bool? ?? false,
    cancellationReason: data['cancellationReason'] as String? ?? '',
    imageRefs: [for (final r in (data['imageRefs'] as List? ?? const [])) '$r'],
    expiredAt: readOptionalDate('expiredAt'),
    moderationReason: data['moderationReason'] as String? ?? '',
    statusBeforeReview: data['statusBeforeReview'] == null
        ? null
        : DonationStatusX.parse(data['statusBeforeReview']),
    cancelledByAdmin: data['cancelledByAdmin'] as bool? ?? false,
    allocatedQuantity: (data['allocatedQuantity'] as num?)?.toDouble() ?? 0,
    reservedQuantity: (data['reservedQuantity'] as num?)?.toDouble() ?? 0,
    collectedQuantity: (data['collectedQuantity'] as num?)?.toDouble() ?? 0,
    remainingQuantity:
        (data['remainingQuantity'] as num?)?.toDouble() ??
        (((data['totalQuantity'] as num?)?.toDouble() ?? 0) -
            ((data['allocatedQuantity'] as num?)?.toDouble() ?? 0)),
  );
}
