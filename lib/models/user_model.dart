/// Account status for admin moderation (suspension / activation).
enum AccountStatus { active, suspended }

extension AccountStatusLabel on AccountStatus {
  String get label {
    switch (this) {
      case AccountStatus.active:
        return 'Active';
      case AccountStatus.suspended:
        return 'Suspended';
    }
  }
}

/// Donor / user model.
///
/// Phase 1: local prototype only. The password is stored in plain text
/// in memory for the demo account only — NEVER do this in production.
/// Phase 2 will replace this with Firebase Authentication, and the
/// password field must NOT be written to Firestore (see [toMap]).
class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    this.password = '',
    this.donorType = 'Household',
    this.ngoDescription = '',
    this.workingArea = '',
    this.communitiesServed = '',
    this.status = AccountStatus.active,
  });

  final String id;
  final String name;
  final String email;
  final String phone;

  /// 'Donor', 'NGO' or 'Admin'.
  final String role;

  /// Demo-only prototype password. Excluded from [toMap] on purpose.
  final String password;

  /// Donor type from registration ('Household', 'Restaurant',
  /// 'Bakery', 'Supermarket'). Defaults to 'Household'.
  final String donorType;

  /// NGO profile fields (empty for Donor / Admin accounts). Ported
  /// from the original NGO profile so NGO screens can read and edit
  /// them on the shared user record instead of a second model.
  final String ngoDescription;
  final String workingArea;
  final String communitiesServed;

  /// Admin moderation status. Defaults to active.
  final AccountStatus status;

  UserModel copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? role,
    String? password,
    String? donorType,
    String? ngoDescription,
    String? workingArea,
    String? communitiesServed,
    AccountStatus? status,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      password: password ?? this.password,
      donorType: donorType ?? this.donorType,
      ngoDescription: ngoDescription ?? this.ngoDescription,
      workingArea: workingArea ?? this.workingArea,
      communitiesServed: communitiesServed ?? this.communitiesServed,
      status: status ?? this.status,
    );
  }

  /// Firestore-ready map. Dates are stored as milliseconds since epoch
  /// in Phase 1; Phase 2 converts them to Firestore Timestamps.
  /// The password is deliberately never included.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'phone': phone,
      'role': role,
      'donorType': donorType,
      'ngoDescription': ngoDescription,
      'workingArea': workingArea,
      'communitiesServed': communitiesServed,
      'status': status.name,
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    return UserModel(
      id: map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      email: map['email'] as String? ?? '',
      phone: map['phone'] as String? ?? '',
      role: map['role'] as String? ?? 'Donor',
      donorType: map['donorType'] as String? ?? 'Household',
      ngoDescription: map['ngoDescription'] as String? ?? '',
      workingArea: map['workingArea'] as String? ?? '',
      communitiesServed: map['communitiesServed'] as String? ?? '',
      status: AccountStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => AccountStatus.active,
      ),
    );
  }
}
