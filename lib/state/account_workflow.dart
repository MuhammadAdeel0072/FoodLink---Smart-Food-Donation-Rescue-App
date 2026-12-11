part of 'donor_state.dart';

/// Donor profile editing (SRS FR-06).
///
/// Phase 5 (DEC-18): the demo preview of seeded sample accounts is
/// removed — sample accounts exist only in test fakes / the Auth
/// emulator, never in production code paths.
extension AccountWorkflow on DonorState {
  /// Donor types offered at registration and on the profile.
  static const List<String> donorTypes = <String>[
    'Household',
    'Restaurant',
    'Bakery',
    'Supermarket',
  ];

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
