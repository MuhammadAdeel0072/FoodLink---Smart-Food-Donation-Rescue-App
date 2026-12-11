import 'package:cloud_functions/cloud_functions.dart';

import '../models/user_role.dart';

/// Trusted registration provisioning (DEC-10): the client side of
/// the `completeRegistration` callable in `functions/src/index.ts`,
/// plus the `syncEmailVerified` mirror refresh.
///
/// Why a callable at all: `users/{uid}.role`, `accountStatus` and
/// `emailVerified` are trusted fields. `firestore.rules` denies
/// every client write to them (the `users` create/update allowlists
/// do not include them), so only trusted logic running with the
/// Admin SDK can write them. The client therefore never writes a
/// role for itself; it asks the Function to, and the Function
/// re-validates everything server-side (Donor/NGO only, never
/// Admin, never a role change: an account that already has a role
/// gets `already-exists`).
///
/// Contract (`completeRegistration`, `onCall`, default region
/// asia-south1 — DEC-09 is still pending, so if the deployed region
/// changes, [FirebaseRegistrationProvisioner] must be constructed
/// with that region or every call fails `unavailable`/`not-found`
/// and accounts stay provisioning-pending):
///
/// * Request: `{role: 'donor'|'ngo', displayName, phone, donorType}`
///   (`donorType` is the registration enum for donors, `''` for
///   NGOs). The caller must be signed in; the UID comes from the
///   Auth token, never from the payload.
/// * Response: `{uid, role: 'Donor'|'NGO', accountStatus}`. The
///   Function also mirrors the role into custom claims, so the
///   client must force an ID-token refresh (`getIdToken(true)`)
///   after a successful call before rule checks that read the
///   claim can pass.
/// * Errors: `unauthenticated`, `invalid-argument`,
///   `already-exists` (role already provisioned — safe to treat as
///   "re-read the profile document"), `permission-denied` (disabled
///   account), `failed-precondition`, `internal`. When Functions
///   are not deployed yet the call fails (`unavailable` /
///   `not-found`); the account must stay in the
///   provisioning-pending gate state with a retry path, never a
///   role-less dead end.
///
/// Contract (`syncEmailVerified` — trusted mirror refresh):
///
/// * Request: `{}`. The caller must be signed in; the UID comes
///   from the Auth token.
/// * The Function reads the caller's Auth record with the Admin
///   SDK (authoritative) and writes `users/{uid}.emailVerified`
///   (plus `updatedAt`) to match. It must never accept a
///   client-supplied value: the whole point is that the client
///   cannot forge the mirror donor-approval rules read.
/// * Response: `{uid, emailVerified}`.
/// * Errors: `unauthenticated`, `not-found` (no profile document
///   yet — provisioning has not run), `internal`. The client calls
///   it best-effort on sign-in and on verification-status refresh
///   and ignores failures, so an undeployed Function never breaks
///   sign-in; the mirror simply stays stale until it deploys.
abstract class RegistrationProvisioner {
  /// Asks trusted logic to provision the signed-in account's role.
  /// Throws [ProvisioningException] on a callable failure.
  Future<ProvisioningResult> completeRegistration({
    required UserRole role,
    required String displayName,
    required String phone,
    String? donorType,
  });

  /// Asks trusted logic to refresh the `users/{uid}.emailVerified`
  /// mirror from the caller's Auth record. Returns the mirrored
  /// value. Throws [ProvisioningException] on a callable failure;
  /// callers treat this as best-effort.
  Future<bool> syncEmailVerified();
}

/// The `completeRegistration` response.
class ProvisioningResult {
  const ProvisioningResult({
    required this.uid,
    required this.role,
    required this.accountStatus,
  });

  final String uid;

  /// The provisioned role label (`Donor` or `NGO`).
  final String role;

  /// `active` or `suspended` (a pre-suspended account stays
  /// suspended; registration never reactivates it).
  final String accountStatus;
}

/// A callable failure, carrying the Functions error code
/// (`already-exists`, `unavailable`, …) so callers can tell "role
/// already provisioned" from "Functions not deployed".
class ProvisioningException implements Exception {
  const ProvisioningException(this.code, [this.message = '']);

  final String code;
  final String message;

  @override
  String toString() => 'ProvisioningException($code): $message';
}

/// [RegistrationProvisioner] backed by Cloud Functions callables.
///
/// The [FirebaseFunctions] instance is injectable for tests that
/// fake the platform layer; production uses the default instance
/// (default region asia-south1 — see the contract note above).
/// Construction never touches Firebase: the instance resolves
/// lazily on first call, so building this before Firebase is
/// initialized is safe.
class FirebaseRegistrationProvisioner implements RegistrationProvisioner {
  FirebaseRegistrationProvisioner({
    FirebaseFunctions? functions,
    this.region = 'asia-south1',
  })
    : _functionsOverride = functions;

  final FirebaseFunctions? _functionsOverride;

  /// Callable region; null means the default (asia-south1).
  final String? region;

  FirebaseFunctions get _functions =>
      _functionsOverride ??
      (region == null
          ? FirebaseFunctions.instance
          : FirebaseFunctions.instanceFor(region: region));

  @override
  Future<ProvisioningResult> completeRegistration({
    required UserRole role,
    required String displayName,
    required String phone,
    String? donorType,
  }) async {
    final data = await _call('completeRegistration', <String, dynamic>{
      'role': role.name,
      'displayName': displayName,
      'phone': phone,
      'donorType': role == UserRole.ngo ? '' : (donorType ?? 'Household'),
    });
    return ProvisioningResult(
      uid: data['uid'] as String? ?? '',
      role: data['role'] as String? ?? '',
      accountStatus: data['accountStatus'] as String? ?? '',
    );
  }

  @override
  Future<bool> syncEmailVerified() async {
    final data = await _call('syncEmailVerified', const <String, dynamic>{});
    return data['emailVerified'] == true;
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> payload,
  ) async {
    try {
      final result = await _functions
          .httpsCallable(name)
          .call<dynamic>(payload);
      final data = result.data;
      if (data is Map) {
        return data.map((key, value) => MapEntry(key.toString(), value));
      }
      return const <String, dynamic>{};
    } on FirebaseFunctionsException catch (e) {
      throw ProvisioningException(e.code, e.message ?? '');
    }
  }
}
