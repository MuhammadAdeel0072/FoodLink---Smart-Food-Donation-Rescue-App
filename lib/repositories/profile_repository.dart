import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/user_model.dart';
import '../models/user_role.dart';

/// The client-owned registration shell for an account whose role has
/// not been written yet: the `users/{uid}` document written by an
/// earlier (pre-Spark-redesign) registration flow, which carried
/// display name, phone and donor type but no role, plus whether an
/// `ngoProfiles/{uid}` shell exists.
///
/// This is what lets a sign-in that finds no role complete the
/// account client-side with the role the user originally registered
/// for, instead of failing closed into a dead end. The requested
/// role is inferred: an NGO shell means the account registered as
/// an NGO; a non-empty donor type with no NGO shell means a Donor.
/// An empty donor type with no NGO shell is ambiguous — an
/// owner-provisioned Admin shell (DEC-06) looks exactly like that,
/// as does an NGO registration whose NGO shell write failed — so no
/// role is inferred and the account is never auto-completed for it:
/// completing it as Donor/NGO would grant the wrong role and block
/// the owner's Admin provisioning. `firestore.rules` enforces the
/// same boundary server-side: a client may create its own
/// Donor/NGO document, complete a role-less shell as Donor/NGO, and
/// never write `Admin` or change an existing role.
class ProvisioningShell {
  const ProvisioningShell({
    required this.uid,
    required this.displayName,
    required this.phone,
    required this.email,
    required this.donorType,
    required this.hasNgoProfile,
    required this.hasTrustedRole,
  });

  final String uid;
  final String displayName;
  final String phone;
  final String email;
  final String donorType;
  final bool hasNgoProfile;

  /// True when the document already carries a (possibly malformed)
  /// role value. Such an account is NOT awaiting completion:
  /// [ProfileRepository.fetchProfile] returning null for it means
  /// the document is malformed and sign-in must fail closed, never
  /// re-register over it.
  final bool hasTrustedRole;

  /// The role this account registered for, or null when the shell
  /// does not establish one (see the class doc).
  UserRole? get requestedRole {
    if (hasNgoProfile) return UserRole.ngo;
    if (donorType.isNotEmpty) return UserRole.donor;
    return null;
  }
}

/// Persistent user profiles in Cloud Firestore (Spark free-plan
/// redesign: no Cloud Functions, so the client writes its own
/// registration document and `firestore.rules` is the enforcement).
///
/// Field ownership:
///
/// * **Registration** — the client creates its own `users/{uid}`
///   with exactly `displayName`, `phone`, `email`, `donorType`,
///   `role`, `accountStatus`, `createdAt`, `updatedAt`. `role` is
///   `Donor` or `NGO` only (never `Admin` — Admin documents are
///   created by the project owner outside the app, DEC-06),
///   `accountStatus` is `active`, and an NGO's `donorType` is `''`.
///   An NGO also creates `ngoProfiles/{uid}` with its organisation
///   fields and `verificationStatus: 'notSubmitted'`.
/// * **Legacy shells** — a pre-redesign `users/{uid}` with no role
///   may be completed by its owner, adding `role` (Donor/NGO),
///   `accountStatus: 'active'` and the client fields. A document
///   that already has a role only ever receives client-field
///   updates from its owner; the role itself never changes through
///   this repository.
/// * **Admin decisions** — an active Admin (per their own document)
///   may update another account's `accountStatus` and an NGO's
///   `verificationStatus`; each decision is written in one batch
///   with an append-only `auditLogs` entry of exactly
///   `{actorUid, action, targetUid, reason, createdAt}`.
/// * **NGO submission** — the NGO owner may move its own
///   `verificationStatus` to `pending` (submit/resubmit) and
///   nothing else.
/// * **Email verification** is never stored here: it comes from the
///   Firebase Auth user only.
///
/// [fetchProfile] is the role-resolution read: it returns null when
/// the document is missing or malformed, and the caller
/// ([FirebaseAuthRepository]) fails closed on null — never a silent
/// Donor default, never a guessed role.
abstract class ProfileRepository {
  /// Reads the persisted profile for [uid] and assembles the app's
  /// [UserModel] from it.
  ///
  /// The role, account status and NGO verification status come from
  /// the documents; [emailVerified] comes from the Firebase Auth
  /// user (the parameter — the Auth user is authoritative for it).
  /// Returns null when the `users` document is missing, its role or
  /// status is unknown or malformed, or the read fails for any
  /// reason — the caller fails closed on null.
  Future<UserModel?> fetchProfile(String uid, {required bool emailVerified});

  /// Creates or completes the profile documents for [user].
  ///
  /// * No `users/{uid}` document: creates the full registration
  ///   document (see the class doc). Refuses `Admin` — a client
  ///   never creates an Admin document.
  /// * Document without a role (legacy shell): completes it with
  ///   `role` (Donor/NGO only), `accountStatus: 'active'` and the
  ///   client fields.
  /// * Document with a role: updates client fields only; role,
  ///   account status and verification are never touched here.
  ///
  /// For an NGO, `ngoProfiles/{uid}` is created with
  /// `verificationStatus: 'notSubmitted'` when absent, and its
  /// organisation fields are updated when present (verification
  /// status untouched).
  Future<void> createProfile(UserModel user);

  /// Reads the registration shell for [uid] (see [ProvisioningShell]),
  /// or null when there is no `users` document or the read fails.
  /// Used only to distinguish "registered but role not written yet"
  /// (completable) from "document malformed" (fail closed) when
  /// [fetchProfile] returns null.
  Future<ProvisioningShell?> fetchProvisioningShell(String uid);

  /// Writes [user]'s client-owned fields to the profile documents.
  /// Role, account status and verification status are not part of
  /// the write; those changes belong to [adminSetAccountStatus],
  /// [adminSetNgoVerification] and [submitNgoVerification].
  Future<void> updateClientFields(UserModel user);

  /// Admin decision: set [uid]'s `accountStatus` to [status] and
  /// append the audit entry, in one batch. [actorUid] is the
  /// signed-in admin; an admin cannot change their own status
  /// (enforced here and in rules).
  Future<void> adminSetAccountStatus(
    String uid,
    AccountStatus status, {
    required String actorUid,
    required String reason,
  });

  /// Admin decision: set NGO [uid]'s `verificationStatus` to
  /// [status] and append the audit entry, in one batch.
  Future<void> adminSetNgoVerification(
    String uid,
    NgoVerificationStatus status, {
    required String actorUid,
    required String reason,
  });

  /// The NGO owner submits (or resubmits) verification: moves its
  /// own `verificationStatus` to `pending`. Throws [StateError]
  /// when the NGO profile document does not exist yet.
  Future<void> submitNgoVerification(String uid);

  /// Every parseable profile, for the admin user directory. The
  /// rules allow an active Admin to read each `users`/`ngoProfiles`
  /// document, so the collection queries succeed for an admin
  /// session and are denied for anyone else. Role-less shells and
  /// malformed documents are skipped (they are not accounts yet).
  /// `emailVerified` is unknown for other accounts — it lives only
  /// on each account's Auth user — so listed profiles carry false;
  /// the signed-in admin's own record is overlaid by the caller.
  Future<List<UserModel>> fetchAllProfiles();
}

/// [ProfileRepository] backed by Cloud Firestore.
///
/// The [FirebaseFirestore] instance is injectable so tests can pass
/// a fake Firestore: no test touches a live project, and no test
/// needs the emulator to run. When no instance is given, the
/// default instance is resolved lazily on first use (never in the
/// constructor, so constructing the repository is safe before
/// Firebase is initialized).
class FirestoreProfileRepository implements ProfileRepository {
  FirestoreProfileRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  static const String usersCollection = 'users';
  static const String ngoProfilesCollection = 'ngoProfiles';
  static const String auditLogsCollection = 'auditLogs';

  @override
  Future<UserModel?> fetchProfile(
    String uid, {
    required bool emailVerified,
  }) async {
    try {
      final userDoc = await _firestore
          .collection(usersCollection)
          .doc(uid)
          .get();
      final userData = userDoc.data();
      if (userData == null) return null;
      Map<String, dynamic>? ngoData;
      final role = userData['role'];
      if (role == 'NGO') {
        final ngoDoc = await _firestore
            .collection(ngoProfilesCollection)
            .doc(uid)
            .get();
        ngoData = ngoDoc.data();
      }
      return UserModel.fromFirestore(
        userData,
        uid: uid,
        emailVerified: emailVerified,
        ngoDoc: ngoData,
      );
    } on FormatException {
      // Malformed fields (unknown role/status/verification):
      // unresolvable, fail closed.
      return null;
    } catch (_) {
      // Any read failure (network, permissions, missing project)
      // fails closed exactly like a missing document.
      return null;
    }
  }

  @override
  Future<ProvisioningShell?> fetchProvisioningShell(String uid) async {
    try {
      // Both documents are keyed by uid: read them concurrently
      // instead of serially (Phase 4 performance).
      final docs = await Future.wait([
        _firestore.collection(usersCollection).doc(uid).get(),
        _firestore.collection(ngoProfilesCollection).doc(uid).get(),
      ]);
      final userData = docs[0].data();
      if (userData == null) return null;
      final ngoDoc = docs[1];
      final role = userData['role'];
      return ProvisioningShell(
        uid: uid,
        displayName: userData['displayName'] as String? ?? '',
        phone: userData['phone'] as String? ?? '',
        email: userData['email'] as String? ?? '',
        donorType: userData['donorType'] as String? ?? '',
        hasNgoProfile: ngoDoc.exists,
        hasTrustedRole: role is String && role.isNotEmpty,
      );
    } catch (_) {
      // A failed shell read is "no shell": the caller keeps the
      // account provisioning-pending (no dashboard, retry offered)
      // rather than guessing.
      return null;
    }
  }

  /// The donor type stored for [user]: an NGO (and an Admin) always
  /// carries `''`; only a Donor carries a donor type.
  static String _storedDonorType(UserModel user) =>
      user.role == 'Donor' ? user.donorType : '';

  @override
  Future<void> createProfile(UserModel user) async {
    final ref = _firestore.collection(usersCollection).doc(user.id);
    final existing = await ref.get();
    final existingRole = existing.data()?['role'];
    final hasRole = existingRole is String && existingRole.isNotEmpty;
    if (!hasRole && user.role != 'Donor' && user.role != 'NGO') {
      // A client never creates or completes an Admin document
      // (DEC-06): Admin accounts are provisioned by the owner
      // outside the app. Rules deny it too; refusing here keeps a
      // doomed write (and a misleading shell) from being attempted.
      throw StateError(
        'Admin accounts are provisioned by the project owner, '
        'not created in the app.',
      );
    }
    if (!existing.exists) {
      // Full registration document: exactly the eight contract keys.
      await ref.set({
        'displayName': user.name,
        'phone': user.phone,
        'email': user.email,
        'donorType': _storedDonorType(user),
        'role': user.role,
        'accountStatus': AccountStatus.active.name,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else if (!hasRole) {
      // Legacy role-less shell: complete it. Email and createdAt
      // are create-only and already on the document, so they are
      // not part of the update.
      await ref.update({
        'displayName': user.name,
        'phone': user.phone,
        'donorType': _storedDonorType(user),
        'role': user.role,
        'accountStatus': AccountStatus.active.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      // The document already has a role: client fields only. Role,
      // account status and email are never rewritten here.
      await ref.update({
        'displayName': user.name,
        'phone': user.phone,
        'donorType': _storedDonorType(user),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    if (user.role == 'NGO') {
      // Registration/completion never overwrites an existing NGO
      // profile: a legacy shell completion carries only the shell
      // fields, and blanking the organisation profile with them
      // would destroy data the NGO already entered.
      await _writeNgoProfile(user, updateExisting: false);
    }
  }

  @override
  Future<void> updateClientFields(UserModel user) async {
    final ref = _firestore.collection(usersCollection).doc(user.id);
    final existing = await ref.get();
    if (!existing.exists) {
      // No document yet (registration write failed earlier):
      // create it properly instead of a merge-set that rules deny
      // as a malformed create. An Admin with no document is
      // refused by createProfile, as it must be.
      await createProfile(user);
      return;
    }
    await ref.update({
      'displayName': user.name,
      'phone': user.phone,
      'donorType': _storedDonorType(user),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (user.role == 'NGO') {
      await _writeNgoProfile(user, updateExisting: true);
    }
  }

  /// Creates `ngoProfiles/{uid}` with
  /// `verificationStatus: 'notSubmitted'` when absent; updates the
  /// organisation fields (never the verification status) when
  /// present.
  Future<void> _writeNgoProfile(
    UserModel user, {
    required bool updateExisting,
  }) async {
    final ngoRef = _firestore.collection(ngoProfilesCollection).doc(user.id);
    final ngoExisting = await ngoRef.get();
    if (ngoExisting.exists) {
      if (updateExisting) {
        await ngoRef.update(_ngoClientFields(user));
      }
    } else {
      await ngoRef.set({
        ..._ngoClientFields(user),
        'verificationStatus': NgoVerificationStatus.notSubmitted.name,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// The NGO organisation fields the client may write on its own
  /// profile. `verificationStatus` is deliberately absent: it is
  /// set at creation, moved to `pending` by submission, and changed
  /// by admin decision — never by a profile edit.
  Map<String, dynamic> _ngoClientFields(UserModel user) {
    return {
      'organizationName': user.name,
      'contactPerson': user.contactPerson,
      'officialEmail': user.officialEmail,
      'phone': user.phone,
      'address': user.organizationAddress,
      'serviceArea': user.serviceArea,
      'description': user.ngoDescription,
      'workingArea': user.workingArea,
      'communitiesServed': user.communitiesServed,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  @override
  Future<void> adminSetAccountStatus(
    String uid,
    AccountStatus status, {
    required String actorUid,
    required String reason,
  }) async {
    if (actorUid == uid) {
      throw StateError('An administrator cannot change their own status.');
    }
    final batch = _firestore.batch();
    batch.update(_firestore.collection(usersCollection).doc(uid), {
      'accountStatus': status.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_firestore.collection(auditLogsCollection).doc(), {
      'actorUid': actorUid,
      'action': status == AccountStatus.suspended
          ? 'accountSuspended'
          : 'accountReactivated',
      'targetUid': uid,
      'reason': reason,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  @override
  Future<void> adminSetNgoVerification(
    String uid,
    NgoVerificationStatus status, {
    required String actorUid,
    required String reason,
  }) async {
    if (actorUid == uid) {
      throw StateError('An administrator cannot review their own account.');
    }
    final batch = _firestore.batch();
    batch.update(_firestore.collection(ngoProfilesCollection).doc(uid), {
      'verificationStatus': status.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_firestore.collection(auditLogsCollection).doc(), {
      'actorUid': actorUid,
      'action': switch (status) {
        NgoVerificationStatus.verified => 'ngoVerificationApproved',
        NgoVerificationStatus.rejected => 'ngoVerificationRejected',
        NgoVerificationStatus.suspended => 'ngoVerificationSuspended',
        NgoVerificationStatus.pending => 'ngoVerificationPending',
        NgoVerificationStatus.notSubmitted => 'ngoVerificationReset',
      },
      'targetUid': uid,
      'reason': reason,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  @override
  Future<void> submitNgoVerification(String uid) async {
    final ref = _firestore.collection(ngoProfilesCollection).doc(uid);
    final existing = await ref.get();
    if (!existing.exists) {
      throw StateError(
        'Complete your organisation profile before submitting '
        'verification.',
      );
    }
    await ref.update({
      'verificationStatus': NgoVerificationStatus.pending.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<List<UserModel>> fetchAllProfiles() async {
    // Deliberately uncapped (Phase 4 review): the admin
    // directory, verification queue and dashboard counts all
    // read this as the complete account set — a limit would
    // silently drop accounts from moderation. The two
    // collection reads are independent, so they run
    // concurrently instead of serially.
    final snaps = await Future.wait([
      _firestore.collection(usersCollection).get(),
      _firestore.collection(ngoProfilesCollection).get(),
    ]);
    final usersSnap = snaps[0];
    final ngoSnap = snaps[1];
    final ngoByUid = <String, Map<String, dynamic>>{
      for (final doc in ngoSnap.docs) doc.id: doc.data(),
    };
    final profiles = <UserModel>[];
    for (final doc in usersSnap.docs) {
      try {
        profiles.add(
          UserModel.fromFirestore(
            doc.data(),
            uid: doc.id,
            // Unknown for other accounts (Auth-only); the caller
            // overlays the signed-in admin's own record.
            emailVerified: false,
            ngoDoc: ngoByUid[doc.id],
          ),
        );
      } on FormatException {
        // Role-less shell or malformed document: not an account
        // yet, so it does not appear in the admin directory.
        continue;
      }
    }
    profiles.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return profiles;
  }
}
