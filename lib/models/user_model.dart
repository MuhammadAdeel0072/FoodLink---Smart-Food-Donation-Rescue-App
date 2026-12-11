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
///
/// Phase 4: the persisted profile lives in Firestore
/// (`users/{uid}` + `ngoProfiles/{uid}`, see [ProfileRepository]).
/// [fromFirestore] is the strict parser for those documents: the
/// trusted fields (role, account status, NGO verification status)
/// must be known values or parsing throws — an unknown role is never
/// silently defaulted to Donor. [toMap]/[fromMap] are the separate
/// local map format (used by tests and the in-memory fake); [toMap]
/// is NOT a Firestore write map — it contains trusted fields, and
/// only [ProfileRepository]'s explicit field maps may be written to
/// Firestore from the client.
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
    this.provisioningPending = false,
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

  /// True only for test-fixture sample accounts (DEC-18, Phase 5:
  /// they exist only in test fakes / the Auth emulator). A
  /// registered account is never a sample account, and editing
  /// cannot change this flag ([copyWith] has no parameter for it).
  final bool isSampleAccount;

  /// Whether the Firebase Auth user has verified this email address
  /// (Phase 3, FR-03). Mirrors `User.emailVerified`, refreshed with
  /// `reload()` — see [AuthRepository.refreshCurrentUser]. A new
  /// account starts unverified; sample (demo) accounts are treated as
  /// verified, since there is no real email behind them. Only NGO
  /// pickup requests are gated on this flag; it never implies NGO
  /// verification, and NGO verification never implies it.
  final bool emailVerified;

  /// True only for a just-registered Firebase account whose trusted
  /// role has not been provisioned yet (Phase 8). The requested
  /// role is carried for display, but the auth gate shows a
  /// pending-provisioning state instead of a dashboard and the
  /// security rules deny privileged writes until trusted logic
  /// writes `users/{uid}.role` + `accountStatus`.
  final bool provisioningPending;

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
    bool? provisioningPending,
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
      provisioningPending: provisioningPending ?? this.provisioningPending,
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
      'provisioningPending': provisioningPending,
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    // Fail closed (Phase 8): an unknown/missing role, status or
    // verification state is never defaulted to Donor/active.
    final role = map['role'];
    if (role is! String ||
        (role != 'Donor' && role != 'NGO' && role != 'Admin')) {
      throw const FormatException('Unknown or missing role.');
    }
    return UserModel(
      id: map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      email: map['email'] as String? ?? '',
      phone: map['phone'] as String? ?? '',
      role: role,
      donorType: map['donorType'] as String? ?? 'Household',
      ngoDescription: map['ngoDescription'] as String? ?? '',
      workingArea: map['workingArea'] as String? ?? '',
      communitiesServed: map['communitiesServed'] as String? ?? '',
      status: switch (map['status']) {
        'active' => AccountStatus.active,
        'suspended' => AccountStatus.suspended,
        _ => throw const FormatException('Unknown account status.'),
      },
      verificationStatus: switch (map['verificationStatus']) {
        'notSubmitted' => NgoVerificationStatus.notSubmitted,
        'pending' => NgoVerificationStatus.pending,
        'verified' => NgoVerificationStatus.verified,
        'rejected' => NgoVerificationStatus.rejected,
        'suspended' => NgoVerificationStatus.suspended,
        _ => throw const FormatException('Unknown verification status.'),
      },
      verificationIsDemo: map['verificationIsDemo'] as bool? ?? false,
      contactPerson: map['contactPerson'] as String? ?? '',
      officialEmail: map['officialEmail'] as String? ?? '',
      organizationAddress: map['organizationAddress'] as String? ?? '',
      serviceArea: map['serviceArea'] as String? ?? '',
      isSampleAccount: map['isSampleAccount'] as bool? ?? false,
      emailVerified: map['emailVerified'] as bool? ?? false,
      provisioningPending: map['provisioningPending'] as bool? ?? false,
    );
  }

  /// Strict parser for the Firestore profile documents (Phase 4,
  /// DEC-10): `userDoc` is the `users/{uid}` document, `ngoDoc` the
  /// `ngoProfiles/{uid}` document when one exists.
  ///
  /// Trusted fields are validated, never defaulted: [role] must be
  /// exactly `Donor`, `NGO` or `Admin`; `accountStatus` exactly
  /// `active` or `suspended`; an NGO's `verificationStatus` (when
  /// present) one of the five known states. Anything else — a
  /// missing, mistyped or unknown value — throws [FormatException],
  /// and the caller ([ProfileRepository]) turns that into "no
  /// resolvable profile", so the sign-in fails closed instead of
  /// routing an account with an unknown role to a dashboard.
  ///
  /// Client-owned fields are lenient (absent means empty / the
  /// default): only the trusted fields decide whether the document
  /// is usable. [emailVerified] is NOT read from the document — the
  /// Firebase Auth user is authoritative for it (Phase 3), so the
  /// caller passes it in. Demo flags are always false for a
  /// Firestore-backed account: sample accounts never live in
  /// Firestore (DEC-18).
  factory UserModel.fromFirestore(
    Map<String, dynamic> userDoc, {
    required String uid,
    required bool emailVerified,
    Map<String, dynamic>? ngoDoc,
  }) {
    final role = userDoc['role'];
    if (role is! String ||
        (role != 'Donor' && role != 'NGO' && role != 'Admin')) {
      throw FormatException('Unknown or missing role in users/$uid document.');
    }
    final status = switch (userDoc['accountStatus']) {
      'active' => AccountStatus.active,
      'suspended' => AccountStatus.suspended,
      _ => throw FormatException(
        'Unknown accountStatus in users/$uid document.',
      ),
    };
    var verificationStatus = NgoVerificationStatus.notSubmitted;
    var ngoDescription = '';
    var workingArea = '';
    var communitiesServed = '';
    var contactPerson = '';
    var officialEmail = '';
    var organizationAddress = '';
    var serviceArea = '';
    if (role == 'NGO' && ngoDoc != null) {
      final verificationRaw = ngoDoc['verificationStatus'];
      if (verificationRaw != null) {
        verificationStatus = switch (verificationRaw) {
          'notSubmitted' => NgoVerificationStatus.notSubmitted,
          'pending' => NgoVerificationStatus.pending,
          'verified' => NgoVerificationStatus.verified,
          'rejected' => NgoVerificationStatus.rejected,
          'suspended' => NgoVerificationStatus.suspended,
          _ => throw FormatException(
            'Unknown verificationStatus in ngoProfiles/$uid document.',
          ),
        };
      }
      ngoDescription = ngoDoc['description'] as String? ?? '';
      workingArea = ngoDoc['workingArea'] as String? ?? '';
      communitiesServed = ngoDoc['communitiesServed'] as String? ?? '';
      contactPerson = ngoDoc['contactPerson'] as String? ?? '';
      officialEmail = ngoDoc['officialEmail'] as String? ?? '';
      organizationAddress = ngoDoc['address'] as String? ?? '';
      serviceArea = ngoDoc['serviceArea'] as String? ?? '';
    }
    return UserModel(
      id: uid,
      name: userDoc['displayName'] as String? ?? '',
      email: userDoc['email'] as String? ?? '',
      phone: userDoc['phone'] as String? ?? '',
      role: role,
      donorType: userDoc['donorType'] as String? ?? 'Household',
      ngoDescription: ngoDescription,
      workingArea: workingArea,
      communitiesServed: communitiesServed,
      status: status,
      verificationStatus: verificationStatus,
      verificationIsDemo: false,
      contactPerson: contactPerson,
      officialEmail: officialEmail,
      organizationAddress: organizationAddress,
      serviceArea: serviceArea,
      isSampleAccount: false,
      emailVerified: emailVerified,
    );
  }
}
