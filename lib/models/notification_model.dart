/// In-app notification (SRS FR-55, FR-57, FR-58, FR-59).
///
/// The in-app record is the durable source of notification history; push
/// delivery (FCM, FR-56) is added in the Firebase phase and must never be
/// required for the record to exist. Title and body are generic: they
/// never contain an exact address, phone number or pickup instructions
/// (FR-59).
class NotificationModel {
  const NotificationModel({
    required this.id,
    required this.recipientId,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.relatedDonationId = '',
    this.relatedRequestId = '',
    this.readAt,
  });

  final String id;
  final String recipientId;

  /// e.g. requestReceived, requestApproved, requestRejected,
  /// requestCancelled, pickupConfirmed, pickupUpdated, pickupCancelled,
  /// donationCancelled, donationCollected, donationDelivered,
  /// donationRemoved.
  final String type;
  final String title;
  final String body;
  final DateTime createdAt;
  final String relatedDonationId;
  final String relatedRequestId;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  NotificationModel markedRead(DateTime at) => NotificationModel(
    id: id,
    recipientId: recipientId,
    type: type,
    title: title,
    body: body,
    createdAt: createdAt,
    relatedDonationId: relatedDonationId,
    relatedRequestId: relatedRequestId,
    readAt: at,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'recipientUid': recipientId,
    'type': type,
    'title': title,
    'body': body,
    'relatedDonationId': relatedDonationId,
    'relatedRequestId': relatedRequestId,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'readAt': readAt?.millisecondsSinceEpoch,
  };
}
