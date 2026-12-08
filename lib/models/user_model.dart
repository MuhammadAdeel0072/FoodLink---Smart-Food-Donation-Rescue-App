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
  });

  final String id;
  final String name;
  final String email;
  final String phone;

  /// 'Donor', 'NGO' or 'Admin'.
  final String role;

  /// Demo-only prototype password. Excluded from [toMap] on purpose.
  final String password;

  UserModel copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? role,
    String? password,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      password: password ?? this.password,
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
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    return UserModel(
      id: map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      email: map['email'] as String? ?? '',
      phone: map['phone'] as String? ?? '',
      role: map['role'] as String? ?? 'Donor',
    );
  }
}
