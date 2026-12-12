/// Dynamic donor business types (Phase 3).
///
/// The categories offered at Donor registration and on the donor
/// profile are no longer hard-coded: an Admin manages them in the
/// single Firestore document `appConfig/donorTypes`
/// (`docs/firebase/app-config.md`):
///
/// ```json
/// {
///   "categories": [
///     {"name": "Household", "active": true, "sortOrder": 0},
///     ...
///   ],
///   "updatedAt": <server timestamp>,
///   "updatedBy": "<admin uid>"
/// }
/// ```
///
/// `users/{uid}.donorType` stays a plain string: a category name, or
/// the donor's own free text when they pick "Other" (always offered,
/// never stored as a category). Deactivating or removing a category
/// therefore never rewrites an existing account — its stored value
/// is preserved and shown as "Other" on the profile.
///
/// When the config document is absent (fresh project, before an
/// Admin seeds it) or cannot be read, [DonorTypeConfig.defaults]
/// applies so registration always works.
library;

/// One donor-type category in `appConfig/donorTypes`.
class DonorTypeCategory {
  const DonorTypeCategory({
    required this.name,
    this.active = true,
    this.sortOrder = 0,
  });

  final String name;

  /// Inactive categories are hidden at registration/profile but stay
  /// in the config (and on accounts that already carry the name).
  final bool active;

  /// Display order, ascending. The Admin manager rewrites these to
  /// `0..n-1` in list order on every save.
  final int sortOrder;

  DonorTypeCategory copyWith({String? name, bool? active, int? sortOrder}) =>
      DonorTypeCategory(
        name: name ?? this.name,
        active: active ?? this.active,
        sortOrder: sortOrder ?? this.sortOrder,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
    'name': name,
    'active': active,
    'sortOrder': sortOrder,
  };

  /// Tolerant parse of one stored category; null when malformed, so
  /// one bad entry never breaks registration for everyone.
  static DonorTypeCategory? fromMap(Object? value) {
    if (value is! Map) return null;
    final name = value['name'];
    final active = value['active'];
    final sortOrder = value['sortOrder'];
    if (name is! String || name.trim().isEmpty) return null;
    if (active is! bool) return null;
    if (sortOrder is! num) return null;
    return DonorTypeCategory(
      name: name.trim(),
      active: active,
      sortOrder: sortOrder.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DonorTypeCategory &&
      other.name == name &&
      other.active == active &&
      other.sortOrder == sortOrder;

  @override
  int get hashCode => Object.hash(name, active, sortOrder);

  @override
  String toString() =>
      'DonorTypeCategory($name, active: $active, '
      'sortOrder: $sortOrder)';
}

/// The parsed `appConfig/donorTypes` document (or the built-in
/// defaults standing in for it).
class DonorTypeConfig {
  DonorTypeConfig({
    required List<DonorTypeCategory> categories,
    required this.exists,
    this.isFallback = false,
  }) : categories = sorted(categories);

  /// Categories sorted by [DonorTypeCategory.sortOrder] (then name),
  /// de-duplicated case-insensitively by name.
  final List<DonorTypeCategory> categories;

  /// True when `appConfig/donorTypes` exists in Firestore. False
  /// means [categories] are the built-in defaults and an Admin can
  /// seed the document from the Donor types manager.
  final bool exists;

  /// True when the document could not be read and the defaults are
  /// standing in. Registration proceeds; the Admin manager must not
  /// offer to seed over a document it failed to read.
  final bool isFallback;

  /// Bounds mirrored in `firestore.rules` (`appConfig/donorTypes`)
  /// and in the `users/{uid}.donorType` string bound.
  static const int maxCategories = 12;
  static const int maxNameLength = 50;

  /// The label of the always-available free-text choice. It is a UI
  /// choice only; the donor's entered text is what gets stored.
  static const String otherLabel = 'Other';

  /// The pre-Phase-3 hard-coded list, kept as the fallback/seed.
  static const List<String> defaultNames = <String>[
    'Household',
    'Restaurant',
    'Bakery',
    'Supermarket',
  ];

  static List<DonorTypeCategory> get defaultCategories => <DonorTypeCategory>[
    for (var i = 0; i < defaultNames.length; i++)
      DonorTypeCategory(name: defaultNames[i], sortOrder: i),
  ];

  /// Built-in defaults for an absent document (seedable).
  factory DonorTypeConfig.defaults() =>
      DonorTypeConfig(categories: defaultCategories, exists: false);

  /// Built-in defaults standing in after a failed read.
  factory DonorTypeConfig.fallback() => DonorTypeConfig(
    categories: defaultCategories,
    exists: false,
    isFallback: true,
  );

  /// Parses the stored document. Returns null when the top-level
  /// shape is malformed (`categories` missing or not a list); the
  /// caller falls back to the defaults rather than offering an
  /// empty/broken list at registration. Individual malformed
  /// entries are skipped.
  static DonorTypeConfig? fromMap(Map<String, dynamic> data) {
    final raw = data['categories'];
    if (raw is! List) return null;
    final parsed = <DonorTypeCategory>[];
    final seen = <String>{};
    for (final entry in raw) {
      final category = DonorTypeCategory.fromMap(entry);
      if (category == null) continue;
      if (!seen.add(category.name.toLowerCase())) continue;
      parsed.add(category);
    }
    return DonorTypeConfig(categories: sorted(parsed), exists: true);
  }

  static List<DonorTypeCategory> sorted(List<DonorTypeCategory> input) {
    final list = List<DonorTypeCategory>.of(input);
    list.sort((a, b) {
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      return byOrder != 0
          ? byOrder
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return List<DonorTypeCategory>.unmodifiable(list);
  }

  /// Names offered as chips: active categories in display order.
  List<String> get activeNames => <String>[
    for (final category in categories)
      if (category.active) category.name,
  ];

  /// Validates a category list about to be saved (Admin manager and
  /// repository share this; rules enforce the same bounds
  /// server-side). Returns the normalised list: names trimmed,
  /// `sortOrder` rewritten to list position. Throws [ArgumentError]
  /// with a user-facing message.
  static List<DonorTypeCategory> validateForSave(
    List<DonorTypeCategory> input,
  ) {
    if (input.length > maxCategories) {
      throw ArgumentError(
        'At most $maxCategories donor types can be configured.',
      );
    }
    final seen = <String>{};
    final result = <DonorTypeCategory>[];
    for (var i = 0; i < input.length; i++) {
      final name = input[i].name.trim();
      final error = validateName(name);
      if (error != null) throw ArgumentError(error);
      if (!seen.add(name.toLowerCase())) {
        throw ArgumentError('"$name" is already in the list.');
      }
      result.add(input[i].copyWith(name: name, sortOrder: i));
    }
    return List<DonorTypeCategory>.unmodifiable(result);
  }

  /// A category name (and equally a donor's free-text "Other"
  /// value): 1..[maxNameLength] characters after trimming. Returns
  /// an error message or null. "Other" itself is refused as a
  /// category name so the chip list can never show it twice; a
  /// donor typing it as free text is harmless and allowed there.
  static String? validateName(String? value, {bool forCategory = true}) {
    final name = (value ?? '').trim();
    if (name.isEmpty) return 'Enter a donor type.';
    if (name.length > maxNameLength) {
      return 'Keep the donor type to $maxNameLength characters or fewer.';
    }
    if (forCategory && name.toLowerCase() == otherLabel.toLowerCase()) {
      return '"$otherLabel" is always offered; choose another name.';
    }
    return null;
  }
}
