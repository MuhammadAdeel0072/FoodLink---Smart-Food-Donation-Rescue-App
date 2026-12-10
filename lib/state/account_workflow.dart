part of 'donor_state.dart';

/// Donor profile editing (SRS FR-06) and the separate demo preview of
/// the seeded sample accounts (DEC-18 interim, Phase C).
///
/// Phase 1 only: rules are enforced in memory. In the Firebase phase the
/// profile rules move into security rules (a user may write only their
/// own permitted fields; role, status and verification are
/// server-controlled, FR-04), and the sample accounts exist only in an
/// emulator seed, never in production.
extension AccountWorkflow on DonorState {
  /// Donor types offered at registration and on the profile.
  static const List<String> donorTypes = <String>[
    'Household',
    'Restaurant',
    'Bakery',
    'Supermarket',
  ];

  /// True while the signed-in account is one of the seeded sample
  /// accounts. The app shows a "Demo preview · sample data" banner, and
  /// the account is labelled as sample data wherever it appears.
  bool get isDemoSession => currentDonor?.isSampleAccount ?? false;

  /// Opens the demo preview for [role] ('Donor', 'NGO' or 'Admin'): ends
  /// any current session, then signs in to that role's seeded sample
  /// account. It never signs in to a registered (real) account, never
  /// changes an account record, and the sample account goes through the
  /// same role, suspension and verification checks as any other.
  Future<UserModel> startDemoPreview(String role) async {
    await auth.logout();
    final UserModel user;
    switch (role) {
      case 'Donor':
        user = auth.loginAsSampleDonor();
      case 'NGO':
        user = auth.loginAsSampleNgo();
      case 'Admin':
        user = auth.loginAsSampleAdmin();
      default:
        throw ArgumentError('Unknown role: $role');
    }
    if (!user.isSampleAccount) {
      await auth.logout();
      throw StateError('The demo preview is not available.');
    }
    if (user.status == AccountStatus.suspended) {
      await auth.logout();
      _changed();
      throw StateError(
        'This sample account is suspended, so the $role preview is not '
        'available.',
      );
    }
    _expireDue();
    _changed();
    return user;
  }

  /// Saves the signed-in donor's own profile (SRS FR-06). Only the name,
  /// phone and donor type may change; the email, role, account status
  /// and ID are protected and kept from the stored record. Every field
  /// is validated here, not only in the form. The change is recorded in
  /// history and the audit log; the phone number itself is not copied
  /// into the log (NFR-03).
  UserModel updateDonorProfile({
    required String name,
    required String phone,
    String? donorType,
  }) {
    final user = currentDonor;
    if (user == null) throw StateError('Please sign in first.');
    if (user.role != 'Donor') {
      throw StateError('Only a donor can edit a donor profile.');
    }
    final type = donorType ?? user.donorType;
    if (!donorTypes.contains(type)) {
      throw ArgumentError('Choose a donor type from the list.');
    }
    // The repository validates and saves the name and phone of the
    // signed-in account only, so one account can never edit another.
    final saved = auth.updateProfile(name: name, phone: phone);
    final updated = saved.donorType == type
        ? saved
        : auth.updateUser(saved.copyWith(donorType: type));
    final changes = <String>[
      if (user.name != updated.name) 'name "${user.name}" → "${updated.name}"',
      if (user.phone != updated.phone) 'phone number changed',
      if (user.donorType != updated.donorType)
        'donor type ${user.donorType} → ${updated.donorType}',
    ];
    if (changes.isNotEmpty) {
      _addHistory(
        donationId: '',
        donationName: updated.name,
        eventType: 'profileUpdated',
        description: 'Donor profile updated: ${changes.join('; ')}.',
        actorId: updated.id,
        accountId: updated.id,
        auditTarget: AuditTargetType.account,
      );
    }
    _changed();
    return updated;
  }
}
