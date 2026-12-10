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
/// change, the transition and why (FR-39). They are optional so older
/// entries and events without a status change stay valid.
class DonationHistoryModel {
  const DonationHistoryModel({
    required this.id,
    required this.donationId,
    required this.donationName,
    required this.eventType,
    required this.description,
    required this.timestamp,
    this.actorName = '',
    this.fromStatus = '',
    this.toStatus = '',
    this.reason = '',
    this.requestId = '',
  });

  final String id;
  final String donationId;
  final String donationName;
  final String eventType;
  final String description;
  final DateTime timestamp;
  final String actorName;
  final String fromStatus;
  final String toStatus;
  final String reason;

  /// The pickup request the event belongs to, when there is one. Lets
  /// each request show its own chronological timeline (SRS FR-39, FR-53).
  final String requestId;

  bool get hasTransition =>
      fromStatus.isNotEmpty && toStatus.isNotEmpty && fromStatus != toStatus;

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
      'fromStatus': fromStatus,
      'toStatus': toStatus,
      'reason': reason,
      'requestId': requestId,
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
      fromStatus: map['fromStatus'] as String? ?? '',
      toStatus: map['toStatus'] as String? ?? '',
      reason: map['reason'] as String? ?? '',
    );
  }
}
