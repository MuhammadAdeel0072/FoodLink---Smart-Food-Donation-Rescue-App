import '../models/donation_model.dart';

/// Synchronous in-memory cache contract [DonorState] reads through.
///
/// The state layer and every screen read donations synchronously
/// (DEC-08: DonorState singleton), so the cache stays synchronous.
/// Durable persistence is the asynchronous [DonationStore] below;
/// [DonorState] writes through to it and merges its reads back into
/// this cache. In production the store is Firestore
/// (`FirestoreDonationRepository`); in tests it is
/// [InMemoryDonationRepository], which implements both contracts.
abstract class DonationRepository {
  List<DonationModel> getAll();
  List<DonationModel> getByDonor(String donorId);
  DonationModel? getById(String id);
  DonationModel create(DonationModel donation);
  DonationModel update(DonationModel donation);
  void replace(DonationModel donation);
}

/// Asynchronous durable donation store (Phase 5).
///
/// Every write names its [actorUid] and ownership is enforced here,
/// in the repository, as well as in `firestore.rules`: a donor can
/// create donations only as themselves and can edit, publish or
/// cancel only their own. Violations throw [StateError] — they are
/// never silently ignored.
abstract class DonationStore {
  /// Persists a new [donation]. Throws when
  /// `donation.donorId != actorUid` or the ID already exists.
  Future<DonationModel> createDonation(
    DonationModel donation, {
    required String actorUid,
  });

  /// Persists an edited [donation] (including publish/cancel status
  /// changes the owner may make). Throws when the stored donation
  /// belongs to another donor, does not exist, or the status change
  /// is not an owner-permitted transition.
  Future<DonationModel> updateDonation(
    DonationModel donation, {
    required String actorUid,
  });

  /// Cancels the owner's donation with [reason]. Throws when the
  /// donation belongs to another donor or is not in a cancellable
  /// (draft/available) status.
  Future<DonationModel> cancelDonation(
    String donationId, {
    required String actorUid,
    required String reason,
  });

  /// The donor's own donations, all statuses.
  Future<List<DonationModel>> listByDonor(String donorUid);

  /// Donations open to NGO browsing (available / partially reserved /
  /// partially collected). Eligibility (deadline, remaining quantity)
  /// is applied by the state layer on top of this.
  Future<List<DonationModel>> listAvailable();

  /// Every donation (admin monitoring; rules restrict this read to
  /// admins in Firestore).
  Future<List<DonationModel>> listAll();

  Future<DonationModel?> getDonationById(String id);

  Stream<List<DonationModel>> watchByDonor(String donorUid);
  Stream<List<DonationModel>> watchAvailable();
}

/// Owner-permitted status transitions for a client write (Phase 5).
/// Allocation-driven transitions (reserved / collected / completed)
/// and moderation (under review) belong to the trusted backend
/// (Phase 6 / admin path) and are refused here and in the rules.
bool isOwnerDonationTransition(DonationStatus from, DonationStatus to) {
  if (from == to) return from.isEditable;
  return (from == DonationStatus.draft && to == DonationStatus.available) ||
      (from.isEditable && to == DonationStatus.cancelled);
}

/// In-memory implementation: the test fake for [DonationStore] and
/// the synchronous cache [DonorState] reads through. Data lives only
/// for the lifetime of the app run — it does NOT persist after
/// restart. Production uses `FirestoreDonationRepository` as the
/// store; this class is never the production store.
class InMemoryDonationRepository implements DonationRepository, DonationStore {
  InMemoryDonationRepository({List<DonationModel>? seed})
    : _donations = List<DonationModel>.from(seed ?? const <DonationModel>[]);

  final List<DonationModel> _donations;

  @override
  List<DonationModel> getAll() => List<DonationModel>.unmodifiable(_donations);

  @override
  List<DonationModel> getByDonor(String donorId) {
    return _donations.where((d) => d.donorId == donorId).toList();
  }

  @override
  DonationModel? getById(String id) {
    final matches = _donations.where((d) => d.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  @override
  DonationModel create(DonationModel donation) {
    _donations.add(donation);
    return donation;
  }

  @override
  DonationModel update(DonationModel donation) {
    final index = _donations.indexWhere((d) => d.id == donation.id);
    if (index < 0) {
      throw StateError('Donation not found.');
    }
    _donations[index] = donation;
    return donation;
  }

  @override
  void replace(DonationModel donation) => update(donation);

  /// Drops every cached donation (sign-out / user change, Phase 8).
  void clear() => _donations.clear();

  // ---- DonationStore (async, ownership-checked) ----

  @override
  Future<DonationModel> createDonation(
    DonationModel donation, {
    required String actorUid,
  }) async {
    if (donation.donorId != actorUid) {
      throw StateError('A donor can only create donations as themselves.');
    }
    if (getById(donation.id) != null) {
      throw StateError('A donation with this ID already exists.');
    }
    // Phase 6: workflow counters start at zero with the full
    // quantity remaining, whatever the caller put on the model.
    return create(
      donation.copyWith(
        allocatedQuantity: 0,
        reservedQuantity: 0,
        collectedQuantity: 0,
        remainingQuantity: donation.quantity,
        clearExpiredAt: true,
        moderationReason: '',
        clearStatusBeforeReview: true,
        cancelledByAdmin: false,
      ),
    );
  }

  @override
  Future<DonationModel> updateDonation(
    DonationModel donation, {
    required String actorUid,
  }) async {
    final existing = getById(donation.id);
    if (existing == null) throw StateError('Donation not found.');
    if (existing.donorId != actorUid || donation.donorId != actorUid) {
      throw StateError('Only the donor who owns this donation can edit it.');
    }
    if (!isOwnerDonationTransition(existing.status, donation.status)) {
      throw StateError(
        'This donation cannot be changed from '
        '${existing.status.label} to ${donation.status.label}.',
      );
    }
    // Phase 6: an owner edit never overwrites workflow counters or
    // moderation state with model defaults. Remaining is recomputed
    // from the (possibly edited) total minus what is allocated.
    final remaining = donation.quantity - existing.allocatedQuantity;
    return update(
      donation.copyWith(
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
      ),
    );
  }

  @override
  Future<DonationModel> cancelDonation(
    String donationId, {
    required String actorUid,
    required String reason,
  }) async {
    final existing = getById(donationId);
    if (existing == null) throw StateError('Donation not found.');
    if (existing.donorId != actorUid) {
      throw StateError('Only the donor who owns this donation can cancel it.');
    }
    if (!existing.status.isEditable) {
      throw StateError(
        'This donation cannot be cancelled because it is '
        '${existing.status.label}.',
      );
    }
    return update(
      existing.copyWith(
        status: DonationStatus.cancelled,
        cancellationReason: reason,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<List<DonationModel>> listByDonor(String donorUid) async =>
      getByDonor(donorUid);

  @override
  Future<List<DonationModel>> listAvailable() async =>
      _donations.where((d) => d.status.isOpen).toList();

  @override
  Future<List<DonationModel>> listAll() async => getAll();

  @override
  Future<DonationModel?> getDonationById(String id) async => getById(id);

  @override
  Stream<List<DonationModel>> watchByDonor(String donorUid) async* {
    yield await listByDonor(donorUid);
  }

  @override
  Stream<List<DonationModel>> watchAvailable() async* {
    yield await listAvailable();
  }
}
