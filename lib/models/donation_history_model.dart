/// One entry in a donation's history (SRS FR-19, FR-39).
///
/// Event types used in Phase 1: created, requestReceived,
/// requestApproved, requestRejected, requestCancelled, donationCollected,
/// donationDelivered, donationCancelled, donationUpdated,
/// donationRemoved, profileUpdated, pickupConfirmed, pickupUpdated,
/// pickupCancelled, donationExpired, rescheduleProposed,
/// rescheduleAccepted, rescheduleDeclined, noShowReported.
///
/// [actorName], [fromStatus], [toStatus] and [reason] record who made a
/// change, the transition and why (FR-39). [fromStatus]/[toStatus] are the
/// donation status (§6.3) before and after the event; for request events
/// [requestFromStatus]/[requestToStatus] record the request status (§6.2)
/// separately (decision DEC-12). All are optional so events without a
/// status change stay valid. Entries are append-only: corrections add new
/// entries and never edit old ones (§6.4).
class DonationHistoryModel {
  const DonationHistoryModel({
    required this.id,
    required this.donationId,
    required this.donationName,
    required this.eventType,
    required this.description,
    required this.timestamp,
    this.actorName = '',
    this.actorId = '',
    this.actorRole = '',
    this.fromStatus = '',
    this.toStatus = '',
    this.reason = '',
    this.requestId = '',
    this.requestFromStatus = '',
    this.requestToStatus = '',
  });

  final String id;
  final String donationId;
  final String donationName;
  final String eventType;
  final String description;
  final DateTime timestamp;
  final String actorName;

  /// Stable UID of the actor (Phase 6: persisted as `actorUid` on the
  /// pickup-event document). Empty for system events, whose
  /// [actorName] is 'FoodLink'; the repository still encodes the
  /// triggering user's UID as `actorUid` for those.
  final String actorId;

  /// 'Donor', 'NGO', 'Admin' or 'System' (Phase 6 `actorRole`).
  final String actorRole;
  final String fromStatus;
  final String toStatus;
  final String reason;

  /// The pickup request the event belongs to, when there is one. Lets
  /// each request show its own chronological timeline (SRS FR-39, FR-53).
  final String requestId;

  /// Request status (§6.2) before and after a request event.
  final String requestFromStatus;
  final String requestToStatus;

  DonationHistoryModel copyWith({
    String? id,
    String? donationId,
    String? donationName,
    String? eventType,
    String? description,
    DateTime? timestamp,
    String? actorName,
    String? actorId,
    String? actorRole,
    String? fromStatus,
    String? toStatus,
    String? reason,
    String? requestId,
    String? requestFromStatus,
    String? requestToStatus,
  }) {
    return DonationHistoryModel(
      id: id ?? this.id,
      donationId: donationId ?? this.donationId,
      donationName: donationName ?? this.donationName,
      eventType: eventType ?? this.eventType,
      description: description ?? this.description,
      timestamp: timestamp ?? this.timestamp,
      actorName: actorName ?? this.actorName,
      actorId: actorId ?? this.actorId,
      actorRole: actorRole ?? this.actorRole,
      fromStatus: fromStatus ?? this.fromStatus,
      toStatus: toStatus ?? this.toStatus,
      reason: reason ?? this.reason,
      requestId: requestId ?? this.requestId,
      requestFromStatus: requestFromStatus ?? this.requestFromStatus,
      requestToStatus: requestToStatus ?? this.requestToStatus,
    );
  }

  bool get hasTransition =>
      fromStatus.isNotEmpty && toStatus.isNotEmpty && fromStatus != toStatus;

  bool get hasRequestTransition =>
      requestToStatus.isNotEmpty && requestFromStatus != requestToStatus;

  String get eventLabel {
    switch (eventType) {
      case 'created':
        return 'Donation created';
      case 'requestReceived':
        return 'Request received';
      case 'requestApproved':
        return 'Request approved';
      case 'requestRejected':
        return 'Request rejected';
      case 'donationCollected':
        return 'Donation collected';
      case 'donationDelivered':
        return 'Donation delivered';
      case 'donationCancelled':
        return 'Donation cancelled';
      case 'donationUpdated':
        return 'Donation updated';
      case 'requestCancelled':
        return 'Request cancelled';
      case 'donationRemoved':
        return 'Donation removed by admin';
      case 'profileUpdated':
        return 'Profile updated';
      case 'pickupConfirmed':
        return 'Pickup confirmed';
      case 'pickupUpdated':
        return 'Pickup details updated';
      case 'pickupCancelled':
        return 'Approved pickup cancelled';
      case 'donationExpired':
        return 'Donation expired';
      case 'rescheduleProposed':
        return 'New pickup time proposed';
      case 'rescheduleAccepted':
        return 'New pickup time accepted';
      case 'rescheduleDeclined':
        return 'New pickup time declined';
      case 'noShowReported':
        return 'No-show reported';
      case 'requestSubmitted':
        return 'Request submitted';
      case 'collectionRefused':
        return 'Food not accepted at collection';
      case 'verificationSubmitted':
        return 'Verification submitted';
      case 'verificationReviewed':
        return 'Verification reviewed';
      case 'donationPublished':
        return 'Donation published';
      case 'draftSaved':
        return 'Draft saved';
      case 'handoverConfirmed':
        return 'Handover confirmed by donor';
      case 'pickupCodeFailed':
        return 'Wrong pickup code entered';
      case 'pickupExpired':
        return 'Approved pickup expired';
      case 'requestExpired':
        return 'Request expired';
      case 'disputeOpened':
        return 'Transaction disputed';
      case 'disputeResolved':
        return 'Dispute resolved';
      case 'donationHidden':
        return 'Hidden for review';
      case 'donationRestored':
        return 'Restored after review';
      case 'photosUpdated':
        return 'Photos updated';
      default:
        return 'Activity';
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'donationId': donationId,
      'donationName': donationName,
      'eventType': eventType,
      'description': description,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'actorName': actorName,
      'actorId': actorId,
      'actorRole': actorRole,
      'fromStatus': fromStatus,
      'toStatus': toStatus,
      'reason': reason,
      'requestId': requestId,
      'requestFromStatus': requestFromStatus,
      'requestToStatus': requestToStatus,
    };
  }

  factory DonationHistoryModel.fromMap(Map<String, dynamic> map) {
    final value = map['timestamp'];
    final timestamp = value is int
        ? DateTime.fromMillisecondsSinceEpoch(value)
        : DateTime.now();
    return DonationHistoryModel(
      id: map['id'] as String? ?? '',
      donationId: map['donationId'] as String? ?? '',
      donationName: map['donationName'] as String? ?? '',
      eventType: map['eventType'] as String? ?? '',
      description: map['description'] as String? ?? '',
      timestamp: timestamp,
      actorName: map['actorName'] as String? ?? '',
      actorId: map['actorId'] as String? ?? map['actorUid'] as String? ?? '',
      actorRole: map['actorRole'] as String? ?? '',
      fromStatus: map['fromStatus'] as String? ?? '',
      toStatus: map['toStatus'] as String? ?? '',
      reason: map['reason'] as String? ?? '',
      requestId: map['requestId'] as String? ?? '',
      requestFromStatus: map['requestFromStatus'] as String? ?? '',
      requestToStatus: map['requestToStatus'] as String? ?? '',
    );
  }
}
