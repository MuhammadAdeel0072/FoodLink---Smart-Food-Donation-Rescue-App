import 'package:flutter/foundation.dart';

import '../core/utils/validators.dart';
import '../models/audit_log_model.dart';
import '../models/donation_history_model.dart';
import '../models/donation_model.dart';
import '../models/food_info.dart';
import '../models/issue_report_model.dart';
import '../models/ngo_verification_model.dart';
import '../models/ngo_request_stage.dart';
import '../models/notification_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import '../repositories/donation_repository.dart';
import '../repositories/local_auth_repository.dart';
import '../repositories/pickup_request_repository.dart';

part 'admin_workflow.dart';
part 'ngo_workflow.dart';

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
  final List<NotificationModel> _notifications = <NotificationModel>[];

  /// NGO verification information by NGO id (SRS FR-21 – FR-25).
  final Map<String, NgoVerificationRecord> _verifications =
      <String, NgoVerificationRecord>{};

  /// Issue reports (SRS FR-60), oldest first.
  final List<IssueReportModel> _issueReports = <IssueReportModel>[];

  /// Append-only audit trail (SRS FR-68, BR-16). In-memory prototype
  /// only: not tamper-proof and not server-enforced.
  final List<AuditLogEntry> _auditLog = <AuditLogEntry>[];
  int _idCounter = 0;

  /// Notifies listeners from the NGO workflow part (the extension cannot
  /// call the protected [notifyListeners] directly).
  void _changed() => notifyListeners();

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
    String? actorName,
    String fromStatus = '',
    String toStatus = '',
    String reason = '',
    String requestId = '',
    String accountId = '',
    AuditTargetType? auditTarget,
  }) {
    final when = timestamp ?? DateTime.now();
    final actor = actorName ?? currentDonor?.name ?? '';
    // Every history event is also an audit entry (FR-39, FR-68).
    final target =
        auditTarget ??
        (requestId.isNotEmpty
            ? AuditTargetType.request
            : donationId.isNotEmpty
            ? AuditTargetType.donation
            : AuditTargetType.account);
    _audit(
      action: eventType,
      targetType: target,
      targetId: requestId.isNotEmpty
          ? requestId
          : donationId.isNotEmpty
          ? donationId
          : (accountId.isNotEmpty ? accountId : currentDonor?.id ?? ''),
      targetLabel: donationName,
      fromState: fromStatus,
      toState: toStatus,
      reason: reason,
      timestamp: when,
      actorName: actor,
    );
    _history.add(
      DonationHistoryModel(
        id: _nextId('hist'),
        donationId: donationId,
        donationName: donationName,
        eventType: eventType,
        description: description,
        timestamp: when,
        actorName: actor,
        fromStatus: fromStatus,
        toStatus: toStatus,
        reason: reason,
        requestId: requestId,
      ),
    );
  }

  /// Records an in-app notification (SRS FR-55). Called after the state
  /// change it reports, and never allowed to undo it (FR-58). Callers
  /// must keep [title] and [body] free of addresses, phone numbers and
  /// pickup instructions (FR-59).
  void _notify({
    required String recipientId,
    required String type,
    required String title,
    required String body,
    String donationId = '',
    String requestId = '',
    DateTime? createdAt,
  }) {
    if (recipientId.isEmpty) return;
    try {
      _notifications.add(
        NotificationModel(
          id: _nextId('ntf'),
          recipientId: recipientId,
          type: type,
          title: title,
          body: body,
          createdAt: createdAt ?? DateTime.now(),
          relatedDonationId: donationId,
          relatedRequestId: requestId,
        ),
      );
    } catch (_) {
      // FR-58: a notification failure never reverses the transaction.
    }
  }

  // ------------------------------------------------------------------
  // Notifications — SRS FR-55, FR-57.
  // ------------------------------------------------------------------

  /// Notifications for [userId], newest first.
  List<NotificationModel> notificationsFor(String userId) {
    // Newest first; notifications created in the same instant keep the
    // order they were raised in (latest first).
    final indexed = <(int, NotificationModel)>[
      for (var i = 0; i < _notifications.length; i++)
        if (_notifications[i].recipientId == userId) (i, _notifications[i]),
    ];
    indexed.sort((a, b) {
      final byTime = b.$2.createdAt.compareTo(a.$2.createdAt);
      return byTime != 0 ? byTime : b.$1.compareTo(a.$1);
    });
    return [for (final (_, n) in indexed) n];
  }

  /// The signed-in user's notifications, newest first.
  List<NotificationModel> get myNotifications {
    final user = currentDonor;
    return user == null
        ? const <NotificationModel>[]
        : notificationsFor(user.id);
  }

  int get unreadNotificationCount =>
      myNotifications.where((n) => !n.isRead).length;

  /// Marks one of the signed-in user's notifications as read. A user can
  /// only change the read state of their own notifications.
  void markNotificationRead(String notificationId) {
    final user = currentDonor;
    final index = _notifications.indexWhere((n) => n.id == notificationId);
    if (index < 0) {
      throw StateError('Notification not found.');
    }
    final notification = _notifications[index];
    if (user == null || notification.recipientId != user.id) {
      throw StateError('You can only update your own notifications.');
    }
    if (notification.isRead) return;
    _notifications[index] = notification.markedRead(DateTime.now());
    notifyListeners();
  }

  void markAllNotificationsRead() {
    final user = currentDonor;
    if (user == null) return;
    final now = DateTime.now();
    var changed = false;
    for (var i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      if (n.recipientId == user.id && !n.isRead) {
        _notifications[i] = n.markedRead(now);
        changed = true;
      }
    }
    if (changed) notifyListeners();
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
        // Open listings' windows end tomorrow so the sample data stays
        // valid (BR-01: window ends in the future) at any time of day.
        pickupEnd: day(1, 12),
        pickupArea: 'F-7 Markaz, Islamabad',
        notes: 'Freshly cooked, packed in clean containers.',
        status: DonationStatus.requested,
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Cooked, still warm',
          storageMethod: 'Kept covered at room temperature',
          packagingCondition: 'Sealed food-grade containers',
          preparedOrPackedAt: now.subtract(const Duration(hours: 4)),
          ingredients: 'Rice, oil, salt',
          allergens: 'None known',
        ),
        declarationAccepted: true,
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
        pickupEnd: day(1, 12),
        pickupArea: 'G-9 Markaz, Islamabad',
        notes: 'Baked this morning.',
        status: DonationStatus.available,
        divisible: true,
        foodInfo: FoodInfo(
          foodTypeState: 'Baked bread loaves',
          storageMethod: 'Room temperature, dry shelf',
          packagingCondition: 'Paper bags, unopened',
          preparedOrPackedAt: now.subtract(const Duration(hours: 6)),
          ingredients: 'Wheat flour, yeast, salt',
          allergens: 'Gluten (wheat)',
        ),
        declarationAccepted: true,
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
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Cooked, chilled',
          storageMethod: 'Refrigerated',
          packagingCondition: 'Sealed foil trays',
          preparedOrPackedAt: now.subtract(const Duration(days: 1)),
          ingredients: 'Rice, mixed vegetables, spices',
          allergens: 'None known',
        ),
        declarationAccepted: true,
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(hours: 6)),
      ),
      // Historical completed donation (NGO collected and delivered it;
      // the donor does not get collect/deliver buttons — SRS FR-43, FR-50).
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
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Cooked, chilled',
          storageMethod: 'Refrigerated',
          packagingCondition: 'Sealed containers',
          preparedOrPackedAt: now.subtract(const Duration(days: 3)),
          ingredients: 'Chicken, onion, tomato, spices',
          allergens: 'None known',
        ),
        declarationAccepted: true,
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
        divisible: false,
        foodInfo: FoodInfo(
          foodTypeState: 'Fresh, uncut fruit',
          storageMethod: 'Cool, shaded room',
          packagingCondition: 'Cardboard boxes',
          preparedOrPackedAt: now.subtract(const Duration(days: 1, hours: 5)),
          ingredients: 'Mixed seasonal fruit',
          allergens: 'None known',
        ),
        declarationAccepted: true,
        cancellationReason: 'The fruit ripened faster than expected.',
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
        confirmedPickupTime: day(1, 12, 30),
        pickupInstructions:
            'Demo only: side gate of the community hall, F-7 Markaz. '
            'Ask for the kitchen manager.',
        // Demo scenario (SRS FR-47): the NGO side has no reschedule
        // screen yet, so a proposal from City Food Bank is seeded for the
        // donor to accept or decline.
        rescheduleProposal: RescheduleProposal(
          proposedTime: day(1, 15),
          proposedByRole: 'NGO',
          proposedById: 'ngo-3',
          proposedByName: 'City Food Bank',
          createdAt: now.subtract(const Duration(minutes: 30)),
          reason: 'Our van is booked until the afternoon.',
        ),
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
        decisionReason: 'The bread is already promised to a local school.',
      ),
    ];
    for (final r in requests) {
      requestRepository.create(r);
    }

    _notify(
      recipientId: donor.id,
      type: 'requestReceived',
      title: 'New pickup request',
      body: 'Community Kitchen requested 6 portions of Cooked Rice.',
      donationId: 'don-1',
      requestId: 'req-1',
      createdAt: now.subtract(const Duration(hours: 2)),
    );
    _notify(
      recipientId: donor.id,
      type: 'rescheduleProposed',
      title: 'New pickup time proposed',
      body:
          'City Food Bank proposed a new pickup time for “Vegetable '
          'Biryani”. Open the request to reply.',
      donationId: 'don-3',
      requestId: 'req-3',
      createdAt: now.subtract(const Duration(minutes: 30)),
    );
    _notify(
      recipientId: donor.id,
      type: 'requestReceived',
      title: 'New pickup request',
      body: 'Hope Foundation requested 4 portions of Cooked Rice.',
      donationId: 'don-1',
      requestId: 'req-2',
      createdAt: now.subtract(const Duration(hours: 1)),
    );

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
      actorName: 'Community Kitchen',
      fromStatus: DonationStatus.reserved.label,
      toStatus: DonationStatus.collected.label,
    );
    _addHistory(
      donationId: 'don-4',
      donationName: 'Chicken Curry',
      eventType: 'donationDelivered',
      description: 'Delivered by Community Kitchen.',
      timestamp: now.subtract(const Duration(days: 2)),
      actorName: 'Community Kitchen',
      fromStatus: DonationStatus.collected.label,
      toStatus: DonationStatus.delivered.label,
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
      requestId: 'req-1',
      description: 'Pickup request received from Community Kitchen.',
      timestamp: now.subtract(const Duration(hours: 2)),
      actorName: 'Community Kitchen',
      fromStatus: DonationStatus.available.label,
      toStatus: DonationStatus.requested.label,
    );
    _addHistory(
      donationId: 'don-1',
      donationName: 'Cooked Rice',
      eventType: 'requestReceived',
      requestId: 'req-2',
      description: 'Pickup request received from Hope Foundation.',
      timestamp: now.subtract(const Duration(hours: 1)),
      actorName: 'Hope Foundation',
    );
    _addHistory(
      donationId: 'don-3',
      donationName: 'Vegetable Biryani',
      eventType: 'requestApproved',
      requestId: 'req-3',
      description: 'Pickup request approved for City Food Bank.',
      timestamp: now.subtract(const Duration(hours: 6)),
    );
    _addHistory(
      donationId: 'don-2',
      donationName: 'Fresh Bread',
      eventType: 'requestRejected',
      description: 'Pickup request rejected for Hope Foundation.',
      timestamp: now.subtract(const Duration(hours: 4)),
      reason: 'The bread is already promised to a local school.',
    );
    _addHistory(
      donationId: 'don-5',
      donationName: 'Seasonal Fruit Box',
      eventType: 'donationCancelled',
      description: 'Donation cancelled by donor.',
      timestamp: now.subtract(const Duration(hours: 8)),
      fromStatus: DonationStatus.available.label,
      toStatus: DonationStatus.cancelled.label,
      reason: 'The fruit ripened faster than expected.',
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

  /// Own donations, earliest safe-use deadline first (SRS FR-28).
  List<DonationModel> get myDonationsByDeadline {
    final list = List<DonationModel>.from(myDonations);
    list.sort((a, b) => a.safeUseDeadline.compareTo(b.safeUseDeadline));
    return list;
  }

  /// Eligible donations only (SRS BR-02): not cancelled/reserved and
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
  // Allocation accounting — SRS FR-34 – FR-37, BR-05 – BR-07, BR-12.
  //
  // Each approved request is one allocation. A non-divisible donation
  // takes at most one allocation, which reserves the whole lot (BR-07).
  // A divisible donation takes several, as long as their quantities fit
  // the donation quantity (BR-06). Collection and distribution are
  // recorded per allocation on the request.
  // ------------------------------------------------------------------

  /// Approved (active) allocations for a donation, oldest first.
  List<PickupRequestModel> activeAllocations(String donationId) {
    final list = requestRepository
        .getByDonation(donationId)
        .where((r) => r.isActiveApproved)
        .toList();
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  /// Whether an allocation has been collected. Records created before
  /// per-allocation collection existed take it from the donation.
  bool isAllocationCollected(PickupRequestModel r, DonationModel d) =>
      r.isCollected ||
      r.isDelivered ||
      r.isRefusedAtCollection ||
      (!d.divisible &&
          (d.status == DonationStatus.collected ||
              d.status == DonationStatus.delivered));

  /// Whether an allocation is finished: distributed, or refused at
  /// collection (SRS FR-49), which closes it without distribution.
  bool isAllocationDelivered(PickupRequestModel r, DonationModel d) =>
      r.isDelivered ||
      r.isRefusedAtCollection ||
      (!d.divisible && d.status == DonationStatus.delivered);

  /// Quantity committed to approved allocations. A non-divisible
  /// donation with an approval is fully committed.
  double allocatedQuantity(DonationModel d) {
    final active = activeAllocations(d.id);
    if (active.isEmpty) return 0;
    if (!d.divisible) return d.quantity;
    final sum = active.fold<double>(0, (s, r) => s + r.requestedQuantity);
    return sum > d.quantity ? d.quantity : sum;
  }

  /// Quantity not yet allocated (SRS FR-34 "remaining").
  double remainingQuantity(DonationModel d) {
    final rest = d.quantity - allocatedQuantity(d);
    return rest < 0 ? 0 : rest;
  }

  /// Total, requested, reserved, collected and still-requestable
  /// quantities for a donation (SRS FR-14, FR-34).
  DonationQuantities quantitiesFor(DonationModel donation) {
    double requested = 0;
    double reserved = 0;
    double collected = 0;
    for (final r in requestRepository.getByDonation(donation.id)) {
      if (r.status == PickupRequestStatus.pending) {
        requested += r.requestedQuantity;
      }
      if (!r.isActiveApproved) continue;
      if (isAllocationCollected(r, donation)) {
        collected += r.collectedQuantity ?? r.requestedQuantity;
      } else {
        reserved += r.requestedQuantity;
      }
    }
    return DonationQuantities(
      total: donation.quantity,
      requested: requested,
      reserved: reserved,
      collected: collected,
      availableToNgos: donation.isEligible ? remainingQuantity(donation) : 0,
    );
  }

  /// SRS §6.3 "Partially Reserved" / "Partially Collected" for a
  /// divisible donation that still has quantity open to NGOs. Derived
  /// from allocations; the stored status enum is unchanged until DEC-12.
  String? partialStageLabel(DonationModel d) {
    if (!d.divisible) return null;
    if (d.status != DonationStatus.available &&
        d.status != DonationStatus.requested) {
      return null;
    }
    final active = activeAllocations(d.id);
    if (active.isEmpty) return null;
    return active.any((r) => isAllocationCollected(r, d))
        ? 'Partially collected'
        : 'Partially reserved';
  }

  /// Whether the donor may still edit or cancel the listing (SRS FR-15):
  /// the status allows it and no allocation has been approved.
  bool canEditOrCancel(DonationModel d) =>
      d.status.isEditable && activeAllocations(d.id).isEmpty;

  /// Largest quantity requested by a pending request, or 0.
  double largestPendingQuantity(String donationId) => requestRepository
      .getByDonation(donationId)
      .where((r) => r.status == PickupRequestStatus.pending)
      .fold<double>(
        0,
        (max, r) => r.requestedQuantity > max ? r.requestedQuantity : max,
      );

  /// The first active allocation, if any.
  PickupRequestModel? approvedRequestFor(String donationId) {
    final active = activeAllocations(donationId);
    return active.isEmpty ? null : active.first;
  }

  /// Whether the pickup for an allocation can still be coordinated:
  /// approved, not yet collected, donation still open.
  bool canCoordinatePickup(PickupRequestModel r) {
    if (r.status != PickupRequestStatus.approved) return false;
    final d = donationRepository.getById(r.donationId);
    if (d == null) return false;
    if (d.status == DonationStatus.cancelled ||
        d.status == DonationStatus.removed) {
      return false;
    }
    return !isAllocationCollected(r, d);
  }

  /// Approved pickups of the signed-in donor that still need the pickup
  /// time and private instructions confirmed (SRS FR-18).
  List<PickupRequestModel> get pickupsAwaitingConfirmation => myRequests
      .where((r) => canCoordinatePickup(r) && !r.isPickupConfirmed)
      .toList();

  /// Pickup-time changes proposed by NGOs that wait for the donor's
  /// reply (SRS FR-47).
  List<PickupRequestModel> get rescheduleProposalsForDonor => myRequests
      .where(
        (r) =>
            canCoordinatePickup(r) &&
            r.rescheduleProposal?.proposedByRole == 'NGO',
      )
      .toList();

  /// The donor may report a no-show once the confirmed pickup time has
  /// passed without collection (SRS FR-46, §6.4).
  bool canReportNoShow(PickupRequestModel r, {DateTime? now}) =>
      canCoordinatePickup(r) &&
      r.isPickupConfirmed &&
      r.noShowReport == null &&
      r.confirmedPickupTime!.isBefore(now ?? DateTime.now());

  /// Brings a donation's stored status in line with its allocations
  /// (SRS FR-38). Cancelled and removed listings are left alone.
  void _syncDonationStatus(String donationId) {
    final d = donationRepository.getById(donationId);
    if (d == null ||
        d.status == DonationStatus.cancelled ||
        d.status == DonationStatus.removed) {
      return;
    }
    final requests = requestRepository.getByDonation(d.id);
    final active = requests.where((r) => r.isActiveApproved).toList();
    final hasPending = requests.any(
      (r) => r.status == PickupRequestStatus.pending,
    );
    final open = hasPending
        ? DonationStatus.requested
        : DonationStatus.available;
    DonationStatus next;
    if (active.isEmpty) {
      // Older records without request rows keep their final status.
      if (d.status == DonationStatus.collected ||
          d.status == DonationStatus.delivered) {
        return;
      }
      next = open;
    } else if (d.divisible &&
        remainingQuantity(d) > 0 &&
        !d.safeUseDeadline.isBefore(DateTime.now())) {
      next = open;
    } else if (active.every((r) => r.isRefusedAtCollection)) {
      // Interim until DEC-12 adds a closed outcome: food refused at
      // collection by every approved NGO closes the listing as
      // cancelled, with the reason recorded.
      donationRepository.update(
        d.copyWith(
          status: DonationStatus.cancelled,
          cancellationReason: 'Not accepted at collection.',
          updatedAt: DateTime.now(),
        ),
      );
      return;
    } else if (active.every((r) => isAllocationDelivered(r, d))) {
      next = DonationStatus.delivered;
    } else if (active.every((r) => isAllocationCollected(r, d))) {
      next = DonationStatus.collected;
    } else {
      next = DonationStatus.reserved;
    }
    if (next != d.status) {
      donationRepository.update(
        d.copyWith(status: next, updatedAt: DateTime.now()),
      );
    }
  }

  // ------------------------------------------------------------------
  // Expiry — SRS FR-48, BR-14, §6.4.
  // ------------------------------------------------------------------

  /// Closes listings whose safe-use deadline has passed: pending
  /// requests lapse (recorded as Cancelled with an expiry marker until
  /// DEC-12 adds the Expired status), the donor and affected NGOs are
  /// notified, and the listing stops accepting requests. Approved
  /// allocations are left for the participants (the cut-off policy for
  /// them is decision DEC-04). Returns how many listings were expired.
  ///
  /// Runs before every state operation; in the Firebase phase this is
  /// the scheduled `expireDonations` function.
  int processExpiry({DateTime? now}) {
    final count = _expireDue(now: now);
    if (count > 0) notifyListeners();
    return count;
  }

  int _expireDue({DateTime? now}) {
    final at = now ?? DateTime.now();
    var count = 0;
    for (final d in donationRepository.getAll()) {
      if (d.expiredAt != null) continue;
      if (d.status != DonationStatus.available &&
          d.status != DonationStatus.requested) {
        continue;
      }
      if (!d.safeUseDeadline.isBefore(at)) continue;
      const why = 'The donation passed its safe-use deadline.';
      var closed = 0;
      for (final r in requestRepository.getByDonation(d.id)) {
        if (r.status != PickupRequestStatus.pending) continue;
        requestRepository.update(
          r.copyWith(
            status: PickupRequestStatus.cancelled,
            decisionReason: why,
            expiredAt: at,
          ),
        );
        closed++;
        _notify(
          recipientId: r.ngoId,
          type: 'requestExpired',
          title: 'Request expired',
          body:
              'Your request for “${d.foodName}” expired because the food '
              'passed its safe-use deadline.',
          donationId: d.id,
          requestId: r.id,
        );
      }
      donationRepository.update(d.copyWith(expiredAt: at, updatedAt: at));
      _syncDonationStatus(d.id);
      _addHistory(
        donationId: d.id,
        donationName: d.foodName,
        eventType: 'donationExpired',
        description: closed == 0
            ? 'Listing expired at its safe-use deadline.'
            : 'Listing expired at its safe-use deadline; $closed pending '
                  '${closed == 1 ? 'request was' : 'requests were'} closed.',
        actorName: 'FoodLink',
        fromStatus: d.status.label,
        toStatus: 'Expired',
        reason: why,
      );
      _notify(
        recipientId: d.donorId,
        type: 'donationExpired',
        title: 'Donation expired',
        body:
            '“${d.foodName}” passed its safe-use deadline and is no longer '
            'shown to NGOs.',
        donationId: d.id,
      );
      count++;
    }
    return count;
  }

  // ------------------------------------------------------------------
  // Donation actions — SRS business rules enforced here.
  // ------------------------------------------------------------------

  static const int maxReasonLength = 300;
  static const int maxInstructionsLength = 500;

  /// Shared listing validation (SRS FR-10, FR-11, FR-12, BR-01). Throws
  /// [ArgumentError] with a user-readable message.
  void _validateListing({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    required String notes,
    required FoodInfo? foodInfo,
    required bool declarationAccepted,
  }) {
    final now = DateTime.now();
    if (foodName.trim().isEmpty) {
      throw ArgumentError('Please enter the food name.');
    }
    if (foodName.trim().length > 80) {
      throw ArgumentError('Food name must be 80 characters or fewer.');
    }
    if (!foodCategories.contains(category)) {
      throw ArgumentError('Please choose a food category.');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }
    if (!quantityUnits.contains(unit)) {
      throw ArgumentError('Please choose a unit.');
    }
    if (safeUseDeadline.isBefore(now)) {
      throw ArgumentError('Safe-use deadline must be in the future.');
    }
    if (!pickupEnd.isAfter(pickupStart)) {
      throw ArgumentError('Pickup end time must be after the start time.');
    }
    // BR-01: the pickup window must still be open (it may already have
    // started, but not ended).
    if (!pickupEnd.isAfter(now)) {
      throw ArgumentError('The pickup window must end in the future.');
    }
    if (pickupArea.trim().isEmpty) {
      throw ArgumentError('Please enter the general pickup area.');
    }
    if (notes.trim().length > 500) {
      throw ArgumentError('Notes must be 500 characters or fewer.');
    }
    if (foodInfo == null) {
      throw ArgumentError('Please add the food details.');
    }
    final infoError = foodInfo.validate(now: now);
    if (infoError != null) {
      throw ArgumentError(infoError);
    }
    if (!declarationAccepted) {
      throw ArgumentError('Please confirm the food safety declaration.');
    }
  }

  /// Creates a listing (SRS FR-10, FR-11, FR-12, BR-01). [divisible] must
  /// be chosen explicitly by the donor (FR-11).
  DonationModel createDonation({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    required bool divisible,
    required FoodInfo foodInfo,
    required bool declarationAccepted,
    String notes = '',
  }) {
    _requireNotSuspended();
    final donor = currentDonor;
    if (donor == null) {
      throw StateError('No donor is signed in.');
    }
    if (donor.role != 'Donor') {
      throw StateError('Only a donor account can create donations.');
    }
    _validateListing(
      foodName: foodName,
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea,
      notes: notes,
      foodInfo: foodInfo,
      declarationAccepted: declarationAccepted,
    );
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
      divisible: divisible,
      foodInfo: foodInfo.trimmed(),
      declarationAccepted: declarationAccepted,
    );
    donationRepository.create(donation);
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'created',
      description: 'Donation created.',
      toStatus: DonationStatus.available.label,
    );
    notifyListeners();
    return donation;
  }

  /// Loads a donation and checks the signed-in donor owns it.
  DonationModel _requireOwnedDonation(String donationId, String action) {
    _requireNotSuspended();
    final donation = donationRepository.getById(donationId);
    if (donation == null) {
      throw StateError('Donation not found.');
    }
    final donor = currentDonor;
    if (donor == null || donation.donorId != donor.id) {
      throw StateError('Only the donor who owns this donation can $action it.');
    }
    return donation;
  }

  /// Edits a listing (SRS FR-15). Allowed only while it is Available or
  /// Requested (no approval exists). The quantity cannot drop below a
  /// pending request, so no pending request becomes invalid (BR-05).
  /// [divisible], [foodInfo] and [declarationAccepted] keep their
  /// current values when omitted.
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
    bool? divisible,
    FoodInfo? foodInfo,
    bool? declarationAccepted,
  }) {
    _expireDue();
    final current = _requireOwnedDonation(existing.id, 'edit');
    if (!current.status.isEditable) {
      throw StateError(
        'This donation cannot be edited because it is ${current.status.label}.',
      );
    }
    if (activeAllocations(current.id).isNotEmpty) {
      throw StateError(
        'This donation cannot be edited because part of it is reserved.',
      );
    }
    final info = foodInfo ?? current.foodInfo;
    final declared = declarationAccepted ?? current.declarationAccepted;
    _validateListing(
      foodName: foodName,
      category: category,
      quantity: quantity,
      unit: unit,
      safeUseDeadline: safeUseDeadline,
      pickupStart: pickupStart,
      pickupEnd: pickupEnd,
      pickupArea: pickupArea,
      notes: notes,
      foodInfo: info,
      declarationAccepted: declared,
    );
    final pendingMax = largestPendingQuantity(current.id);
    if (quantity < pendingMax) {
      throw ArgumentError(
        'Quantity cannot be less than a pending request '
        '(${_quantityText(pendingMax)} ${current.unit}).',
      );
    }
    if (unit != current.unit && pendingMax > 0) {
      throw ArgumentError(
        'The unit cannot change while pickup requests are pending.',
      );
    }
    final updated = current.copyWith(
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
      divisible: divisible,
      foodInfo: info!.trimmed(),
      declarationAccepted: declared,
    );
    donationRepository.update(updated);
    _addHistory(
      donationId: updated.id,
      donationName: updated.foodName,
      eventType: 'donationUpdated',
      description: 'Donation details updated.',
    );
    for (final request in requestsFor(updated.id)) {
      if (request.status == PickupRequestStatus.pending) {
        _notify(
          recipientId: request.ngoId,
          type: 'donationUpdated',
          title: 'Donation details changed',
          body:
              'The donor updated “${updated.foodName}”. Check the details '
              'before pickup.',
          donationId: updated.id,
          requestId: request.id,
        );
      }
    }
    notifyListeners();
    return updated;
  }

  /// Cancels a listing with a reason (SRS FR-15, BR-13). Pending requests
  /// are cancelled with the same reason and their NGOs are notified.
  void cancelDonation(String donationId, {required String reason}) {
    final donation = _requireOwnedDonation(donationId, 'cancel');
    if (!donation.status.isEditable) {
      throw StateError(
        'This donation cannot be cancelled because it is ${donation.status.label}.',
      );
    }
    if (activeAllocations(donation.id).isNotEmpty) {
      throw StateError(
        'This donation cannot be cancelled because part of it is reserved. '
        'Cancel the approved pickups first.',
      );
    }
    final why = _requireReason(reason);
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.cancelled,
        updatedAt: DateTime.now(),
        cancellationReason: why,
      ),
    );
    // Pending requests for a cancelled donation are cancelled too,
    // so their status stays consistent with the donation (FR-38).
    for (final request in requestsFor(donationId)) {
      if (request.status == PickupRequestStatus.pending) {
        requestRepository.update(
          request.copyWith(
            status: PickupRequestStatus.cancelled,
            decisionReason: why,
          ),
        );
        _notify(
          recipientId: request.ngoId,
          type: 'donationCancelled',
          title: 'Donation cancelled',
          body:
              'The donor cancelled “${donation.foodName}”, so your request '
              'was cancelled. Reason: $why',
          donationId: donation.id,
          requestId: request.id,
        );
      }
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationCancelled',
      description: 'Donation cancelled by donor.',
      fromStatus: donation.status.label,
      toStatus: DonationStatus.cancelled.label,
      reason: why,
    );
    notifyListeners();
  }

  /// Trims [reason] and checks it is present and not too long (BR-13).
  static String _requireReason(String reason) {
    final why = reason.trim();
    if (why.isEmpty) {
      throw ArgumentError('Please give a reason.');
    }
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    return why;
  }

  // ------------------------------------------------------------------
  // Pickup-request decisions — SRS FR-17, FR-35 – FR-38, BR-05 – BR-08.
  // ------------------------------------------------------------------

  /// Approves a pending request as an allocation. Non-divisible: one
  /// approval reserves the whole lot (FR-37, BR-07). Divisible: several
  /// approvals while their total fits the quantity (FR-36, BR-06). The
  /// checks and the update run in one synchronous step, so two approvals
  /// can never over-reserve (FR-35, BR-08 — server transaction later).
  void approveRequest(String requestId) {
    _requireNotSuspended();
    _expireDue();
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
    // Ownership is required; a signed-out caller is refused too (FR-17,
    // TC-17).
    if (currentDonor == null || donation.donorId != currentDonor!.id) {
      throw StateError(
        'Only the donor who owns this donation can approve its requests.',
      );
    }
    final active = activeAllocations(donation.id);
    if (!donation.divisible && active.isNotEmpty) {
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
    if (donation.underReview) {
      throw StateError(
        'This listing is under administrator review, so requests cannot be '
        'approved until the review ends.',
      );
    }
    if (active.any((r) => r.ngoId == request.ngoId)) {
      throw StateError(
        'This NGO already has an approved allocation for this donation.',
      );
    }
    // BR-04: the requester must still be a verified, active NGO.
    final requester = userById(request.ngoId);
    if (requester != null && ngoRequestBlockedReason(requester) != null) {
      throw StateError(
        'This NGO is not currently verified and active, so the request '
        'cannot be approved.',
      );
    }
    // BR-05 / BR-06: the request must fit what is still unallocated.
    final remaining = remainingQuantity(donation);
    if (request.requestedQuantity > remaining) {
      throw StateError(
        active.isEmpty
            ? 'This request is for more than the donation’s current quantity.'
            : 'This request is for more than the remaining '
                  '${_quantityText(remaining)} ${donation.unit}.',
      );
    }
    requestRepository.update(
      request.copyWith(status: PickupRequestStatus.approved),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestApproved',
      description:
          'Pickup request approved for ${request.ngoName} '
          '(${_quantityText(request.requestedQuantity)} ${donation.unit}).',
      fromStatus: donation.status.label,
      toStatus: partialStageLabel(after) ?? after.status.label,
    );
    _notify(
      recipientId: request.ngoId,
      type: 'requestApproved',
      title: 'Request approved',
      body:
          'Your request for “${donation.foodName}” was approved. The donor '
          'will confirm the pickup details.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// Rejects a pending request (SRS FR-17). [reason] is optional ("where
  /// appropriate") and is shared with the NGO.
  void rejectRequest(String requestId, {String reason = ''}) {
    _requireNotSuspended();
    _expireDue();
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
    // Ownership is required; a signed-out caller is refused too (FR-17,
    // TC-17).
    if (currentDonor == null || donation.donorId != currentDonor!.id) {
      throw StateError(
        'Only the donor who owns this donation can reject its requests.',
      );
    }
    final why = reason.trim();
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    requestRepository.update(
      request.copyWith(
        status: PickupRequestStatus.rejected,
        decisionReason: why,
      ),
    );
    // FR-38: a rejection never touches approved allocations; the donation
    // only moves between Requested and Available.
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestRejected',
      description: 'Pickup request rejected for ${request.ngoName}.',
      fromStatus: donation.status.label,
      toStatus: after.status.label,
      reason: why,
    );
    _notify(
      recipientId: request.ngoId,
      type: 'requestRejected',
      title: 'Request not approved',
      body: why.isEmpty
          ? 'Your request for “${donation.foodName}” was not approved.'
          : 'Your request for “${donation.foodName}” was not approved. '
                'Reason: $why',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // Pickup coordination after approval — SRS FR-18, FR-42, FR-45 –
  // FR-47.
  // ------------------------------------------------------------------

  /// Loads an approved, not-yet-collected allocation on the signed-in
  /// donor's own donation.
  ({PickupRequestModel request, DonationModel donation}) _requireOwnApproved(
    String requestId,
    String action,
  ) {
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final donation = _requireOwnedDonation(request.donationId, action);
    return (
      request: request,
      donation: _requireCoordinatable(request, donation),
    );
  }

  DonationModel _requireCoordinatable(
    PickupRequestModel request,
    DonationModel donation,
  ) {
    if (request.status != PickupRequestStatus.approved) {
      throw StateError(
        'Only an approved pickup can be changed. This request is ${request.status.label}.',
      );
    }
    if (isAllocationCollected(request, donation)) {
      throw StateError(
        'This pickup can no longer be changed because it has been collected.',
      );
    }
    if (donation.status == DonationStatus.cancelled ||
        donation.status == DonationStatus.removed) {
      throw StateError(
        'This pickup can no longer be changed because the donation is ${donation.status.label}.',
      );
    }
    return donation;
  }

  /// The donor confirms (or later updates) the pickup time and shares
  /// private pickup instructions with the approved NGO (SRS FR-18, FR-42).
  /// The instructions stay on the request (BR-15) and never go into the
  /// notification text (FR-59). Confirming also settles any open
  /// reschedule proposal.
  PickupRequestModel confirmPickup(
    String requestId, {
    required DateTime pickupTime,
    required String instructions,
  }) {
    _expireDue();
    final loaded = _requireOwnApproved(requestId, 'manage');
    final request = loaded.request;
    final donation = loaded.donation;
    _validatePickupTime(pickupTime, donation);
    final details = instructions.trim();
    if (details.isEmpty) {
      throw ArgumentError(
        'Please add the pickup address and instructions for the NGO.',
      );
    }
    if (details.length > maxInstructionsLength) {
      throw ArgumentError(
        'Pickup instructions must be $maxInstructionsLength characters or fewer.',
      );
    }
    final isUpdate = request.isPickupConfirmed;
    final updated = request.copyWith(
      confirmedPickupTime: pickupTime,
      pickupInstructions: details,
      clearRescheduleProposal: true,
    );
    requestRepository.update(updated);
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: isUpdate ? 'pickupUpdated' : 'pickupConfirmed',
      description: isUpdate
          ? 'Pickup details updated for ${request.ngoName}.'
          : 'Pickup confirmed with ${request.ngoName}.',
      fromStatus: isUpdate ? '' : 'Approved',
      toStatus: isUpdate ? '' : 'Scheduled',
    );
    _notify(
      recipientId: request.ngoId,
      type: isUpdate ? 'pickupUpdated' : 'pickupConfirmed',
      title: isUpdate ? 'Pickup details changed' : 'Pickup confirmed',
      body: isUpdate
          ? 'The donor changed the pickup for “${donation.foodName}”. Open '
                'the request to see the new details.'
          : 'The donor confirmed the pickup for “${donation.foodName}”. Open '
                'the request to see the pickup details.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  void _validatePickupTime(DateTime time, DonationModel donation) {
    if (time.isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      throw ArgumentError('Pickup time cannot be in the past.');
    }
    if (time.isAfter(donation.safeUseDeadline)) {
      throw ArgumentError('Pickup time must be before the safe-use deadline.');
    }
  }

  /// The donor cancels an approved pickup with a reason (SRS FR-45,
  /// BR-13). The NGO is notified and the allocation is released in the
  /// same step, so its quantity returns to the donation (FR-35). The
  /// cancellation cut-off policy is decision DEC-04, so no cut-off is
  /// applied yet.
  void cancelApprovedPickup(String requestId, {required String reason}) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    // FR-45: the donor or the approved NGO may cancel before collection.
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    final why = _requireReason(reason);
    requestRepository.update(
      request.copyWith(
        status: PickupRequestStatus.cancelled,
        decisionReason: why,
        clearRescheduleProposal: true,
      ),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    final byDonor = who.role == 'Donor';
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'pickupCancelled',
      description:
          'Approved pickup with ${request.ngoName} cancelled by '
          '${byDonor ? 'donor' : request.ngoName} '
          '(${_quantityText(request.requestedQuantity)} ${donation.unit} released).',
      fromStatus: donation.status.label,
      toStatus: partialStageLabel(after) ?? after.status.label,
      reason: why,
    );
    _notify(
      recipientId: byDonor ? request.ngoId : donation.donorId,
      type: 'pickupCancelled',
      title: 'Pickup cancelled',
      body: byDonor
          ? 'The donor cancelled your approved pickup of “${donation.foodName}”. '
                'Reason: $why'
          : '${request.ngoName} cancelled its approved pickup of '
                '“${donation.foodName}”. Reason: $why',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// Who the signed-in user is on [request]: 'Donor' (owner of the
  /// donation) or 'NGO' (the requester). Anyone else is refused.
  ({String role, DonationModel donation}) _participant(
    PickupRequestModel request,
  ) {
    _requireNotSuspended();
    final user = currentDonor;
    final donation = donationRepository.getById(request.donationId);
    if (user == null || donation == null) {
      throw StateError('Pickup request not found.');
    }
    if (user.role == 'Donor' && donation.donorId == user.id) {
      return (role: 'Donor', donation: donation);
    }
    if (user.role == 'NGO' && request.ngoId == user.id) {
      return (role: 'NGO', donation: donation);
    }
    throw StateError('Only the donor and the approved NGO can do this.');
  }

  /// Proposes a new pickup time for an approved allocation (SRS FR-47).
  /// Either participant may propose; the other one accepts or declines.
  /// Only one proposal can be open at a time.
  PickupRequestModel proposeReschedule(
    String requestId, {
    required DateTime newTime,
    String reason = '',
  }) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    if (request.rescheduleProposal != null) {
      throw StateError('A new pickup time is already waiting for a reply.');
    }
    _validatePickupTime(newTime, donation);
    final why = reason.trim();
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    final user = currentDonor!;
    final updated = request.copyWith(
      rescheduleProposal: RescheduleProposal(
        proposedTime: newTime,
        proposedByRole: who.role,
        proposedById: user.id,
        proposedByName: user.name,
        createdAt: DateTime.now(),
        reason: why,
      ),
    );
    requestRepository.update(updated);
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'rescheduleProposed',
      description: '${user.name} proposed a new pickup time.',
      reason: why,
    );
    _notify(
      recipientId: who.role == 'Donor' ? request.ngoId : donation.donorId,
      type: 'rescheduleProposed',
      title: 'New pickup time proposed',
      body:
          '${user.name} proposed a new pickup time for “${donation.foodName}”. '
          'Open the request to reply.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  /// The other participant accepts or declines an open proposal (SRS
  /// FR-47). Accepting makes it the confirmed pickup time.
  PickupRequestModel respondToReschedule(
    String requestId, {
    required bool accept,
    String reason = '',
  }) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    final proposal = request.rescheduleProposal;
    if (proposal == null) {
      throw StateError('There is no new pickup time to reply to.');
    }
    if (proposal.proposedByRole == who.role) {
      throw StateError('The other party must reply to this proposal.');
    }
    final why = reason.trim();
    if (why.length > maxReasonLength) {
      throw ArgumentError(
        'The reason must be $maxReasonLength characters or fewer.',
      );
    }
    if (accept) _validatePickupTime(proposal.proposedTime, donation);
    final updated = request.copyWith(
      confirmedPickupTime: accept ? proposal.proposedTime : null,
      clearRescheduleProposal: true,
    );
    requestRepository.update(updated);
    final user = currentDonor!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: accept ? 'rescheduleAccepted' : 'rescheduleDeclined',
      description: accept
          ? '${user.name} accepted the new pickup time.'
          : '${user.name} declined the new pickup time.',
      reason: why,
    );
    _notify(
      recipientId: proposal.proposedById,
      type: accept ? 'rescheduleAccepted' : 'rescheduleDeclined',
      title: accept ? 'New pickup time accepted' : 'New pickup time declined',
      body: accept
          ? 'Your new pickup time for “${donation.foodName}” was accepted.'
          : 'Your new pickup time for “${donation.foodName}” was declined.'
                '${why.isEmpty ? '' : ' Reason: $why'}',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  /// Reports that a scheduled pickup did not happen (SRS FR-46). Allowed
  /// for either participant after the confirmed time has passed. The
  /// report is neutral (§6.4): it does not close the allocation or blame
  /// anyone; the participants then reschedule or cancel with a reason.
  PickupRequestModel reportNoShow(String requestId, {String notes = ''}) {
    _expireDue();
    final request = requestRepository.getById(requestId);
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    final who = _participant(request);
    final donation = _requireCoordinatable(request, who.donation);
    if (!request.isPickupConfirmed) {
      throw StateError(
        'A no-show can only be reported for a scheduled pickup.',
      );
    }
    if (!request.confirmedPickupTime!.isBefore(DateTime.now())) {
      throw StateError(
        'A no-show can be reported only after the scheduled pickup time.',
      );
    }
    if (request.noShowReport != null) {
      throw StateError('A no-show has already been reported for this pickup.');
    }
    final text = notes.trim();
    if (text.length > maxReasonLength) {
      throw ArgumentError(
        'Notes must be $maxReasonLength characters or fewer.',
      );
    }
    final user = currentDonor!;
    final updated = request.copyWith(
      noShowReport: NoShowReport(
        reportedByRole: who.role,
        reportedById: user.id,
        reportedAt: DateTime.now(),
        notes: text,
      ),
    );
    requestRepository.update(updated);
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'noShowReported',
      description: 'No-show reported by ${user.name}.',
      fromStatus: 'Scheduled',
      toStatus: 'No-show',
      reason: text,
    );
    _notify(
      recipientId: who.role == 'Donor' ? request.ngoId : donation.donorId,
      type: 'noShowReported',
      title: 'No-show reported',
      body:
          'A no-show was reported for the pickup of “${donation.foodName}”. '
          'Open the request to reschedule or cancel.',
      donationId: donation.id,
      requestId: request.id,
    );
    // Important transaction alert for administrators (neutral: no blame,
    // SRS §6.4).
    _notifyAdmins(
      type: 'noShowReported',
      title: 'No-show reported',
      body: 'A no-show was reported for the pickup of “${donation.foodName}”.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return updated;
  }

  // ------------------------------------------------------------------
  // NGO queries and actions — shared data, same repositories as the
  // Donor side. The NGO reads the same donation/request lists, so a
  // request created here is the same object the donor sees and
  // approves in the donor Pickup Requests screen (FR-16 / FR-17).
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

  /// NGO verification label for a requester (SRS FR-16, FR-22). Seeded
  /// demo organisations carry "(demo)" so they are never presented as
  /// genuinely verified partners. Null for unknown or non-NGO accounts.
  String? ngoVerificationLabel(String ngoId) {
    final user = userById(ngoId);
    if (user == null || user.role != 'NGO') return null;
    final label = user.verificationStatus.publicLabel;
    return user.verificationIsDemo ? '$label (demo)' : label;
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
    double? minQuantity,
    double Function(DonationModel)? availableOf,
    PickupAvailability pickup = PickupAvailability.any,
    DateTime? now,
  }) {
    final q = query.trim().toLowerCase();
    final reference = now ?? DateTime.now();
    return source.where((d) {
      final info = d.foodInfo;
      if (q.isNotEmpty &&
          !d.foodName.toLowerCase().contains(q) &&
          !d.category.toLowerCase().contains(q) &&
          !d.pickupArea.toLowerCase().contains(q) &&
          !d.donorName.toLowerCase().contains(q) &&
          !d.notes.toLowerCase().contains(q) &&
          !(info != null &&
              ('${info.foodTypeState} ${info.ingredients} ${info.storageMethod}')
                  .toLowerCase()
                  .contains(q))) {
        return false;
      }
      // FR-27: quantity still available to NGOs.
      if (minQuantity != null &&
          (availableOf?.call(d) ?? d.quantity) < minQuantity) {
        return false;
      }
      if (!pickup.matches(d, reference)) return false;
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

  /// Where a request stands in the full workflow. Approved requests take
  /// their Collected / Delivered stage from the allocation record (older
  /// records: from the donation).
  NgoRequestStage requestStage(PickupRequestModel request) {
    switch (request.status) {
      case PickupRequestStatus.pending:
        return NgoRequestStage.pending;
      case PickupRequestStatus.rejected:
        return NgoRequestStage.rejected;
      case PickupRequestStatus.cancelled:
        return request.isExpiredRequest
            ? NgoRequestStage.expired
            : NgoRequestStage.cancelled;
      case PickupRequestStatus.approved:
        if (request.isRefusedAtCollection) return NgoRequestStage.notCollected;
        final donation = donationRepository.getById(request.donationId);
        if (donation == null) return NgoRequestStage.approved;
        if (isAllocationDelivered(request, donation)) {
          return NgoRequestStage.delivered;
        }
        if (isAllocationCollected(request, donation)) {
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
    // BR-04 / FR-24: only verified, active NGOs make live requests.
    final blocked = ngoRequestBlockedReason(ngo);
    if (blocked != null) throw StateError(blocked);
    _expireDue();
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
    // BR-05: 0 < requested <= available. For a divisible donation the
    // available quantity is what is not yet allocated.
    final available = remainingQuantity(donation);
    final requested = quantity ?? available;
    if (!requested.isFinite || requested <= 0) {
      throw ArgumentError('Requested quantity must be greater than zero.');
    }
    if (requested > available) {
      throw ArgumentError(
        'Requested quantity cannot be more than the available '
        '${_quantityText(available)} ${donation.unit}.',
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
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'requestReceived',
      description: 'Pickup request received from ${ngo.name}.',
      fromStatus: donation.status.label,
      toStatus: donation.status == DonationStatus.available
          ? DonationStatus.requested.label
          : donation.status.label,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'requestReceived',
      title: 'New pickup request',
      body:
          '${ngo.name} requested ${_quantityText(requested)} ${donation.unit} '
          'of ${donation.foodName}.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
    return request;
  }

  static String _quantityText(double value) => value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();

  /// NGO cancels its own pending request with a reason (SRS FR-32,
  /// BR-13). A Requested donation with no other pending request returns
  /// to Available.
  void cancelPickupRequest(String requestId, {String reason = ''}) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.status != PickupRequestStatus.pending) {
      throw StateError(
        'Only a pending request can be cancelled. This request is ${request.status.label}.',
      );
    }
    final why = _requireReason(reason);
    requestRepository.update(
      request.copyWith(
        status: PickupRequestStatus.cancelled,
        decisionReason: why,
      ),
    );
    final donation = donationRepository.getById(request.donationId);
    if (donation != null) _syncDonationStatus(donation.id);
    _addHistory(
      requestId: request.id,
      donationId: request.donationId,
      donationName: request.donationName,
      eventType: 'requestCancelled',
      description: 'Pickup request cancelled by ${ngo.name}.',
      reason: why,
    );
    if (donation != null) {
      _notify(
        recipientId: donation.donorId,
        type: 'requestCancelled',
        title: 'Request withdrawn',
        body:
            '${ngo.name} withdrew its request for ${donation.foodName}. '
            'Reason: $why',
        donationId: donation.id,
        requestId: request.id,
      );
    }
    notifyListeners();
  }

  /// The requesting NGO records collection of its allocation (SRS FR-43,
  /// BR-12). [actualQuantity] defaults to the approved quantity and must
  /// be between 0 and it. Food past its safe-use deadline must not be
  /// collected. A non-divisible donation moves Reserved → Collected; a
  /// divisible one becomes Collected once every allocation is collected
  /// and nothing remains open.
  void markRequestCollected(
    String requestId, {
    double? actualQuantity,
    DateTime? collectedAt,
  }) {
    final ngo = _requireNgo();
    final request = _requireOwnRequest(ngo, requestId);
    if (request.isRefusedAtCollection) {
      throw StateError('This food was already recorded as not accepted.');
    }
    if (request.status != PickupRequestStatus.approved) {
      throw StateError(
        'Only an approved request can be marked as collected. This request is ${request.status.label}.',
      );
    }
    final donation = donationRepository.getById(request.donationId);
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (isAllocationCollected(request, donation)) {
      throw StateError('This donation has already been collected.');
    }
    if (donation.status == DonationStatus.cancelled ||
        donation.status == DonationStatus.removed ||
        (!donation.divisible && donation.status != DonationStatus.reserved)) {
      throw StateError(
        'This donation cannot be collected because it is ${donation.status.label}.',
      );
    }
    if (donation.safeUseDeadline.isBefore(DateTime.now())) {
      throw StateError(
        'This food is past its safe-use deadline and must not be collected.',
      );
    }
    final quantity = actualQuantity ?? request.requestedQuantity;
    if (!quantity.isFinite ||
        quantity < 0 ||
        quantity > request.requestedQuantity) {
      throw ArgumentError(
        'Collected quantity must be between 0 and the approved '
        '${_quantityText(request.requestedQuantity)} ${request.unit}.',
      );
    }
    final now = DateTime.now();
    final when = collectedAt ?? now;
    if (when.isAfter(now.add(const Duration(minutes: 5)))) {
      throw ArgumentError('Collection time cannot be in the future.');
    }
    if (when.isBefore(request.createdAt)) {
      throw ArgumentError(
        'Collection time cannot be before the request was made.',
      );
    }
    requestRepository.update(
      request.copyWith(
        collectedQuantity: quantity,
        collectedAt: when,
        clearRescheduleProposal: true,
      ),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationCollected',
      description:
          'Collected by ${ngo.name} '
          '(${_quantityText(quantity)} ${donation.unit}).',
      fromStatus: partialStageLabel(donation) ?? donation.status.label,
      toStatus: partialStageLabel(after) ?? after.status.label,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationCollected',
      title: 'Donation collected',
      body:
          '${ngo.name} collected ${_quantityText(quantity)} ${donation.unit} '
          'of ${donation.foodName}.',
      donationId: donation.id,
      requestId: request.id,
    );
    notifyListeners();
  }

  /// The requesting NGO records the distribution outcome of a collected
  /// allocation (SRS FR-50 – FR-52, BR-11, BR-12, BR-18). The optional
  /// figures are aggregate only and may not exceed the collected
  /// quantity.
  void markRequestDelivered(
    String requestId, {
    double? distributedQuantity,
    double? remainingQuantity,
    DistributionException? exception,
    int? beneficiaryCount,
    DateTime? distributedAt,
    String note = '',
  }) {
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
    if (isAllocationDelivered(request, donation)) {
      throw StateError('This donation has already been delivered.');
    }
    if (!isAllocationCollected(request, donation)) {
      throw StateError(
        'Mark the donation as collected before marking it as delivered.',
      );
    }
    final collected = request.collectedQuantity ?? request.requestedQuantity;
    final distributed = distributedQuantity ?? collected;
    if (!distributed.isFinite || distributed < 0 || distributed > collected) {
      throw ArgumentError(
        'Distributed quantity must be between 0 and the collected '
        '${_quantityText(collected)} ${request.unit}.',
      );
    }
    // FR-51: what was not distributed is recorded with a reason.
    final left = remainingQuantity ?? (collected - distributed);
    if (!left.isFinite || left < 0) {
      throw ArgumentError('Remaining quantity cannot be negative.');
    }
    if (distributed + left > collected + 1e-9) {
      throw ArgumentError(
        'Distributed and remaining quantities together cannot be more '
        'than the collected ${_quantityText(collected)} ${request.unit}.',
      );
    }
    final fullyDistributed = distributed >= collected - 1e-9;
    if (!fullyDistributed && exception == null) {
      throw ArgumentError(
        'Please choose why the food was not fully distributed.',
      );
    }
    if (beneficiaryCount != null && beneficiaryCount < 0) {
      throw ArgumentError('Beneficiary count cannot be negative.');
    }
    final text = note.trim();
    if (text.length > maxReasonLength) {
      throw ArgumentError(
        'The note must be $maxReasonLength characters or fewer.',
      );
    }
    if (exception == DistributionException.other && text.isEmpty) {
      throw ArgumentError('Please describe what happened to the rest.');
    }
    final now = DateTime.now();
    final when = distributedAt ?? now;
    if (when.isAfter(now.add(const Duration(minutes: 5)))) {
      throw ArgumentError('Distribution date cannot be in the future.');
    }
    final collectedWhen = request.collectedAt ?? now;
    if (when.isBefore(collectedWhen.subtract(const Duration(minutes: 1)))) {
      throw ArgumentError('Distribution cannot be before collection.');
    }
    requestRepository.update(
      request.copyWith(
        collectedQuantity: collected,
        collectedAt: collectedWhen,
        deliveredAt: when,
        distributedQuantity: distributed,
        remainingAfterDistribution: left,
        distributionException: fullyDistributed ? null : exception,
        beneficiaryCount: beneficiaryCount,
        distributionNote: text,
      ),
    );
    _syncDonationStatus(donation.id);
    final after = donationRepository.getById(donation.id)!;
    _addHistory(
      requestId: request.id,
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationDelivered',
      description: 'Delivered by ${ngo.name}.',
      fromStatus: partialStageLabel(donation) ?? donation.status.label,
      toStatus: partialStageLabel(after) ?? after.status.label,
      reason: text,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationDelivered',
      title: 'Donation delivered',
      body:
          '${ngo.name} distributed ${_quantityText(distributed)} '
          '${donation.unit} of ${donation.foodName}. Thank you!',
      donationId: donation.id,
      requestId: request.id,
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

  int get totalDonors => auth.users.where((u) => u.role == 'Donor').length;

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

  /// Suspend a user account (SRS FR-07, FR-66). Only an admin may do
  /// this; an admin cannot suspend their own account or the only active
  /// admin. A reason is required and recorded in the audit log (BR-16).
  void suspendUser(String userId, {String reason = ''}) {
    _requireAdmin();
    _requireNotSuspended();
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
    final why = _requireReason(reason);
    auth.updateUser(target.copyWith(status: AccountStatus.suspended));
    _recordAccountStatusChange(
      target,
      action: 'accountSuspended',
      from: AccountStatus.active,
      to: AccountStatus.suspended,
      reason: why,
    );
    notifyListeners();
  }

  /// Reactivate a suspended user account (SRS FR-66). Only an admin may
  /// do this, with a recorded reason.
  void activateUser(String userId, {String reason = ''}) {
    _requireAdmin();
    _requireNotSuspended();
    final target = auth.getUserById(userId);
    if (target == null) {
      throw StateError('User not found.');
    }
    if (target.status != AccountStatus.suspended) {
      throw StateError('Only a suspended account can be activated.');
    }
    final why = _requireReason(reason);
    auth.updateUser(target.copyWith(status: AccountStatus.active));
    _recordAccountStatusChange(
      target,
      action: 'accountReactivated',
      from: AccountStatus.suspended,
      to: AccountStatus.active,
      reason: why,
    );
    notifyListeners();
  }

  /// Remove a donation listing (SRS FR-62). Only an admin may do this,
  /// with a recorded reason. Reserved, collected and delivered donations
  /// cannot be removed; cancelled and already-removed listings are
  /// rejected with their own messages. Pending requests for the
  /// donation are cancelled and the NGOs notified.
  void removeDonation(String donationId, {String reason = ''}) {
    _requireAdmin();
    _requireNotSuspended();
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
    if (activeAllocations(donation.id).isNotEmpty) {
      throw StateError(
        'This donation cannot be removed while it has approved pickups.',
      );
    }
    final why = _requireReason(reason);
    donationRepository.update(
      donation.copyWith(
        status: DonationStatus.removed,
        updatedAt: DateTime.now(),
        underReview: false,
        moderationReason: why,
      ),
    );
    for (final request in requestsFor(donationId)) {
      if (request.status == PickupRequestStatus.pending) {
        requestRepository.update(
          request.copyWith(
            status: PickupRequestStatus.cancelled,
            decisionReason: 'Listing removed by an administrator.',
          ),
        );
        _notify(
          recipientId: request.ngoId,
          type: 'donationRemoved',
          title: 'Listing removed',
          body:
              '“${donation.foodName}” was removed by an administrator, so '
              'your request was cancelled.',
          donationId: donation.id,
          requestId: request.id,
        );
      }
    }
    _addHistory(
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: 'donationRemoved',
      description: 'Donation removed by admin.',
      fromStatus: donation.underReview ? 'Under review' : donation.status.label,
      toStatus: DonationStatus.removed.label,
      reason: why,
    );
    _notify(
      recipientId: donation.donorId,
      type: 'donationRemoved',
      title: 'Listing removed',
      body:
          '“${donation.foodName}” was removed by an administrator. Open '
          'the listing to see the reason.',
      donationId: donation.id,
    );
    notifyListeners();
  }

  /// Update the signed-in admin's own profile.
  UserModel updateAdminProfile({required String name, required String phone}) {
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

/// Quantities for one donation (SRS FR-14, FR-34). [availableToNgos] is
/// what NGOs can still request: the unallocated quantity while the
/// listing is open, 0 once it is fully reserved, closed or expired.
class DonationQuantities {
  const DonationQuantities({
    required this.total,
    required this.reserved,
    required this.collected,
    required this.availableToNgos,
    this.requested = 0,
  });

  final double total;

  /// Sum of pending requests. Pending requests hold no quantity (BR-09).
  final double requested;
  final double reserved;
  final double collected;
  final double availableToNgos;
}

/// Pickup-availability filter for NGO browsing (SRS FR-27).
enum PickupAvailability { any, openNow, today, next24h }

extension PickupAvailabilityX on PickupAvailability {
  String get label {
    switch (this) {
      case PickupAvailability.any:
        return 'Any pickup time';
      case PickupAvailability.openNow:
        return 'Pickup open now';
      case PickupAvailability.today:
        return 'Pickup today';
      case PickupAvailability.next24h:
        return 'Pickup within 24 hours';
    }
  }

  /// Whether the donor's pickup window overlaps the chosen period.
  bool matches(DonationModel d, DateTime now) {
    bool overlaps(DateTime from, DateTime to) =>
        d.pickupStart.isBefore(to) && d.pickupEnd.isAfter(from);
    switch (this) {
      case PickupAvailability.any:
        return true;
      case PickupAvailability.openNow:
        return !d.pickupStart.isAfter(now) && d.pickupEnd.isAfter(now);
      case PickupAvailability.today:
        final end = DateTime(now.year, now.month, now.day + 1);
        return overlaps(now, end);
      case PickupAvailability.next24h:
        return overlaps(now, now.add(const Duration(hours: 24)));
    }
  }
}
