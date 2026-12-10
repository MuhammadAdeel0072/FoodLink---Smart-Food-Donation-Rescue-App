/// Pickup-request statuses (SRS §6.2; Scheduled / Collected / Delivered /
/// Expired / No-show / Disputed are pending decision DEC-12). Kept separate from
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
    this.decisionReason = '',
    this.confirmedPickupTime,
    this.pickupInstructions = '',
    this.collectedQuantity,
    this.collectedAt,
    this.deliveredAt,
    this.distributedQuantity,
    this.beneficiaryCount,
    this.distributionNote = '',
    this.rescheduleProposal,
    this.noShowReport,
    this.expiredAt,
    this.collectionRejection,
    this.remainingAfterDistribution,
    this.distributionException,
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

  /// Reason recorded with a rejection (SRS FR-17, optional) or a
  /// cancellation (SRS BR-13, FR-45, required).
  final String decisionReason;

  /// Pickup time the donor confirmed after approval (SRS FR-18, FR-42).
  final DateTime? confirmedPickupTime;

  /// Private pickup details — exact address and handover instructions —
  /// shared by the donor after approval (SRS FR-18, BR-15). Only the
  /// owner donor, the requesting NGO and admins may see this; it is never
  /// copied into listings, history or notification text (FR-59).
  final String pickupInstructions;

  /// Actual quantity the NGO recorded at collection (SRS FR-43, BR-12).
  /// Null until the NGO records collection.
  final double? collectedQuantity;
  final DateTime? collectedAt;

  /// Distribution outcome recorded by the NGO (SRS FR-50 – FR-52). The
  /// Donor module only displays these; they are null until recorded.
  final DateTime? deliveredAt;
  final double? distributedQuantity;

  /// Aggregate count only — never beneficiary identities (BR-18).
  final int? beneficiaryCount;
  final String distributionNote;

  /// An open pickup-time change awaiting the other party (SRS FR-47).
  final RescheduleProposal? rescheduleProposal;

  /// A no-show report for this pickup (SRS FR-46). It records what was
  /// reported; it does not blame either party or close the request.
  final NoShowReport? noShowReport;

  /// Set when the request lapsed because its donation passed the safe-use
  /// deadline while it was still pending (SRS §6.2 "Expired", FR-48).
  /// Stored as Cancelled with this marker until DEC-12 adds the status.
  final DateTime? expiredAt;

  /// Food refused by the NGO at collection (SRS FR-49). A refused
  /// allocation is closed: nothing was collected and nothing is
  /// distributed.
  final CollectionRejection? collectionRejection;

  /// Quantity left over after distribution (SRS FR-51) and why it was
  /// not distributed. Both are null until the NGO records distribution.
  final double? remainingAfterDistribution;
  final DistributionException? distributionException;

  /// The donor has confirmed the pickup time and shared private details
  /// (SRS §6.2 "Scheduled").
  bool get isPickupConfirmed =>
      status == PickupRequestStatus.approved &&
      confirmedPickupTime != null &&
      pickupInstructions.trim().isNotEmpty;

  bool get isCollected => collectedAt != null;
  bool get isDelivered => deliveredAt != null;
  bool get isExpiredRequest => expiredAt != null;
  bool get isRefusedAtCollection => collectionRejection != null;

  /// An approved request that is still active (SRS FR-37, BR-07).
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
    String? decisionReason,
    DateTime? confirmedPickupTime,
    String? pickupInstructions,
    double? collectedQuantity,
    DateTime? collectedAt,
    DateTime? deliveredAt,
    double? distributedQuantity,
    int? beneficiaryCount,
    String? distributionNote,
    RescheduleProposal? rescheduleProposal,
    bool clearRescheduleProposal = false,
    NoShowReport? noShowReport,
    DateTime? expiredAt,
    CollectionRejection? collectionRejection,
    double? remainingAfterDistribution,
    DistributionException? distributionException,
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
      decisionReason: decisionReason ?? this.decisionReason,
      confirmedPickupTime: confirmedPickupTime ?? this.confirmedPickupTime,
      pickupInstructions: pickupInstructions ?? this.pickupInstructions,
      collectedQuantity: collectedQuantity ?? this.collectedQuantity,
      collectedAt: collectedAt ?? this.collectedAt,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      distributedQuantity: distributedQuantity ?? this.distributedQuantity,
      beneficiaryCount: beneficiaryCount ?? this.beneficiaryCount,
      distributionNote: distributionNote ?? this.distributionNote,
      rescheduleProposal: clearRescheduleProposal
          ? null
          : (rescheduleProposal ?? this.rescheduleProposal),
      noShowReport: noShowReport ?? this.noShowReport,
      expiredAt: expiredAt ?? this.expiredAt,
      collectionRejection: collectionRejection ?? this.collectionRejection,
      remainingAfterDistribution:
          remainingAfterDistribution ?? this.remainingAfterDistribution,
      distributionException:
          distributionException ?? this.distributionException,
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
      'reason': decisionReason,
      'confirmedPickupTime': confirmedPickupTime?.millisecondsSinceEpoch,
      'collectedQuantity': collectedQuantity,
      'collectedAt': collectedAt?.millisecondsSinceEpoch,
      'deliveredAt': deliveredAt?.millisecondsSinceEpoch,
      'distributedQuantity': distributedQuantity,
      'beneficiaryCount': beneficiaryCount,
      'expiredAt': expiredAt?.millisecondsSinceEpoch,
      'collectionRejectionReason': collectionRejection?.reason.name,
      'remainingAfterDistribution': remainingAfterDistribution,
      'distributionException': distributionException?.name,
      // pickupInstructions is private (BR-15): it belongs in a restricted
      // document in the Firebase phase, not in the public request map.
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
      decisionReason: map['reason'] as String? ?? '',
      confirmedPickupTime: map['confirmedPickupTime'] is int
          ? DateTime.fromMillisecondsSinceEpoch(
              map['confirmedPickupTime'] as int,
            )
          : null,
    );
  }
}

/// A proposed change to a confirmed or approved pickup time (SRS FR-47).
/// The party that did not propose it accepts or declines.
class RescheduleProposal {
  const RescheduleProposal({
    required this.proposedTime,
    required this.proposedByRole,
    required this.proposedById,
    required this.proposedByName,
    required this.createdAt,
    this.reason = '',
  });

  final DateTime proposedTime;

  /// 'Donor' or 'NGO'.
  final String proposedByRole;
  final String proposedById;
  final String proposedByName;
  final DateTime createdAt;
  final String reason;
}

/// A no-show report (SRS FR-46). Neutral by design (§6.4): it records who
/// reported what and when, without deciding fault.
class NoShowReport {
  const NoShowReport({
    required this.reportedByRole,
    required this.reportedById,
    required this.reportedAt,
    this.notes = '',
  });

  final String reportedByRole;
  final String reportedById;
  final DateTime reportedAt;
  final String notes;
}

/// Why food was refused at collection (SRS FR-49).
enum CollectionRejectionReason {
  conditionMismatch,
  packagingConcern,
  temperatureStorage,
  other,
}

extension CollectionRejectionReasonLabel on CollectionRejectionReason {
  String get label {
    switch (this) {
      case CollectionRejectionReason.conditionMismatch:
        return 'Condition did not match the listing';
      case CollectionRejectionReason.packagingConcern:
        return 'Packaging concern';
      case CollectionRejectionReason.temperatureStorage:
        return 'Temperature or storage concern';
      case CollectionRejectionReason.other:
        return 'Other issue';
    }
  }
}

/// Record of food refused at collection (SRS FR-49).
class CollectionRejection {
  const CollectionRejection({
    required this.reason,
    required this.recordedAt,
    this.note = '',
  });

  final CollectionRejectionReason reason;
  final DateTime recordedAt;
  final String note;
}

/// Why collected food was not fully distributed (SRS FR-51).
enum DistributionException { retained, spoiled, rejected, disposed, other }

extension DistributionExceptionLabel on DistributionException {
  String get label {
    switch (this) {
      case DistributionException.retained:
        return 'Retained for later use';
      case DistributionException.spoiled:
        return 'Spoiled';
      case DistributionException.rejected:
        return 'Rejected by recipients';
      case DistributionException.disposed:
        return 'Disposed of';
      case DistributionException.other:
        return 'Other';
    }
  }
}
