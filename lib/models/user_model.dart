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

/// NGO verification state (SRS FR-22): Draft, Pending Review, Verified,
/// Rejected, Suspended. Only the NGO's own submission moves it from
/// Draft/Rejected to Pending Review; every other change is an
/// administrator decision (FR-23). A new NGO starts as [notSubmitted]
/// (Draft). Donors see [publicLabel] on requests (FR-16).
enum NgoVerificationStatus {
  notSubmitted,
  pending,
  verified,
  rejected,
  suspended,
}

extension NgoVerificationStatusLabel on NgoVerificationStatus {
  /// The state name shown to the NGO itself.
  String get label {
    switch (this) {
      case NgoVerificationStatus.notSubmitted:
        return 'Draft';
      case NgoVerificationStatus.pending:
        return 'Pending review';
      case NgoVerificationStatus.verified:
        return 'Verified';
      case NgoVerificationStatus.rejected:
        return 'Rejected';
      case NgoVerificationStatus.suspended:
        return 'Suspended';
    }
  }

  /// What donors see next to the NGO's name.
  String get publicLabel {
    switch (this) {
      case NgoVerificationStatus.notSubmitted:
      case NgoVerificationStatus.rejected:
        return 'Not verified';
      case NgoVerificationStatus.pending:
        return 'Verification pending';
      case NgoVerificationStatus.verified:
        return 'Verified NGO';
      case NgoVerificationStatus.suspended:
        return 'Verification suspended';
    }
  }

  /// The NGO may (re)submit verification information.
  bool get canSubmit =>
      this == NgoVerificationStatus.notSubmitted ||
      this == NgoVerificationStatus.rejected;
}

/// Donor / user model.
///
/// Phase 1: Firebase Authentication. The Firebase UID is the stable
/// user ID ([id]); credentials live only in Firebase Auth. There is no
/// password field on this model — a password is never stored, logged,
/// or placed in [toMap]. Role, account status and verification status
/// are still client-side strings in Phase 1; server-controlled roles
/// land in Phase 4 (DEC-10).
///
/// Phase 3: [emailVerified] mirrors the Firebase Auth user's flag. It
/// is read from Firebase (via `reload()`) and never set by client code
/// — [AuthRepository.checkUpdateAllowed] refuses any change to it
/// through [AuthRepository.updateUser]. Only NGO pickup requests are
/// gated on it (see `ngoRequestBlockedReason`); it is separate from
/// NGO verification and never implies it.
class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    this.donorType = 'Household',
    this.ngoDescription = '',
    this.workingArea = '',
    this.communitiesServed = '',
    this.status = AccountStatus.active,
    this.verificationStatus = NgoVerificationStatus.notSubmitted,
    this.verificationIsDemo = false,
    this.contactPerson = '',
    this.officialEmail = '',
    this.organizationAddress = '',
    this.serviceArea = '',
    this.isSampleAccount = false,
    this.emailVerified = false,
  });

  /// The stable user ID: the Firebase UID for real accounts, the seeded
  /// sample ID (for example `donor-1`) for demo accounts.
  final String id;
  final String name;
  final String email;
  final String phone;

  /// 'Donor', 'NGO' or 'Admin'.
  final String role;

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

  /// NGO verification (meaningful for NGO accounts only).
  final NgoVerificationStatus verificationStatus;

  /// True for seeded demo organisations whose "Verified" state is sample
  /// data, not a real administrator review. Shown as "(demo)" wherever
  /// the status appears, so a demo NGO is never presented as a
  /// genuinely verified partner.
  final bool verificationIsDemo;

  /// NGO organisation profile (SRS FR-20). [workingArea] is the general
  /// area; [organizationAddress] is the office address, shown to the NGO
  /// itself and later to administrators, never on public cards.
  final String contactPerson;
  final String officialEmail;
  final String organizationAddress;
  final String serviceArea;

  /// True for the seeded sample accounts of this local prototype. They
  /// are fictional demo data (DEC-18), reached through the separate
  /// "Demo preview" entry, and are always labelled as sample data. A
  /// registered account is never a sample account, and editing cannot
  /// change this flag ([copyWith] has no parameter for it).
  final bool isSampleAccount;

  /// Whether the Firebase Auth user has verified this email address
  /// (Phase 3, FR-03). Mirrors `User.emailVerified`, refreshed with
  /// `reload()` — see [AuthRepository.refreshCurrentUser]. A new
  /// account starts unverified; sample (demo) accounts are treated as
  /// verified, since there is no real email behind them. Only NGO
  /// pickup requests are gated on this flag; it never implies NGO
  /// verification, and NGO verification never implies it.
  final bool emailVerified;

  /// [copyWith] has no `role` parameter on purpose (Phase 1 interim
  /// hardening, SRS §8.3): a role change never happens by copying a
  /// record. [AuthRepository.updateUser] additionally refuses any record
  /// whose role, email or ID differs from the stored one.
  UserModel copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? donorType,
    String? ngoDescription,
    String? workingArea,
    String? communitiesServed,
    AccountStatus? status,
    NgoVerificationStatus? verificationStatus,
    bool? verificationIsDemo,
    String? contactPerson,
    String? officialEmail,
    String? organizationAddress,
    String? serviceArea,
    bool? emailVerified,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role,
      donorType: donorType ?? this.donorType,
      ngoDescription: ngoDescription ?? this.ngoDescription,
      workingArea: workingArea ?? this.workingArea,
      communitiesServed: communitiesServed ?? this.communitiesServed,
      status: status ?? this.status,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      verificationIsDemo: verificationIsDemo ?? this.verificationIsDemo,
      contactPerson: contactPerson ?? this.contactPerson,
      officialEmail: officialEmail ?? this.officialEmail,
      organizationAddress: organizationAddress ?? this.organizationAddress,
      serviceArea: serviceArea ?? this.serviceArea,
      isSampleAccount: isSampleAccount,
      emailVerified: emailVerified ?? this.emailVerified,
    );
  }

  /// Firestore-ready map. Dates are stored as milliseconds since epoch
  /// in Phase 1; Phase 2 converts them to Firestore Timestamps.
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
      'verificationStatus': verificationStatus.name,
      'verificationIsDemo': verificationIsDemo,
      'contactPerson': contactPerson,
      'officialEmail': officialEmail,
      'organizationAddress': organizationAddress,
      'serviceArea': serviceArea,
      'isSampleAccount': isSampleAccount,
      'emailVerified': emailVerified,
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
      verificationStatus: NgoVerificationStatus.values.firstWhere(
        (s) => s.name == map['verificationStatus'],
        orElse: () => NgoVerificationStatus.notSubmitted,
      ),
      verificationIsDemo: map['verificationIsDemo'] as bool? ?? false,
      contactPerson: map['contactPerson'] as String? ?? '',
      officialEmail: map['officialEmail'] as String? ?? '',
      organizationAddress: map['organizationAddress'] as String? ?? '',
      serviceArea: map['serviceArea'] as String? ?? '',
      isSampleAccount: map['isSampleAccount'] as bool? ?? false,
      emailVerified: map['emailVerified'] as bool? ?? false,
    );
  }
}
