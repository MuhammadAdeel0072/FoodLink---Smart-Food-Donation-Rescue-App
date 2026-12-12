import '../models/donation_history_model.dart';
import '../models/donation_model.dart';
import '../models/notification_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';

/// Phase 6 pickup-request data layer.
///
/// [PickupRequestStore] is the asynchronous durable contract the
/// state layer syncs through: one [PickupSyncBatch] carries every
/// request/donation change, history event and notification produced
/// by a single user action, and the store applies it atomically
/// (one Firestore transaction in `FirestorePickupRequestRepository`;
/// the same validation in [InMemoryPickupRequestRepository], the
/// test fake).
///
/// Privacy split (BR-15, FR-44, FR-59): the pickup-request document
/// never holds pickup instructions or the pickup code. Instructions
/// live in `donationPrivate/{donationId}` (readable by the donor,
/// admins and NGOs with an active approved marker) and the code in
/// `pickupRequestPrivate/{requestId}` (donor/admin only). The models
/// keep both fields in memory; [PickupRequestStore.loadForUser]
/// merges them back only for actors allowed to see them, and never
/// merges the code for an NGO.

/// One request transition in a [PickupSyncBatch]. [before] is null
/// for a newly created request.
class PickupRequestChange {
  const PickupRequestChange({this.before, required this.after});

  final PickupRequestModel? before;
  final PickupRequestModel after;
}

/// One donation workflow change (status/counters/moderation/expiry)
/// in a [PickupSyncBatch]. [persistWorkflow] is false when the
/// donation is included only as context/validation and its workflow
/// fields must not be written by this batch.
class DonationWorkflowChange {
  const DonationWorkflowChange({
    this.before,
    required this.after,
    this.persistWorkflow = true,
  });

  final DonationModel? before;
  final DonationModel after;
  final bool persistWorkflow;
}

/// Everything one user action changed, applied atomically.
class PickupSyncBatch {
  const PickupSyncBatch({
    required this.actor,
    this.requestChanges = const <PickupRequestChange>[],
    this.donationChanges = const <DonationWorkflowChange>[],
    this.events = const <DonationHistoryModel>[],
    this.notifications = const <NotificationModel>[],
    this.enteredPickupCodeByRequestId = const <String, String>{},
    this.requester,
  });

  /// The signed-in user performing the action. Every event and
  /// notification in the batch is encoded with this actor's UID.
  final UserModel actor;
  final List<PickupRequestChange> requestChanges;
  final List<DonationWorkflowChange> donationChanges;
  final List<DonationHistoryModel> events;
  final List<NotificationModel> notifications;

  /// Pickup codes the NGO entered, by request ID, for a
  /// scheduled-to-collected transition or a wrong-code attempt.
  /// The attempt is recorded before the main transaction so a wrong
  /// code still counts when collection is refused.
  final Map<String, String> enteredPickupCodeByRequestId;

  /// Known snapshot of the requesting NGO, when available, so an
  /// approval can recheck that the NGO is still active, email
  /// verified and verification-approved.
  final UserModel? requester;
}

/// Newest notifications [PickupRequestStore.loadForUser] loads
/// (Phase 4 performance). Notifications are an inbox, not a
/// ledger: the screens show the newest first and nothing counts
/// or reconciles against older ones, so the load is capped
/// instead of growing without bound. Mark-all-read still
/// reaches every unread notification (it queries separately).
const int maxLoadedNotifications = 100;

/// Newest pickup events [PickupRequestStore.loadForUser] loads
/// (Phase 4 performance). Events feed history/audit display
/// only; request/donation state itself is never derived from
/// them, so capping the display window cannot change workflow
/// outcomes. Requests are deliberately NOT capped: counts,
/// allocation accounting and duplicate-request checks read the
/// full set.
const int maxLoadedPickupEvents = 100;

/// The actor-scoped data [PickupRequestStore.loadForUser] returns.
/// Requests, events and notifications are newest first; donations
/// are the ones referenced by those requests/events, newest first.
/// Events/notifications are capped at [maxLoadedPickupEvents] /
/// [maxLoadedNotifications] newest.
class PickupDataSnapshot {
  const PickupDataSnapshot({
    this.requests = const <PickupRequestModel>[],
    this.donations = const <DonationModel>[],
    this.events = const <DonationHistoryModel>[],
    this.notifications = const <NotificationModel>[],
  });

  final List<PickupRequestModel> requests;
  final List<DonationModel> donations;
  final List<DonationHistoryModel> events;
  final List<NotificationModel> notifications;
}

/// Asynchronous durable pickup-request store (Phase 6).
abstract class PickupRequestStore {
  /// Validates and atomically applies [batch]. Violations throw
  /// [StateError] (or [ArgumentError] for malformed quantities) and
  /// nothing is written, except a pickup-code attempt, which is
  /// recorded first by design.
  Future<void> applyChanges(PickupSyncBatch batch);

  /// Loads the requests, referenced donations, history events and
  /// notifications visible to [actor], with private pickup details
  /// merged only where the actor may see them (see file doc).
  Future<PickupDataSnapshot> loadForUser(UserModel actor);

  /// Marks one notification read. Only its recipient (or an admin,
  /// for a role-addressed notification) may do this.
  Future<void> markNotificationRead({
    required UserModel actor,
    required String notificationId,
    required DateTime readAt,
  });

  /// Marks every notification visible to [actor] read.
  Future<void> markAllNotificationsRead({
    required UserModel actor,
    required DateTime readAt,
  });
}

/// Synchronous in-memory cache contract the state layer reads
/// through (DEC-08), mirroring `DonationRepository`.
abstract class PickupRequestRepository {
  List<PickupRequestModel> getAll();
  List<PickupRequestModel> getByDonation(String donationId);
  List<PickupRequestModel> getByDonorDonations(List<String> donationIds);
  List<PickupRequestModel> getByNgo(String ngoId);
  PickupRequestModel? getById(String id);
  PickupRequestModel create(PickupRequestModel request);
  PickupRequestModel update(PickupRequestModel request);
}

/// Deterministic active-request lock document ID:
/// `activePickupRequests/{donationId}_{ngoUid}`.
String pickupLockKey(String donationId, String ngoUid) =>
    '${donationId}_$ngoUid';

// ---------------------------------------------------------------------------
// Stored records for the Phase 6 collections. These are the shared
// in-memory representation the workflow planner validates against;
// the Firestore repository encodes/decodes them to documents.
// ---------------------------------------------------------------------------

class PickupActiveLockRecord {
  const PickupActiveLockRecord({
    required this.donationId,
    required this.donorUid,
    required this.ngoUid,
    required this.requestId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String donationId;
  final String donorUid;
  final String ngoUid;
  final String requestId;

  /// 'active' or 'released'.
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isActive => status == 'active';

  PickupActiveLockRecord copyWith({
    String? requestId,
    String? status,
    DateTime? updatedAt,
  }) {
    return PickupActiveLockRecord(
      donationId: donationId,
      donorUid: donorUid,
      ngoUid: ngoUid,
      requestId: requestId ?? this.requestId,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class PickupAllocationRecord {
  const PickupAllocationRecord({
    required this.requestId,
    required this.donationId,
    required this.donorUid,
    required this.ngoUid,
    required this.reservedQuantity,
    required this.collectedQuantity,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String requestId;
  final String donationId;
  final String donorUid;
  final String ngoUid;
  final double reservedQuantity;
  final double collectedQuantity;

  /// 'active', 'collected', 'delivered', 'released' or 'refused'.
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;

  PickupAllocationRecord copyWith({
    double? collectedQuantity,
    String? status,
    DateTime? updatedAt,
  }) {
    return PickupAllocationRecord(
      requestId: requestId,
      donationId: donationId,
      donorUid: donorUid,
      ngoUid: ngoUid,
      reservedQuantity: reservedQuantity,
      collectedQuantity: collectedQuantity ?? this.collectedQuantity,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class DonationPrivateRecord {
  const DonationPrivateRecord({
    required this.donationId,
    required this.donorUid,
    required this.exactAddress,
    required this.pickupInstructions,
    required this.donorContact,
    required this.createdAt,
    required this.updatedAt,
  });

  final String donationId;
  final String donorUid;
  final String exactAddress;
  final String pickupInstructions;
  final String donorContact;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class ApprovedNgoMarkerRecord {
  const ApprovedNgoMarkerRecord({
    required this.donationId,
    required this.ngoUid,
    required this.requestId,
    required this.active,
    required this.approvedAt,
    required this.updatedAt,
  });

  final String donationId;
  final String ngoUid;
  final String requestId;
  final bool active;
  final DateTime approvedAt;
  final DateTime updatedAt;

  ApprovedNgoMarkerRecord copyWith({
    String? requestId,
    bool? active,
    DateTime? approvedAt,
    DateTime? updatedAt,
  }) {
    return ApprovedNgoMarkerRecord(
      donationId: donationId,
      ngoUid: ngoUid,
      requestId: requestId ?? this.requestId,
      active: active ?? this.active,
      approvedAt: approvedAt ?? this.approvedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class PickupRequestPrivateRecord {
  const PickupRequestPrivateRecord({
    required this.requestId,
    required this.donationId,
    required this.donorUid,
    required this.ngoUid,
    required this.pickupCode,
    required this.failedCodeAttempts,
    required this.pickupInstructions,
    required this.createdAt,
    required this.updatedAt,
  });

  final String requestId;
  final String donationId;
  final String donorUid;
  final String ngoUid;
  final String pickupCode;
  final int failedCodeAttempts;
  final String pickupInstructions;
  final DateTime createdAt;
  final DateTime updatedAt;

  PickupRequestPrivateRecord copyWith({
    String? pickupCode,
    int? failedCodeAttempts,
    String? pickupInstructions,
    DateTime? updatedAt,
  }) {
    return PickupRequestPrivateRecord(
      requestId: requestId,
      donationId: donationId,
      donorUid: donorUid,
      ngoUid: ngoUid,
      pickupCode: pickupCode ?? this.pickupCode,
      failedCodeAttempts: failedCodeAttempts ?? this.failedCodeAttempts,
      pickupInstructions: pickupInstructions ?? this.pickupInstructions,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class PickupCodeAttemptRecord {
  const PickupCodeAttemptRecord({
    required this.requestId,
    required this.donationId,
    required this.donorUid,
    required this.ngoUid,
    required this.attemptedCode,
    required this.attemptCount,
    required this.updatedAt,
  });

  final String requestId;
  final String donationId;
  final String donorUid;
  final String ngoUid;
  final String attemptedCode;
  final int attemptCount;
  final DateTime updatedAt;
}

class PickupDistributionRecord {
  const PickupDistributionRecord({
    required this.requestId,
    required this.donationId,
    required this.donorUid,
    required this.ngoUid,
    required this.quantityDistributed,
    required this.quantityRemaining,
    required this.beneficiaryCount,
    required this.distributionAt,
    required this.exceptionReason,
    required this.note,
    required this.createdAt,
    required this.updatedAt,
  });

  final String requestId;
  final String donationId;
  final String donorUid;
  final String ngoUid;
  final double quantityDistributed;
  final double quantityRemaining;
  final int? beneficiaryCount;
  final DateTime distributionAt;
  final String exceptionReason;
  final String note;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// A history event plus the donor/NGO scope it is visible to.
class PickupEventRecord {
  const PickupEventRecord({
    required this.event,
    required this.donorUid,
    required this.ngoUid,
    this.quantity,
  });

  final DonationHistoryModel event;
  final String donorUid;
  final String ngoUid;
  final double? quantity;
}

/// The full set of Phase 6 records the planner works on. The
/// in-memory fake holds all of it; the Firestore repository loads
/// only the documents a batch touches, plans against them, and
/// writes back the touched records in one transaction.
class PickupWorkflowState {
  PickupWorkflowState({
    Map<String, PickupRequestModel>? requests,
    Map<String, DonationModel>? donations,
    Map<String, PickupActiveLockRecord>? locks,
    Map<String, PickupAllocationRecord>? allocations,
    Map<String, DonationPrivateRecord>? donationPrivate,
    Map<String, ApprovedNgoMarkerRecord>? markers,
    Map<String, PickupRequestPrivateRecord>? requestPrivate,
    Map<String, PickupCodeAttemptRecord>? attempts,
    Map<String, PickupDistributionRecord>? distributions,
    Map<String, PickupEventRecord>? events,
    Map<String, NotificationModel>? notifications,
  }) : requests = requests ?? <String, PickupRequestModel>{},
       donations = donations ?? <String, DonationModel>{},
       locks = locks ?? <String, PickupActiveLockRecord>{},
       allocations = allocations ?? <String, PickupAllocationRecord>{},
       donationPrivate = donationPrivate ?? <String, DonationPrivateRecord>{},
       markers = markers ?? <String, ApprovedNgoMarkerRecord>{},
       requestPrivate =
           requestPrivate ?? <String, PickupRequestPrivateRecord>{},
       attempts = attempts ?? <String, PickupCodeAttemptRecord>{},
       distributions = distributions ?? <String, PickupDistributionRecord>{},
       events = events ?? <String, PickupEventRecord>{},
       notifications = notifications ?? <String, NotificationModel>{};

  final Map<String, PickupRequestModel> requests;
  final Map<String, DonationModel> donations;

  /// By [pickupLockKey].
  final Map<String, PickupActiveLockRecord> locks;

  /// By request ID.
  final Map<String, PickupAllocationRecord> allocations;

  /// By donation ID.
  final Map<String, DonationPrivateRecord> donationPrivate;

  /// By [pickupLockKey] (donation + NGO).
  final Map<String, ApprovedNgoMarkerRecord> markers;

  /// By request ID.
  final Map<String, PickupRequestPrivateRecord> requestPrivate;

  /// By request ID.
  final Map<String, PickupCodeAttemptRecord> attempts;

  /// By request ID.
  final Map<String, PickupDistributionRecord> distributions;

  /// By event ID.
  final Map<String, PickupEventRecord> events;

  /// By notification ID.
  final Map<String, NotificationModel> notifications;

  // Records the planner changed; the Firestore repository writes
  // exactly these back.
  final Set<String> touchedRequestIds = <String>{};
  final Set<String> touchedDonationIds = <String>{};
  final Set<String> touchedLockKeys = <String>{};
  final Set<String> touchedAllocationIds = <String>{};
  final Set<String> touchedDonationPrivateIds = <String>{};
  final Set<String> touchedMarkerKeys = <String>{};
  final Set<String> touchedRequestPrivateIds = <String>{};
  final Set<String> touchedAttemptIds = <String>{};
  final Set<String> touchedDistributionIds = <String>{};
  final Set<String> touchedEventIds = <String>{};
  final Set<String> touchedNotificationIds = <String>{};

  PickupWorkflowState clone() {
    return PickupWorkflowState(
      requests: Map.of(requests),
      donations: Map.of(donations),
      locks: Map.of(locks),
      allocations: Map.of(allocations),
      donationPrivate: Map.of(donationPrivate),
      markers: Map.of(markers),
      requestPrivate: Map.of(requestPrivate),
      attempts: Map.of(attempts),
      distributions: Map.of(distributions),
      events: Map.of(events),
      notifications: Map.of(notifications),
    );
  }
}

// ---------------------------------------------------------------------------
// Workflow planner: validation + side effects, shared by both stores.
// ---------------------------------------------------------------------------

enum _ChangeKind {
  create,
  approve,
  reject,
  cancelPending,
  expirePending,
  confirm,
  cancelApproved,
  refuse,
  expireApproved,
  collect,
  deliver,
  disputeOpen,
  disputeClose,
  noShow,
  coordination,
  codeFail,
  handoverFallback,
}

class _PlannedRequest {
  _PlannedRequest({
    required this.change,
    required this.kind,
    required this.donation,
    required this.current,
    required this.resolvedInstructions,
    required this.resolvedCode,
    required this.resolvedFailedAttempts,
  });

  final PickupRequestChange change;
  final _ChangeKind kind;
  final DonationModel donation;

  /// The stored request with private fields merged (null on create).
  final PickupRequestModel? current;
  final String resolvedInstructions;
  final String resolvedCode;
  final int resolvedFailedAttempts;

  PickupRequestModel get after => change.after;
  PickupRequestStatus? get fromStatus => current?.status;
}

/// Validates a [PickupSyncBatch] against a [PickupWorkflowState]
/// and returns the new state with every side effect applied
/// (locks, allocations, private documents, markers, counters,
/// distribution records, events, notifications). Throws without
/// mutating [initial] when the batch is not allowed.
class PickupWorkflowPlanner {
  static const double _eps = 1e-9;

  static bool _close(double a, double b) => (a - b).abs() <= 1e-6;

  static bool _sameInstant(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.millisecondsSinceEpoch == b.millisecondsSinceEpoch;
  }

  /// Whether [change] is a pickup-code attempt whose entered code
  /// must be recorded before the main transaction: a collection
  /// attempt, or a wrong-code attempt that only increments the
  /// failed-attempt count.
  static bool isPickupCodeAttemptChange(PickupRequestChange change) {
    final before = change.before;
    if (before == null || before.status != PickupRequestStatus.scheduled) {
      return false;
    }
    if (change.after.status == PickupRequestStatus.collected) return true;
    return change.after.status == PickupRequestStatus.scheduled &&
        change.after.failedCodeAttempts > before.failedCodeAttempts;
  }

  /// Records one entered-code attempt into [state] (mutating it),
  /// refusing when the code is already locked. This runs before
  /// the main transaction so the attempt survives a refused
  /// collection. The caller persists the attempt record.
  ///
  /// [pickupCodeCheckedByRules] is the Firestore path: the NGO
  /// client never reads `pickupRequestPrivate` (rules deny it), so
  /// no private record is required here and the lock is enforced
  /// from the attempt record alone; the collect rule compares the
  /// attempted code against the private code server-side. The
  /// in-memory fake keeps the private record and refuses a wrong
  /// code itself.
  static PickupCodeAttemptRecord recordCodeAttempt(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    String requestId,
    String enteredCode, {
    DateTime? now,
    bool pickupCodeCheckedByRules = false,
  }) {
    final actor = batch.actor;
    final request = state.requests[requestId];
    if (request == null) {
      throw StateError('Pickup request not found.');
    }
    if (actor.role != 'NGO' || request.ngoId != actor.id) {
      throw StateError('Only the requesting NGO can enter the pickup code.');
    }
    if (actor.status == AccountStatus.suspended) {
      throw StateError('Your account is suspended.');
    }
    if (request.status != PickupRequestStatus.scheduled) {
      throw StateError('Only a scheduled pickup can be collected.');
    }
    if (enteredCode.trim().isEmpty) {
      throw ArgumentError('Enter the pickup code from the donor.');
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(enteredCode.trim())) {
      throw ArgumentError('Enter the 6-digit pickup code from the donor.');
    }
    final private = state.requestPrivate[requestId];
    if (!pickupCodeCheckedByRules &&
        (private == null || private.pickupCode.isEmpty)) {
      throw StateError('The donor has not confirmed this pickup yet.');
    }
    final existing = state.attempts[requestId];
    final count = existing?.attemptCount ?? 0;
    if (count >= PickupRequestModel.maxCodeAttempts ||
        (private != null &&
            private.failedCodeAttempts >= PickupRequestModel.maxCodeAttempts)) {
      throw StateError(
        'Too many wrong pickup codes. Ask the donor to confirm the '
        'handover in the app.',
      );
    }
    final donorUid = request.donorId.isNotEmpty
        ? request.donorId
        : (private?.donorUid ?? '');
    if (donorUid.isEmpty) {
      throw StateError('Pickup request not found.');
    }
    final record = PickupCodeAttemptRecord(
      requestId: requestId,
      donationId: request.donationId,
      donorUid: donorUid,
      ngoUid: request.ngoId,
      attemptedCode: enteredCode.trim(),
      attemptCount: count + 1,
      updatedAt: now ?? DateTime.now(),
    );
    state.attempts[requestId] = record;
    return record;
  }

  /// [pickupCodeCheckedByRules]: Firestore path for an NGO actor.
  /// The private code record is intentionally absent from [initial]
  /// (the NGO may never read it), so code equality and the
  /// private-record requirement are skipped here and enforced by
  /// the collect security rule instead; attempt counting and the
  /// 5-attempt lock still run from the attempt record. The
  /// in-memory fake passes false and refuses a wrong code itself.
  static PickupWorkflowState apply(
    PickupWorkflowState initial,
    PickupSyncBatch batch, {
    Set<String> preRecordedCodeRequestIds = const <String>{},
    DateTime? now,
    bool pickupCodeCheckedByRules = false,
  }) {
    final at = now ?? DateTime.now();
    final actor = batch.actor;
    if (actor.id.isEmpty ||
        (actor.role != 'Donor' &&
            actor.role != 'NGO' &&
            actor.role != 'Admin')) {
      throw StateError('A signed-in donor, NGO or admin is required.');
    }
    _requireUnique(
      batch.requestChanges.map((c) => c.after.id),
      'pickup request',
    );
    _requireUnique(batch.donationChanges.map((c) => c.after.id), 'donation');
    _requireUnique(batch.events.map((e) => e.id), 'history event');
    _requireUnique(batch.notifications.map((n) => n.id), 'notification');
    for (final entry in batch.enteredPickupCodeByRequestId.entries) {
      if (!batch.requestChanges.any((c) => c.after.id == entry.key)) {
        throw StateError(
          'A pickup code was supplied for a request that is not '
          'changing in this batch.',
        );
      }
    }

    final state = initial.clone();

    // Plan every request change against the stored state first.
    final planned = <_PlannedRequest>[
      for (final change in batch.requestChanges)
        _planRequest(
          state,
          batch,
          change,
          at,
          pickupCodeCheckedByRules: pickupCodeCheckedByRules,
          attemptPreRecorded: preRecordedCodeRequestIds.contains(
            change.after.id,
          ),
        ),
    ];
    final plannedById = {for (final p in planned) p.after.id: p};
    final donationChangeById = {
      for (final c in batch.donationChanges) c.after.id: c,
    };

    // Privacy: no private instruction/code text in events or
    // notifications (FR-59).
    _checkPrivacy(state, batch, planned);

    // Donation workflow (counters/status/moderation) per affected
    // donation, including donations with no explicit change whose
    // counters move because of a request transition.
    final affectedDonationIds = <String>{
      for (final p in planned) p.donation.id,
      for (final c in batch.donationChanges) c.after.id,
    };
    final resolvedDonations = <String, DonationModel>{};
    for (final donationId in affectedDonationIds) {
      resolvedDonations[donationId] = _planDonation(
        state,
        batch,
        donationId,
        planned.where((p) => p.donation.id == donationId).toList(),
        donationChangeById[donationId],
        at,
      );
    }

    // Events and notifications are validated/derived before any
    // mutation, so a bad one refuses the whole batch.
    final eventRecords = <PickupEventRecord>[
      for (final event in batch.events)
        _planEvent(state, batch, event, plannedById),
    ];
    final notifications = <NotificationModel>[
      for (final notification in batch.notifications)
        _planNotification(state, batch, notification, plannedById),
    ];

    // ---- Apply mutations to the cloned state. ----
    for (final p in planned) {
      _applyRequest(
        state,
        batch,
        p,
        preRecordedCodeRequestIds,
        at,
        pickupCodeCheckedByRules: pickupCodeCheckedByRules,
      );
    }
    for (final entry in resolvedDonations.entries) {
      final change = donationChangeById[entry.key];
      if (change != null && !change.persistWorkflow) continue;
      final stored = state.donations[entry.key]!;
      state.donations[entry.key] = entry.value;
      if (_workflowDiffers(stored, entry.value)) {
        state.touchedDonationIds.add(entry.key);
      }
    }
    for (final record in eventRecords) {
      state.events[record.event.id] = record;
      state.touchedEventIds.add(record.event.id);
    }
    for (final notification in notifications) {
      state.notifications[notification.id] = notification;
      state.touchedNotificationIds.add(notification.id);
    }
    return state;
  }

  static void _requireUnique(Iterable<String> ids, String what) {
    final seen = <String>{};
    for (final id in ids) {
      if (id.isEmpty) throw StateError('A $what ID is missing.');
      if (!seen.add(id)) {
        throw StateError('Duplicate $what change for $id in one batch.');
      }
    }
  }

  static void _requireActive(UserModel actor) {
    if (actor.status == AccountStatus.suspended) {
      throw StateError('Your account is suspended.');
    }
  }

  static void _requireNgoEligible(UserModel user, String action) {
    if (user.role != 'NGO') {
      throw StateError('Only an NGO account can $action.');
    }
    if (user.status == AccountStatus.suspended) {
      throw StateError('This NGO account is suspended.');
    }
    if (!user.emailVerified) {
      throw StateError('Verify your email address before requesting a pickup.');
    }
    if (user.verificationStatus != NgoVerificationStatus.verified) {
      throw StateError(
        'Only a verified NGO can $action. Complete NGO verification '
        'first.',
      );
    }
  }

  /// Pickup instants must be inside the donor window and by the
  /// deadline, not in the past beyond clock-skew tolerance —
  /// mirroring firestore.rules and Functions validation (Phase 8).
  static void _validatePickupInstant(
    DateTime time,
    DonationModel donation,
    DateTime at,
  ) {
    if (time.isBefore(at.subtract(const Duration(minutes: 5)))) {
      throw ArgumentError('Pickup time cannot be in the past.');
    }
    if (time.isBefore(donation.pickupStart) ||
        time.isAfter(donation.pickupEnd)) {
      throw ArgumentError(
        "Pickup time must be inside the donor's pickup window.",
      );
    }
    if (time.isAfter(donation.safeUseDeadline)) {
      throw ArgumentError('Pickup time must be before the safe-use deadline.');
    }
  }

  static double _remainingOf(DonationModel d) {
    final remaining = d.remainingQuantity ?? (d.quantity - d.allocatedQuantity);
    return remaining < 0 ? 0 : remaining;
  }

  /// The stored request with its private fields merged, for
  /// comparison against the batch's after-model.
  ///
  /// Failed attempts are derived from the attempt record when a
  /// real entered code is recorded there: it is the NGO-writable
  /// record, while `pickupRequestPrivate.failedCodeAttempts` is
  /// donor-written at confirmation and never updated by the NGO.
  /// [attemptPreRecorded] means the attempt count already includes
  /// the entry this batch is processing, so the count *before*
  /// that entry is the current failed count. After a code
  /// collection the final (correct) entry is not a failure.
  static PickupRequestModel _currentWithPrivate(
    PickupWorkflowState state,
    PickupRequestModel stored, {
    bool attemptPreRecorded = false,
  }) {
    final private = state.requestPrivate[stored.id];
    final donation = state.donations[stored.donationId];
    final attempt = state.attempts[stored.id];
    var failed = private?.failedCodeAttempts ?? stored.failedCodeAttempts;
    if (attempt != null && attempt.attemptedCode.isNotEmpty) {
      failed = attempt.attemptCount - (attemptPreRecorded ? 1 : 0);
      if (!attemptPreRecorded &&
          (stored.status == PickupRequestStatus.collected ||
              stored.status == PickupRequestStatus.delivered) &&
          stored.handover?.method == HandoverMethod.pickupCode) {
        failed -= 1;
      }
      if (failed < 0) failed = 0;
      if (failed > PickupRequestModel.maxCodeAttempts) {
        failed = PickupRequestModel.maxCodeAttempts;
      }
    }
    return stored.copyWith(
      donorId: stored.donorId.isNotEmpty
          ? stored.donorId
          : (donation?.donorId ?? private?.donorUid ?? ''),
      pickupInstructions:
          private?.pickupInstructions ?? stored.pickupInstructions,
      pickupCode: private?.pickupCode ?? stored.pickupCode,
      failedCodeAttempts: failed,
    );
  }

  static _PlannedRequest _planRequest(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    PickupRequestChange change,
    DateTime at, {
    bool pickupCodeCheckedByRules = false,
    bool attemptPreRecorded = false,
  }) {
    final after = change.after;
    final donation = state.donations[after.donationId];
    if (donation == null) {
      throw StateError('The donation for this request was not found.');
    }
    if (after.donorId.isNotEmpty && after.donorId != donation.donorId) {
      throw StateError('The request donor does not own this donation.');
    }
    final stored = state.requests[after.id];

    if (change.before == null) {
      if (stored != null) {
        throw StateError('A pickup request with this ID already exists.');
      }
      _validateCreate(state, batch, after, donation, at);
      return _PlannedRequest(
        change: change,
        kind: _ChangeKind.create,
        donation: donation,
        current: null,
        resolvedInstructions: '',
        resolvedCode: '',
        resolvedFailedAttempts: 0,
      );
    }

    if (stored == null) {
      throw StateError('Pickup request not found.');
    }
    final current = _currentWithPrivate(
      state,
      stored,
      attemptPreRecorded: attemptPreRecorded,
    );
    final before = change.before!;
    // createdAt is deliberately not compared: the stored value is
    // a server timestamp while the batch model may still carry
    // the client creation time. The stored value is preserved on
    // write (planner and encoder), and the rules exclude it from
    // update affected keys, so it cannot be changed either way.
    if (before.id != after.id ||
        before.donationId != after.donationId ||
        before.ngoId != after.ngoId ||
        before.status != current.status ||
        (before.donorId.isNotEmpty && before.donorId != donation.donorId) ||
        !_close(before.requestedQuantity, current.requestedQuantity) ||
        before.unit != current.unit) {
      throw StateError(
        'This pickup request changed since it was loaded. Reload '
        'and try again.',
      );
    }
    // Immutable fields (task contract).
    if (after.donationId != current.donationId ||
        after.ngoId != current.ngoId ||
        !_close(after.requestedQuantity, current.requestedQuantity) ||
        after.unit != current.unit) {
      throw StateError(
        'A pickup request\'s donation, NGO, quantity and unit '
        'cannot change.',
      );
    }

    final kind = _kindFor(state, batch, change, current, after, donation);
    _authorize(state, batch, kind, current, after, donation, at);
    _validateFields(
      state,
      batch,
      kind,
      current,
      after,
      donation,
      at,
      pickupCodeCheckedByRules: pickupCodeCheckedByRules,
    );

    // Resolve private fields.
    var instructions = current.pickupInstructions;
    var code = current.pickupCode;
    var failed = current.failedCodeAttempts;
    if (kind == _ChangeKind.confirm) {
      instructions = after.pickupInstructions.trim();
      if (code.isEmpty) code = after.pickupCode.trim();
    } else if (kind == _ChangeKind.codeFail) {
      // A codeFail batch with no entered code reports an attempt
      // that was already recorded (the collect transaction the
      // rules refused); it must not count the entry twice.
      final alreadyRecorded =
          !batch.enteredPickupCodeByRequestId.containsKey(after.id) &&
          state.attempts.containsKey(after.id);
      failed = alreadyRecorded
          ? current.failedCodeAttempts
          : current.failedCodeAttempts + 1;
    }
    return _PlannedRequest(
      change: change,
      kind: kind,
      donation: donation,
      current: current,
      resolvedInstructions: instructions,
      resolvedCode: code,
      resolvedFailedAttempts: failed,
    );
  }

  static void _validateCreate(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    PickupRequestModel after,
    DonationModel donation,
    DateTime at,
  ) {
    final actor = batch.actor;
    _requireNgoEligible(actor, 'request a pickup');
    if (after.ngoId != actor.id) {
      throw StateError('An NGO can only request pickups as itself.');
    }
    if (after.status != PickupRequestStatus.pending ||
        after.confirmedPickupTime != null ||
        after.collectedQuantity != null ||
        after.collectedAt != null ||
        after.deliveredAt != null ||
        after.distributedQuantity != null ||
        after.beneficiaryCount != null ||
        after.remainingAfterDistribution != null ||
        after.distributionException != null ||
        after.rescheduleProposal != null ||
        after.noShowReport != null ||
        after.expiredAt != null ||
        after.collectionRejection != null ||
        after.statusBeforeDispute != null ||
        after.handover != null ||
        after.pickupInstructions.trim().isNotEmpty ||
        after.pickupCode.trim().isNotEmpty ||
        after.failedCodeAttempts != 0 ||
        after.decisionReason.trim().isNotEmpty) {
      throw StateError('A new pickup request must start as pending.');
    }
    if (after.ngoId == donation.donorId) {
      throw StateError('You cannot request your own donation.');
    }
    if (after.donationName != donation.foodName ||
        after.ngoName != actor.name ||
        after.ngoContact.trim().length > 300) {
      throw StateError('This pickup request does not match the listing.');
    }
    if (!donation.status.isOpen || donation.expiredAt != null) {
      throw StateError('This donation is no longer available.');
    }
    if (donation.safeUseDeadline.isBefore(at)) {
      throw StateError(
        'This donation is past its safe-use deadline and cannot be '
        'requested.',
      );
    }
    if (!after.requestedQuantity.isFinite ||
        after.requestedQuantity <= 0 ||
        after.requestedQuantity > _remainingOf(donation) + _eps) {
      throw ArgumentError(
        'Requested quantity must be more than zero and no more '
        'than the remaining quantity.',
      );
    }
    if (!donation.divisible &&
        (after.requestedQuantity - donation.quantity).abs() > _eps) {
      throw ArgumentError(
        'This donation is not divisible; request the whole quantity.',
      );
    }
    if (after.unit != donation.unit) {
      throw StateError('The request unit does not match the donation.');
    }
    _validatePickupInstant(after.proposedPickupTime, donation, at);
    if (after.message.trim().length > 300) {
      throw ArgumentError('Message must be 300 characters or fewer.');
    }
    if (after.distributionNote.trim().isNotEmpty) {
      throw StateError('A new pickup request must start as pending.');
    }
    final lock = state.locks[pickupLockKey(donation.id, after.ngoId)];
    if (lock != null && lock.isActive) {
      throw StateError('You have already requested this donation.');
    }
    if (state.allocations.containsKey(after.id) ||
        state.requestPrivate.containsKey(after.id)) {
      throw StateError('A pickup request with this ID already exists.');
    }
  }

  static _ChangeKind _kindFor(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    PickupRequestChange change,
    PickupRequestModel current,
    PickupRequestModel after,
    DonationModel donation,
  ) {
    final from = current.status;
    final to = after.status;
    if (from != to &&
        !(requestTransitions[from] ?? const <PickupRequestStatus>{}).contains(
          to,
        )) {
      throw StateError(
        'A ${from.label.toLowerCase()} request cannot become '
        '${to.label.toLowerCase()}.',
      );
    }
    if (from == PickupRequestStatus.pending) {
      return switch (to) {
        PickupRequestStatus.approved => _ChangeKind.approve,
        PickupRequestStatus.rejected => _ChangeKind.reject,
        PickupRequestStatus.cancelled => _ChangeKind.cancelPending,
        PickupRequestStatus.expired => _ChangeKind.expirePending,
        _ => throw StateError('A pending request cannot change that way.'),
      };
    }
    if (to == PickupRequestStatus.disputed &&
        from != PickupRequestStatus.disputed) {
      return _ChangeKind.disputeOpen;
    }
    if (from == PickupRequestStatus.disputed) {
      if (to == PickupRequestStatus.disputed) {
        return _ChangeKind.coordination;
      }
      return _ChangeKind.disputeClose;
    }
    if (from == to && from == PickupRequestStatus.scheduled) {
      // Same-status scheduled changes: a wrong-code attempt, the
      // donor handover fallback, reschedule coordination, or a
      // donor confirmation update.
      if (change.before != null &&
          after.failedCodeAttempts > change.before!.failedCodeAttempts) {
        return _ChangeKind.codeFail;
      }
      if (current.handover == null &&
          after.handover?.method == HandoverMethod.donorConfirmed) {
        return _ChangeKind.handoverFallback;
      }
      final proposal = current.rescheduleProposal;
      final instructionsChanged =
          after.pickupInstructions.trim().isNotEmpty &&
          after.pickupInstructions.trim() != current.pickupInstructions.trim();
      final proposalChange = !_proposalEquals(
        after.rescheduleProposal,
        proposal,
      );
      if (proposalChange && !instructionsChanged) {
        return _ChangeKind.coordination;
      }
      if (batch.actor.role == 'Donor' &&
          (instructionsChanged ||
              !_sameInstant(
                after.confirmedPickupTime,
                current.confirmedPickupTime,
              ))) {
        return _ChangeKind.confirm;
      }
      return _ChangeKind.coordination;
    }
    if (to == PickupRequestStatus.scheduled &&
        (from == PickupRequestStatus.approved ||
            from == PickupRequestStatus.noShow)) {
      // A reschedule acceptance after a no-show also lands on
      // scheduled; it is coordination, not a donor confirmation,
      // when the confirmed time becomes the proposed time and
      // instructions do not change.
      final proposal = current.rescheduleProposal;
      final instructionsChanged =
          after.pickupInstructions.trim().isNotEmpty &&
          after.pickupInstructions.trim() != current.pickupInstructions.trim();
      if (proposal != null &&
          after.rescheduleProposal == null &&
          _sameInstant(after.confirmedPickupTime, proposal.proposedTime) &&
          !instructionsChanged &&
          batch.actor.role == 'NGO') {
        return _ChangeKind.coordination;
      }
      return _ChangeKind.confirm;
    }
    if (to == PickupRequestStatus.cancelled) {
      if (after.collectionRejection != null &&
          current.collectionRejection == null) {
        return _ChangeKind.refuse;
      }
      return _ChangeKind.cancelApproved;
    }
    if (to == PickupRequestStatus.expired) {
      return _ChangeKind.expireApproved;
    }
    if (from == PickupRequestStatus.scheduled &&
        to == PickupRequestStatus.collected) {
      return _ChangeKind.collect;
    }
    if (from == PickupRequestStatus.collected &&
        to == PickupRequestStatus.delivered) {
      return _ChangeKind.deliver;
    }
    if (from == PickupRequestStatus.scheduled &&
        to == PickupRequestStatus.noShow) {
      return _ChangeKind.noShow;
    }
    if (from == to) {
      if (from == PickupRequestStatus.approved ||
          from == PickupRequestStatus.scheduled ||
          from == PickupRequestStatus.noShow) {
        return _ChangeKind.coordination;
      }
      throw StateError(
        'A ${from.label.toLowerCase()} request cannot be changed.',
      );
    }
    throw StateError(
      'A ${from.label.toLowerCase()} request cannot become '
      '${to.label.toLowerCase()}.',
    );
  }

  static bool _isDonorOwner(UserModel actor, DonationModel donation) =>
      actor.role == 'Donor' && actor.id == donation.donorId;

  static bool _isNgoOwner(UserModel actor, PickupRequestModel request) =>
      actor.role == 'NGO' && actor.id == request.ngoId;

  static bool _isParticipant(
    UserModel actor,
    PickupRequestModel request,
    DonationModel donation,
  ) => _isDonorOwner(actor, donation) || _isNgoOwner(actor, request);

  static void _authorize(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    _ChangeKind kind,
    PickupRequestModel current,
    PickupRequestModel after,
    DonationModel donation,
    DateTime at,
  ) {
    final actor = batch.actor;
    final donationChange = batch.donationChanges
        .where((c) => c.after.id == donation.id)
        .firstOrNull;
    switch (kind) {
      case _ChangeKind.create:
        break;
      case _ChangeKind.approve:
      case _ChangeKind.reject:
      case _ChangeKind.confirm:
      case _ChangeKind.handoverFallback:
        _requireActive(actor);
        if (!_isDonorOwner(actor, donation)) {
          throw StateError(
            'Only the donor who owns this donation can do this.',
          );
        }
      case _ChangeKind.cancelPending:
        _requireActive(actor);
        if (_isNgoOwner(actor, current)) break;
        // The donor (cancelling the donation) or an admin (removing
        // the listing) closes pending requests with the donation.
        final closesDonation =
            donationChange != null &&
            donationChange.after.status == DonationStatus.cancelled &&
            donation.status != DonationStatus.cancelled;
        if (_isDonorOwner(actor, donation) && closesDonation) break;
        if (actor.role == 'Admin' &&
            closesDonation &&
            donationChange.after.cancelledByAdmin) {
          break;
        }
        throw StateError(
          'Only the requesting NGO can cancel this pending request.',
        );
      case _ChangeKind.expirePending:
      case _ChangeKind.expireApproved:
        // Expiry is system-like once the deadline has passed, but
        // only a participant, the donor or an admin may trigger it
        // (Phase 8; suspension does not block expiry).
        if (!_isParticipant(actor, current, donation) &&
            actor.role != 'Admin') {
          throw StateError(
            'Only a participant or an administrator can expire '
            'this pickup.',
          );
        }
        if (!donation.safeUseDeadline.isBefore(at)) {
          throw StateError(
            'This donation has not passed its safe-use deadline.',
          );
        }
      case _ChangeKind.cancelApproved:
      case _ChangeKind.noShow:
      case _ChangeKind.disputeOpen:
      case _ChangeKind.coordination:
        _requireActive(actor);
        if (!_isParticipant(actor, current, donation)) {
          // A second dispute report joining an already-disputed
          // pickup may also be queued by an admin.
          if (!(kind == _ChangeKind.coordination &&
              current.status == PickupRequestStatus.disputed &&
              actor.role == 'Admin')) {
            throw StateError(
              'Only the donor and the approved NGO can do this.',
            );
          }
        }
      case _ChangeKind.refuse:
      case _ChangeKind.collect:
      case _ChangeKind.deliver:
      case _ChangeKind.codeFail:
        _requireActive(actor);
        if (!_isNgoOwner(actor, current)) {
          throw StateError('Only the requesting NGO can do this.');
        }
        if (kind == _ChangeKind.collect || kind == _ChangeKind.codeFail) {
          // Eligibility is rechecked at collection (Phase 8).
          _requireNgoEligible(actor, 'collect this pickup');
        }
      case _ChangeKind.disputeClose:
        _requireActive(actor);
        if (actor.role != 'Admin') {
          throw StateError('Only an administrator can resolve a dispute.');
        }
    }
  }

  static bool _proposalEquals(RescheduleProposal? a, RescheduleProposal? b) {
    if (a == null || b == null) return a == b;
    return _sameInstant(a.proposedTime, b.proposedTime) &&
        a.proposedByRole == b.proposedByRole &&
        a.proposedById == b.proposedById &&
        a.proposedByName == b.proposedByName &&
        _sameInstant(a.createdAt, b.createdAt) &&
        a.reason == b.reason;
  }

  static bool _noShowEquals(NoShowReport? a, NoShowReport? b) {
    if (a == null || b == null) return a == b;
    return a.reportedByRole == b.reportedByRole &&
        a.reportedById == b.reportedById &&
        _sameInstant(a.reportedAt, b.reportedAt) &&
        a.notes == b.notes;
  }

  static bool _rejectionEquals(CollectionRejection? a, CollectionRejection? b) {
    if (a == null || b == null) return a == b;
    return a.reason == b.reason &&
        _sameInstant(a.recordedAt, b.recordedAt) &&
        a.note == b.note;
  }

  static bool _handoverEquals(
    HandoverConfirmation? a,
    HandoverConfirmation? b,
  ) {
    if (a == null || b == null) return a == b;
    return a.method == b.method &&
        _sameInstant(a.confirmedAt, b.confirmedAt) &&
        a.confirmedById == b.confirmedById &&
        a.reason == b.reason;
  }

  static void _validateFields(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    _ChangeKind kind,
    PickupRequestModel current,
    PickupRequestModel after,
    DonationModel donation,
    DateTime at, {
    bool pickupCodeCheckedByRules = false,
  }) {
    final actor = batch.actor;
    // Fields that may differ from the stored request for this kind.
    final allowed = switch (kind) {
      _ChangeKind.create => const <String>{},
      _ChangeKind.approve => const <String>{},
      _ChangeKind.reject => const {'decisionReason'},
      _ChangeKind.cancelPending => const {'decisionReason', 'proposal'},
      _ChangeKind.expirePending => const {
        'decisionReason',
        'expiredAt',
        'proposal',
      },
      _ChangeKind.confirm => const {'confirmedPickupTime', 'proposal'},
      _ChangeKind.cancelApproved => const {'decisionReason', 'proposal'},
      _ChangeKind.refuse => const {
        'decisionReason',
        'proposal',
        'collectionRejection',
        'collectedQuantity',
      },
      _ChangeKind.expireApproved => const {
        'decisionReason',
        'expiredAt',
        'proposal',
      },
      _ChangeKind.collect => const {
        'collectedQuantity',
        'collectedAt',
        'handover',
        'proposal',
      },
      _ChangeKind.deliver => const {
        'deliveredAt',
        'distributedQuantity',
        'beneficiaryCount',
        'distributionNote',
        'remainingAfterDistribution',
        'distributionException',
      },
      _ChangeKind.disputeOpen => const {'statusBeforeDispute'},
      _ChangeKind.disputeClose => const {
        'decisionReason',
        'statusBeforeDispute',
        'proposal',
      },
      _ChangeKind.noShow => const {'noShowReport'},
      _ChangeKind.coordination => const {'proposal', 'confirmedPickupTime'},
      _ChangeKind.codeFail => const <String>{},
      _ChangeKind.handoverFallback => const {'handover'},
    };

    void check(String field, bool same) {
      if (!same && !allowed.contains(field)) {
        throw StateError('This change cannot modify the request\'s $field.');
      }
    }

    check('donationName', after.donationName == current.donationName);
    check('ngoName', after.ngoName == current.ngoName);
    check('ngoContact', after.ngoContact == current.ngoContact);
    check('message', after.message == current.message);
    check(
      'proposedPickupTime',
      _sameInstant(after.proposedPickupTime, current.proposedPickupTime),
    );
    check('decisionReason', after.decisionReason == current.decisionReason);
    check(
      'confirmedPickupTime',
      _sameInstant(after.confirmedPickupTime, current.confirmedPickupTime),
    );
    check(
      'collectedQuantity',
      (after.collectedQuantity == null && current.collectedQuantity == null) ||
          (after.collectedQuantity != null &&
              current.collectedQuantity != null &&
              _close(after.collectedQuantity!, current.collectedQuantity!)),
    );
    check('collectedAt', _sameInstant(after.collectedAt, current.collectedAt));
    check('deliveredAt', _sameInstant(after.deliveredAt, current.deliveredAt));
    check(
      'distributedQuantity',
      (after.distributedQuantity == null &&
              current.distributedQuantity == null) ||
          (after.distributedQuantity != null &&
              current.distributedQuantity != null &&
              _close(after.distributedQuantity!, current.distributedQuantity!)),
    );
    check(
      'beneficiaryCount',
      after.beneficiaryCount == current.beneficiaryCount,
    );
    check(
      'distributionNote',
      after.distributionNote == current.distributionNote,
    );
    check(
      'proposal',
      _proposalEquals(after.rescheduleProposal, current.rescheduleProposal),
    );
    check(
      'noShowReport',
      _noShowEquals(after.noShowReport, current.noShowReport),
    );
    check('expiredAt', _sameInstant(after.expiredAt, current.expiredAt));
    check(
      'collectionRejection',
      _rejectionEquals(after.collectionRejection, current.collectionRejection),
    );
    check(
      'remainingAfterDistribution',
      (after.remainingAfterDistribution == null &&
              current.remainingAfterDistribution == null) ||
          (after.remainingAfterDistribution != null &&
              current.remainingAfterDistribution != null &&
              _close(
                after.remainingAfterDistribution!,
                current.remainingAfterDistribution!,
              )),
    );
    check(
      'distributionException',
      after.distributionException == current.distributionException,
    );
    check(
      'statusBeforeDispute',
      after.statusBeforeDispute == current.statusBeforeDispute,
    );
    check('handover', _handoverEquals(after.handover, current.handover));

    // Length caps mirroring firestore.rules (Phase 8).
    if (after.decisionReason.trim().length > 300 ||
        after.distributionNote.trim().length > 500 ||
        (after.rescheduleProposal?.reason.trim().length ?? 0) > 300 ||
        (after.noShowReport?.notes.trim().length ?? 0) > 300 ||
        (after.collectionRejection?.note.trim().length ?? 0) > 300 ||
        (after.handover?.reason.trim().length ?? 0) > 300) {
      throw ArgumentError('A reason or note is too long.');
    }
    const reasonRequired = {
      _ChangeKind.reject,
      _ChangeKind.cancelPending,
      _ChangeKind.cancelApproved,
      _ChangeKind.refuse,
      _ChangeKind.expirePending,
      _ChangeKind.expireApproved,
    };
    if (reasonRequired.contains(kind) && after.decisionReason.trim().isEmpty) {
      throw ArgumentError('Please give a reason.');
    }

    // Private fields: only a donor confirmation may set/change
    // instructions or the code; other actors' models may simply
    // not carry them (stripped on load).
    if (kind == _ChangeKind.confirm) {
      if (after.pickupInstructions.trim().isEmpty) {
        throw ArgumentError(
          'Please add the pickup address and instructions for the NGO.',
        );
      }
      if (after.pickupInstructions.trim().length > 500) {
        throw ArgumentError(
          'Pickup instructions must be 500 characters or fewer.',
        );
      }
      if (current.pickupCode.isEmpty && after.pickupCode.trim().isEmpty) {
        throw StateError('A pickup code is required to confirm a pickup.');
      }
      if (current.pickupCode.isNotEmpty &&
          after.pickupCode.trim().isNotEmpty &&
          after.pickupCode.trim() != current.pickupCode) {
        throw StateError('The pickup code cannot change once created.');
      }
    } else {
      if (current.pickupInstructions.trim().isNotEmpty &&
          after.pickupInstructions.trim().isNotEmpty &&
          after.pickupInstructions.trim() !=
              current.pickupInstructions.trim()) {
        throw StateError('Pickup instructions cannot change this way.');
      }
      if (current.pickupCode.isNotEmpty &&
          after.pickupCode.trim().isNotEmpty &&
          after.pickupCode.trim() != current.pickupCode) {
        throw StateError('The pickup code cannot change this way.');
      }
    }
    // Only the NGO's own model is checked: donor/admin models
    // legitimately carry the derived failed count, and no private
    // record is written for them outside a donor confirmation.
    if (kind != _ChangeKind.codeFail &&
        batch.actor.role == 'NGO' &&
        after.failedCodeAttempts > current.failedCodeAttempts) {
      throw StateError('Failed code attempts cannot change this way.');
    }

    final lock = state.locks[pickupLockKey(donation.id, current.ngoId)];
    final allocation = state.allocations[current.id];

    switch (kind) {
      case _ChangeKind.create:
        break;
      case _ChangeKind.approve:
        if (!donation.status.isOpen || donation.expiredAt != null) {
          throw StateError(
            'This donation cannot be approved because it is '
            '${donation.status.label}.',
          );
        }
        if (donation.safeUseDeadline.isBefore(at)) {
          throw StateError(
            'This donation is past its safe-use deadline and cannot '
            'be approved.',
          );
        }
        final requester = batch.requester;
        if (requester != null) {
          if (requester.id != current.ngoId) {
            throw StateError(
              'The requester snapshot does not match this request.',
            );
          }
          _requireNgoEligible(requester, 'have a request approved');
        }
        if (lock == null || !lock.isActive || lock.requestId != current.id) {
          throw StateError(
            'This NGO already has an active request or allocation '
            'for this donation.',
          );
        }
        if (allocation != null) {
          throw StateError('This request already has an allocation.');
        }
        if (!donation.divisible && donation.allocatedQuantity > _eps) {
          throw StateError(
            'This donation already has an approved pickup request. '
            'A donation cannot have more than one active approved '
            'request.',
          );
        }
        if (current.requestedQuantity > _remainingOf(donation) + _eps) {
          throw StateError(
            'This request is for more than the remaining quantity.',
          );
        }
      case _ChangeKind.reject:
      case _ChangeKind.cancelPending:
      case _ChangeKind.expirePending:
        if (kind == _ChangeKind.expirePending && after.expiredAt == null) {
          throw StateError('An expired request must record when it expired.');
        }
      case _ChangeKind.confirm:
        if (donation.status == DonationStatus.cancelled ||
            donation.status == DonationStatus.expired) {
          throw StateError(
            'This pickup can no longer be changed because the '
            'donation is ${donation.status.label}.',
          );
        }
        if (after.confirmedPickupTime == null) {
          throw ArgumentError('A confirmed pickup time is required.');
        }
        if (!_sameInstant(
          after.confirmedPickupTime,
          current.confirmedPickupTime,
        )) {
          _validatePickupInstant(after.confirmedPickupTime!, donation, at);
        }
        // Confirming while a reschedule proposal is open may only
        // update instructions at the same time, or accept the
        // proposal's time (clearing it).
        final proposal = current.rescheduleProposal;
        if (proposal != null &&
            !_sameInstant(
              after.confirmedPickupTime,
              current.confirmedPickupTime,
            ) &&
            !_sameInstant(after.confirmedPickupTime, proposal.proposedTime)) {
          throw StateError(
            'A new pickup time is waiting for a reply. Wait for the '
            'reply before changing the time.',
          );
        }
        if (allocation == null || allocation.status != 'active') {
          throw StateError('This request has no active allocation.');
        }
      case _ChangeKind.cancelApproved:
      case _ChangeKind.expireApproved:
        if (kind == _ChangeKind.cancelApproved &&
            current.confirmedPickupTime != null &&
            current.confirmedPickupTime!.isBefore(
              at.subtract(const Duration(minutes: 5)),
            )) {
          throw StateError(
            'The scheduled pickup time has passed, so this pickup '
            'can no longer be cancelled.',
          );
        }
        if (kind == _ChangeKind.expireApproved && after.expiredAt == null) {
          throw StateError('An expired pickup must record when it expired.');
        }
        if (after.rescheduleProposal != null) {
          throw StateError('A closed pickup cannot keep a proposal open.');
        }
      case _ChangeKind.refuse:
        if (current.status != PickupRequestStatus.scheduled) {
          throw StateError('Food can be refused only at a scheduled pickup.');
        }
        if (after.collectionRejection == null ||
            after.collectedQuantity == null ||
            !_close(after.collectedQuantity!, 0)) {
          throw StateError(
            'A refused collection must record the refusal and a '
            'collected quantity of zero.',
          );
        }
        if (after.rescheduleProposal != null) {
          throw StateError('A closed pickup cannot keep a proposal open.');
        }
      case _ChangeKind.collect:
        if (donation.status == DonationStatus.cancelled ||
            donation.status == DonationStatus.expired ||
            donation.status == DonationStatus.underReview) {
          throw StateError(
            'This donation cannot be collected because it is '
            '${donation.status.label}.',
          );
        }
        if (donation.safeUseDeadline.isBefore(at) ||
            (after.collectedAt != null &&
                after.collectedAt!.isAfter(donation.safeUseDeadline))) {
          throw StateError(
            'This food is past its safe-use deadline and must not '
            'be collected.',
          );
        }
        final quantity = after.collectedQuantity;
        if (quantity == null ||
            !quantity.isFinite ||
            quantity < 0 ||
            quantity > current.requestedQuantity + _eps) {
          throw ArgumentError(
            'Collected quantity must be between 0 and the approved '
            'quantity.',
          );
        }
        if (after.collectedAt == null) {
          throw StateError('A collection time is required.');
        }
        if (after.rescheduleProposal != null) {
          throw StateError('A collected pickup cannot keep a proposal open.');
        }
        _validateHandover(
          state,
          batch,
          current,
          after,
          pickupCodeCheckedByRules: pickupCodeCheckedByRules,
        );
        if (allocation == null || allocation.status != 'active') {
          throw StateError('This request has no active allocation.');
        }
      case _ChangeKind.deliver:
        final collected =
            current.collectedQuantity ?? current.requestedQuantity;
        final distributed = after.distributedQuantity;
        if (distributed == null ||
            !distributed.isFinite ||
            distributed < 0 ||
            distributed > collected + _eps) {
          throw ArgumentError(
            'Distributed quantity must be between 0 and the '
            'collected quantity.',
          );
        }
        final remaining = after.remainingAfterDistribution;
        if (remaining == null || !remaining.isFinite || remaining < 0) {
          throw ArgumentError('Remaining quantity cannot be negative.');
        }
        if (distributed + remaining > collected + 1e-6) {
          throw ArgumentError(
            'Distributed and remaining quantities together cannot '
            'be more than the collected quantity.',
          );
        }
        if (distributed < collected - 1e-6 &&
            after.distributionException == null) {
          throw ArgumentError(
            'Please choose why the food was not fully distributed.',
          );
        }
        if (after.beneficiaryCount != null && after.beneficiaryCount! < 0) {
          throw ArgumentError('Beneficiary count cannot be negative.');
        }
        if (after.deliveredAt == null) {
          throw StateError('A distribution time is required.');
        }
        if (current.collectedAt != null &&
            after.deliveredAt!.isBefore(
              current.collectedAt!.subtract(const Duration(minutes: 1)),
            )) {
          throw ArgumentError('Distribution cannot be before collection.');
        }
        if (state.distributions.containsKey(current.id)) {
          throw StateError('Distribution was already recorded.');
        }
      case _ChangeKind.disputeOpen:
        if (after.statusBeforeDispute != current.status) {
          throw StateError('A dispute must record the status it interrupted.');
        }
      case _ChangeKind.disputeClose:
        final expected =
            current.statusBeforeDispute ?? PickupRequestStatus.approved;
        if (after.status != PickupRequestStatus.cancelled &&
            after.status != expected) {
          throw StateError(
            'A resolved dispute returns the pickup to '
            '${expected.label.toLowerCase()} or cancels it.',
          );
        }
        if (after.statusBeforeDispute != null) {
          throw StateError('A resolved dispute clears its marker.');
        }
        if (after.status == PickupRequestStatus.cancelled &&
            after.rescheduleProposal != null) {
          throw StateError('A closed pickup cannot keep a proposal open.');
        }
      case _ChangeKind.noShow:
        if (current.confirmedPickupTime == null ||
            !current.confirmedPickupTime!.isBefore(at)) {
          throw StateError(
            'A no-show can be reported only after the scheduled '
            'pickup time.',
          );
        }
        final report = after.noShowReport;
        if (report == null ||
            report.reportedById != actor.id ||
            report.reportedByRole != actor.role) {
          throw StateError('A no-show report must name its reporter.');
        }
        if (current.noShowReport != null) {
          throw StateError('A no-show has already been reported.');
        }
      case _ChangeKind.coordination:
        _validateCoordination(batch, current, after, donation, at);
      case _ChangeKind.codeFail:
        final entered = batch.enteredPickupCodeByRequestId[current.id];
        // Reporting an already-recorded attempt (no entered code
        // in this batch) may land exactly on the lock; a new entry
        // past the lock is refused by recordCodeAttempt / here.
        final alreadyRecorded =
            entered == null && state.attempts.containsKey(current.id);
        if (current.failedCodeAttempts >= PickupRequestModel.maxCodeAttempts &&
            !alreadyRecorded) {
          throw StateError(
            'Too many wrong pickup codes. Ask the donor to confirm '
            'the handover in the app.',
          );
        }
        if (entered != null &&
            current.pickupCode.isNotEmpty &&
            entered.trim() == current.pickupCode) {
          throw StateError(
            'That pickup code is correct, so it cannot be recorded '
            'as a failed attempt.',
          );
        }
        if (current.pickupCode.isEmpty && !pickupCodeCheckedByRules) {
          throw StateError('The donor has not confirmed this pickup yet.');
        }
      case _ChangeKind.handoverFallback:
        if (current.handover != null) {
          throw StateError('The handover has already been confirmed.');
        }
        final handover = after.handover;
        if (handover == null ||
            handover.method != HandoverMethod.donorConfirmed ||
            handover.confirmedById != actor.id ||
            handover.reason.trim().isEmpty) {
          throw StateError(
            'A donor handover confirmation must name the donor and '
            'give a reason.',
          );
        }
    }
  }

  static void _validateHandover(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    PickupRequestModel current,
    PickupRequestModel after, {
    bool pickupCodeCheckedByRules = false,
  }) {
    final handover = after.handover;
    if (handover == null) {
      throw StateError(
        'Enter the pickup code from the donor, or ask the donor to '
        'confirm the handover in the app.',
      );
    }
    final entered = batch.enteredPickupCodeByRequestId[current.id];
    if (handover.method == HandoverMethod.donorConfirmed) {
      if (entered != null && entered.trim().isNotEmpty) {
        throw StateError(
          'A donor-confirmed handover does not use a pickup code.',
        );
      }
      if (current.handover == null ||
          current.handover!.method != HandoverMethod.donorConfirmed ||
          !_handoverEquals(after.handover, current.handover)) {
        throw StateError(
          'The donor has not confirmed this handover in the app.',
        );
      }
      return;
    }
    // Pickup-code handover: in the in-memory fake the entered
    // code is checked against the private record here. On the
    // Firestore path the NGO never reads that record; the collect
    // security rule compares the pre-recorded attempt against the
    // private code server-side and refuses the whole transaction
    // on a mismatch.
    if (current.handover != null) {
      throw StateError('The handover has already been confirmed.');
    }
    if (entered == null || entered.trim().isEmpty) {
      throw ArgumentError('Enter the pickup code from the donor.');
    }
    if (handover.confirmedById != batch.actor.id) {
      throw StateError('The handover must name the collecting NGO.');
    }
    final attempt = state.attempts[current.id];
    if (attempt == null ||
        attempt.attemptedCode != entered.trim() ||
        attempt.attemptCount > PickupRequestModel.maxCodeAttempts) {
      throw StateError('That pickup code attempt was not recorded.');
    }
    if (current.failedCodeAttempts >= PickupRequestModel.maxCodeAttempts) {
      throw StateError(
        'Too many wrong pickup codes. Ask the donor to confirm the '
        'handover in the app.',
      );
    }
    if (!pickupCodeCheckedByRules && entered.trim() != current.pickupCode) {
      throw StateError('That pickup code is not correct.');
    }
  }

  static void _validateCoordination(
    PickupSyncBatch batch,
    PickupRequestModel current,
    PickupRequestModel after,
    DonationModel donation,
    DateTime at,
  ) {
    final actor = batch.actor;
    if (current.status == PickupRequestStatus.disputed) {
      // Another report joining the dispute: no field changes.
      if (!_proposalEquals(
            after.rescheduleProposal,
            current.rescheduleProposal,
          ) ||
          !_sameInstant(
            after.confirmedPickupTime,
            current.confirmedPickupTime,
          )) {
        throw StateError('A disputed pickup cannot be coordinated.');
      }
      return;
    }
    final beforeProposal = current.rescheduleProposal;
    final afterProposal = after.rescheduleProposal;
    if (beforeProposal == null && afterProposal != null) {
      // Propose.
      if (afterProposal.proposedById != actor.id ||
          afterProposal.proposedByRole != actor.role) {
        throw StateError('A reschedule proposal must name its proposer.');
      }
      _validatePickupInstant(afterProposal.proposedTime, donation, at);
      if (!_sameInstant(
        after.confirmedPickupTime,
        current.confirmedPickupTime,
      )) {
        throw StateError('Proposing a time does not confirm it.');
      }
      return;
    }
    if (beforeProposal != null && afterProposal == null) {
      // Respond: only the other party.
      if (beforeProposal.proposedByRole == actor.role) {
        throw StateError('The other party must reply to this proposal.');
      }
      final accepted = _sameInstant(
        after.confirmedPickupTime,
        beforeProposal.proposedTime,
      );
      final declined = _sameInstant(
        after.confirmedPickupTime,
        current.confirmedPickupTime,
      );
      if (!accepted && !declined) {
        throw StateError(
          'Replying to a proposal either accepts its time or '
          'keeps the confirmed time.',
        );
      }
      if (accepted) {
        _validatePickupInstant(beforeProposal.proposedTime, donation, at);
      }
      return;
    }
    throw StateError('No pickup-time change was supplied.');
  }

  /// Expected counters after [planned] transitions, from the
  /// stored counters. Definitions: allocated = committed active +
  /// refused (full lot for a non-divisible donation once
  /// allocated), reserved = uncollected active allocation,
  /// collected = recorded collected sum, remaining = total -
  /// allocated.
  static ({double allocated, double reserved, double collected})
  _expectedCounters(DonationModel donation, List<_PlannedRequest> planned) {
    var allocated = donation.allocatedQuantity;
    var reserved = donation.reservedQuantity;
    var collected = donation.collectedQuantity;
    for (final p in planned) {
      final requested = p.after.requestedQuantity;
      final allocationDelta = donation.divisible
          ? requested
          : donation.quantity;
      switch (p.kind) {
        case _ChangeKind.approve:
          allocated += allocationDelta;
          reserved += requested;
        case _ChangeKind.cancelApproved:
        case _ChangeKind.expireApproved:
          allocated -= allocationDelta;
          reserved -= requested;
        case _ChangeKind.refuse:
          // Refused quantity stays committed; it is not re-offered.
          reserved -= requested;
        case _ChangeKind.collect:
          reserved -= requested;
          collected += p.after.collectedQuantity ?? 0;
        case _ChangeKind.disputeClose:
          if (p.after.status == PickupRequestStatus.cancelled) {
            allocated -= allocationDelta;
            if (p.current!.statusBeforeDispute ==
                PickupRequestStatus.collected) {
              collected -= p.current!.collectedQuantity ?? 0;
            } else {
              reserved -= requested;
            }
          }
        case _ChangeKind.create:
        case _ChangeKind.reject:
        case _ChangeKind.cancelPending:
        case _ChangeKind.expirePending:
        case _ChangeKind.confirm:
        case _ChangeKind.deliver:
        case _ChangeKind.disputeOpen:
        case _ChangeKind.noShow:
        case _ChangeKind.coordination:
        case _ChangeKind.codeFail:
        case _ChangeKind.handoverFallback:
          break;
      }
    }
    double clamp(double v) => v < 0 && v > -1e-6 ? 0 : v;
    return (
      allocated: clamp(allocated),
      reserved: clamp(reserved),
      collected: clamp(collected),
    );
  }

  static bool _workflowDiffers(DonationModel a, DonationModel b) {
    return a.status != b.status ||
        !_close(a.allocatedQuantity, b.allocatedQuantity) ||
        !_close(a.reservedQuantity, b.reservedQuantity) ||
        !_close(a.collectedQuantity, b.collectedQuantity) ||
        !_close(_remainingOf(a), _remainingOf(b)) ||
        !_sameInstant(a.expiredAt, b.expiredAt) ||
        a.moderationReason != b.moderationReason ||
        a.statusBeforeReview != b.statusBeforeReview ||
        a.cancelledByAdmin != b.cancelledByAdmin ||
        a.cancellationReason != b.cancellationReason;
  }

  static DonationModel _planDonation(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    String donationId,
    List<_PlannedRequest> planned,
    DonationWorkflowChange? change,
    DateTime at,
  ) {
    final stored = state.donations[donationId];
    if (stored == null) throw StateError('Donation not found.');
    final actor = batch.actor;
    final counters = _expectedCounters(stored, planned);
    if (counters.allocated < -_eps ||
        counters.reserved < -_eps ||
        counters.collected < -_eps ||
        counters.allocated > stored.quantity + 1e-6 ||
        counters.reserved > counters.allocated + 1e-6 ||
        counters.collected > counters.allocated + 1e-6) {
      throw StateError(
        'This change would over-allocate the donation quantity.',
      );
    }
    final remaining = stored.quantity - counters.allocated;

    if (change == null) {
      // No explicit donation change: counters still move with the
      // request transitions, with a computed status.
      return stored.copyWith(
        status: _computedStatus(stored, planned, counters, remaining),
        allocatedQuantity: counters.allocated,
        reservedQuantity: counters.reserved,
        collectedQuantity: counters.collected,
        remainingQuantity: remaining < 0 ? 0 : remaining,
        updatedAt: at,
      );
    }

    final after = change.after;
    if (after.id != stored.id || after.donorId != stored.donorId) {
      throw StateError('The donation change does not match the listing.');
    }
    final before = change.before;
    if (before != null &&
        before.remainingQuantity != null &&
        (before.status != stored.status ||
            !_close(before.allocatedQuantity, stored.allocatedQuantity) ||
            !_close(before.reservedQuantity, stored.reservedQuantity) ||
            !_close(before.collectedQuantity, stored.collectedQuantity))) {
      throw StateError(
        'This donation changed since it was loaded. Reload and '
        'try again.',
      );
    }
    // After-model counters must at least be arithmetically
    // plausible; the authoritative values are the expected ones
    // recomputed from the stored counters and the transitions.
    if (after.allocatedQuantity < -_eps ||
        after.reservedQuantity < -_eps ||
        after.collectedQuantity < -_eps ||
        after.allocatedQuantity > stored.quantity + 1e-6 ||
        (after.remainingQuantity != null &&
            !_close(
              after.remainingQuantity!,
              stored.quantity - after.allocatedQuantity,
            ))) {
      throw StateError('The donation quantities are inconsistent.');
    }

    final kinds = planned.map((p) => p.kind).toSet();
    final isExpiry =
        kinds.contains(_ChangeKind.expirePending) ||
        kinds.contains(_ChangeKind.expireApproved) ||
        (after.expiredAt != null && stored.expiredAt == null);
    final isHide =
        stored.status != DonationStatus.underReview &&
        after.status == DonationStatus.underReview;
    final isRestore =
        stored.status == DonationStatus.underReview &&
        after.status != DonationStatus.underReview &&
        after.status != DonationStatus.cancelled &&
        after.status != DonationStatus.expired;
    final isRemove =
        after.status == DonationStatus.cancelled && after.cancelledByAdmin;
    final isDonorCancel =
        after.status == DonationStatus.cancelled &&
        !after.cancelledByAdmin &&
        stored.status != DonationStatus.cancelled &&
        !kinds.contains(_ChangeKind.refuse);
    final isPublish =
        stored.status == DonationStatus.draft &&
        after.status == DonationStatus.available;

    if (planned.isEmpty) {
      // Donation-only change: hide / restore / remove / donor
      // cancel / publish / expire.
      if (isHide || isRestore || isRemove) {
        _requireActive(actor);
        if (actor.role != 'Admin') {
          throw StateError('Only an administrator can moderate a listing.');
        }
      } else if (isDonorCancel || isPublish) {
        _requireActive(actor);
        if (!_isDonorOwner(actor, stored)) {
          throw StateError(
            'Only the donor who owns this donation can do this.',
          );
        }
      } else if (isExpiry) {
        if (actor.role != 'Admin' && !_isDonorOwner(actor, stored)) {
          throw StateError(
            'Only the donor or an administrator can expire a listing.',
          );
        }
        if (!stored.safeUseDeadline.isBefore(at)) {
          throw StateError(
            'This donation has not passed its safe-use deadline.',
          );
        }
      } else if (_workflowDiffers(stored, after)) {
        throw StateError(
          'A donation workflow change must accompany the request '
          'change that causes it.',
        );
      }
      if (!_close(counters.allocated, stored.allocatedQuantity) ||
          !_close(counters.reserved, stored.reservedQuantity) ||
          !_close(counters.collected, stored.collectedQuantity)) {
        throw StateError('Donation quantities cannot change on their own.');
      }
    } else {
      // Accompanying change: moderation is still admin-only, and a
      // donor cancel / admin remove closing pending requests keeps
      // its own authorization.
      if ((isHide || isRestore) && actor.role != 'Admin') {
        throw StateError('Only an administrator can moderate a listing.');
      }
      if (isRemove && actor.role != 'Admin') {
        throw StateError('Only an administrator can remove a listing.');
      }
      if (isDonorCancel &&
          kinds.every((k) => k == _ChangeKind.cancelPending) &&
          !_isDonorOwner(actor, stored)) {
        throw StateError(
          'Only the donor who owns this donation can cancel it.',
        );
      }
    }

    if (isHide) {
      if (!stored.status.isOpen) {
        throw StateError('Only an open listing can be hidden.');
      }
      if (after.moderationReason.trim().isEmpty) {
        throw ArgumentError('Please give a reason.');
      }
    }
    if (isRestore && after.moderationReason.trim().isEmpty) {
      throw ArgumentError('Please give a reason.');
    }
    if (isRemove) {
      if (stored.status != DonationStatus.available &&
          stored.status != DonationStatus.underReview) {
        throw StateError(
          'This donation cannot be removed because it is '
          '${stored.status.label}.',
        );
      }
      if (stored.reservedQuantity > _eps) {
        throw StateError(
          'This donation cannot be removed while it has approved '
          'pickups.',
        );
      }
      if (after.moderationReason.trim().isEmpty &&
          after.cancellationReason.trim().isEmpty) {
        throw ArgumentError('Please give a reason.');
      }
    }
    if (isDonorCancel && planned.isEmpty) {
      if (!stored.status.isEditable) {
        throw StateError(
          'This donation cannot be cancelled because it is '
          '${stored.status.label}.',
        );
      }
      if (stored.reservedQuantity > _eps) {
        throw StateError(
          'This donation cannot be cancelled because part of it is '
          'reserved. Cancel the approved pickups first.',
        );
      }
    }
    if (isExpiry && after.expiredAt == null && stored.expiredAt == null) {
      throw StateError('An expired donation must record when it expired.');
    }
    if (after.expiredAt != null &&
        stored.expiredAt == null &&
        stored.safeUseDeadline.isAfter(at)) {
      throw StateError('This donation has not passed its safe-use deadline.');
    }

    _validateDonationStatus(
      stored,
      after,
      planned,
      counters,
      remaining,
      isExpiry: isExpiry,
      isHide: isHide,
      isRestore: isRestore,
    );

    // Resolve workflow fields: moderation/expiry fields only move
    // in their own contexts; anything else is preserved from the
    // stored document rather than overwritten by model defaults.
    final expiredAt = after.expiredAt ?? stored.expiredAt;
    final moderationReason = (isHide || isRestore || isRemove)
        ? (after.moderationReason.trim().isNotEmpty
              ? after.moderationReason
              : after.cancellationReason)
        : stored.moderationReason;
    final DonationStatus? statusBeforeReview;
    if (isHide) {
      statusBeforeReview = stored.status;
    } else if (isRestore || isRemove) {
      statusBeforeReview = null;
    } else {
      statusBeforeReview = stored.statusBeforeReview;
    }
    final cancelledByAdmin = isRemove
        ? true
        : (after.status == DonationStatus.cancelled &&
                  stored.status != DonationStatus.cancelled &&
                  !kinds.contains(_ChangeKind.refuse)
              ? after.cancelledByAdmin
              : stored.cancelledByAdmin);
    final cancellationReason =
        after.status == DonationStatus.cancelled &&
            after.cancellationReason.trim().isNotEmpty
        ? after.cancellationReason
        : stored.cancellationReason;

    return stored.copyWith(
      status: after.status,
      allocatedQuantity: counters.allocated,
      reservedQuantity: counters.reserved,
      collectedQuantity: counters.collected,
      remainingQuantity: remaining < 0 ? 0 : remaining,
      expiredAt: expiredAt,
      clearExpiredAt: expiredAt == null,
      moderationReason: moderationReason,
      statusBeforeReview: statusBeforeReview,
      clearStatusBeforeReview: statusBeforeReview == null,
      cancelledByAdmin: cancelledByAdmin,
      cancellationReason: cancellationReason,
      updatedAt: at,
    );
  }

  static DonationStatus _computedStatus(
    DonationModel stored,
    List<_PlannedRequest> planned,
    ({double allocated, double reserved, double collected}) counters,
    double remaining,
  ) {
    if (stored.status == DonationStatus.underReview ||
        stored.status == DonationStatus.draft ||
        stored.status == DonationStatus.cancelled ||
        stored.status == DonationStatus.completed ||
        stored.status == DonationStatus.expired) {
      // Expiry of an under-review listing closes it; other
      // transitions do not recompute these statuses.
      final expiring = planned.any(
        (p) =>
            p.kind == _ChangeKind.expirePending ||
            p.kind == _ChangeKind.expireApproved,
      );
      if (expiring && stored.status == DonationStatus.underReview) {
        return DonationStatus.expired;
      }
      return stored.status;
    }
    final refusedAll =
        planned.any((p) => p.kind == _ChangeKind.refuse) &&
        counters.reserved <= _eps &&
        counters.collected <= _eps &&
        remaining <= _eps;
    if (refusedAll) return DonationStatus.cancelled;
    final expiring = planned.any(
      (p) =>
          p.kind == _ChangeKind.expirePending ||
          p.kind == _ChangeKind.expireApproved,
    );
    if (expiring && counters.collected <= _eps) {
      return DonationStatus.expired;
    }
    if (counters.collected > _eps ||
        planned.any((p) => p.kind == _ChangeKind.collect)) {
      if (counters.reserved <= _eps && remaining <= _eps) {
        // Collected vs completed depends on deliveries the batch
        // may not describe; keep a completed listing completed.
        return stored.status == DonationStatus.completed
            ? DonationStatus.completed
            : DonationStatus.collected;
      }
      return DonationStatus.partiallyCollected;
    }
    if (counters.reserved > _eps) {
      return remaining <= _eps
          ? DonationStatus.reserved
          : DonationStatus.partiallyReserved;
    }
    return DonationStatus.available;
  }

  static void _validateDonationStatus(
    DonationModel stored,
    DonationModel after,
    List<_PlannedRequest> planned,
    ({double allocated, double reserved, double collected}) counters,
    double remaining, {
    required bool isExpiry,
    required bool isHide,
    required bool isRestore,
  }) {
    final status = after.status;
    void implausible() {
      throw StateError(
        'The donation status ${status.label} does not match its '
        'quantities.',
      );
    }

    switch (status) {
      case DonationStatus.draft:
        if (stored.status != DonationStatus.draft || planned.isNotEmpty) {
          implausible();
        }
      case DonationStatus.available:
        if (counters.reserved > _eps || counters.collected > _eps) {
          implausible();
        }
        if (stored.status == DonationStatus.underReview && !isRestore) {
          implausible();
        }
      case DonationStatus.partiallyReserved:
        if (counters.reserved <= _eps ||
            remaining <= _eps ||
            counters.collected > _eps) {
          implausible();
        }
      case DonationStatus.reserved:
        if (counters.reserved <= _eps ||
            remaining > _eps ||
            counters.collected > _eps) {
          implausible();
        }
      case DonationStatus.partiallyCollected:
        if (counters.collected <= _eps &&
            !planned.any((p) => p.kind == _ChangeKind.collect) &&
            stored.status != DonationStatus.partiallyCollected) {
          implausible();
        }
      case DonationStatus.collected:
        if (counters.reserved > _eps ||
            (remaining > _eps && !isExpiry && stored.expiredAt == null)) {
          implausible();
        }
      case DonationStatus.completed:
        if (counters.reserved > _eps ||
            counters.collected <= _eps ||
            (remaining > _eps && !isExpiry && stored.expiredAt == null)) {
          implausible();
        }
      case DonationStatus.expired:
        if (!isExpiry && stored.status != DonationStatus.expired) {
          implausible();
        }
      case DonationStatus.cancelled:
        final refusal = planned.any((p) => p.kind == _ChangeKind.refuse);
        final closesWithPending = planned.every(
          (p) => p.kind == _ChangeKind.cancelPending,
        );
        if (stored.status != DonationStatus.cancelled &&
            !refusal &&
            !closesWithPending &&
            planned.isNotEmpty) {
          implausible();
        }
        if (refusal && counters.reserved > _eps) implausible();
      case DonationStatus.underReview:
        if (!isHide && stored.status != DonationStatus.underReview) {
          implausible();
        }
    }
  }

  static void _applyRequest(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    _PlannedRequest p,
    Set<String> preRecordedCodeRequestIds,
    DateTime at, {
    bool pickupCodeCheckedByRules = false,
  }) {
    final after = p.after;
    final donation = p.donation;
    final stored = after.copyWith(
      donorId: donation.donorId,
      // The stored (server) creation time wins over the batch
      // model's client time; see _planRequest.
      createdAt: p.current?.createdAt ?? after.createdAt,
      pickupInstructions: p.resolvedInstructions,
      pickupCode: p.resolvedCode,
      failedCodeAttempts: p.resolvedFailedAttempts,
    );
    state.requests[after.id] = stored;
    state.touchedRequestIds.add(after.id);

    final lockKey = pickupLockKey(donation.id, after.ngoId);
    final existingLock = state.locks[lockKey];
    void writeLock(String status) {
      if (existingLock != null &&
          existingLock.status == status &&
          existingLock.requestId == after.id) {
        return;
      }
      final record = existingLock == null
          ? PickupActiveLockRecord(
              donationId: donation.id,
              donorUid: donation.donorId,
              ngoUid: after.ngoId,
              requestId: after.id,
              status: status,
              createdAt: at,
              updatedAt: at,
            )
          : existingLock.copyWith(
              requestId: after.id,
              status: status,
              updatedAt: at,
            );
      state.locks[lockKey] = record;
      state.touchedLockKeys.add(lockKey);
    }

    final existingAllocation = state.allocations[after.id];
    void writeAllocation(String status, {double? collectedQuantity}) {
      if (existingAllocation != null &&
          existingAllocation.status == status &&
          (collectedQuantity == null ||
              _close(
                existingAllocation.collectedQuantity,
                collectedQuantity,
              ))) {
        return;
      }
      final record = existingAllocation == null
          ? PickupAllocationRecord(
              requestId: after.id,
              donationId: donation.id,
              donorUid: donation.donorId,
              ngoUid: after.ngoId,
              reservedQuantity: after.requestedQuantity,
              collectedQuantity: collectedQuantity ?? 0,
              status: status,
              createdAt: at,
              updatedAt: at,
            )
          : existingAllocation.copyWith(
              status: status,
              collectedQuantity: collectedQuantity,
              updatedAt: at,
            );
      state.allocations[after.id] = record;
      state.touchedAllocationIds.add(after.id);
    }

    final existingMarker = state.markers[lockKey];
    void writeMarker(bool active) {
      if (existingMarker != null &&
          existingMarker.active == active &&
          existingMarker.requestId == after.id) {
        return;
      }
      final record = existingMarker == null
          ? ApprovedNgoMarkerRecord(
              donationId: donation.id,
              ngoUid: after.ngoId,
              requestId: after.id,
              active: active,
              approvedAt: at,
              updatedAt: at,
            )
          : existingMarker.copyWith(
              requestId: after.id,
              active: active,
              approvedAt: active && !existingMarker.active
                  ? at
                  : existingMarker.approvedAt,
              updatedAt: at,
            );
      state.markers[lockKey] = record;
      state.touchedMarkerKeys.add(lockKey);
    }

    switch (p.kind) {
      case _ChangeKind.create:
        writeLock('active');
      case _ChangeKind.approve:
        writeLock('active');
        writeAllocation('active');
        // Marker only: the private document itself is created when
        // the donor confirms pickup details, so no exact address
        // exists before then.
        writeMarker(true);
      case _ChangeKind.reject:
      case _ChangeKind.cancelPending:
      case _ChangeKind.expirePending:
        writeLock('released');
      case _ChangeKind.confirm:
        if (existingLock != null) writeLock('active');
        if (existingAllocation != null) writeAllocation('active');
        writeMarker(true);
        final existingPrivate = state.donationPrivate[donation.id];
        state.donationPrivate[donation.id] = DonationPrivateRecord(
          donationId: donation.id,
          donorUid: donation.donorId,
          exactAddress: p.resolvedInstructions,
          pickupInstructions: p.resolvedInstructions,
          donorContact: batch.actor.phone.trim().isNotEmpty
              ? batch.actor.phone.trim()
              : batch.actor.email,
          createdAt: existingPrivate?.createdAt ?? at,
          updatedAt: at,
        );
        state.touchedDonationPrivateIds.add(donation.id);
        final existingRequestPrivate = state.requestPrivate[after.id];
        state.requestPrivate[after.id] = PickupRequestPrivateRecord(
          requestId: after.id,
          donationId: donation.id,
          donorUid: donation.donorId,
          ngoUid: after.ngoId,
          pickupCode: p.resolvedCode,
          failedCodeAttempts: p.resolvedFailedAttempts,
          pickupInstructions: p.resolvedInstructions,
          createdAt: existingRequestPrivate?.createdAt ?? at,
          updatedAt: at,
        );
        state.touchedRequestPrivateIds.add(after.id);
      case _ChangeKind.cancelApproved:
      case _ChangeKind.expireApproved:
        writeLock('released');
        writeAllocation('released');
        writeMarker(false);
      case _ChangeKind.refuse:
        writeLock('released');
        writeAllocation('refused', collectedQuantity: 0);
        writeMarker(false);
      case _ChangeKind.collect:
        if (existingLock != null) writeLock('active');
        writeAllocation(
          'collected',
          collectedQuantity: after.collectedQuantity ?? 0,
        );
        if (existingMarker != null) writeMarker(true);
      case _ChangeKind.deliver:
        // Terminal: release the duplicate lock and deactivate the
        // private-address marker (Phase 8).
        writeLock('released');
        writeAllocation('delivered');
        writeMarker(false);
        state.distributions[after.id] = PickupDistributionRecord(
          requestId: after.id,
          donationId: donation.id,
          donorUid: donation.donorId,
          ngoUid: after.ngoId,
          quantityDistributed: after.distributedQuantity ?? 0,
          quantityRemaining: after.remainingAfterDistribution ?? 0,
          beneficiaryCount: after.beneficiaryCount,
          distributionAt: after.deliveredAt ?? at,
          exceptionReason: after.distributionException?.name ?? '',
          note: after.distributionNote,
          createdAt: at,
          updatedAt: at,
        );
        state.touchedDistributionIds.add(after.id);
      case _ChangeKind.disputeOpen:
      case _ChangeKind.noShow:
      case _ChangeKind.coordination:
      case _ChangeKind.handoverFallback:
        if (existingLock != null) writeLock('active');
        if (existingAllocation != null) {
          writeAllocation(existingAllocation.status);
        }
        if (existingMarker != null) writeMarker(existingMarker.active);
      case _ChangeKind.disputeClose:
        if (after.status == PickupRequestStatus.cancelled) {
          writeLock('released');
          writeAllocation('released');
          writeMarker(false);
        } else {
          if (existingLock != null) writeLock('active');
          if (existingAllocation != null) {
            writeAllocation(
              after.status == PickupRequestStatus.collected
                  ? 'collected'
                  : 'active',
            );
          }
          writeMarker(true);
        }
      case _ChangeKind.codeFail:
        // The attempt record is the NGO-writable count. On the
        // Firestore path the NGO never writes (or reads) the
        // private record; only the in-memory fake mirrors the
        // failed count into it.
        if (!pickupCodeCheckedByRules) {
          final existingPrivate = state.requestPrivate[after.id];
          if (existingPrivate != null) {
            state.requestPrivate[after.id] = existingPrivate.copyWith(
              failedCodeAttempts: p.resolvedFailedAttempts,
              updatedAt: at,
            );
            state.touchedRequestPrivateIds.add(after.id);
          }
        }
        final entered = batch.enteredPickupCodeByRequestId[after.id];
        if (!preRecordedCodeRequestIds.contains(after.id) &&
            (entered != null || !pickupCodeCheckedByRules)) {
          // The entry was not pre-recorded: persist the attempt
          // here so the counts stay consistent. A Firestore
          // codeFail batch with no entered code reports an attempt
          // that is already recorded, so it writes no attempt doc
          // (an unchanged count would also fail the +1 rule).
          final existingAttempt = state.attempts[after.id];
          state.attempts[after.id] = PickupCodeAttemptRecord(
            requestId: after.id,
            donationId: donation.id,
            donorUid: donation.donorId,
            ngoUid: after.ngoId,
            attemptedCode:
                entered?.trim() ?? existingAttempt?.attemptedCode ?? '',
            attemptCount: (existingAttempt?.attemptCount ?? 0) + 1,
            updatedAt: at,
          );
          state.touchedAttemptIds.add(after.id);
        }
    }
  }

  static void _checkPrivacy(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    List<_PlannedRequest> planned,
  ) {
    final secrets = <String>{};
    void addSecret(String value) {
      final trimmed = value.trim();
      if (trimmed.length >= 4) secrets.add(trimmed);
    }

    for (final p in planned) {
      addSecret(p.resolvedInstructions);
      addSecret(p.resolvedCode);
      addSecret(p.after.pickupInstructions);
      addSecret(p.after.pickupCode);
      if (p.current != null) {
        addSecret(p.current!.pickupInstructions);
        addSecret(p.current!.pickupCode);
      }
    }
    for (final code in batch.enteredPickupCodeByRequestId.values) {
      addSecret(code);
    }
    if (secrets.isEmpty) return;
    for (final event in batch.events) {
      final text = '${event.description}\n${event.reason}';
      if (secrets.any(text.contains)) {
        throw StateError(
          'History events must not contain pickup instructions or '
          'the pickup code.',
        );
      }
    }
    for (final notification in batch.notifications) {
      final text = '${notification.title}\n${notification.body}';
      if (secrets.any(text.contains)) {
        throw StateError(
          'Notifications must not contain pickup instructions or '
          'the pickup code.',
        );
      }
    }
  }

  static PickupEventRecord _planEvent(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    DonationHistoryModel event,
    Map<String, _PlannedRequest> plannedById,
  ) {
    final actor = batch.actor;
    if (state.events.containsKey(event.id)) {
      throw StateError('A history event with this ID already exists.');
    }
    const eventTypes = {
      'created',
      'draftSaved',
      'donationPublished',
      'donationUpdated',
      'donationCancelled',
      'donationExpired',
      'donationHidden',
      'donationRestored',
      'donationRemoved',
      'requestReceived',
      'requestApproved',
      'requestRejected',
      'requestCancelled',
      'requestExpired',
      'pickupConfirmed',
      'pickupUpdated',
      'pickupCancelled',
      'pickupExpired',
      'pickupCodeFailed',
      'rescheduleProposed',
      'rescheduleAccepted',
      'rescheduleDeclined',
      'noShowReported',
      'handoverConfirmed',
      'donationCollected',
      'collectionRefused',
      'donationDelivered',
      'disputeOpened',
      'disputeResolved',
    };
    if (!eventTypes.contains(event.eventType) ||
        event.description.trim().isEmpty ||
        event.description.trim().length > 1000 ||
        event.reason.trim().length > 300) {
      throw StateError('A history event needs a valid type and description.');
    }
    if (event.donationId.isEmpty) {
      throw StateError('A pickup history event must name its donation.');
    }
    final donation = state.donations[event.donationId];
    if (donation == null) {
      throw StateError('The donation for this history event was not found.');
    }
    if (event.actorId.isNotEmpty && event.actorId != actor.id) {
      throw StateError('A history event must name the acting user.');
    }
    var ngoUid = '';
    double? quantity;
    if (event.requestId.isNotEmpty) {
      final planned = plannedById[event.requestId];
      final request = planned?.after ?? state.requests[event.requestId];
      if (request == null || request.donationId != event.donationId) {
        throw StateError('The request for this history event was not found.');
      }
      ngoUid = request.ngoId;
      quantity = switch (event.eventType) {
        'requestReceived' ||
        'requestSubmitted' ||
        'requestApproved' ||
        'requestRejected' ||
        'requestCancelled' ||
        'requestExpired' ||
        'pickupCancelled' ||
        'pickupExpired' => request.requestedQuantity,
        'donationCollected' => request.collectedQuantity,
        'donationDelivered' => request.distributedQuantity,
        'collectionRefused' => 0,
        _ => null,
      };
    }
    final isSystem = event.actorName == 'FoodLink' && event.actorId.isEmpty;
    final actorRole = event.actorRole.isNotEmpty
        ? event.actorRole
        : (isSystem ? 'System' : actor.role);
    if (actorRole != 'Donor' &&
        actorRole != 'NGO' &&
        actorRole != 'Admin' &&
        actorRole != 'System') {
      throw StateError('Unknown history event actor role.');
    }
    if (isSystem || actorRole == 'System') {
      // System events are expiry-only, after the deadline, by a
      // participant or admin (Phase 8: no System impersonation).
      const expiryTypes = {
        'requestExpired',
        'pickupExpired',
        'donationExpired',
      };
      final participant =
          actor.id == donation.donorId ||
          (event.requestId.isNotEmpty &&
              state.requests[event.requestId]?.ngoId == actor.id) ||
          plannedById[event.requestId]?.after.ngoId == actor.id;
      if (!expiryTypes.contains(event.eventType) ||
          donation.safeUseDeadline.isAfter(DateTime.now()) ||
          (!participant && actor.role != 'Admin')) {
        throw StateError('A history event must name the acting user.');
      }
    } else {
      if (actorRole != actor.role) {
        throw StateError('A history event must name the acting user.');
      }
      if (event.actorName.isNotEmpty && event.actorName != actor.name) {
        throw StateError('A history event must name the acting user.');
      }
      // Participant/admin only.
      final request = event.requestId.isEmpty
          ? null
          : (plannedById[event.requestId]?.after ??
                state.requests[event.requestId]);
      final participant =
          actor.id == donation.donorId ||
          (request != null && request.ngoId == actor.id);
      if (!participant && actor.role != 'Admin') {
        throw StateError('Only a participant can record this event.');
      }
      if (event.requestId.isEmpty &&
          actor.role != 'Admin' &&
          actor.id != donation.donorId) {
        throw StateError('Only the donor can record this event.');
      }
    }
    final stored = event.copyWith(
      donationName: event.donationName.isNotEmpty
          ? event.donationName
          : donation.foodName,
      actorName: event.actorName.isNotEmpty ? event.actorName : actor.name,
      actorId: actor.id,
      actorRole: actorRole,
    );
    return PickupEventRecord(
      event: stored,
      donorUid: donation.donorId,
      ngoUid: ngoUid,
      quantity: quantity,
    );
  }

  static NotificationModel _planNotification(
    PickupWorkflowState state,
    PickupSyncBatch batch,
    NotificationModel notification,
    Map<String, _PlannedRequest> plannedById,
  ) {
    final actor = batch.actor;
    if (state.notifications.containsKey(notification.id)) {
      throw StateError('A notification with this ID already exists.');
    }
    if (notification.type.trim().isEmpty ||
        notification.type.trim().length > 100 ||
        notification.title.trim().isEmpty ||
        notification.title.trim().length > 200 ||
        notification.body.trim().isEmpty ||
        notification.body.trim().length > 1000) {
      throw StateError('A notification needs a type, title and body.');
    }
    if (notification.readAt != null) {
      throw StateError('A new notification cannot already be read.');
    }
    if (notification.actorId.isNotEmpty && notification.actorId != actor.id) {
      throw StateError('A notification must name the acting user.');
    }
    final roleAddressed = notification.isRoleAddressed;
    if (!roleAddressed && notification.recipientId.isEmpty) {
      throw StateError('A notification needs a recipient.');
    }
    // Phase 8: notifications only between participants of the
    // related request/donation (admin may notify a participant or
    // the donor; a participant may notify Admin about it). No
    // stranger spam to donors, NGOs or Admin.
    PickupRequestModel? request;
    if (notification.relatedRequestId.isNotEmpty) {
      request =
          plannedById[notification.relatedRequestId]?.after ??
          state.requests[notification.relatedRequestId];
      if (request == null) {
        throw StateError('The request for this notification was not found.');
      }
      if (notification.relatedDonationId.isNotEmpty &&
          notification.relatedDonationId != request.donationId) {
        throw StateError('The request for this notification was not found.');
      }
    }
    DonationModel? donation;
    final donationId = notification.relatedDonationId.isNotEmpty
        ? notification.relatedDonationId
        : (request?.donationId ?? '');
    if (donationId.isNotEmpty) {
      donation = state.donations[donationId];
      if (donation == null) {
        throw StateError('The donation for this notification was not found.');
      }
    }
    if (request == null && donation == null) {
      throw StateError('A notification must relate to a donation or pickup.');
    }
    final actorIsDonor = donation != null && actor.id == donation.donorId;
    final actorIsNgo = request != null && actor.id == request.ngoId;
    final actorHasLock =
        donation != null &&
        (state.locks[pickupLockKey(donation.id, actor.id)]?.isActive ?? false);
    final actorPlannedNgo =
        donation != null &&
        plannedById.values.any(
          (p) => p.donation.id == donation!.id && p.after.ngoId == actor.id,
        );
    final actorParticipant =
        actorIsDonor || actorIsNgo || actorHasLock || actorPlannedNgo;
    if (roleAddressed) {
      final verifiedNgoBrowsing =
          actor.role == 'NGO' &&
          actor.verificationStatus == NgoVerificationStatus.verified &&
          donation != null &&
          donation.status.isOpen;
      if (!actorParticipant && actor.role != 'Admin' && !verifiedNgoBrowsing) {
        throw StateError(
          'A notification can only go to a participant in this pickup.',
        );
      }
    } else {
      final recipient = notification.recipientId;
      final allowed = <String>{};
      if (request != null) {
        if (actorParticipant || actor.role == 'Admin') {
          allowed.add(request.ngoId);
          allowed.add(request.donorId);
          if (donation != null) allowed.add(donation.donorId);
        }
      } else if (donation != null) {
        if (actor.role == 'Admin') allowed.add(donation.donorId);
        if (actorIsDonor) {
          // Expiry notifies the donor about their own listing.
          allowed.add(actor.id);
          // Pending-request closures notify each affected NGO.
          for (final p in plannedById.values) {
            if (p.donation.id == donation.id) allowed.add(p.after.ngoId);
          }
          for (final lock in state.locks.values) {
            if (lock.donationId == donation.id) allowed.add(lock.ngoUid);
          }
        }
        if (actorHasLock || actorPlannedNgo) {
          allowed.add(donation.donorId);
        }
      }
      if (!allowed.contains(recipient)) {
        throw StateError(
          'A notification can only go to a participant in this pickup.',
        );
      }
    }
    return notification.copyWith(
      recipientId: roleAddressed ? 'role:Admin' : notification.recipientId,
      recipientRole: roleAddressed ? 'Admin' : '',
      actorId: actor.id,
    );
  }

  /// Actor-scoped snapshot from a full (or query-loaded) state,
  /// merging private details only where the actor may see them.
  static PickupDataSnapshot snapshotForUser(
    PickupWorkflowState state,
    UserModel actor,
  ) {
    if (actor.role != 'Donor' && actor.role != 'NGO' && actor.role != 'Admin') {
      throw StateError('A signed-in donor, NGO or admin is required.');
    }
    bool requestVisible(PickupRequestModel r) {
      final donorId = r.donorId.isNotEmpty
          ? r.donorId
          : (state.donations[r.donationId]?.donorId ?? '');
      return switch (actor.role) {
        'Donor' => donorId == actor.id,
        'NGO' => r.ngoId == actor.id,
        _ => true,
      };
    }

    final requests = <PickupRequestModel>[];
    for (final stored in state.requests.values) {
      if (!requestVisible(stored)) continue;
      final donation = state.donations[stored.donationId];
      final donorId = stored.donorId.isNotEmpty
          ? stored.donorId
          : (donation?.donorId ?? '');
      if (actor.role == 'NGO') {
        // Instructions only while the pickup is live
        // (approved/scheduled/collected/no-show/disputed; not
        // after delivery — Phase 8); never the code.
        final instructions =
            stored.status.holdsAllocation &&
                stored.status != PickupRequestStatus.delivered
            ? (state.donationPrivate[stored.donationId]?.pickupInstructions ??
                  '')
            : '';
        requests.add(
          stored.copyWith(
            donorId: donorId,
            pickupInstructions: instructions,
            pickupCode: '',
            failedCodeAttempts: 0,
          ),
        );
      } else {
        final current = _currentWithPrivate(state, stored);
        requests.add(current.copyWith(donorId: donorId));
      }
    }
    requests.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // Newest first, capped (Phase 4): the Firestore store applies
    // the same order + limit in its queries (orderBy eventAt /
    // createdAt desc, limit), so the in-memory fake and the
    // durable store return the same window. The ID tie-break
    // keeps same-instant ordering deterministic.
    final events =
        <DonationHistoryModel>[
          for (final record in state.events.values)
            if (actor.role == 'Admin' ||
                (actor.role == 'Donor' && record.donorUid == actor.id) ||
                (actor.role == 'NGO' && record.ngoUid == actor.id))
              record.event,
        ]..sort((a, b) {
          final byTime = b.timestamp.compareTo(a.timestamp);
          return byTime != 0 ? byTime : b.id.compareTo(a.id);
        });

    final notifications =
        <NotificationModel>[
          for (final notification in state.notifications.values)
            if (notification.recipientId == actor.id ||
                (actor.role == 'Admin' && notification.isRoleAddressed))
              notification,
        ]..sort((a, b) {
          final byTime = b.createdAt.compareTo(a.createdAt);
          return byTime != 0 ? byTime : b.id.compareTo(a.id);
        });

    final cappedEvents = events.take(maxLoadedPickupEvents).toList();
    final cappedNotifications = notifications
        .take(maxLoadedNotifications)
        .toList();

    final donationIds = <String>{
      for (final r in requests) r.donationId,
      for (final e in cappedEvents) e.donationId,
    };
    final donations = <DonationModel>[
      for (final id in donationIds)
        if (state.donations[id] != null) state.donations[id]!,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return PickupDataSnapshot(
      requests: requests,
      donations: donations,
      events: cappedEvents,
      notifications: cappedNotifications,
    );
  }
}

/// In-memory implementation: the synchronous cache the state layer
/// reads through, and the [PickupRequestStore] test fake enforcing
/// the same validation as the Firestore store (through
/// [PickupWorkflowPlanner]). Data lives only for the lifetime of
/// the app run — it does NOT persist after restart. Production
/// uses `FirestorePickupRequestRepository` as the store.
class InMemoryPickupRequestRepository
    implements PickupRequestRepository, PickupRequestStore {
  InMemoryPickupRequestRepository({
    List<PickupRequestModel>? seed,
    List<DonationModel>? seedDonations,
    List<DonationHistoryModel>? seedEvents,
    List<NotificationModel>? seedNotifications,
  }) : _state = PickupWorkflowState() {
    for (final donation in seedDonations ?? const <DonationModel>[]) {
      _state.donations[donation.id] = donation;
    }
    for (final request in seed ?? const <PickupRequestModel>[]) {
      _insertSeedRequest(request);
    }
    _deriveSeedCounters();
    for (final event in seedEvents ?? const <DonationHistoryModel>[]) {
      upsertEvent(event);
    }
    for (final notification
        in seedNotifications ?? const <NotificationModel>[]) {
      _state.notifications[notification.id] = notification;
    }
  }

  PickupWorkflowState _state;

  /// The full stored state, for tests that inspect side effects
  /// (locks, allocations, private records, attempts).
  PickupWorkflowState get workflowState => _state;

  List<DonationModel> get donations =>
      List<DonationModel>.unmodifiable(_state.donations.values);

  List<DonationHistoryModel> get events =>
      List<DonationHistoryModel>.unmodifiable(
        _state.events.values.map((r) => r.event),
      );

  List<NotificationModel> get notifications =>
      List<NotificationModel>.unmodifiable(_state.notifications.values);

  // ---- Synchronous cache ----

  @override
  List<PickupRequestModel> getAll() =>
      List<PickupRequestModel>.unmodifiable(_state.requests.values);

  @override
  List<PickupRequestModel> getByDonation(String donationId) {
    return _state.requests.values
        .where((r) => r.donationId == donationId)
        .toList();
  }

  @override
  List<PickupRequestModel> getByDonorDonations(List<String> donationIds) {
    return _state.requests.values
        .where((r) => donationIds.contains(r.donationId))
        .toList();
  }

  @override
  List<PickupRequestModel> getByNgo(String ngoId) {
    return _state.requests.values.where((r) => r.ngoId == ngoId).toList();
  }

  @override
  PickupRequestModel? getById(String id) => _state.requests[id];

  @override
  PickupRequestModel create(PickupRequestModel request) {
    if (_state.requests.containsKey(request.id)) {
      throw StateError('A pickup request with this ID already exists.');
    }
    _insertSeedRequest(request);
    return _state.requests[request.id]!;
  }

  @override
  PickupRequestModel update(PickupRequestModel request) {
    if (!_state.requests.containsKey(request.id)) {
      throw StateError('Pickup request not found.');
    }
    _insertSeedRequest(request);
    return _state.requests[request.id]!;
  }

  /// Inserts or replaces a request in the cache, deriving its
  /// lock/allocation/marker/private records. Private records for a
  /// known request are preserved when the incoming model does not
  /// carry them (for example an NGO-scoped snapshot), so seeding
  /// the cache from a load cannot erase the stored code.
  void upsertRequest(PickupRequestModel request) => _insertSeedRequest(request);

  void replaceAllRequests(List<PickupRequestModel> requests) {
    final private = Map.of(_state.requestPrivate);
    final attempts = Map.of(_state.attempts);
    final donationPrivate = Map.of(_state.donationPrivate);
    _state.requests.clear();
    _state.locks.clear();
    _state.allocations.clear();
    _state.markers.clear();
    _state.distributions.clear();
    _state.requestPrivate
      ..clear()
      ..addAll(private);
    _state.attempts
      ..clear()
      ..addAll(attempts);
    _state.donationPrivate
      ..clear()
      ..addAll(donationPrivate);
    for (final request in requests) {
      _insertSeedRequest(request);
    }
  }

  void upsertDonation(DonationModel donation) {
    _state.donations[donation.id] = donation;
  }

  void replaceAllDonations(List<DonationModel> donations) {
    _state.donations
      ..clear()
      ..addEntries(donations.map((d) => MapEntry(d.id, d)));
  }

  void upsertEvent(DonationHistoryModel event) {
    final request = event.requestId.isEmpty
        ? null
        : _state.requests[event.requestId];
    final donation = _state.donations[event.donationId];
    _state.events[event.id] = PickupEventRecord(
      event: event,
      donorUid: donation?.donorId ?? request?.donorId ?? '',
      ngoUid: request?.ngoId ?? '',
    );
  }

  void replaceAllEvents(List<DonationHistoryModel> events) {
    _state.events.clear();
    for (final event in events) {
      upsertEvent(event);
    }
  }

  void upsertNotification(NotificationModel notification) {
    _state.notifications[notification.id] = notification;
  }

  void replaceAllNotifications(List<NotificationModel> notifications) {
    _state.notifications
      ..clear()
      ..addEntries(notifications.map((n) => MapEntry(n.id, n)));
  }

  void _insertSeedRequest(PickupRequestModel request) {
    final donation = _state.donations[request.donationId];
    final existingPrivate = _state.requestPrivate[request.id];
    final normalized = request.copyWith(
      donorId: request.donorId.isNotEmpty
          ? request.donorId
          : (donation?.donorId ?? existingPrivate?.donorUid ?? ''),
      pickupInstructions: request.pickupInstructions.isNotEmpty
          ? request.pickupInstructions
          : (existingPrivate?.pickupInstructions ?? ''),
      pickupCode: request.pickupCode.isNotEmpty
          ? request.pickupCode
          : (existingPrivate?.pickupCode ?? ''),
      failedCodeAttempts: request.failedCodeAttempts > 0
          ? request.failedCodeAttempts
          : (existingPrivate?.failedCodeAttempts ?? 0),
    );
    _state.requests[normalized.id] = normalized;
    final now = DateTime.now();
    final lockKey = pickupLockKey(normalized.donationId, normalized.ngoId);
    final holdsOrPending =
        normalized.status == PickupRequestStatus.pending ||
        normalized.status.holdsAllocation;
    final existingLock = _state.locks[lockKey];
    if (holdsOrPending ||
        existingLock == null ||
        existingLock.requestId == normalized.id) {
      _state.locks[lockKey] = PickupActiveLockRecord(
        donationId: normalized.donationId,
        donorUid: normalized.donorId,
        ngoUid: normalized.ngoId,
        requestId: normalized.id,
        status: holdsOrPending ? 'active' : 'released',
        createdAt: existingLock?.createdAt ?? normalized.createdAt,
        updatedAt: now,
      );
    }
    if (normalized.status.holdsAllocation || normalized.isRefusedAtCollection) {
      _state.allocations[normalized.id] = PickupAllocationRecord(
        requestId: normalized.id,
        donationId: normalized.donationId,
        donorUid: normalized.donorId,
        ngoUid: normalized.ngoId,
        reservedQuantity: normalized.requestedQuantity,
        collectedQuantity: normalized.collectedQuantity ?? 0,
        status: normalized.isRefusedAtCollection
            ? 'refused'
            : switch (normalized.status) {
                PickupRequestStatus.collected => 'collected',
                PickupRequestStatus.delivered => 'delivered',
                _ => 'active',
              },
        createdAt: normalized.createdAt,
        updatedAt: now,
      );
      _state.markers[lockKey] = ApprovedNgoMarkerRecord(
        donationId: normalized.donationId,
        ngoUid: normalized.ngoId,
        requestId: normalized.id,
        active: normalized.status.holdsAllocation,
        approvedAt: normalized.createdAt,
        updatedAt: now,
      );
    }
    if (normalized.pickupInstructions.isNotEmpty) {
      final existing = _state.donationPrivate[normalized.donationId];
      _state.donationPrivate[normalized.donationId] = DonationPrivateRecord(
        donationId: normalized.donationId,
        donorUid: normalized.donorId,
        exactAddress: normalized.pickupInstructions,
        pickupInstructions: normalized.pickupInstructions,
        donorContact: existing?.donorContact ?? '',
        createdAt: existing?.createdAt ?? normalized.createdAt,
        updatedAt: now,
      );
    }
    if (normalized.pickupCode.isNotEmpty ||
        normalized.pickupInstructions.isNotEmpty ||
        normalized.failedCodeAttempts > 0) {
      _state.requestPrivate[normalized.id] = PickupRequestPrivateRecord(
        requestId: normalized.id,
        donationId: normalized.donationId,
        donorUid: normalized.donorId,
        ngoUid: normalized.ngoId,
        pickupCode: normalized.pickupCode,
        failedCodeAttempts: normalized.failedCodeAttempts,
        pickupInstructions: normalized.pickupInstructions,
        createdAt: existingPrivate?.createdAt ?? normalized.createdAt,
        updatedAt: now,
      );
    }
    if (normalized.failedCodeAttempts > 0 &&
        !_state.attempts.containsKey(normalized.id)) {
      _state.attempts[normalized.id] = PickupCodeAttemptRecord(
        requestId: normalized.id,
        donationId: normalized.donationId,
        donorUid: normalized.donorId,
        ngoUid: normalized.ngoId,
        attemptedCode: '',
        attemptCount: normalized.failedCodeAttempts,
        updatedAt: now,
      );
    }
    if (normalized.status == PickupRequestStatus.delivered) {
      _state.distributions[normalized.id] = PickupDistributionRecord(
        requestId: normalized.id,
        donationId: normalized.donationId,
        donorUid: normalized.donorId,
        ngoUid: normalized.ngoId,
        quantityDistributed: normalized.distributedQuantity ?? 0,
        quantityRemaining: normalized.remainingAfterDistribution ?? 0,
        beneficiaryCount: normalized.beneficiaryCount,
        distributionAt: normalized.deliveredAt ?? now,
        exceptionReason: normalized.distributionException?.name ?? '',
        note: normalized.distributionNote,
        createdAt: normalized.deliveredAt ?? now,
        updatedAt: now,
      );
    }
  }

  /// Seed donations without counters get them derived from the
  /// seeded requests, matching the counter definitions.
  void _deriveSeedCounters() {
    for (final donation in _state.donations.values.toList()) {
      if (donation.remainingQuantity != null) continue;
      final requests = getByDonation(donation.id);
      final committed = requests
          .where((r) => r.status.holdsAllocation || r.isRefusedAtCollection)
          .toList();
      final allocated = committed.isEmpty
          ? 0.0
          : (!donation.divisible
                ? donation.quantity
                : committed.fold<double>(
                    0,
                    (sum, r) => sum + r.requestedQuantity,
                  ));
      final reserved = committed
          .where(
            (r) =>
                r.status == PickupRequestStatus.approved ||
                r.status == PickupRequestStatus.scheduled ||
                r.status == PickupRequestStatus.noShow ||
                (r.status == PickupRequestStatus.disputed &&
                    r.statusBeforeDispute != PickupRequestStatus.collected),
          )
          .fold<double>(0, (sum, r) => sum + r.requestedQuantity);
      final collected = committed
          .where(
            (r) =>
                r.status == PickupRequestStatus.collected ||
                r.status == PickupRequestStatus.delivered ||
                (r.status == PickupRequestStatus.disputed &&
                    r.statusBeforeDispute == PickupRequestStatus.collected),
          )
          .fold<double>(0, (sum, r) => sum + (r.collectedQuantity ?? 0));
      final cappedAllocated = allocated > donation.quantity
          ? donation.quantity
          : allocated;
      _state.donations[donation.id] = donation.copyWith(
        allocatedQuantity: cappedAllocated,
        reservedQuantity: reserved,
        collectedQuantity: collected,
        remainingQuantity: donation.quantity - cappedAllocated,
      );
    }
  }

  // ---- PickupRequestStore ----

  @override
  Future<void> applyChanges(PickupSyncBatch batch) async {
    // Record entered-code attempts first: they survive a refused
    // collection, exactly as in the Firestore store.
    final preRecorded = <String>{};
    for (final change in batch.requestChanges) {
      final entered = batch.enteredPickupCodeByRequestId[change.after.id];
      if (entered != null &&
          PickupWorkflowPlanner.isPickupCodeAttemptChange(change)) {
        PickupWorkflowPlanner.recordCodeAttempt(
          _state,
          batch,
          change.after.id,
          entered,
        );
        preRecorded.add(change.after.id);
      }
    }
    _state = PickupWorkflowPlanner.apply(
      _state,
      batch,
      preRecordedCodeRequestIds: preRecorded,
    );
  }

  @override
  Future<PickupDataSnapshot> loadForUser(UserModel actor) async =>
      PickupWorkflowPlanner.snapshotForUser(_state, actor);

  @override
  Future<void> markNotificationRead({
    required UserModel actor,
    required String notificationId,
    required DateTime readAt,
  }) async {
    final notification = _state.notifications[notificationId];
    if (notification == null) {
      throw StateError('Notification not found.');
    }
    final allowed =
        notification.recipientId == actor.id ||
        (actor.role == 'Admin' && notification.isRoleAddressed);
    if (!allowed) {
      throw StateError('You can only update your own notifications.');
    }
    if (notification.isRead) return;
    _state.notifications[notificationId] = notification.markedRead(readAt);
  }

  @override
  Future<void> markAllNotificationsRead({
    required UserModel actor,
    required DateTime readAt,
  }) async {
    for (final notification in _state.notifications.values.toList()) {
      final visible =
          notification.recipientId == actor.id ||
          (actor.role == 'Admin' && notification.isRoleAddressed);
      if (visible && !notification.isRead) {
        _state.notifications[notification.id] = notification.markedRead(readAt);
      }
    }
  }
}
