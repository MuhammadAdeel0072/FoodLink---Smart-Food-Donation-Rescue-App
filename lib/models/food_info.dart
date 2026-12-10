/// Food information a donor provides for a listing (SRS FR-12, §9).
///
/// FR-12 requires food type/state, storage method, packaging condition
/// and a safety declaration for every listing; preparation/packaging time
/// is "where applicable" and ingredients/allergens are "where known", so
/// those are optional. The declaration is stored on [DonationModel]
/// (`declarationAccepted`), matching the SRS §9 field list.
///
/// Values are free text: the category-specific fields and any fixed
/// option lists depend on decision DEC-02 (still pending).
class FoodInfo {
  const FoodInfo({
    required this.foodTypeState,
    required this.storageMethod,
    required this.packagingCondition,
    this.preparedOrPackedAt,
    this.ingredients = '',
    this.allergens = '',
  });

  /// e.g. "Cooked, still warm", "Raw vegetables", "Sealed packets".
  final String foodTypeState;

  /// e.g. "Refrigerated", "Room temperature, shaded".
  final String storageMethod;

  /// e.g. "Sealed containers", "Original packaging, unopened".
  final String packagingCondition;

  /// Preparation or packaging time, where applicable.
  final DateTime? preparedOrPackedAt;

  /// Ingredients, where known.
  final String ingredients;

  /// Allergens, where known.
  final String allergens;

  static const int maxTextLength = 200;

  /// Returns a user-readable problem, or null when the info is valid.
  /// [now] is injectable for tests.
  String? validate({DateTime? now}) {
    if (foodTypeState.trim().isEmpty) {
      return 'Please describe the food type and state.';
    }
    if (storageMethod.trim().isEmpty) {
      return 'Please describe how the food is stored.';
    }
    if (packagingCondition.trim().isEmpty) {
      return 'Please describe the packaging condition.';
    }
    for (final value in [
      foodTypeState,
      storageMethod,
      packagingCondition,
      ingredients,
      allergens,
    ]) {
      if (value.trim().length > maxTextLength) {
        return 'Food details must be $maxTextLength characters or fewer.';
      }
    }
    final prepared = preparedOrPackedAt;
    if (prepared != null &&
        prepared.isAfter(
          (now ?? DateTime.now()).add(const Duration(minutes: 5)),
        )) {
      return 'Preparation or packaging time cannot be in the future.';
    }
    return null;
  }

  FoodInfo trimmed() => FoodInfo(
    foodTypeState: foodTypeState.trim(),
    storageMethod: storageMethod.trim(),
    packagingCondition: packagingCondition.trim(),
    preparedOrPackedAt: preparedOrPackedAt,
    ingredients: ingredients.trim(),
    allergens: allergens.trim(),
  );

  /// Flattened with the SRS §9 field names.
  Map<String, dynamic> toMap() => {
    'foodType': foodTypeState,
    'storageMethod': storageMethod,
    'packagingCondition': packagingCondition,
    'preparedOrPackedAt': preparedOrPackedAt?.millisecondsSinceEpoch,
    'ingredients': ingredients,
    'allergens': allergens,
  };

  /// Returns null when the map has no food information (older records).
  static FoodInfo? fromMap(Map<String, dynamic> map) {
    final type = map['foodType'] as String? ?? '';
    final storage = map['storageMethod'] as String? ?? '';
    final packaging = map['packagingCondition'] as String? ?? '';
    if (type.isEmpty && storage.isEmpty && packaging.isEmpty) return null;
    final prepared = map['preparedOrPackedAt'];
    return FoodInfo(
      foodTypeState: type,
      storageMethod: storage,
      packagingCondition: packaging,
      preparedOrPackedAt: prepared is int
          ? DateTime.fromMillisecondsSinceEpoch(prepared)
          : null,
      ingredients: map['ingredients'] as String? ?? '',
      allergens: map['allergens'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FoodInfo &&
      other.foodTypeState == foodTypeState &&
      other.storageMethod == storageMethod &&
      other.packagingCondition == packagingCondition &&
      other.preparedOrPackedAt == preparedOrPackedAt &&
      other.ingredients == ingredients &&
      other.allergens == allergens;

  @override
  int get hashCode => Object.hash(
    foodTypeState,
    storageMethod,
    packagingCondition,
    preparedOrPackedAt,
    ingredients,
    allergens,
  );
}
