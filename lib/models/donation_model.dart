import 'food_info.dart';
import 'local_attachment.dart';

/// Donation statuses — SRS v2.0 §6.3, stored (decision DEC-12,
/// 2026-12-10). Kept separate from the request status (§6.2): a divisible
/// donation may have several requests in different states.
///
/// Prototype values were migrated as follows (see [DonationStatusX.parse]):
/// `requested` → [available] (pending requests hold no quantity, BR-09),
/// `delivered` → [completed], `removed` → [cancelled] with
/// [DonationModel.cancelledByAdmin], the old `underReview` flag →
/// [underReview].
enum DonationStatus {
  draft,
  available,
  partiallyReserved,
  reserved,
  partiallyCollected,
  collected,
  completed,
  expired,
  cancelled,
  underReview,
}

extension DonationStatusX on DonationStatus {
  String get label {
    switch (this) {
      case DonationStatus.draft:
        return 'Draft';
      case DonationStatus.available:
        return 'Available';
      case DonationStatus.partiallyReserved:
        return 'Partially reserved';
      case DonationStatus.reserved:
        return 'Reserved';
      case DonationStatus.partiallyCollected:
        return 'Partially collected';
      case DonationStatus.collected:
        return 'Collected';
      case DonationStatus.completed:
        return 'Completed';
      case DonationStatus.expired:
        return 'Expired';
      case DonationStatus.cancelled:
        return 'Cancelled';
      case DonationStatus.underReview:
        return 'Under review';
    }
  }

  /// Statuses in which the donor may still edit or cancel the listing
  /// (SRS FR-15). Whether an allocation exists is checked separately.
  bool get isEditable =>
      this == DonationStatus.draft || this == DonationStatus.available;

  /// Published and still able to take requests when quantity remains
  /// (SRS §6.3 Available / Partially Reserved / Partially Collected).
  bool get isOpen =>
      this == DonationStatus.available ||
      this == DonationStatus.partiallyReserved ||
      this == DonationStatus.partiallyCollected;

  /// No further change is possible (except administrator correction).
  bool get isFinal =>
      this == DonationStatus.completed ||
      this == DonationStatus.expired ||
      this == DonationStatus.cancelled;

  /// Collection has happened for part or all of the listing.
  bool get hasCollection =>
      this == DonationStatus.partiallyCollected ||
      this == DonationStatus.collected ||
      this == DonationStatus.completed;

  /// Reads a stored status, migrating prototype values (DEC-12).
  static DonationStatus parse(Object? raw) {
    switch (raw) {
      case 'requested':
        return DonationStatus.available;
      case 'delivered':
        return DonationStatus.completed;
      case 'removed':
        return DonationStatus.cancelled;
    }
    // Fail closed on unknown values (Phase 8).
    return DonationStatus.values.firstWhere(
      (s) => s.name == raw,
      orElse: () => throw FormatException('Unknown donation status: $raw'),
    );
  }
}

/// Valid donation status transitions (SRS §6.3, FR-38). Status changes
/// are made only by [DonorState]; anything not listed here is refused.
const Map<DonationStatus, Set<DonationStatus>> donationTransitions = {
  DonationStatus.draft: {DonationStatus.available, DonationStatus.cancelled},
  DonationStatus.available: {
    DonationStatus.partiallyReserved,
    DonationStatus.reserved,
    DonationStatus.expired,
    DonationStatus.cancelled,
    DonationStatus.underReview,
  },
  DonationStatus.partiallyReserved: {
    DonationStatus.available,
    DonationStatus.reserved,
    DonationStatus.partiallyCollected,
    DonationStatus.collected,
    DonationStatus.completed,
    DonationStatus.expired,
    DonationStatus.cancelled,
    DonationStatus.underReview,
  },
  DonationStatus.reserved: {
    DonationStatus.available,
    DonationStatus.partiallyReserved,
    DonationStatus.partiallyCollected,
    DonationStatus.collected,
    DonationStatus.completed,
    DonationStatus.expired,
    DonationStatus.cancelled,
  },
  DonationStatus.partiallyCollected: {
    DonationStatus.partiallyReserved,
    DonationStatus.reserved,
    DonationStatus.collected,
    DonationStatus.completed,
    DonationStatus.cancelled,
    DonationStatus.underReview,
  },
  DonationStatus.collected: {
    DonationStatus.partiallyCollected,
    DonationStatus.completed,
  },
  DonationStatus.completed: {},
  DonationStatus.expired: {},
  DonationStatus.cancelled: {},
  DonationStatus.underReview: {
    DonationStatus.available,
    DonationStatus.partiallyReserved,
    DonationStatus.partiallyCollected,
    DonationStatus.expired,
    DonationStatus.cancelled,
  },
};

const List<String> foodCategories = <String>[
  'Cooked Food',
  'Bakery',
  'Fruits',
  'Vegetables',
  'Dairy',
  'Beverages',
  'Packaged Food',
  'Other',
];

const List<String> quantityUnits = <String>[
  'portions',
  'pieces',
  'kg',
  'litres',
  'boxes',
  'packets',
];

class DonationModel {
  const DonationModel({
    required this.id,
    required this.donorId,
    required this.donorName,
    required this.foodName,
    required this.category,
    required this.quantity,
    required this.unit,
    required this.safeUseDeadline,
    required this.pickupStart,
    required this.pickupEnd,
    required this.pickupArea,
    this.notes = '',
    this.status = DonationStatus.available,
    required this.createdAt,
    required this.updatedAt,
    this.divisible = false,
    this.foodInfo,
    this.declarationAccepted = false,
    this.cancellationReason = '',
    this.photos = const <LocalAttachment>[],
    this.imageRefs = const <String>[],
    this.expiredAt,
    this.moderationReason = '',
    this.statusBeforeReview,
    this.cancelledByAdmin = false,
    this.allocatedQuantity = 0,
    this.reservedQuantity = 0,
    this.collectedQuantity = 0,
    this.remainingQuantity,
  });

  final String id;
  final String donorId;
  final String donorName;
  final String foodName;
  final String category;
  final double quantity;
  final String unit;
  final DateTime safeUseDeadline;
  final DateTime pickupStart;
  final DateTime pickupEnd;
  final String pickupArea;
  final String notes;
  final DonationStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// SRS FR-11: true when the donor allows the quantity to be split
  /// across several allocations; false when it must be collected as one
  /// lot. Defaults to false so existing records keep one-lot behaviour.
  final bool divisible;

  /// SRS FR-12 food information; null only for records created before
  /// FR-12 was implemented.
  final FoodInfo? foodInfo;

  /// SRS FR-12 safety declaration accepted by the donor.
  final bool declarationAccepted;

  /// SRS BR-13: reason recorded when the donor cancels the listing.
  final String cancellationReason;

  /// Donation photographs (SRS FR-13). Each was validated when attached:
  /// JPEG or PNG content, at most 180 KB after compression, at most 5 per donation (decision
  /// DEC-19). Prototype: the files stay on the device; Firebase Storage
  /// replaces this later. Seeded listings have none.
  final List<LocalAttachment> photos;

  /// Device paths of [photos].
  List<String> get photoRefs => [for (final p in photos) p.path];

  /// Persisted image references (Phase 5 field; upload is Phase 7).
  /// Storage paths / download references only — never image binaries
  /// and never device paths.
  final List<String> imageRefs;

  /// When the expiry check closed this listing's pending requests
  /// (SRS FR-48, BR-14). Null while the listing has not been processed.
  final DateTime? expiredAt;

  /// SRS FR-62 / §6.3 "Under Review": an administrator has temporarily
  /// hidden the listing. Hidden listings are not eligible for NGOs.
  bool get underReview => status == DonationStatus.underReview;

  /// The status the listing returns to when an administrator restores it
  /// from [DonationStatus.underReview].
  final DonationStatus? statusBeforeReview;

  /// Cancelled by an administrator (removal, FR-62) rather than by the
  /// donor. Migrated from the prototype `removed` status (DEC-12).
  final bool cancelledByAdmin;

  /// Reason recorded by the administrator for the latest moderation
  /// action (hide or remove).
  final String moderationReason;

  /// Phase 6 workflow counters persisted on the donation document.
  /// [allocatedQuantity] is quantity committed to active allocations
  /// plus allocations refused at collection (the full lot for a
  /// non-divisible donation once allocated); [reservedQuantity] is
  /// quantity in uncollected active allocations; [collectedQuantity]
  /// is the recorded collected sum. [remainingQuantity] is
  /// `quantity - allocatedQuantity`; it is nullable so records that
  /// predate the counters can be told apart from a genuine zero.
  final double allocatedQuantity;
  final double reservedQuantity;
  final double collectedQuantity;
  final double? remainingQuantity;

  /// Expired (SRS §6.3), or past the safe-use deadline while still open
  /// and waiting for the expiry check (FR-48, BR-14).
  bool get isExpired {
    if (status == DonationStatus.expired) return true;
    if (status.isFinal || status.hasCollection) return false;
    if (status == DonationStatus.draft) return false;
    return safeUseDeadline.isBefore(DateTime.now());
  }

  /// Eligible for NGO browsing (SRS BR-02): published, open for requests,
  /// not under review and not past its safe-use deadline. Remaining
  /// quantity is checked by the state.
  bool get isEligible => status.isOpen && !isExpired;

  DonationModel copyWith({
    String? id,
    String? donorId,
    String? donorName,
    String? foodName,
    String? category,
    double? quantity,
    String? unit,
    DateTime? safeUseDeadline,
    DateTime? pickupStart,
    DateTime? pickupEnd,
    String? pickupArea,
    String? notes,
    DonationStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? divisible,
    FoodInfo? foodInfo,
    bool? declarationAccepted,
    String? cancellationReason,
    List<LocalAttachment>? photos,
    List<String>? imageRefs,
    DateTime? expiredAt,
    bool clearExpiredAt = false,
    String? moderationReason,
    DonationStatus? statusBeforeReview,
    bool clearStatusBeforeReview = false,
    bool? cancelledByAdmin,
    double? allocatedQuantity,
    double? reservedQuantity,
    double? collectedQuantity,
    double? remainingQuantity,
    bool clearRemainingQuantity = false,
  }) {
    return DonationModel(
      id: id ?? this.id,
      donorId: donorId ?? this.donorId,
      donorName: donorName ?? this.donorName,
      foodName: foodName ?? this.foodName,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      safeUseDeadline: safeUseDeadline ?? this.safeUseDeadline,
      pickupStart: pickupStart ?? this.pickupStart,
      pickupEnd: pickupEnd ?? this.pickupEnd,
      pickupArea: pickupArea ?? this.pickupArea,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      divisible: divisible ?? this.divisible,
      foodInfo: foodInfo ?? this.foodInfo,
      declarationAccepted: declarationAccepted ?? this.declarationAccepted,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      photos: photos ?? this.photos,
      imageRefs: imageRefs ?? this.imageRefs,
      expiredAt: clearExpiredAt ? null : (expiredAt ?? this.expiredAt),
      moderationReason: moderationReason ?? this.moderationReason,
      statusBeforeReview: clearStatusBeforeReview
          ? null
          : (statusBeforeReview ?? this.statusBeforeReview),
      cancelledByAdmin: cancelledByAdmin ?? this.cancelledByAdmin,
      allocatedQuantity: allocatedQuantity ?? this.allocatedQuantity,
      reservedQuantity: reservedQuantity ?? this.reservedQuantity,
      collectedQuantity: collectedQuantity ?? this.collectedQuantity,
      remainingQuantity: clearRemainingQuantity
          ? null
          : (remainingQuantity ?? this.remainingQuantity),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'donorId': donorId,
      'donorName': donorName,
      'foodName': foodName,
      'category': category,
      'quantity': quantity,
      'unit': unit,
      'safeUseDeadline': safeUseDeadline.millisecondsSinceEpoch,
      'pickupStart': pickupStart.millisecondsSinceEpoch,
      'pickupEnd': pickupEnd.millisecondsSinceEpoch,
      'pickupArea': pickupArea,
      'notes': notes,
      'status': status.name,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt.millisecondsSinceEpoch,
      'divisible': divisible,
      ...?foodInfo?.toMap(),
      'declarationAccepted': declarationAccepted,
      'cancellationReason': cancellationReason,
      // Metadata only; device paths are not part of the record.
      'photos': [for (final p in photos) p.toMap()],
      'imageRefs': imageRefs,
      'expiredAt': expiredAt?.millisecondsSinceEpoch,
      'moderationReason': moderationReason,
      'statusBeforeReview': statusBeforeReview?.name,
      'cancelledByAdmin': cancelledByAdmin,
      'allocatedQuantity': allocatedQuantity,
      'reservedQuantity': reservedQuantity,
      'collectedQuantity': collectedQuantity,
      'remainingQuantity': remainingQuantity,
    };
  }

  factory DonationModel.fromMap(Map<String, dynamic> map) {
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

    return DonationModel(
      id: map['id'] as String? ?? '',
      donorId: map['donorId'] as String? ?? '',
      donorName: map['donorName'] as String? ?? '',
      foodName: map['foodName'] as String? ?? '',
      category: map['category'] as String? ?? 'Other',
      quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
      unit: map['unit'] as String? ?? 'portions',
      safeUseDeadline: readDate('safeUseDeadline'),
      pickupStart: readDate('pickupStart'),
      pickupEnd: readDate('pickupEnd'),
      pickupArea: map['pickupArea'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
      // DEC-12 migration: old prototype values map onto §6.3; the old
      // underReview flag becomes the Under Review status.
      status: map['underReview'] == true
          ? DonationStatus.underReview
          : DonationStatusX.parse(map['status']),
      createdAt: readDate('createdAt'),
      updatedAt: readDate('updatedAt'),
      divisible: map['divisible'] as bool? ?? false,
      foodInfo: FoodInfo.fromMap(map),
      declarationAccepted: map['declarationAccepted'] as bool? ?? false,
      cancellationReason: map['cancellationReason'] as String? ?? '',
      // Device files cannot be restored from a map; a server record
      // would hold Storage references instead (DEC-19).
      photos: const <LocalAttachment>[],
      imageRefs: [
        for (final r in (map['imageRefs'] as List? ?? const [])) '$r',
      ],
      expiredAt: map['expiredAt'] is int
          ? DateTime.fromMillisecondsSinceEpoch(map['expiredAt'] as int)
          : null,
      moderationReason: map['moderationReason'] as String? ?? '',
      statusBeforeReview: map['statusBeforeReview'] == null
          ? (map['underReview'] == true
                ? DonationStatusX.parse(map['status'])
                : null)
          : DonationStatusX.parse(map['statusBeforeReview']),
      cancelledByAdmin:
          map['cancelledByAdmin'] as bool? ?? map['status'] == 'removed',
      allocatedQuantity: (map['allocatedQuantity'] as num?)?.toDouble() ?? 0,
      reservedQuantity: (map['reservedQuantity'] as num?)?.toDouble() ?? 0,
      collectedQuantity: (map['collectedQuantity'] as num?)?.toDouble() ?? 0,
      remainingQuantity: (map['remainingQuantity'] as num?)?.toDouble(),
    );
  }
}
