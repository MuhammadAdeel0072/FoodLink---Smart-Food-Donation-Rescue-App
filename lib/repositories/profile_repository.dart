import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/user_model.dart';
import '../models/user_role.dart';

/// The client-owned registration shell for an account whose trusted
/// role has not been provisioned yet: the `users/{uid}` document the
/// client wrote at registration (display name, phone, donor type)
/// plus whether an `ngoProfiles/{uid}` shell exists.
///
/// This is what lets a sign-in that finds no trusted role stay in
/// the provisioning-pending state and retry the
/// `completeRegistration` callable with the role the user originally
/// registered for, instead of failing closed into a dead end. The
/// requested role is inferred, never trusted: an NGO shell means
/// the account registered as an NGO; a non-empty donor type with
/// no NGO shell means a Donor. An empty donor type with no NGO
/// shell is ambiguous — an owner-provisioned Admin shell
/// (`addUser`, DEC-06) looks exactly like that, as does an NGO
/// registration whose NGO shell write failed — so no role is
/// inferred and provisioning is never auto-retried for it: asking
/// trusted logic for Donor/NGO would provision the wrong role and
/// block the owner's Admin provisioning with `already-exists`.
/// The inference only chooses what to *ask* trusted logic for —
/// the Function re-validates and is the only writer of the actual
/// role, and no dashboard or privileged read is granted on the
/// strength of a shell.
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
  /// role value. Such an account is NOT awaiting provisioning:
  /// [ProfileRepository.fetchProfile] returning null for it means
  /// the trusted document is malformed and sign-in must fail
  /// closed, never retry registration over it.
  final bool hasTrustedRole;

  /// The role this account registered for, or null when the shell
  /// does not establish one (see the class doc).
  UserRole? get requestedRole {
    if (hasNgoProfile) return UserRole.ngo;
    if (donorType.isNotEmpty) return UserRole.donor;
    return null;
  }
}

/// Persistent user profiles in Cloud Firestore (Phase 4, DEC-10).
///
/// The repository is the only client code that talks to the profile
/// documents. It enforces the field ownership the SRS and the
/// decision register require (implementation plan §3; `firestore.rules`
/// enforces the same boundary server-side):
///
/// * **Client-owned fields** — written by this repository:
///   `users/{uid}`: `displayName`, `phone`, `email` (create only),
///   `donorType`; `ngoProfiles/{uid}`: `organizationName`,
///   `contactPerson`, `officialEmail`, `phone`, `address`,
///   `serviceArea`, `description`, `workingArea`,
///   `communitiesServed`. Plus `createdAt`/`updatedAt` timestamps.
/// * **Trusted fields** — never written by this repository, never
///   present in any client write map: `users/{uid}.role`,
///   `accountStatus`, `emailVerified` and
///   `ngoProfiles/{uid}.verificationStatus`. Only trusted logic (the
///   Cloud Functions in `functions/`, or an owner-run Admin SDK
///   script) writes them. A client that tried would be refused twice:
///   there is no API here to do it, and `firestore.rules` denies it.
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
  /// the trusted documents; [emailVerified] comes from the Firebase
  /// Auth user (the parameter — the Auth user is authoritative for
  /// it, Phase 3, not the document). Returns null when the `users`
  /// document is missing, its role or status is unknown or
  /// malformed, or the read fails for any reason — the caller fails
  /// closed on null.
  Future<UserModel?> fetchProfile(String uid, {required bool emailVerified});

  /// Creates the profile documents for a newly registered [user]
  /// with client-owned fields only (see the class doc). The documents
  /// carry no role, status or verification: trusted provisioning
  /// fills those in afterwards. Safe to call when a document already
  /// exists (for example the shell the `onUserCreate` function
  /// wrote): only client-owned fields are merged, trusted fields are
  /// never touched.
  Future<void> createProfile(UserModel user);

  /// Reads the registration shell for [uid] (see [ProvisioningShell]),
  /// or null when there is no `users` document or the read fails.
  /// Used only to distinguish "registered but not yet provisioned"
  /// (retryable provisioning-pending) from "trusted document
  /// malformed" (fail closed) when [fetchProfile] returns null.
  Future<ProvisioningShell?> fetchProvisioningShell(String uid);

  /// Writes [user]'s client-owned fields to the profile documents.
  /// Trusted fields are not part of the write — a record whose role,
  /// status or verification changed is not persisted here; those
  /// changes belong to the trusted path (see [AuthRepository
  /// .updateTrustedFields]).
  Future<void> updateClientFields(UserModel user);
}

/// [ProfileRepository] backed by Cloud Firestore.
///
/// The [FirebaseFirestore] instance is injectable so tests can pass a
/// [FakeFirebaseFirestore]: no test touches a live project, and no
/// test needs the emulator to run. When no instance is given, the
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
      // Malformed trusted fields (unknown role/status/verification):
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
      final userDoc = await _firestore
          .collection(usersCollection)
          .doc(uid)
          .get();
      final userData = userDoc.data();
      if (userData == null) return null;
      final ngoDoc = await _firestore
          .collection(ngoProfilesCollection)
          .doc(uid)
          .get();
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

  @override
  Future<void> createProfile(UserModel user) async {
    // Client-owned fields only — see the class doc. Phase 8: an
    // existing document is updated with client fields only (never
    // createdAt/email, which rules rightly deny on update); a new
    // document is created with the full client field set.
    final ref = _firestore.collection(usersCollection).doc(user.id);
    final existing = await ref.get();
    if (existing.exists) {
      await ref.update({
        'displayName': user.name,
        'phone': user.phone,
        'donorType': user.donorType,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await ref.set({
        'displayName': user.name,
        'phone': user.phone,
        'email': user.email,
        'donorType': user.donorType,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    if (user.role == 'NGO') {
      final ngoRef = _firestore.collection(ngoProfilesCollection).doc(user.id);
      final ngoExisting = await ngoRef.get();
      if (ngoExisting.exists) {
        await ngoRef.update(_ngoClientFields(user));
      } else {
        await ngoRef.set({
          ..._ngoClientFields(user),
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    }
  }

  @override
  Future<void> updateClientFields(UserModel user) async {
    final ref = _firestore.collection(usersCollection).doc(user.id);
    final existing = await ref.get();
    if (!existing.exists) {
      // No shell yet (provisioning race): create it properly
      // instead of a merge-set that rules deny as a malformed
      // create.
      await createProfile(user);
      return;
    }
    await ref.update({
      'displayName': user.name,
      'phone': user.phone,
      'donorType': user.donorType,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (user.role == 'NGO') {
      final ngoRef = _firestore.collection(ngoProfilesCollection).doc(user.id);
      final ngoExisting = await ngoRef.get();
      if (ngoExisting.exists) {
        await ngoRef.update(_ngoClientFields(user));
      } else {
        await ngoRef.set({
          ..._ngoClientFields(user),
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    }
  }

  /// The NGO organisation fields the client may write. No
  /// `verificationStatus`: it is trusted (DEC-10) and never appears
  /// in a client write.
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
}
