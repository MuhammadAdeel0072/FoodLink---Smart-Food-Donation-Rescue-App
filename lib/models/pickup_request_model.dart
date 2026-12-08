/// Pickup-request statuses from SRS §5. Kept separate from
/// [DonationStatus]: a request may be Pending / Approved / Rejected /
/// Cancelled while its donation is Available / Reserved / etc.
enum PickupRequestStatus { pending, approved, rejected, cancelled }

extension PickupRequestStatusLabel on PickupRequestStatus {
  String get label {
    switch (this) {
      case PickupRequestStatus.pending:
        return 'Pending';
      case PickupRequestStatus.approved:
        return 'Approved';
      case PickupRequestStatus.rejected:
        return 'Rejected';
      case PickupRequestStatus.cancelled:
        return 'Cancelled';
    }
  }
}

class PickupRequestModel {
  const PickupRequestModel({
    required this.id,
    required this.donationId,
    required this.donationName,
    required this.ngoId,
    required this.ngoName,
    this.ngoContact = '',
    required this.requestedQuantity,
    required this.unit,
    required this.proposedPickupTime,
    this.status = PickupRequestStatus.pending,
    required this.createdAt,
    this.message = '',
  });

  final String id;
  final String donationId;
  final String donationName;
  final String ngoId;
  final String ngoName;
  final String ngoContact;
  final double requestedQuantity;
  final String unit;
  final DateTime proposedPickupTime;
  final PickupRequestStatus status;
  final DateTime createdAt;
  final String message;

  /// An approved request that is still active (SRS FR-22).
  bool get isActiveApproved => status == PickupRequestStatus.approved;

  PickupRequestModel copyWith({
    String? id,
    String? donationId,
    String? donationName,
    String? ngoId,
    String? ngoName,
    String? ngoContact,
    double? requestedQuantity,
    String? unit,
    DateTime? proposedPickupTime,
    PickupRequestStatus? status,
    DateTime? createdAt,
    String? message,
  }) {
    return PickupRequestModel(
      id: id ?? this.id,
      donationId: donationId ?? this.donationId,
      donationName: donationName ?? this.donationName,
      ngoId: ngoId ?? this.ngoId,
      ngoName: ngoName ?? this.ngoName,
      ngoContact: ngoContact ?? this.ngoContact,
      requestedQuantity: requestedQuantity ?? this.requestedQuantity,
      unit: unit ?? this.unit,
      proposedPickupTime: proposedPickupTime ?? this.proposedPickupTime,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      message: message ?? this.message,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'donationId': donationId,
      'donationName': donationName,
      'ngoId': ngoId,
      'ngoName': ngoName,
      'ngoContact': ngoContact,
      'requestedQuantity': requestedQuantity,
      'unit': unit,
      'proposedPickupTime': proposedPickupTime.millisecondsSinceEpoch,
      'status': status.name,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'message': message,
    };
  }

  factory PickupRequestModel.fromMap(Map<String, dynamic> map) {
    DateTime readDate(String key) {
      final value = map[key];
      if (value is int) {
        return DateTime.fromMillisecondsSinceEpoch(value);
      }
      if (value is String) {
        return DateTime.tryParse(value) ?? DateTime.now();
      }
      return DateTime.now();
    }

    return PickupRequestModel(
      id: map['id'] as String? ?? '',
      donationId: map['donationId'] as String? ?? '',
      donationName: map['donationName'] as String? ?? '',
      ngoId: map['ngoId'] as String? ?? '',
      ngoName: map['ngoName'] as String? ?? '',
      ngoContact: map['ngoContact'] as String? ?? '',
      requestedQuantity: (map['requestedQuantity'] as num?)?.toDouble() ?? 0,
      unit: map['unit'] as String? ?? 'portions',
      proposedPickupTime: readDate('proposedPickupTime'),
      status: PickupRequestStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => PickupRequestStatus.pending,
      ),
      createdAt: readDate('createdAt'),
      message: map['message'] as String? ?? '',
    );
  }
}
