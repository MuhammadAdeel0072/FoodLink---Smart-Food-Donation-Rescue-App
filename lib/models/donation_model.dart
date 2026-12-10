import 'food_info.dart';

/// Donation statuses (SRS §6.3; migration to the full v2.0 list is
/// pending decision DEC-12).
///
/// Donation status and pickup-request status are kept separate, as the
/// SRS requires. [requested] is the UI/storage state used when at least
/// one pending request exists and no request has been approved yet.
enum DonationStatus {
  available,
  requested,
  reserved,
  collected,
  delivered,
  cancelled,
  removed,
}

extension DonationStatusLabel on DonationStatus {
  String get label {
    switch (this) {
      case DonationStatus.available:
        return 'Available';
      case DonationStatus.requested:
        return 'Requested';
      case DonationStatus.reserved:
        return 'Reserved';
      case DonationStatus.collected:
        return 'Collected';
      case DonationStatus.delivered:
        return 'Delivered';
      case DonationStatus.cancelled:
        return 'Cancelled';
      case DonationStatus.removed:
        return 'Removed';
    }
  }

  /// Statuses in which the donor may still edit or cancel (SRS FR-15).
  bool get isEditable =>
      this == DonationStatus.available || this == DonationStatus.requested;
}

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
    this.photoRefs = const <String>[],
    this.expiredAt,
    this.underReview = false,
    this.moderationReason = '',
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

  /// Local references to donation photos (SRS FR-13). Empty until photo
  /// capture is enabled (allowed types, sizes and count: decision DEC-19).
  final List<String> photoRefs;

  /// When the expiry check closed this listing's pending requests
  /// (SRS FR-48, BR-14). Null while the listing has not been processed.
  final DateTime? expiredAt;

  /// SRS FR-62 / §6.3 "Under Review": an administrator has temporarily
  /// hidden the listing. Stored as a flag next to [status] (interim while
  /// DEC-12 is pending) so the listing returns to its real state when
  /// the hold is lifted. Hidden listings are not eligible for NGOs.
  final bool underReview;

  /// Reason recorded by the administrator for the latest moderation
  /// action (hide or remove).
  final String moderationReason;

  /// True when the safe-use deadline has passed and the donation has
  /// not already been collected / delivered / cancelled.
  bool get isExpired {
    if (status == DonationStatus.collected ||
        status == DonationStatus.delivered ||
        status == DonationStatus.cancelled ||
        status == DonationStatus.removed) {
      return false;
    }
    return safeUseDeadline.isBefore(DateTime.now());
  }

  /// Eligible for NGO browsing (SRS BR-02): not cancelled, not
  /// reserved/unavailable, and not past its safe-use deadline.
  bool get isEligible =>
      (status == DonationStatus.available ||
          status == DonationStatus.requested) &&
      !underReview &&
      !isExpired;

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
    List<String>? photoRefs,
    DateTime? expiredAt,
    bool? underReview,
    String? moderationReason,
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
      photoRefs: photoRefs ?? this.photoRefs,
      expiredAt: expiredAt ?? this.expiredAt,
      underReview: underReview ?? this.underReview,
      moderationReason: moderationReason ?? this.moderationReason,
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
      'photoRefs': photoRefs,
      'expiredAt': expiredAt?.millisecondsSinceEpoch,
      'underReview': underReview,
      'moderationReason': moderationReason,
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
      status: DonationStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => DonationStatus.available,
      ),
      createdAt: readDate('createdAt'),
      updatedAt: readDate('updatedAt'),
      divisible: map['divisible'] as bool? ?? false,
      foodInfo: FoodInfo.fromMap(map),
      declarationAccepted: map['declarationAccepted'] as bool? ?? false,
      cancellationReason: map['cancellationReason'] as String? ?? '',
      photoRefs:
          (map['photoRefs'] as List?)?.whereType<String>().toList() ??
          const <String>[],
      expiredAt: map['expiredAt'] is int
          ? DateTime.fromMillisecondsSinceEpoch(map['expiredAt'] as int)
          : null,
      underReview: map['underReview'] as bool? ?? false,
      moderationReason: map['moderationReason'] as String? ?? '',
    );
  }
}
