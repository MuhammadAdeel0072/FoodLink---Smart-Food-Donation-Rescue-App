/// One entry in a donation's history (SRS FR-11).
///
/// Event types used in Phase 1: created, requestReceived,
/// requestApproved, requestRejected, requestCancelled, donationCollected,
/// donationDelivered, donationCancelled, donationUpdated,
/// donationRemoved, profileUpdated.
class DonationHistoryModel {
  const DonationHistoryModel({
    required this.id,
    required this.donationId,
    required this.donationName,
    required this.eventType,
    required this.description,
    required this.timestamp,
  });

  final String id;
  final String donationId;
  final String donationName;
  final String eventType;
  final String description;
  final DateTime timestamp;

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
    );
  }
}
