import 'package:flutter/foundation.dart';

import '../core/utils/validators.dart';
import '../models/donation_history_model.dart';
import '../models/donation_model.dart';
import '../models/ngo_request_stage.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import '../repositories/donation_repository.dart';
import '../repositories/local_auth_repository.dart';
import '../repositories/pickup_request_repository.dart';

/// Central donor state for Phase 1.
///
/// Holds the in-memory repositories, the signed-in donor, and the
/// history log. All SRS business rules live here (not in the UI), so
/// Phase 2 can keep the same rules behind Firestore repositories.
///
/// A single shared instance is used by the app ([instance]); tests
/// create their own [DonorState] with fresh repositories.
class DonorState extends ChangeNotifier {
  DonorState({
    LocalAuthRepository? auth,
    DonationRepository? donations,
    PickupRequestRepository? requests,
    bool seed = true,
  }) : auth = auth ?? InMemoryLocalAuthRepository(),
       donationRepository = donations ?? InMemoryDonationRepository(),
       requestRepository = requests ?? InMemoryPickupRequestRepository() {
    if (seed) {
      _seedSampleData();
    }
  }

  static final DonorState instance = DonorState();

  final LocalAuthRepository auth;
  final DonationRepository donationRepository;
  final PickupRequestRepository requestRepository;

  final List<DonationHistoryModel> _history = <DonationHistoryModel>[];
  int _idCounter = 0;

  UserModel? get currentDonor => auth.currentUser;

  /// Re-notify listeners after a change made through a repository
  /// directly (for example a profile update in [LocalAuthRepository]).
  void refresh() => notifyListeners();

  List<DonationHistoryModel> get history =>
      List<DonationHistoryModel>.unmodifiable(_history);

  String _nextId(String prefix) {
    _idCounter++;
    return '$prefix-${DateTime.now().millisecondsSinceEpoch}-$_idCounter';
  }

  void _addHistory({
    required String donationId,
    required String donationName,
    required String eventType,
    required String description,
    DateTime? timestamp,
  }) {
    _history.add(
      DonationHistoryModel(
        id: _nextId('hist'),
        donationId: donationId,
        donationName: donationName,
        eventType: eventType,
        description: description,
        timestamp: timestamp ?? DateTime.now(),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Sample data (clearly labelled; in-memory only, dates relative to
  // DateTime.now() so deadlines are not already expired).
  // ------------------------------------------------------------------

  void _seedSampleData() {
    final now = DateTime.now();
    final donor = auth.loginAsSampleDonor();

    DateTime day(int daysFromNow, int hour, [int minute = 0]) {
      final base = now.add(Duration(days: daysFromNow));
      return DateTime(base.year, base.month, base.day, hour, minute);
    }

    final donations = <DonationModel>[
      DonationModel(
        id: 'don-1',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Cooked Rice',
        category: 'Cooked Food',
        quantity: 10,
        unit: 'portions',
        safeUseDeadline: day(1, 18),
        pickupStart: day(0, 17),
        pickupEnd: day(0, 19),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: 'Freshly cooked, packed in clean containers.',
        status: DonationStatus.requested,
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      DonationModel(
        id: 'don-2',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Fresh Bread',
        category: 'Bakery',
        quantity: 25,
        unit: 'pieces',
        safeUseDeadline: day(2, 20),
        pickupStart: day(0, 9),
        pickupEnd: day(0, 12),
        pickupArea: 'G-9 Markaz, Islamabad',
        notes: 'Baked this morning.',
        status: DonationStatus.available,
        createdAt: now.subtract(const Duration(hours: 3)),
        updatedAt: now.subtract(const Duration(hours: 3)),
      ),
      DonationModel(
        id: 'don-3',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Vegetable Biryani',
        category: 'Cooked Food',
        quantity: 15,
        unit: 'portions',
        safeUseDeadline: day(3, 19),
        pickupStart: day(1, 12),
        pickupEnd: day(1, 14),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: 'Mild spices, suitable for children.',
        status: DonationStatus.reserved,
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(hours: 6)),
      ),
      // Historical completed donation (NGO collected and delivered it;
      // the donor does not get collect/deliver buttons — SRS FR-17).
      DonationModel(
        id: 'don-4',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Chicken Curry',
        category: 'Cooked Food',
        quantity: 8,
        unit: 'portions',
        safeUseDeadline: day(-2, 18),
        pickupStart: day(-2, 12),
        pickupEnd: day(-2, 14),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: '',
        status: DonationStatus.delivered,
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
      DonationModel(
        id: 'don-5',
        donorId: donor.id,
        donorName: donor.name,
        foodName: 'Seasonal Fruit Box',
        category: 'Fruits',
        quantity: 5,
        unit: 'boxes',
        safeUseDeadline: day(1, 12),
        pickupStart: day(0, 10),
        pickupEnd: day(0, 13),
        pickupArea: 'I-8 Markaz, Islamabad',
        notes: 'Mixed fruit, some pieces ripening fast.',
        status: DonationStatus.cancelled,
        createdAt: now.subtract(const Duration(days: 1, hours: 4)),
        updatedAt: now.subtract(const Duration(hours: 8)),
      ),
    ];
    for (final d in donations) {
      donationRepository.create(d);
    }

    final requests = <PickupRequestModel>[
      PickupRequestModel(
        id: 'req-1',
        donationId: 'don-1',
        donationName: 'Cooked Rice',
        ngoId: 'ngo-1',
        ngoName: 'Community Kitchen',
        ngoContact: 'community@foodlink.demo',
        requestedQuantity: 6,
        unit: 'portions',
        proposedPickupTime: day(0, 18),
        status: PickupRequestStatus.pending,
        createdAt: now.subtract(const Duration(hours: 2)),
        message: 'We can collect this evening for dinner service.',
      ),
      PickupRequestModel(
        id: 'req-2',
        donationId: 'don-1',
        donationName: 'Cooked Rice',
        ngoId: 'ngo-2',
        ngoName: 'Hope Foundation',
        ngoContact: 'hope@foodlink.demo',
        requestedQuantity: 4,
        unit: 'portions',
        proposedPickupTime: day(0, 18, 30),
        status: PickupRequestStatus.pending,
        createdAt: now.subtract(const Duration(hours: 1)),
        message: 'For our shelter in F-6.',
      ),
      PickupRequestModel(
        id: 'req-3',
        donationId: 'don-3',
        donationName: 'Vegetable Biryani',
        ngoId: 'ngo-3',
        ngoName: 'City Food Bank',
        ngoContact: 'cityfood@foodlink.demo',
        requestedQuantity: 10,
        unit: 'portions',
        proposedPickupTime: day(1, 12, 30),
        status: PickupRequestStatus.approved,
        createdAt: now.subtract(const Duration(hours: 6)),
        message: 'Approved for tomorrow lunch distribution.',
      ),
      PickupRequestModel(
        id: 'req-4',
        donationId: 'don-2',
        donationName: 'Fresh Bread',
        ngoId: 'ngo-2',
        ngoName: 'Hope Foundation',
        ngoContact: 'hope@foodlink.demo',
        requestedQuantity: 10,
        unit: 'pieces',
        proposedPickupTime: day(0, 10),
        status: PickupRequestStatus.rejected,
        createdAt: now.subtract(const Duration(hours: 4)),
        message: 'We asked for too little; will request again later.',
      ),
    ];
    for (final r in requests) {
      requestRepository.create(r);
    }

    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'created',
      description: 'Donation created.',
      timestamp: now.subtract(const Duration(days: 3)),
    );
    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'donationCollected',
      description: 'Collected by Community Kitchen.',
      timestamp: now.subtract(const Duration(days: 2, hours: 2)),
    );
    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'donationDelivered',
      description: 'Delivered by Community Kitchen.',
      timestamp: now.subtract(const Duration(days: 2)),
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'created',
      description: 'Donation created.',
      timestamp: now.subtract(const Duration(hours: 5)),
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'requestReceived',
      description: 'Pickup request received from Community Kitchen.',
      timestamp: now.subtract(const Duration(hours: 2)),
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'requestReceived',
      description: 'Pickup request received from Hope Foundation.',
      timestamp: now.subtract(const Duration(hours: 1)),
    );
    _addHistory(
      donationId: 'don-3',
      donationName: 'Vegetable Biryani',
      eventType: 'requestApproved',
      description: 'Pickup request approved for City Food Bank.',
      timestamp: now.subtract(const Duration(hours: 6)),
    );
    _addHistory(
      donationId: 'don-2',
      donationName: 'Fresh Bread',
      eventType: 'requestRejected',
      description: 'Pickup request rejected for Hope Foundation.',
      timestamp: now.subtract(const Duration(hours: 4)),
    );
    _addHistory(
      donationId: 'don-5',
      donationName: 'Seasonal Fruit Box',
      eventType: 'donationCancelled',
      description: 'Donation cancelled by donor.',
      timestamp: now.subtract(const Duration(hours: 8)),
    );
  }

  // ------------------------------------------------------------------
  // Donor queries
  // ------------------------------------------------------------------

  List<DonationModel> get myDonations {
    final donor = currentDonor;
    if (donor == null) return const <DonationModel>[];
    return donationRepository.getByDonor(donor.id);
  }

  /// Own donations, earliest safe-use deadline first (SRS FR-20).
  List<DonationModel> get myDonationsByDeadline {
    final list = List<DonationModel>.from(myDonations);
    list.sort((a, b) => a.safeUseDeadline.compareTo(b.safeUseDeadline));
    return list;
  }

  /// Eligible donations only (SRS FR-19): not cancelled/reserved and
  /// not expired. Expired Available/Requested donations are excluded.
  List<DonationModel> get eligibleDonations {
    return myDonationsByDeadline
        .where((d) => d.isEligible && !d.isExpired)
        .toList();
  }

  int get totalDonations => myDonations.length;

  int get availableCount =>
      myDonations.where((d) => d.status == DonationStatus.available).length;

  int get completedCount => myDonations
      .where(
        (d) =>
            d.status == DonationStatus.delivered ||
            d.status == DonationStatus.collected,
      )
      .length;

  List<PickupRequestModel> get myRequests {
    final ids = myDonations.map((d) => d.id).toList();
    final list = requestRepository.getByDonorDonations(ids);
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int get pendingRequestCount =>
      myRequests.where((r) => r.status == PickupRequestStatus.pending).length;

  List<PickupRequestModel> requestsFor(String donationId) {
    final list = requestRepository.getByDonation(donationId);
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<DonationHistoryModel> get sortedHistory {
    final list = List<DonationHistoryModel>.from(_history);
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  // ------------------------------------------------------------------
  // Donation actions — SRS business rules enforced here.
  // ------------------------------------------------------------------

  DonationModel createDonation({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    String notes = '',
  }) {
    _requireNotSuspended();
    final donor = currentDonor;
    if (donor == null) {
      throw StateError('No donor is signed in.');
    }
    if (foodName.trim().isEmpty) {
      throw ArgumentError('Please enter the food name.');
    }
    if (!foodCategories.contains(category)) {
      throw ArgumentError('Please choose a food category.');
    }
    if (quantity <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }
    if (safeUseDeadline.isBefore(DateTime.now())) {
      throw ArgumentError('Safe-use deadline must be in the future.');
    }
    if (!pickupEnd.isAfter(pickupStart)) {
      throw ArgumentError('Pickup end time must be after the start time.');
    }
    if (pickupArea.trim().isEmpty) {
      throw ArgumentError('Please enter the pickup area or address.');
    }
    final now = DateTime.now();
    final donation = DonationModel(
      id: _nextId('don'),
      donorId: donor.id,
      donorName: donor.name,
      foodName: foodName.trim(),
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea.trim(),
      notes: notes.trim(),
      status: DonationStatus.available,
      createdAt: now,
      updatedAt: now,
    );
    donationRepository.create(donation);
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'created',
      description: 'Donation created.',
    );
    notifyListeners();
    return donation;
  }

  DonationModel updateDonation(
    DonationModel existing, {
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    String notes = '',
  }) {
    _requireNotSuspended();
    if (!existing.status.isEditable) {
      throw StateError(
        'This donation cannot be edited because it is ${existing.status.label}.',
      );
    }
    if (foodName.trim().isEmpty) {
      throw ArgumentError('Please enter the food name.');
    }
    if (quantity <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }
    if (safeUseDeadline.isBefore(DateTime.now())) {
      throw ArgumentError('Safe-use deadline must be in the future.');
    }
    if (!pickupEnd.isAfter(pickupStart)) {
      throw ArgumentError('Pickup end time must be after the start time.');
    }
    final updated = existing.copyWith(
      foodName: foodName.trim(),
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea.trim(),
      notes: notes.trim(),
      updatedAt: DateTime.now(),
    );
    donationRepository.update(updated);
    _addHistory(
      donationId: updated.id,
      donationName: updated.foodName,
      eventType: 'donationUpdated',
      description: 'Donation details updated.',
    );
    notifyListeners();
    return updated;
  }

  void cancelDonation(String donationId) {
    _requireNotSuspended();
    final donation = donationRepository.getById(donationId);
    if (donation == null) {
      throw StateError('Donation not found.');
    }
    if (!donation.status.isEditable) {
      throw StateError(
        'This donation cannot be cancelled because it is ${donation.status.label}.',
      );
    }
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.cancelled,
        updatedAt: DateTime.now(),
      ),
    );
    // Pending requests for a cancelled donation are cancelled too,
    // so their status stays consistent with the donation (FR-23).
    for (final request in requestsFor(donationId)) {
      if (request.status == PickupRequestStatus.pending) {
        requestRepository.update(
          request.copyWith(status: PickupRequestStatus.cancelled),
        );
      }
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationCancelled',
      description: 'Donation cancelled by donor.',
    );
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // Pickup-request decisions — SRS FR-10, FR-22, FR-23, FR-24.
  // ------------------------------------------------------------------

  void approveRequest(String requestId) {
    _requireNotSuspended();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be approved. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (currentDonor != null && donation.donorId != currentDonor!.id) {
      throw StateError(
        'Only the donor who owns this donation can approve its requests.',
      );
    }
    // FR-22: at most one active approved request per donation.
    final alreadyApproved = requestRepository
        .getByDonation(donation.id)
        .any((r) => r.isActiveApproved);
    if (alreadyApproved) {
      throw StateError(
        'This donation already has an approved pickup request. '
        'A donation cannot have more than one active approved request.',
      );
    }
    if (donation.status == DonationStatus.reserved ||
        donation.status == DonationStatus.collected ||
        donation.status == DonationStatus.delivered ||
        donation.status == DonationStatus.cancelled ||
        donation.status == DonationStatus.removed) {
      throw StateError(
        'This donation cannot be approved because it is ${donation.status.label}.',
      );
    }
    if (donation.isExpired) {
      throw StateError(
        'This donation is past its safe-use deadline and cannot be approved.',
      );
    }
    requestRepository.update(
      request.copyWith(status: PickupRequestStatus.approved),
    );
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.reserved,
        updatedAt: DateTime.now(),
      ),
    );
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestApproved',
      description: 'Pickup request approved for ${request.ngoName}.',
    );
    notifyListeners();
  }

  void rejectRequest(String requestId) {
    _requireNotSuspended();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be rejected. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (currentDonor != null && donation.donorId != currentDonor!.id) {
      throw StateError(
        'Only the donor who owns this donation can reject its requests.',
      );
    }
    requestRepository.update(
      request.copyWith(status: PickupRequestStatus.rejected),
    );
    // FR-23: if no approved request remains, the donation goes back
    // to Available (or stays Requested while other requests are pending).
    final others = requestRepository.getByDonation(donation.id);
    final hasApproved = others.any((r) => r.isActiveApproved);
    final hasPending = others.any(
      (r) => r.status == PickupRequestStatus.pending,
    );
    if (!hasApproved) {
      donationRepository.update(
        donation.copyWith(
          status: hasPending
              ? DonationStatus.requested
              : DonationStatus.available,
          updatedAt: DateTime.now(),
        ),
      );
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestRejected',
      description: 'Pickup request rejected for ${request.ngoName}.',
    );
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // NGO queries and actions — shared data, same repositories as the
  // Donor side. The NGO reads the same donation/request lists, so a
  // request created here is the same object the donor sees and
  // approves in the donor Pickup Requests screen (FR-09 / FR-10).
  //
  // NOTE: DonorState now serves all roles. The name is kept so the
  // Phase 1 donor files do not need to change.
  // ------------------------------------------------------------------

  /// Donations any NGO may browse (SRS FR-19 / FR-20): eligible across
  /// ALL donors — not donor-scoped like [eligibleDonations] — earliest
  /// safe-use deadline first.
  List<DonationModel> get ngoAvailableDonations {
    final list = donationRepository
        .getAll()
        .where((d) => d.isEligible && !d.isExpired)
        .toList();
    list.sort((a, b) => a.safeUseDeadline.compareTo(b.safeUseDeadline));
    return list;
  }

  /// The signed-in NGO's own requests, newest first.
  List<PickupRequestModel> get myNgoRequests {
    final ngo = currentDonor;
    if (ngo == null) return const <PickupRequestModel>[];
    final list = requestRepository.getByNgo(ngo.id);
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// Lookup of the NGO (or donor) behind a request, for the donor's
  /// Request Details screen. Returns null if the id is unknown.
  UserModel? userById(String id) {
    final matches = auth.users.where((u) => u.id == id);
    return matches.isEmpty ? null : matches.first;
  }

  /// Browse filter for NGOs (SRS FR-12 / FR-19 / FR-20). Pure function
  /// over [source] so the Browse screen and the tests use one rule:
  /// [query] matches food name, category, area, donor or notes;
  /// [category] / [area] match exactly; [deadlineWithin] keeps
  /// donations whose safe-use deadline falls within that window.
  /// Order of [source] is preserved (earliest deadline first).
  static List<DonationModel> filterNgoDonations(
    List<DonationModel> source, {
    String query = '',
    String? category,
    String? area,
    Duration? deadlineWithin,
    DateTime? now,
  }) {
    final q = query.trim().toLowerCase();
    final reference = now ?? DateTime.now();
    return source.where((d) {
      if (q.isNotEmpty &&
          !d.foodName.toLowerCase().contains(q) &&
          !d.category.toLowerCase().contains(q) &&
          !d.pickupArea.toLowerCase().contains(q) &&
          !d.donorName.toLowerCase().contains(q) &&
          !d.notes.toLowerCase().contains(q)) {
        return false;
      }
      if (category != null && d.category != category) return false;
      if (area != null && d.pickupArea != area) return false;
      if (deadlineWithin != null &&
          d.safeUseDeadline.isAfter(reference.add(deadlineWithin))) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Distinct pickup areas among the donations NGOs can browse, for
  /// the location filter.
  List<String> get ngoPickupAreas {
    final areas = ngoAvailableDonations.map((d) => d.pickupArea).toSet()
      ..removeWhere((a) => a.trim().isEmpty);
    return areas.toList()..sort();
  }

  /// Where a request stands in the full workflow. Approved requests
  /// take their Collected / Delivered stage from the donation, which
  /// is where collection and delivery are recorded.
  NgoRequestStage requestStage(PickupRequestModel request) {
    switch (request.status) {
      case PickupRequestStatus.pending:
        return NgoRequestStage.pending;
      case PickupRequestStatus.rejected:
        return NgoRequestStage.rejected;
      case PickupRequestStatus.cancelled:
        return NgoRequestStage.cancelled;
      case PickupRequestStatus.approved:
        final donation = donationRepository.getById(request.donationId);
        if (donation?.status == DonationStatus.delivered) {
          return NgoRequestStage.delivered;
        }
        if (donation?.status == DonationStatus.collected) {
          return NgoRequestStage.collected;
        }
        return NgoRequestStage.approved;
    }
  }

  /// The signed-in NGO's open (pending or approved) request for a
  /// donation, if any. Used to show "Request Submitted" instead of a
  /// second request button.
  PickupRequestModel? myOpenRequestFor(String donationId) {
    for (final r in myNgoRequests) {
      if (r.donationId == donationId &&
          (r.status == PickupRequestStatus.pending ||
              r.status == PickupRequestStatus.approved)) {
        return r;
      }
    }
    return null;
  }

  int _ngoStageCount(NgoRequestStage stage) =>
      myNgoRequests.where((r) => requestStage(r) == stage).length;

  int get ngoPendingCount => _ngoStageCount(NgoRequestStage.pending);
  int get ngoApprovedCount => _ngoStageCount(NgoRequestStage.approved);
  int get ngoCollectedCount => _ngoStageCount(NgoRequestStage.collected);
  int get ngoDeliveredCount => _ngoStageCount(NgoRequestStage.delivered);
  int get ngoRejectedCount => _ngoStageCount(NgoRequestStage.rejected);
  int get ngoCancelledCount => _ngoStageCount(NgoRequestStage.cancelled);

  /// Current requests: pending, approved (awaiting collection) or
  /// collected (awaiting delivery), newest first.
  List<PickupRequestModel> get ngoActiveRequests =>
      myNgoRequests.where((r) => requestStage(r).isActive).toList();

  /// Previous requests with a final status: delivered, rejected or
  /// cancelled, newest first.
  List<PickupRequestModel> get ngoPastRequests =>
      myNgoRequests.where((r) => requestStage(r).isFinal).toList();

  UserModel _requireNgo() {
    _requireNotSuspended();
    final ngo = currentDonor;
    if (ngo == null || ngo.role != 'NGO') {
      throw StateError('Please sign in with an NGO account.');
    }
    return ngo;
  }

  /// Loads a request and checks it belongs to the signed-in NGO, so
  /// only the requesting NGO can cancel / collect / deliver it.
  PickupRequestModel _requireOwnRequest(UserModel ngo, String requestId) {
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (request.ngoId != ngo.id) {
      throw StateError('You can only update your own pickup requests.');
    }
    return request;
  }

  /// NGO requests a pickup for a donation (SRS FR-13 / FR-14).
  ///
  /// [quantity] defaults to the whole donation and may not exceed it.
  /// [proposedPickupTime] defaults to the start of the donor's pickup
  /// window; an explicit time must not be in the past or after the
  /// safe-use deadline. The request is created in the shared
  /// [requestRepository] with the signed-in NGO's real id, name and
  /// contact, so it appears in the donor's Pickup Requests screen and
  /// the Admin monitoring screens immediately. An Available donation
  /// becomes Requested.
  PickupRequestModel requestPickup(
    String donationId, {
    double? quantity,
    DateTime? proposedPickupTime,
    String message = '',
  }) {
    final ngo = _requireNgo();
    final donation = donationRepository.getById(donationId);
    // Eligible means Available or Requested and not expired: several
    // NGOs may hold pending requests for one donation, and only an
    // approval reserves it. Cancelled, removed, reserved, collected,
    // delivered and expired donations cannot receive new requests.
    if (donation == null || !donation.isEligible) {
      throw StateError('This donation is no longer available.');
    }
    final alreadyRequested = requestRepository
        .getByNgo(ngo.id)
        .any(
          (r) =>
              r.donationId == donationId &&
              (r.status == PickupRequestStatus.pending ||
                  r.status == PickupRequestStatus.approved),
        );
    if (alreadyRequested) {
      throw StateError('You have already requested this donation.');
    }
    final requested = quantity ?? donation.quantity;
    if (!requested.isFinite || requested <= 0) {
      throw ArgumentError('Requested quantity must be greater than zero.');
    }
    if (requested > donation.quantity) {
      throw ArgumentError(
        'Requested quantity cannot be more than the available '
        '${_quantityText(donation.quantity)} ${donation.unit}.',
      );
    }
    final pickupTime = proposedPickupTime ?? donation.pickupStart;
    if (proposedPickupTime != null) {
      final now = DateTime.now();
      if (proposedPickupTime.isBefore(
        now.subtract(const Duration(minutes: 5)),
      )) {
        throw ArgumentError('Proposed pickup time cannot be in the past.');
      }
      if (proposedPickupTime.isAfter(donation.safeUseDeadline)) {
        throw ArgumentError(
          'Proposed pickup time must be before the safe-use deadline.',
        );
      }
    }
    final note = message.trim();
    if (note.length > 300) {
      throw ArgumentError('Message must be 300 characters or fewer.');
    }
    final request = PickupRequestModel(
      id: _nextId('req'),
      donationId: donation.id,
      donationName: donation.foodName,
      ngoId: ngo.id,
      ngoName: ngo.name,
      ngoContact: ngo.phone.isEmpty ? ngo.email : '${ngo.email} • ${ngo.phone}',
      requestedQuantity: requested,
      unit: donation.unit,
      proposedPickupTime: pickupTime,
      status: PickupRequestStatus.pending,
      createdAt: DateTime.now(),
      message: note.isEmpty ? 'Pickup requested by ${ngo.name}.' : note,
    );
    requestRepository.create(request);
    if (donation.status == DonationStatus.available) {
      donationRepository.update(
        donation.copyWith(
          status: DonationStatus.requested,
          updatedAt: DateTime.now(),
        ),
      );
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestReceived',
      description: 'Pickup request received from ${ngo.name}.',
    );
    notifyListeners();
    return request;
  }

  static String _quantityText(double value) =>
      value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();

  /// NGO cancels its own pending request (SRS FR-15). A Requested
  /// donation with no other pending request returns to Available.
  void cancelPickupRequest(String requestId) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be cancelled. This request is ${request.status.label}.',
      );
    }
    requestRepository.update(
      request.copyWith(status: PickupRequestStatus.cancelled),
    );
    final donation = donationRepository.getById(request.donationId);
    if (donation != null && donation.status == DonationStatus.requested) {
      final stillPending = requestRepository
          .getByDonation(donation.id)
          .any((r) => r.status == PickupRequestStatus.pending);
      if (!stillPending) {
        donationRepository.update(
          donation.copyWith(
            status: DonationStatus.available,
            updatedAt: DateTime.now(),
          ),
        );
      }
    }
    _addHistory(
      donationId: request.donationId,
      donationName: request.donationName,
      eventType: 'requestCancelled',
      description: 'Pickup request cancelled by ${ngo.name}.',
    );
    notifyListeners();
  }

  /// The requesting NGO marks its approved pickup as Collected
  /// (SRS FR-17). The donation moves Reserved → Collected. Food past
  /// its safe-use deadline must not be collected.
  void markRequestCollected(String requestId) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.status != PickupRequestStatus.approved) {
      throw StateError(
        'Only an approved request can be marked as collected. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (donation.status == DonationStatus.collected ||
        donation.status == DonationStatus.delivered) {
      throw StateError('This donation has already been collected.');
    }
    if (donation.status != DonationStatus.reserved) {
      throw StateError(
        'This donation cannot be collected because it is ${donation.status.label}.',
      );
    }
    if (donation.safeUseDeadline.isBefore(DateTime.now())) {
      throw StateError(
        'This food is past its safe-use deadline and must not be collected.',
      );
    }
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.collected,
        updatedAt: DateTime.now(),
      ),
    );
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationCollected',
      description: 'Collected by ${ngo.name}.',
    );
    notifyListeners();
  }

  /// The requesting NGO marks a collected donation as Delivered
  /// (SRS FR-18). The donation moves Collected → Delivered.
  void markRequestDelivered(String requestId) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.status != PickupRequestStatus.approved) {
      throw StateError(
        'Only an approved request can be marked as delivered. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (donation.status == DonationStatus.delivered) {
      throw StateError('This donation has already been delivered.');
    }
    if (donation.status != DonationStatus.collected) {
      throw StateError(
        'Mark the donation as collected before marking it as delivered.',
      );
    }
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.delivered,
        updatedAt: DateTime.now(),
      ),
    );
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationDelivered',
      description: 'Delivered by ${ngo.name}.',
    );
    notifyListeners();
  }

  /// NGO profile editing (SRS FR-04 for NGOs). [phone] is optional for
  /// backward compatibility; when given it must be a valid number.
  void updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
    String? phone,
  }) {
    _requireNotSuspended();
    if (phone != null) {
      final error = Validators.validatePhoneNumber(phone);
      if (error != null) {
        throw StateError(error);
      }
    }
    auth.updateNgoProfile(
      fullName: fullName,
      description: description,
      workingArea: workingArea,
      communitiesServed: communitiesServed,
    );
    final ngo = currentDonor;
    if (ngo != null && phone != null) {
      auth.updateUser(ngo.copyWith(phone: phone.trim()));
    }
    if (ngo != null) {
      _addHistory(
        donationId: '',
        donationName: ngo.name,
        eventType: 'profileUpdated',
        description: 'NGO profile updated.',
      );
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // Admin queries and actions.
  // ------------------------------------------------------------------

  /// Admin summary counts, computed live from the shared data
  /// (replaces the hardcoded values in the original dashboard).
  int get totalUsers => auth.users.length;

  int get totalDonationCount => donationRepository.getAll().length;

  int get totalPendingRequestCount => requestRepository
      .getAll()
      .where((r) => r.status == PickupRequestStatus.pending)
      .length;

  /// Collected + delivered donations (same definition as the
  /// original repository's completed-donations count).
  int get totalCollectedCount => donationRepository
      .getAll()
      .where(
        (d) =>
            d.status == DonationStatus.collected ||
            d.status == DonationStatus.delivered,
      )
      .length;

  /// All users (admin views).
  List<UserModel> get allUsers => auth.users;

  /// All donations, newest first (admin views).
  List<DonationModel> get allDonations {
    final list = List<DonationModel>.from(donationRepository.getAll());
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// All pickup requests, newest first (admin views).
  List<PickupRequestModel> get allRequests {
    final list = List<PickupRequestModel>.from(requestRepository.getAll());
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int get totalDonors =>
      auth.users.where((u) => u.role == 'Donor').length;

  int get totalNgos => auth.users.where((u) => u.role == 'NGO').length;

  int get activeUserCount =>
      auth.users.where((u) => u.status == AccountStatus.active).length;

  int get suspendedUserCount =>
      auth.users.where((u) => u.status == AccountStatus.suspended).length;

  int donationCountByStatus(DonationStatus status) =>
      donationRepository.getAll().where((d) => d.status == status).length;

  int requestCountByStatus(PickupRequestStatus status) =>
      requestRepository.getAll().where((r) => r.status == status).length;

  void _requireAdmin() {
    if (currentDonor?.role != 'Admin') {
      throw StateError('Only an administrator can perform this action.');
    }
  }

  void _requireNotSuspended() {
    if (currentDonor?.status == AccountStatus.suspended) {
      throw StateError('Your account is suspended.');
    }
  }

  /// Suspend a user account. Only an admin may do this; an admin
  /// cannot suspend their own account or the only active admin.
  void suspendUser(String userId) {
    _requireAdmin();
    final target = auth.getUserById(userId);
    if (target == null) {
      throw StateError('User not found.');
    }
    if (userId == currentDonor!.id) {
      throw StateError('You cannot suspend your own account.');
    }
    if (target.role == 'Admin' &&
        !auth.users.any(
          (u) =>
              u.role == 'Admin' &&
              u.status == AccountStatus.active &&
              u.id != userId,
        )) {
      throw StateError('Cannot suspend the only administrator account.');
    }
    if (target.status != AccountStatus.active) {
      throw StateError('Only an active account can be suspended.');
    }
    auth.updateUser(target.copyWith(status: AccountStatus.suspended));
    notifyListeners();
  }

  /// Reactivate a suspended user account. Only an admin may do this.
  void activateUser(String userId) {
    _requireAdmin();
    final target = auth.getUserById(userId);
    if (target == null) {
      throw StateError('User not found.');
    }
    if (target.status != AccountStatus.suspended) {
      throw StateError('Only a suspended account can be activated.');
    }
    auth.updateUser(target.copyWith(status: AccountStatus.active));
    notifyListeners();
  }

  /// Remove a donation listing. Only an admin may do this. Reserved,
  /// collected and delivered donations cannot be removed; cancelled
  /// and already-removed listings are rejected with their own
  /// messages. Pending requests for the donation are cancelled.
  void removeDonation(String donationId) {
    _requireAdmin();
    final donation = donationRepository.getById(donationId);
    if (donation == null) {
      throw StateError('Donation not found.');
    }
    if (donation.status == DonationStatus.reserved ||
        donation.status == DonationStatus.collected ||
        donation.status == DonationStatus.delivered) {
      throw StateError(
        'This donation cannot be removed because it is ${donation.status.label}.',
      );
    }
    if (donation.status == DonationStatus.cancelled) {
      throw StateError('This listing has already been cancelled.');
    }
    if (donation.status == DonationStatus.removed) {
      throw StateError('This listing has already been removed.');
    }
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.removed,
        updatedAt: DateTime.now(),
      ),
    );
    for (final request in requestsFor(donationId)) {
      if (request.status == PickupRequestStatus.pending) {
        requestRepository.update(
          request.copyWith(status: PickupRequestStatus.cancelled),
        );
      }
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationRemoved',
      description: 'Donation removed by admin.',
    );
    notifyListeners();
  }

  /// Update the signed-in admin's own profile.
  UserModel updateAdminProfile({
    required String name,
    required String phone,
  }) {
    _requireAdmin();
    final updated = auth.updateProfile(name: name, phone: phone);
    notifyListeners();
    return updated;
  }

  /// Create an admin account. Only a signed-in Admin may do this.
  /// The new admin is NOT signed in automatically.
  void createAdminAccount({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) {
    if (currentDonor?.role != 'Admin') {
      throw StateError('Only an administrator can create admin accounts.');
    }
    if (fullName.trim().isEmpty ||
        email.trim().isEmpty ||
        phone.trim().isEmpty ||
        password.isEmpty) {
      throw StateError('Please complete all required fields.');
    }
    if (password.length < 8) {
      throw ArgumentError('Password must be at least 8 characters.');
    }
    final cleanEmail = email.trim().toLowerCase();
    if (auth.users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw StateError('An account with this email already exists.');
    }
    final admin = UserModel(
      id: 'admin-${DateTime.now().millisecondsSinceEpoch}',
      name: fullName.trim(),
      email: cleanEmail,
      phone: phone.trim(),
      role: 'Admin',
      password: password,
    );
    // register() cannot create Admins, so the account is added
    // through the repository's addUser path (same user list).
    auth.addUser(admin);
    notifyListeners();
  }
}
