import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/user_model.dart';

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
