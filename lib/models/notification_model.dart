/// In-app notification (SRS FR-55, FR-57, FR-58, FR-59).
///
/// The in-app record is the durable source of notification history; push
/// delivery (FCM, FR-56) is added in the Firebase phase and must never be
/// required for the record to exist. Title and body are generic: they
/// never contain an exact address, phone number or pickup instructions
/// (FR-59).
///
/// Phase 6: [actorId] is the UID that caused the notification
/// (persisted as `actorUid`). A notification addressed to all
/// administrators uses [recipientId] `'role:Admin'` locally and
/// [recipientRole] `'Admin'`; the repository encodes that as
/// `recipientUid: null, recipientRole: 'Admin'` in Firestore and maps
/// it back to `'role:Admin'` on load (the state layer maps that to the
/// signed-in admin's own ID for display/read state).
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
    this.actorId = '',
    this.recipientRole = '',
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

  /// UID of the user whose action raised this notification ('' when
  /// the state layer did not record one; the repository encodes the
  /// batch actor as `actorUid` regardless).
  final String actorId;

  /// 'Admin' for role-addressed notifications, '' for a direct
  /// recipient. Derived from [recipientId] when that is `'role:Admin'`.
  final String recipientRole;

  bool get isRead => readAt != null;

  bool get isRoleAddressed =>
      recipientRole == 'Admin' || recipientId == 'role:Admin';

  NotificationModel copyWith({
    String? id,
    String? recipientId,
    String? type,
    String? title,
    String? body,
    DateTime? createdAt,
    String? relatedDonationId,
    String? relatedRequestId,
    DateTime? readAt,
    bool clearReadAt = false,
    String? actorId,
    String? recipientRole,
  }) {
    return NotificationModel(
      id: id ?? this.id,
      recipientId: recipientId ?? this.recipientId,
      type: type ?? this.type,
      title: title ?? this.title,
      body: body ?? this.body,
      createdAt: createdAt ?? this.createdAt,
      relatedDonationId: relatedDonationId ?? this.relatedDonationId,
      relatedRequestId: relatedRequestId ?? this.relatedRequestId,
      readAt: clearReadAt ? null : (readAt ?? this.readAt),
      actorId: actorId ?? this.actorId,
      recipientRole: recipientRole ?? this.recipientRole,
    );
  }

  NotificationModel markedRead(DateTime at) => copyWith(readAt: at);

  Map<String, dynamic> toMap() => {
    'id': id,
    'recipientUid': isRoleAddressed ? null : recipientId,
    'recipientRole': isRoleAddressed ? 'Admin' : null,
    'actorUid': actorId.isEmpty ? null : actorId,
    'type': type,
    'title': title,
    'body': body,
    'relatedDonationId': relatedDonationId,
    'relatedRequestId': relatedRequestId,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'readAt': readAt?.millisecondsSinceEpoch,
  };

  factory NotificationModel.fromMap(Map<String, dynamic> map) {
    DateTime? readOptionalDate(Object? value) {
      if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    final role = map['recipientRole'] as String? ?? '';
    final recipientUid =
        map['recipientUid'] as String? ?? map['recipientId'] as String? ?? '';
    return NotificationModel(
      id: map['id'] as String? ?? '',
      recipientId: role == 'Admin' && recipientUid.isEmpty
          ? 'role:Admin'
          : recipientUid,
      type: map['type'] as String? ?? '',
      title: map['title'] as String? ?? '',
      body: map['body'] as String? ?? '',
      createdAt: readOptionalDate(map['createdAt']) ?? DateTime.now(),
      relatedDonationId: map['relatedDonationId'] as String? ?? '',
      relatedRequestId: map['relatedRequestId'] as String? ?? '',
      readAt: readOptionalDate(map['readAt']),
      actorId: map['actorUid'] as String? ?? map['actorId'] as String? ?? '',
      recipientRole: role,
    );
  }
}
