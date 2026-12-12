part of 'donor_state.dart';

/// Donor profile editing (SRS FR-06).
///
/// Phase 5 (DEC-18): the demo preview of seeded sample accounts is
/// removed — sample accounts exist only in test fakes / the Auth
/// emulator, never in production code paths.
extension AccountWorkflow on DonorState {
  /// Built-in donor-type defaults, offered when the Admin-managed
  /// `appConfig/donorTypes` document is absent/unreadable (Phase 3;
  /// see [DonorTypeConfig]). The live list comes from
  /// [DonorState.donorTypeConfig]; this constant is only the
  /// fallback/seed.
  static const List<String> donorTypes = DonorTypeConfig.defaultNames;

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
    // Phase 3: any bounded non-empty value is valid — a configured
    // category or the donor's own "Other" free text (stored as
    // entered, trimmed). An existing custom/inactive value is
    // preserved, never coerced back to a default.
    final type = (donorType ?? user.donorType).trim();
    final typeError = DonorTypeConfig.validateName(type, forCategory: false);
    if (typeError != null) {
      throw ArgumentError(typeError);
    }
    // One repository write for name + phone + donor type (Phase 4
    // performance): this used to be updateProfile followed by
    // updateUser when the type changed — two session emissions
    // and two profile-document writes for one save. Validation is
    // the same shared check updateProfile ran, and updateUser's
    // guard still refuses any protected-field change; the record
    // is built from the signed-in account only, so one account
    // can never edit another.
    AuthRepository.validateProfileUpdate(name: name, phone: phone);
    final updated = auth.updateUser(
      user.copyWith(name: name.trim(), phone: phone.trim(), donorType: type),
    );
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
