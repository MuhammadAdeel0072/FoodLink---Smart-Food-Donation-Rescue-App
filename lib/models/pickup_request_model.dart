/// Pickup-request statuses — SRS v2.0 §6.2, stored (decision DEC-12,
/// 2026-12-10). Kept separate from the donation status (§6.3).
///
/// Prototype records are migrated by [PickupRequestStatusX.parse]: an
/// approved request with a confirmed pickup is Scheduled, a recorded
/// collection / distribution is Collected / Delivered, a cancelled request
/// with an expiry marker is Expired.
enum PickupRequestStatus {
  pending,
  approved,
  scheduled,
  collected,
  delivered,
  rejected,
  cancelled,
  expired,
  noShow,
  disputed,
}

extension PickupRequestStatusX on PickupRequestStatus {
  String get label {
    switch (this) {
      case PickupRequestStatus.pending:
        return 'Pending';
      case PickupRequestStatus.approved:
        return 'Approved';
      case PickupRequestStatus.scheduled:
        return 'Scheduled';
      case PickupRequestStatus.collected:
        return 'Collected';
      case PickupRequestStatus.delivered:
        return 'Delivered';
      case PickupRequestStatus.rejected:
        return 'Rejected';
      case PickupRequestStatus.cancelled:
        return 'Cancelled';
      case PickupRequestStatus.expired:
        return 'Expired';
      case PickupRequestStatus.noShow:
        return 'No-show';
      case PickupRequestStatus.disputed:
        return 'Disputed';
    }
  }

  /// The request holds an allocation of the donation's quantity (SRS
  /// FR-34 – FR-37). Pending requests hold nothing (BR-09).
  bool get holdsAllocation =>
      this == PickupRequestStatus.approved ||
      this == PickupRequestStatus.scheduled ||
      this == PickupRequestStatus.collected ||
      this == PickupRequestStatus.delivered ||
      this == PickupRequestStatus.noShow ||
      this == PickupRequestStatus.disputed;

  /// No further transition (§6.2 "Terminal"); Delivered closes the
  /// transaction.
  bool get isTerminal =>
      this == PickupRequestStatus.delivered ||
      this == PickupRequestStatus.rejected ||
      this == PickupRequestStatus.cancelled ||
      this == PickupRequestStatus.expired;

  /// The pickup can still be coordinated (scheduled, rescheduled,
  /// cancelled or collected).
  bool get isCoordinatable =>
      this == PickupRequestStatus.approved ||
      this == PickupRequestStatus.scheduled ||
      this == PickupRequestStatus.noShow;

  /// Reads a stored status name. Unknown values fail closed.
  static PickupRequestStatus parse(Object? raw) =>
      PickupRequestStatus.values.firstWhere(
        (s) => s.name == raw,
        orElse: () =>
            throw FormatException('Unknown pickup request status: $raw'),
      );
}

/// Valid request transitions — SRS §6.2 "Allowed next outcomes", with
/// decision DEC-04 (uncollected allocations expire at the safe-use
/// deadline) and DEC-12. [DonorState] refuses anything else (FR-38).
/// Disputed returns to the status it interrupted when resolved.
const Map<PickupRequestStatus, Set<PickupRequestStatus>> requestTransitions = {
  PickupRequestStatus.pending: {
    PickupRequestStatus.approved,
    PickupRequestStatus.rejected,
    PickupRequestStatus.cancelled,
    PickupRequestStatus.expired,
  },
  PickupRequestStatus.approved: {
    PickupRequestStatus.scheduled,
    PickupRequestStatus.cancelled,
    PickupRequestStatus.noShow,
    PickupRequestStatus.disputed,
    PickupRequestStatus.expired,
  },
  PickupRequestStatus.scheduled: {
    PickupRequestStatus.collected,
    PickupRequestStatus.cancelled,
    PickupRequestStatus.noShow,
    PickupRequestStatus.disputed,
    PickupRequestStatus.expired,
  },
  PickupRequestStatus.collected: {
    PickupRequestStatus.delivered,
    PickupRequestStatus.disputed,
  },
  PickupRequestStatus.delivered: {},
  PickupRequestStatus.rejected: {},
  PickupRequestStatus.cancelled: {},
  PickupRequestStatus.expired: {},
  PickupRequestStatus.noShow: {
    PickupRequestStatus.scheduled,
    PickupRequestStatus.cancelled,
    PickupRequestStatus.disputed,
    PickupRequestStatus.expired,
  },
  PickupRequestStatus.disputed: {
    // Resolved: back to the interrupted status, or an admin decision.
    PickupRequestStatus.approved,
    PickupRequestStatus.scheduled,
    PickupRequestStatus.collected,
    PickupRequestStatus.noShow,
    PickupRequestStatus.cancelled,
  },
};

class PickupRequestModel {
  const PickupRequestModel({
    required this.id,
    required this.donationId,
    this.donorId = '',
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
    this.statusBeforeDispute,
    this.pickupCode = '',
    this.failedCodeAttempts = 0,
    this.handover,
  });

  final String id;
  final String donationId;

  /// UID of the donor who owns the donation (Phase 6: persisted as
  /// `donorUid` on the request document so donor-scoped queries and
  /// rules do not need a join). Empty only on records created before
  /// Phase 6; the repository fills it from the donation on write/load.
  final String donorId;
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

  /// The status a dispute interrupted (SRS §6.2 "Disputed"); restored
  /// when an administrator resolves or dismisses the dispute.
  final PickupRequestStatus? statusBeforeDispute;

  /// One-time 6-digit pickup code (SRS FR-44, decision DEC-03). Created
  /// when the pickup is scheduled and shown only to the donor; the NGO
  /// enters it at handover. Private (BR-15): never in maps, history or
  /// notification text.
  final String pickupCode;

  /// Wrong pickup-code entries; after [maxCodeAttempts] the code is
  /// locked and only the donor fallback confirmation works.
  final int failedCodeAttempts;
  static const int maxCodeAttempts = 5;

  /// How the handover was confirmed (SRS FR-43/FR-44).
  final HandoverConfirmation? handover;

  bool get isCodeLocked => failedCodeAttempts >= maxCodeAttempts;

  /// The donor confirmed the pickup time and shared private details
  /// (SRS §6.2 "Scheduled"). Stays true through a no-show report or a
  /// dispute of a scheduled pickup.
  bool get isPickupConfirmed =>
      (status == PickupRequestStatus.scheduled ||
          status == PickupRequestStatus.noShow ||
          (status == PickupRequestStatus.disputed &&
              statusBeforeDispute != PickupRequestStatus.approved)) &&
      confirmedPickupTime != null &&
      pickupInstructions.trim().isNotEmpty;

  bool get isCollected => collectedAt != null;
  bool get isDelivered => deliveredAt != null;
  bool get isExpiredRequest => status == PickupRequestStatus.expired;
  bool get isRefusedAtCollection => collectionRejection != null;

  /// The request holds an allocation (SRS FR-37, BR-07).
  bool get isActiveApproved => status.holdsAllocation;

  PickupRequestModel copyWith({
    String? id,
    String? donationId,
    String? donorId,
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
    PickupRequestStatus? statusBeforeDispute,
    bool clearStatusBeforeDispute = false,
    String? pickupCode,
    int? failedCodeAttempts,
    HandoverConfirmation? handover,
  }) {
    return PickupRequestModel(
      id: id ?? this.id,
      donationId: donationId ?? this.donationId,
      donorId: donorId ?? this.donorId,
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
      statusBeforeDispute: clearStatusBeforeDispute
          ? null
          : (statusBeforeDispute ?? this.statusBeforeDispute),
      pickupCode: pickupCode ?? this.pickupCode,
      failedCodeAttempts: failedCodeAttempts ?? this.failedCodeAttempts,
      handover: handover ?? this.handover,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'donationId': donationId,
      'donorId': donorId,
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
      'distributionNote': distributionNote,
      'rescheduleProposal': rescheduleProposal == null
          ? null
          : {
              'proposedTime':
                  rescheduleProposal!.proposedTime.millisecondsSinceEpoch,
              'proposedByRole': rescheduleProposal!.proposedByRole,
              'proposedById': rescheduleProposal!.proposedById,
              'proposedByName': rescheduleProposal!.proposedByName,
              'createdAt': rescheduleProposal!.createdAt.millisecondsSinceEpoch,
              'reason': rescheduleProposal!.reason,
            },
      'noShowReport': noShowReport == null
          ? null
          : {
              'reportedByRole': noShowReport!.reportedByRole,
              'reportedById': noShowReport!.reportedById,
              'reportedAt': noShowReport!.reportedAt.millisecondsSinceEpoch,
              'notes': noShowReport!.notes,
            },
      'expiredAt': expiredAt?.millisecondsSinceEpoch,
      'collectionRejectionReason': collectionRejection?.reason.name,
      'collectionRejection': collectionRejection == null
          ? null
          : {
              'reason': collectionRejection!.reason.name,
              'recordedAt':
                  collectionRejection!.recordedAt.millisecondsSinceEpoch,
              'note': collectionRejection!.note,
            },
      'remainingAfterDistribution': remainingAfterDistribution,
      'distributionException': distributionException?.name,
      'statusBeforeDispute': statusBeforeDispute?.name,
      'handoverMethod': handover?.method.name,
      'handoverAt': handover?.confirmedAt.millisecondsSinceEpoch,
      'handover': handover == null
          ? null
          : {
              'method': handover!.method.name,
              'confirmedAt': handover!.confirmedAt.millisecondsSinceEpoch,
              'confirmedById': handover!.confirmedById,
              'reason': handover!.reason,
            },
      // pickupCode and pickupInstructions are private (BR-15, FR-44):
      // they belong in a restricted document in the Firebase phase, not
      // in the public request map.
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

    DateTime? readOptionalDate(Object? value) {
      if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    Map<String, dynamic>? readMap(Object? value) =>
        value is Map ? Map<String, dynamic>.from(value) : null;

    final proposalMap = readMap(map['rescheduleProposal']);
    final noShowMap = readMap(map['noShowReport']);
    final rejectionMap = readMap(map['collectionRejection']);
    final handoverMap = readMap(map['handover']);
    final rejectionReason =
        rejectionMap?['reason'] ?? map['collectionRejectionReason'];
    final handoverMethod = handoverMap?['method'] ?? map['handoverMethod'];

    return PickupRequestModel(
      id: map['id'] as String? ?? '',
      donationId: map['donationId'] as String? ?? '',
      donorId: map['donorId'] as String? ?? map['donorUid'] as String? ?? '',
      donationName: map['donationName'] as String? ?? '',
      ngoId: map['ngoId'] as String? ?? map['ngoUid'] as String? ?? '',
      ngoName: map['ngoName'] as String? ?? '',
      ngoContact: map['ngoContact'] as String? ?? '',
      requestedQuantity: (map['requestedQuantity'] as num?)?.toDouble() ?? 0,
      unit: map['unit'] as String? ?? 'portions',
      proposedPickupTime: readDate('proposedPickupTime'),
      status: _migratedStatus(map),
      createdAt: readDate('createdAt'),
      message: map['message'] as String? ?? '',
      decisionReason: map['reason'] as String? ?? '',
      confirmedPickupTime: readOptionalDate(map['confirmedPickupTime']),
      pickupInstructions: map['pickupInstructions'] as String? ?? '',
      collectedQuantity: (map['collectedQuantity'] as num?)?.toDouble(),
      collectedAt: readOptionalDate(map['collectedAt']),
      deliveredAt: readOptionalDate(map['deliveredAt']),
      distributedQuantity: (map['distributedQuantity'] as num?)?.toDouble(),
      beneficiaryCount: (map['beneficiaryCount'] as num?)?.toInt(),
      distributionNote: map['distributionNote'] as String? ?? '',
      rescheduleProposal: proposalMap == null
          ? null
          : RescheduleProposal(
              proposedTime:
                  readOptionalDate(proposalMap['proposedTime']) ??
                  DateTime.now(),
              proposedByRole: proposalMap['proposedByRole'] as String? ?? '',
              proposedById: proposalMap['proposedById'] as String? ?? '',
              proposedByName: proposalMap['proposedByName'] as String? ?? '',
              createdAt:
                  readOptionalDate(proposalMap['createdAt']) ?? DateTime.now(),
              reason: proposalMap['reason'] as String? ?? '',
            ),
      noShowReport: noShowMap == null
          ? null
          : NoShowReport(
              reportedByRole: noShowMap['reportedByRole'] as String? ?? '',
              reportedById: noShowMap['reportedById'] as String? ?? '',
              reportedAt:
                  readOptionalDate(noShowMap['reportedAt']) ?? DateTime.now(),
              notes: noShowMap['notes'] as String? ?? '',
            ),
      expiredAt: readOptionalDate(map['expiredAt']),
      collectionRejection: rejectionReason == null
          ? null
          : CollectionRejection(
              reason: CollectionRejectionReason.values.firstWhere(
                (r) => r.name == rejectionReason,
                orElse: () =>
                    throw const FormatException('Unknown rejection reason.'),
              ),
              recordedAt:
                  readOptionalDate(rejectionMap?['recordedAt']) ??
                  readOptionalDate(map['expiredAt']) ??
                  DateTime.now(),
              note: rejectionMap?['note'] as String? ?? '',
            ),
      remainingAfterDistribution: (map['remainingAfterDistribution'] as num?)
          ?.toDouble(),
      distributionException: map['distributionException'] == null
          ? null
          : DistributionException.values.firstWhere(
              (e) => e.name == map['distributionException'],
              orElse: () => throw const FormatException(
                'Unknown distribution exception.',
              ),
            ),
      statusBeforeDispute: map['statusBeforeDispute'] == null
          ? null
          : PickupRequestStatusX.parse(map['statusBeforeDispute']),
      pickupCode: map['pickupCode'] as String? ?? '',
      failedCodeAttempts: (map['failedCodeAttempts'] as num?)?.toInt() ?? 0,
      handover: handoverMethod == null
          ? null
          : HandoverConfirmation(
              method: HandoverMethod.values.firstWhere(
                (m) => m.name == handoverMethod,
                orElse: () =>
                    throw const FormatException('Unknown handover method.'),
              ),
              confirmedAt:
                  readOptionalDate(handoverMap?['confirmedAt']) ??
                  readOptionalDate(map['handoverAt']) ??
                  DateTime.now(),
              confirmedById: handoverMap?['confirmedById'] as String? ?? '',
              reason: handoverMap?['reason'] as String? ?? '',
            ),
    );
  }

  /// DEC-12 migration of prototype records: the old enum had only
  /// pending / approved / rejected / cancelled, with progress kept in
  /// separate fields.
  static PickupRequestStatus _migratedStatus(Map<String, dynamic> map) {
    final raw = map['status'];
    if (raw == 'cancelled' && map['expiredAt'] is int) {
      return PickupRequestStatus.expired;
    }
    if (raw == 'approved') {
      if (map['deliveredAt'] is int) return PickupRequestStatus.delivered;
      if (map['collectedAt'] is int) return PickupRequestStatus.collected;
      if (map['confirmedPickupTime'] is int &&
          (map['pickupInstructions'] as String? ?? '').trim().isNotEmpty) {
        return PickupRequestStatus.scheduled;
      }
    }
    return PickupRequestStatusX.parse(raw);
  }
}

/// How a pickup handover was confirmed (SRS FR-43, FR-44, DEC-03).
enum HandoverMethod {
  /// The NGO entered the donor's one-time pickup code.
  pickupCode,

  /// The donor confirmed the handover in the app because the code could
  /// not be used; the reason is recorded.
  donorConfirmed,
}

class HandoverConfirmation {
  const HandoverConfirmation({
    required this.method,
    required this.confirmedAt,
    required this.confirmedById,
    this.reason = '',
  });

  final HandoverMethod method;
  final DateTime confirmedAt;
  final String confirmedById;
  final String reason;

  String get label => method == HandoverMethod.pickupCode
      ? 'Confirmed with pickup code'
      : 'Confirmed by the donor without code';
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
