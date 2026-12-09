/// Donation statuses from SRS §5.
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

  /// Statuses in which the donor may still edit or cancel (SRS FR-08).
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

  /// Eligible for NGO browsing (SRS FR-19): not cancelled, not
  /// reserved/unavailable, and not past its safe-use deadline.
  bool get isEligible =>
      (status == DonationStatus.available ||
          status == DonationStatus.requested) &&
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
    );
  }
}
