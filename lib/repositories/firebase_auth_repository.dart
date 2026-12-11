import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_options.dart';
import '../models/user_model.dart';
import '../models/user_role.dart';
import 'auth_repository.dart';
import 'profile_repository.dart';
import 'registration_provisioning.dart';

/// Production authentication: Firebase Authentication email/password.
///
/// The Firebase user supplies the credential check and the stable user
/// ID ([User.uid] becomes [UserModel.id]); the profile data (role,
/// status, verification, NGO fields) is the repository's in-memory
/// record in Phase 1, exactly as the prototype held it — server-side
/// profile storage lands in Phase 4. Profile data is therefore
/// session-only: a restart loses it, and signing in to a Firebase
/// account whose profile was created in an earlier session fails closed
/// (see [login]) instead of guessing a role.
///
/// Phase 4 (DEC-10): profiles persist in Firestore
/// ([ProfileRepository]) and `users/{uid}.role` is the role source of
/// truth. [login] resolves the profile from the document — a
/// malformed document fails closed, and a suspended document fails
/// closed — and [register] writes the client-owned profile fields
/// (never role, status or verification: those are trusted fields,
/// written only by the Cloud Functions or an owner-run script),
/// then calls the `completeRegistration` callable
/// ([RegistrationProvisioner]) to provision the role, forces an
/// ID-token refresh so the mirrored custom claim applies, and
/// re-reads the profile document. If the callable is unavailable
/// (Functions not deployed yet, DEC-05 billing), the session stays
/// provisioning-pending (Phase 8): the requested role is
/// display-only, the gate shows no dashboard, and the security
/// rules deny privileged writes — but it is never a dead end:
/// `refreshCurrentUser` (the gate's "Check again"), the next
/// [login] and a restored session all retry provisioning from the
/// registration shell instead of signing the account out.
///
/// Phase 5 (DEC-18): the demo preview and one-tap sample sign-in
/// are removed. No sample account exists in this repository; every
/// session comes from a real Firebase credential check.
///
/// The constructor never touches Firebase, so constructing the
/// repository is safe before Firebase is initialized (for example in
/// widget tests that pump the app without `main()`). Every method that
/// needs Firebase reaches it lazily through [_auth] (and Firestore
/// through [_profileRepo]).
class FirebaseAuthRepository implements AuthRepository {
  /// [auth] is the Firebase Auth instance to use (tests inject the
  /// fake-platform instance); [secondaryAuth] is the Auth instance
  /// used for admin creation (see [addUser]); [profiles] is the
  /// Firestore profile store (tests inject a fake-backed one);
  /// [provisioner] is the trusted-provisioning callable seam
  /// (tests inject a fake). All default to the real Firebase
  /// instances, resolved lazily.
  FirebaseAuthRepository({
    FirebaseAuth? auth,
    FirebaseAuth? secondaryAuth,
    ProfileRepository? profiles,
    RegistrationProvisioner? provisioner,
  }) : _authOverride = auth,
       _secondaryAuthOverride = secondaryAuth,
       _profilesOverride = profiles,
       _provisionerOverride = provisioner,
       _profiles = <String, UserModel>{};

  final FirebaseAuth? _authOverride;
  final FirebaseAuth? _secondaryAuthOverride;
  final ProfileRepository? _profilesOverride;
  final RegistrationProvisioner? _provisionerOverride;

  /// Lazily created Cloud Functions provisioner, used only when no
  /// [RegistrationProvisioner] was injected.
  RegistrationProvisioner? _functionsProvisioner;

  /// The trusted-provisioning callable seam, or null when there is
  /// no Firebase app in this process (tests without Firebase):
  /// registration then stays provisioning-pending exactly as it did
  /// before the callable was wired, and no network is touched.
  RegistrationProvisioner? get _provisioner {
    if (_provisionerOverride != null) return _provisionerOverride;
    if (Firebase.apps.isEmpty) return null;
    return _functionsProvisioner ??= FirebaseRegistrationProvisioner();
  }

  /// Lazily created Firestore-backed profile store, used only when
  /// no [ProfileRepository] was injected. Null means "no Firestore
  /// in this process" (tests without Firebase): the repository then
  /// behaves as it did in Phase 1 — session profiles only.
  ProfileRepository? _firestoreProfiles;

  /// The Firestore profile store, or null when there is none in this
  /// process. With no Firebase app initialized there is no Firestore
  /// to read, so profile resolution falls back to the session cache
  /// (the Phase 1 behaviour widget tests rely on).
  ProfileRepository? get _profileRepo {
    if (_profilesOverride != null) return _profilesOverride;
    if (Firebase.apps.isEmpty) return null;
    return _firestoreProfiles ??= FirestoreProfileRepository();
  }

  /// Profiles known in this session, keyed by user ID.
  final Map<String, UserModel> _profiles;

  UserModel? _currentUser;

  /// Local session changes (sign-in, registration, sign-out,
  /// profile updates). The auth gate must see these even though
  /// they never touch Firebase.
  final StreamController<UserModel?> _localChanges =
      StreamController<UserModel?>.broadcast();

  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  void _setCurrentUser(UserModel? user) {
    // The session cache is the app's source of truth; the stream in
    // [authStateChanges] follows the Firebase session itself.
    _currentUser = user;
    _localChanges.add(user);
  }

  @override
  UserModel? get currentUser => _currentUser;

  @override
  List<UserModel> get users => List<UserModel>.unmodifiable(_profiles.values);

  @override
  Stream<UserModel?> get authStateChanges {
    // The auth gate (Phase 2) resolves its loading state on the first
    // event and must see every session change, so this stream merges
    // two sources and drops consecutive duplicates (a password
    // sign-in emits the same profile instance on both legs):
    //
    // * the Firebase session stream — the only signal for a restored
    //   session after a cold start, and for sign-outs that happen
    //   outside the app;
    // * local cache changes — sign-ins and profile updates that
    //   never touch Firebase.
    //
    // With no Firebase app in this process (widget tests that pump the
    // app without main()), there is no Firebase session to follow, so
    // the stream emits the cached session first and then local changes
    // only.
    if (Firebase.apps.isEmpty) {
      return _mergeStreams(
        Stream<UserModel?>.value(_currentUser),
        _localChanges.stream,
      ).distinct();
    }
    return _mergeStreams(_firebaseLeg(), _localChanges.stream).distinct();
  }

  /// Sign-ins in flight ([login]/[register]). While one runs, the
  /// Firebase platform already emits the new user — before the
  /// operation has stored the session profile. The Firebase leg of
  /// [authStateChanges] skips user events while this is non-zero:
  /// the local leg emits the resolved profile when the operation
  /// completes, so the gate never sees a spurious role-less profile
  /// for a user who just signed in. Sign-out (null) events are
  /// never skipped.
  int _signInInProgress = 0;

  /// Runs a sign-in operation with [_signInInProgress] held, so the
  /// Firebase leg (above) can tell a just-signed-in user from a
  /// restored session.
  Future<T> _trackSignIn<T>(Future<T> Function() run) async {
    _signInInProgress++;
    try {
      return await run();
    } finally {
      _signInInProgress--;
    }
  }

  /// The Firebase session leg of [authStateChanges], with Firestore
  /// role resolution (Phase 4, DEC-10).
  ///
  /// A Firebase user whose profile is already cached in this session
  /// is emitted synchronously from the cache (the sign-in /
  /// registration path, where [login] already resolved the profile
  /// from the document). A Firebase user with no cached profile can
  /// only be a restored session after a cold start: the profile is
  /// resolved from Firestore first, so the gate never routes on a
  /// guessed role. The gate shows its loading state until this leg's
  /// first event, so the read does not flash a wrong screen.
  ///
  /// A resolution that finishes after the session moved on (sign-out
  /// or a different sign-in while the document was read) is dropped:
  /// the current Firebase user is re-checked before the resolved
  /// profile is emitted, so a stale profile can never reach the gate
  /// after a newer event.
  Stream<UserModel?> _firebaseLeg() {
    late final StreamController<UserModel?> controller;
    StreamSubscription<User?>? sub;
    controller = StreamController<UserModel?>(
      onListen: () {
        sub = _auth.authStateChanges().listen((fbUser) async {
          if (controller.isClosed) return;
          if (fbUser == null) {
            controller.add(null);
            return;
          }
          if (_signInInProgress > 0) {
            // A sign-in is running: the platform emitted the new
            // user before the operation stored the session profile.
            // The local leg emits the resolved profile when it
            // completes; resolving here would emit a spurious
            // role-less profile for a user who just signed in.
            return;
          }
          final cached = _profiles[fbUser.uid];
          if (cached != null) {
            controller.add(_syncEmailVerified(cached, fbUser));
            return;
          }
          final resolved = await _resolveRestoredSession(fbUser);
          if (controller.isClosed) return;
          if (_auth.currentUser?.uid != fbUser.uid) return;
          controller.add(resolved);
        }, onError: controller.addError);
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  /// Returns the cached profile with the verification flag re-synced
  /// from the Firebase user (Phase 3), storing the synced copy.
  UserModel _syncEmailVerified(UserModel profile, User fbUser) {
    if (profile.emailVerified == fbUser.emailVerified) return profile;
    final synced = profile.copyWith(emailVerified: fbUser.emailVerified);
    _profiles[fbUser.uid] = synced;
    return synced;
  }

  /// Resolves a restored Firebase session (cold start) from the
  /// Firestore profile document.
  ///
  /// * Registered but not yet provisioned (registration shell with
  ///   no trusted role, or no document at all): a
  ///   provisioning-pending profile. The gate shows its
  ///   pending-setup screen — no dashboard — and "Check again"
  ///   retries the `completeRegistration` callable, so a cold start
  ///   is not a role-less dead end. Cached, so the retry knows the
  ///   requested role; a pending record is never mistaken for a
  ///   resolved one (the gate keys on `provisioningPending`).
  /// * Malformed trusted document (a role value is present but the
  ///   document does not parse): a minimal profile with no role
  ///   (`role: ''`, not pending). The gate treats that as
  ///   unresolvable — it ends the session and shows its error
  ///   screen instead of silently bouncing to Welcome (Phase 2
  ///   follow-up). The profile is not cached.
  /// * Suspended document: the session is ended here (local session
  ///   cleared, Firebase sign-out best effort) and null is returned,
  ///   so no dashboard is ever shown for a suspended account. The
  ///   next sign-in reports the suspension precisely (see [login]).
  /// * Valid document: the resolved profile, cached for the session.
  Future<UserModel?> _resolveRestoredSession(User fbUser) async {
    final repo = _profileRepo;
    if (repo == null) {
      // No Firestore in this process (tests without Firebase):
      // the Phase 1 minimal profile.
      return _minimalProfile(fbUser);
    }
    final resolved = await repo.fetchProfile(
      fbUser.uid,
      emailVerified: fbUser.emailVerified,
    );
    if (resolved == null) {
      final shell = await repo.fetchProvisioningShell(fbUser.uid);
      if (shell != null && shell.hasTrustedRole) {
        return _minimalProfile(fbUser);
      }
      final pending = _pendingProfile(fbUser, shell);
      _profiles[fbUser.uid] = pending;
      _currentUser = pending;
      return pending;
    }
    if (resolved.status == AccountStatus.suspended) {
      if (_auth.currentUser?.uid == fbUser.uid) {
        _setCurrentUser(null);
        await _signOutBestEffort();
      }
      return null;
    }
    _profiles[fbUser.uid] = resolved;
    _syncEmailVerifiedMirror();
    return resolved;
  }

  /// A provisioning-pending profile for [fbUser]: the requested
  /// role and client-owned fields come from the registration
  /// [shell] when one exists. Without a shell the role is unknown
  /// (`''`) — the gate still shows the pending screen (never a
  /// dashboard) and "Check again" re-reads the document, but the
  /// callable cannot be retried until a shell or a provisioned
  /// document exists.
  UserModel _pendingProfile(User fbUser, ProvisioningShell? shell) {
    return UserModel(
      id: fbUser.uid,
      name: shell?.displayName ?? fbUser.displayName ?? '',
      email: shell?.email.isNotEmpty == true
          ? shell!.email
          : (fbUser.email ?? ''),
      phone: shell?.phone ?? '',
      role: shell?.requestedRole?.label ?? '',
      donorType: shell?.donorType ?? 'Household',
      emailVerified: fbUser.emailVerified,
      provisioningPending: true,
    );
  }

  /// Best-effort refresh of the trusted `users/{uid}.emailVerified`
  /// mirror via the `syncEmailVerified` callable (see
  /// [RegistrationProvisioner]). The client cannot write that field
  /// itself — `firestore.rules` denies it, by design, so the mirror
  /// donor-approval checks read cannot be forged — and the mirror
  /// otherwise never updates after the user verifies their email.
  /// Fire-and-forget: a failure (Functions not deployed yet) must
  /// never break sign-in or a verification refresh; the mirror
  /// simply stays stale until the callable lands.
  void _syncEmailVerifiedMirror() {
    final provisioner = _provisioner;
    if (provisioner == null) return;
    unawaited(
      provisioner.syncEmailVerified().then<void>(
        (_) {},
        onError: (Object _) {},
      ),
    );
  }

  /// Attempts trusted provisioning for a provisioning-pending
  /// [pending] session: calls `completeRegistration`, forces an
  /// ID-token refresh so the mirrored role claim applies, then
  /// re-reads the profile document. Returns the resolved profile
  /// on success (cached and emitted as the session), or [pending]
  /// unchanged when provisioning cannot complete yet — callable
  /// unavailable (Functions not deployed), a failure, or the
  /// document not readable yet. `already-exists` means the role
  /// was provisioned by an earlier attempt, so it falls through
  /// to the token refresh and document re-read. Never throws and
  /// never grants a role locally: the resolved profile comes from
  /// the trusted document or not at all.
  Future<UserModel> _attemptProvisioning(User fbUser, UserModel pending) async {
    final provisioner = _provisioner;
    final role = switch (pending.role) {
      'Donor' => UserRole.donor,
      'NGO' => UserRole.ngo,
      _ => null,
    };
    if (provisioner == null || role == null || pending.name.trim().isEmpty) {
      return pending;
    }
    try {
      await provisioner.completeRegistration(
        role: role,
        displayName: pending.name.trim(),
        phone: pending.phone.trim(),
        donorType: pending.donorType,
      );
    } on ProvisioningException catch (e) {
      if (e.code != 'already-exists') return pending;
    } catch (_) {
      return pending;
    }
    // The Function mirrored the role into custom claims; without a
    // forced refresh the current token keeps the old (role-less)
    // claims and claim-reading rules keep denying. Best effort:
    // the document is the role source of truth, so a refresh
    // failure must not discard a provisioned profile.
    try {
      await fbUser.getIdToken(true);
    } catch (_) {
      // See above.
    }
    final repo = _profileRepo;
    if (repo == null) return pending;
    final resolved = await repo.fetchProfile(
      fbUser.uid,
      emailVerified: fbUser.emailVerified,
    );
    if (resolved == null) return pending;
    final merged = _mergePendingTrustedChanges(resolved);
    _profiles[fbUser.uid] = merged;
    if (_auth.currentUser?.uid == fbUser.uid) {
      _setCurrentUser(merged);
    }
    return merged;
  }

  /// A profile for a Firebase user the app has no resolved profile
  /// for: no role, so the gate fails it closed (see
  /// [_resolveRestoredSession]).
  UserModel _minimalProfile(User fbUser) {
    return UserModel(
      id: fbUser.uid,
      name: fbUser.displayName ?? '',
      email: fbUser.email ?? '',
      phone: '',
      role: '',
      emailVerified: fbUser.emailVerified,
    );
  }

  /// Merges two streams into one, forwarding every event from either.
  /// The merged stream is single-subscription; cancelling it cancels
  /// both source subscriptions.
  static Stream<T> _mergeStreams<T>(Stream<T> first, Stream<T> second) {
    late final StreamController<T> controller;
    StreamSubscription<T>? subFirst;
    StreamSubscription<T>? subSecond;
    controller = StreamController<T>(
      onListen: () {
        subFirst = first.listen(controller.add, onError: controller.addError);
        subSecond = second.listen(controller.add, onError: controller.addError);
      },
      onCancel: () async {
        await subFirst?.cancel();
        await subSecond?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<UserModel> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    UserRole role = UserRole.donor,
    String? donorType,
  }) {
    return _trackSignIn(
      () => _register(
        name: name,
        email: email,
        phone: phone,
        password: password,
        role: role,
        donorType: donorType,
      ),
    );
  }

  Future<UserModel> _register({
    required String name,
    required String email,
    required String phone,
    required String password,
    UserRole role = UserRole.donor,
    String? donorType,
  }) async {
    final cleanEmail = AuthRepository.validateRegistration(
      name: name,
      email: email,
      phone: phone,
      password: password,
      role: role,
    );
    if (_profiles.values.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw AccountFieldError(
        AccountField.email,
        AuthRepository.duplicateEmailMessage,
      );
    }
    final UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw _mapRegisterError(e);
    }
    final fbUser = credential.user!;
    final user = UserModel(
      id: fbUser.uid,
      name: name.trim(),
      email: cleanEmail,
      phone: phone.trim(),
      role: role.label,
      // An NGO shell carries an empty donor type (as the Function
      // stores it); that is also how a later sign-in tells an
      // unprovisioned NGO shell from a donor shell when retrying
      // provisioning (see ProvisioningShell).
      donorType: role == UserRole.ngo ? '' : (donorType ?? 'Household'),
      emailVerified: fbUser.emailVerified,
      provisioningPending: true,
    );
    _profiles[fbUser.uid] = user;
    _setCurrentUser(user);
    // Phase 4 (DEC-10): persist the client-owned profile fields to
    // Firestore. The document carries no role, status or
    // verification — trusted provisioning (the `completeRegistration`
    // Function, or an owner-run script) fills those in afterwards.
    // A failed write is best effort, like the display-name and
    // verification-email writes below: the account already exists,
    // and the callable below writes the document itself.
    await _writeProfileBestEffort((repo) => repo.createProfile(user));
    // Provision the trusted role now. On success the session
    // resolves to the document profile (dashboard); on any failure
    // — Functions not deployed yet (DEC-05), network, a document
    // not yet readable — the session stays provisioning-pending
    // and the gate's "Check again" retries (see
    // _attemptProvisioning). Registration itself never fails here:
    // the account exists either way.
    final provisioned = await _attemptProvisioning(fbUser, user);
    if (provisioned.status == AccountStatus.suspended) {
      // A pre-suspended account stays suspended through
      // registration; end the session like a suspended login.
      _profiles.remove(fbUser.uid);
      _setCurrentUser(null);
      await _signOutBestEffort();
      throw ArgumentError('This account is suspended.');
    }
    try {
      // Auxiliary only: the profile record already holds the name.
      await fbUser.updateDisplayName(name.trim());
    } catch (_) {
      // A display-name failure must not fail a registration that
      // already succeeded.
    }
    // Phase 3 (FR-03): a new account starts unverified, so the
    // verification email goes out with the registration. Best effort
    // only — the account already exists at this point, so a send
    // failure must not fail the registration; the verification banner
    // offers a resend.
    try {
      await fbUser.sendEmailVerification();
    } catch (_) {
      // Covered by the resend action; see sendEmailVerification.
    }
    return provisioned;
  }

  @override
  Future<UserModel> login({required String email, required String password}) {
    return _trackSignIn(() => _login(email: email, password: password));
  }

  Future<UserModel> _login({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final UserCredential credential;
    try {
      credential = await _auth.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw _mapLoginError(e);
    }
    final fbUser = credential.user!;
    // Phase 4 (DEC-10): the profile is resolved from the Firestore
    // document, not from the session cache — a restart must not lose
    // it, and the role comes from the trusted document.
    final profile = await _resolveSignedInProfile(fbUser);
    if (_auth.currentUser?.uid != fbUser.uid) {
      // The session moved on while the profile was read (sign-out
      // or a different sign-in): do not establish a session for a
      // Firebase user who is no longer signed in.
      throw ArgumentError('You could not be signed in. Please try again.');
    }
    if (profile == null) {
      // The Firebase credential is valid, but there is no resolved
      // profile document. Two different situations hide here:
      //
      // * Registered but never provisioned (the registration shell
      //   has no trusted role, or there is no document yet): NOT a
      //   dead end. Establish the provisioning-pending session and
      //   retry the `completeRegistration` callable; the gate
      //   shows the pending-setup screen (no dashboard) until
      //   provisioning lands, and "Check again" retries.
      // * Malformed trusted document (a role value is present but
      //   the document does not parse): fail closed rather than
      //   guess a role or re-register over it, and end the
      //   Firebase session we just opened.
      final repo = _profileRepo;
      final shell = repo == null
          ? null
          : await repo.fetchProvisioningShell(fbUser.uid);
      if (shell != null && shell.hasTrustedRole) {
        await _signOutBestEffort();
        throw ArgumentError(
          'We couldn\'t find your account profile on this device. '
          'Please register again.',
        );
      }
      if (repo == null) {
        // No Firestore in this process and no session profile:
        // nothing to provision against (Phase 1 behaviour).
        await _signOutBestEffort();
        throw ArgumentError(
          'We couldn\'t find your account profile on this device. '
          'Please register again.',
        );
      }
      final pending = _pendingProfile(fbUser, shell);
      _profiles[fbUser.uid] = pending;
      _setCurrentUser(pending);
      final provisioned = await _attemptProvisioning(fbUser, pending);
      if (provisioned.status == AccountStatus.suspended) {
        _profiles.remove(fbUser.uid);
        _setCurrentUser(null);
        await _signOutBestEffort();
        throw ArgumentError('This account is suspended.');
      }
      return provisioned;
    }
    if (profile.status == AccountStatus.suspended) {
      await _signOutBestEffort();
      throw ArgumentError('This account is suspended.');
    }
    _profiles[fbUser.uid] = profile;
    _setCurrentUser(profile);
    // The emailVerified mirror may be stale (verified since the
    // last sign-in); refresh it through trusted logic, best
    // effort, without delaying the sign-in.
    _syncEmailVerifiedMirror();
    return profile;
  }

  /// Ends the Firebase session after a login that cannot complete
  /// (unknown profile, suspended account). Best effort only: the login
  /// has already failed, so a sign-out failure must not replace its
  /// error.
  Future<void> _signOutBestEffort() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // The app-level session was never established; nothing else to do.
    }
  }

  /// Runs a Firestore profile write without failing the caller's
  /// operation when Firestore is unavailable (no network, no
  /// Firestore in this process, permissions). The session record is
  /// always updated first; the document is the durable copy, and a
  /// write that fails here leaves the next sign-in to fail closed
  /// rather than surfacing a raw Firestore error for an operation
  /// that otherwise succeeded.
  Future<void> _writeProfileBestEffort(
    Future<void> Function(ProfileRepository repo) write,
  ) async {
    final repo = _profileRepo;
    if (repo == null) return;
    try {
      await write(repo);
    } catch (_) {
      // Best effort only — see above.
    }
  }

  /// UIDs whose account status or NGO verification status changed
  /// through [updateTrustedFields] in this process and may not be
  /// durable yet (the Functions own the durable write). At sign-in
  /// their cached values are overlaid on the document's, so an
  /// admin's decision is not undone by a re-login in the same
  /// session. An entry clears once a document read agrees with the
  /// cached values — the change is durable then, and the document is
  /// authoritative again.
  final Set<String> _trustedChangedInSession = <String>{};

  /// Pending trusted values by UID (status + verification only, no
  /// profile data), retained across logout so an in-session
  /// suspension is not undone by signing out and back in before
  /// the Function write lands (Phase 8).
  final Map<
    String,
    ({AccountStatus status, NgoVerificationStatus verification})
  >
  _pendingTrustedOverlay = {};

  /// Merges a freshly read document profile with any pending
  /// in-session trusted change for its UID (see
  /// [_trustedChangedInSession]). Returns the profile the session
  /// should use.
  UserModel _mergePendingTrustedChanges(UserModel docProfile) {
    final overlay = _pendingTrustedOverlay[docProfile.id];
    if (overlay == null) return docProfile;
    if (docProfile.status == AccountStatus.suspended) {
      // A durable suspension always wins over an in-session
      // activation overlay (Phase 8).
      _trustedChangedInSession.remove(docProfile.id);
      _pendingTrustedOverlay.remove(docProfile.id);
      return docProfile;
    }
    if (overlay.status == docProfile.status &&
        overlay.verification == docProfile.verificationStatus) {
      // The durable store caught up with the in-session change:
      // the document is authoritative again.
      _trustedChangedInSession.remove(docProfile.id);
      _pendingTrustedOverlay.remove(docProfile.id);
      return docProfile;
    }
    return docProfile.copyWith(
      status: overlay.status,
      verificationStatus: overlay.verification,
    );
  }

  /// Resolves the signed-in user's profile for [login]: a fresh read
  /// of the Firestore document (Phase 4, DEC-10). Returns null when
  /// there is no resolvable profile — the document is missing or
  /// malformed, or the read failed. With no Firestore in this
  /// process (tests without Firebase) the session cache is the
  /// profile, as in Phase 1. The document always wins for the role
  /// itself: a role never changes in-session.
  Future<UserModel?> _resolveSignedInProfile(User fbUser) async {
    final repo = _profileRepo;
    if (repo == null) {
      final cached = _profiles[fbUser.uid];
      if (cached == null) return null;
      // Phase 3: the verification flag is read from the Firebase
      // user, so a verification completed since the profile was
      // stored is visible immediately after sign-in.
      return _syncEmailVerified(cached, fbUser);
    }
    final resolved = await repo.fetchProfile(
      fbUser.uid,
      emailVerified: fbUser.emailVerified,
    );
    if (resolved == null) return null;
    return _mergePendingTrustedChanges(resolved);
  }

  @override
  Future<void> logout() async {
    // Phase 8: end the Firebase session FIRST. If sign-out fails,
    // the app session stays established and the error surfaces —
    // showing Welcome while a live Firebase session survives would
    // let a cold start restore the previous user on a shared
    // device. On success every cached profile is dropped so the
    // next user inherits nothing.
    if (Firebase.apps.isNotEmpty) {
      await _auth.signOut();
    }
    _profiles.clear();
    // _pendingTrustedOverlay (enums only) survives logout; see above.
    _setCurrentUser(null);
  }

  @override
  Future<void> sendEmailVerification() async {
    // The Firebase user is the authority here, not the cached
    // profile.
    final fbUser = _auth.currentUser;
    if (fbUser == null || _currentUser?.id != fbUser.uid) {
      throw StateError(
        'Please sign in with a registered account to verify your email.',
      );
    }
    try {
      await fbUser.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      throw _mapVerificationError(e);
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!AuthRepository.isValidEmail(cleanEmail)) {
      throw AccountFieldError(
        AccountField.email,
        'Please enter a valid email address.',
      );
    }
    try {
      await _auth.sendPasswordResetEmail(email: cleanEmail);
    } on FirebaseAuthException catch (e) {
      // FR-09: the response must never reveal whether the email is
      // registered. With enumeration protection on, Firebase does not
      // throw for unknown emails; with it off it throws
      // `user-not-found` — either way the caller sees success.
      if (e.code == 'user-not-found') return;
      throw _mapResetError(e);
    }
  }

  @override
  Future<UserModel?> refreshCurrentUser() async {
    final fbUser = _auth.currentUser;
    if (fbUser == null) return null;
    await fbUser.reload();
    // `reload()` refreshes the user in place; re-read it for the
    // current verification flag.
    final fresh = _auth.currentUser;
    if (fresh == null) return null;
    // Phase 4: re-read the profile document as well, so a role or
    // verification provisioned since sign-in (or an admin decision
    // made elsewhere) reaches the session without a re-login. The
    // document wins for the role; a pending in-session trusted
    // change (see _mergePendingTrustedChanges) is kept. Phase 8:
    // an explicitly suspended document ends the session here; a
    // missing document (which a read failure also produces) does
    // not, so a network blip cannot sign the user out.
    final repo = _profileRepo;
    final docProfile = repo == null
        ? null
        : await repo.fetchProfile(
            fresh.uid,
            emailVerified: fresh.emailVerified,
          );
    if (docProfile != null && docProfile.status == AccountStatus.suspended) {
      _profiles.remove(fresh.uid);
      _trustedChangedInSession.remove(fresh.uid);
      _pendingTrustedOverlay.remove(fresh.uid);
      _setCurrentUser(null);
      await _signOutBestEffort();
      return null;
    }
    // The verification flag was just re-read from Auth; refresh
    // the trusted mirror to match (best effort — the client
    // cannot write it, and donor approval reads the mirror).
    _syncEmailVerifiedMirror();
    final profile = _profiles[fresh.uid];
    if (docProfile == null && profile != null && profile.provisioningPending) {
      // The gate's "Check again" on the pending-setup screen:
      // retry trusted provisioning, not just the document re-read.
      // A still-unavailable callable leaves the pending session
      // exactly as it was — retryable, never a dead end.
      final pending = _syncEmailVerified(profile, fresh);
      _profiles[fresh.uid] = pending;
      final provisioned = await _attemptProvisioning(fresh, pending);
      if (provisioned.status == AccountStatus.suspended) {
        _profiles.remove(fresh.uid);
        _setCurrentUser(null);
        await _signOutBestEffort();
        return null;
      }
      if (provisioned.provisioningPending &&
          _currentUser?.id == fresh.uid &&
          (_currentUser == null || !_sameProfile(_currentUser!, provisioned))) {
        // Still pending, but the synced verification flag must
        // reach the session (the banner/guard read it).
        _setCurrentUser(provisioned);
      }
      return provisioned;
    }
    final UserModel updated;
    if (docProfile != null) {
      updated = _mergePendingTrustedChanges(docProfile);
    } else if (profile != null) {
      updated = _syncEmailVerified(profile, fresh);
    } else {
      // Restored session with no local profile: report the live flag
      // without changing the session — the gate already fails such
      // sessions closed.
      return _minimalProfile(fresh);
    }
    if (profile != null && _sameProfile(profile, updated)) return profile;
    _profiles[fresh.uid] = updated;
    // Emit so the gate, the verification banner and the NGO request
    // guard see the new state without a re-login.
    _setCurrentUser(updated);
    return updated;
  }

  /// Field-by-field equality for the profile values the document can
  /// change, so [refreshCurrentUser] does not emit a new session
  /// event when nothing actually changed.
  static bool _sameProfile(UserModel a, UserModel b) {
    return a.id == b.id &&
        a.name == b.name &&
        a.email == b.email &&
        a.phone == b.phone &&
        a.role == b.role &&
        a.donorType == b.donorType &&
        a.ngoDescription == b.ngoDescription &&
        a.workingArea == b.workingArea &&
        a.communitiesServed == b.communitiesServed &&
        a.status == b.status &&
        a.verificationStatus == b.verificationStatus &&
        a.contactPerson == b.contactPerson &&
        a.officialEmail == b.officialEmail &&
        a.organizationAddress == b.organizationAddress &&
        a.serviceArea == b.serviceArea &&
        a.emailVerified == b.emailVerified &&
        a.provisioningPending == b.provisioningPending;
  }

  /// Persists a record's client-owned profile fields to Firestore
  /// without awaiting the write (the profile methods are
  /// synchronous by contract — the workflow layer is sync
  /// throughout). The write itself is best effort (see
  /// [_writeProfileBestEffort]).
  void _persistClientFields(UserModel user) {
    if (user.isSampleAccount) return;
    unawaited(_writeProfileBestEffort((repo) => repo.updateClientFields(user)));
  }

  @override
  UserModel updateProfile({required String name, required String phone}) {
    final user = _currentUser;
    if (user == null) {
      throw StateError('No user is signed in.');
    }
    AuthRepository.validateProfileUpdate(name: name, phone: phone);
    final updated = user.copyWith(name: name.trim(), phone: phone.trim());
    _profiles[user.id] = updated;
    _setCurrentUser(updated);
    _persistClientFields(updated);
    return updated;
  }

  @override
  UserModel updateUser(UserModel user) {
    // Phase 8: only the account itself or an active admin may
    // update a profile record through this repository.
    final actor = _currentUser;
    if (actor == null ||
        (actor.id != user.id &&
            !(actor.role == 'Admin' && actor.status == AccountStatus.active))) {
      throw StateError('You cannot update another account.');
    }
    final existing = _profiles[user.id];
    if (existing == null) {
      throw StateError('User not found.');
    }
    AuthRepository.checkUpdateAllowed(existing: existing, updated: user);
    _profiles[user.id] = user;
    if (_currentUser?.id == user.id) {
      _setCurrentUser(user);
    }
    _persistClientFields(user);
    return user;
  }

  @override
  UserModel updateTrustedFields(UserModel user) {
    // Phase 8: trusted-field changes require an active admin,
    // except an NGO submitting its own verification (status
    // unchanged, verification -> pending only).
    final actor = _currentUser;
    final existing0 = _profiles[user.id];
    final selfSubmission =
        actor != null &&
        existing0 != null &&
        actor.id == user.id &&
        actor.role == 'NGO' &&
        user.status == existing0.status &&
        user.verificationStatus == NgoVerificationStatus.pending;
    if (actor == null ||
        !(selfSubmission ||
            (actor.role == 'Admin' && actor.status == AccountStatus.active))) {
      throw StateError(
        'Only an administrator can change account status or '
        'verification.',
      );
    }
    final existing = _profiles[user.id];
    if (existing == null) {
      throw StateError('User not found.');
    }
    AuthRepository.checkTrustedUpdateAllowed(existing: existing, updated: user);
    _profiles[user.id] = user;
    if (_currentUser?.id == user.id) {
      _setCurrentUser(user);
    }
    // Session record only — deliberately no Firestore write: the
    // account status and NGO verification status are trusted fields
    // (DEC-10) and `firestore.rules` denies client writes to them.
    // The durable write belongs to the Cloud Functions
    // (`setAccountStatus`, `reviewNGOVerification`), which are not
    // deployed until Blaze billing is approved (DEC-05). The change
    // is recorded as pending (see [_trustedChangedInSession]) so a
    // re-login in this session does not undo it; the next sign-in
    // re-reads the document.
    _trustedChangedInSession.add(user.id);
    _pendingTrustedOverlay[user.id] = (
      status: user.status,
      verification: user.verificationStatus,
    );
    return user;
  }

  @override
  UserModel? getUserById(String id) => _profiles[id];

  @override
  UserModel updateNgoProfile({
    required String fullName,
    required String description,
    required String workingArea,
    required String communitiesServed,
  }) {
    final user = _currentUser;
    if (user == null || user.role != 'NGO') {
      throw StateError('Please sign in with an NGO account.');
    }
    AuthRepository.validateNgoProfileUpdate(
      fullName: fullName,
      description: description,
      workingArea: workingArea,
      communitiesServed: communitiesServed,
    );
    final updated = user.copyWith(
      name: fullName.trim(),
      ngoDescription: description.trim(),
      workingArea: workingArea.trim(),
      communitiesServed: communitiesServed.trim(),
    );
    _profiles[user.id] = updated;
    _setCurrentUser(updated);
    _persistClientFields(updated);
    return updated;
  }

  @override
  Future<UserModel> addUser(UserModel user, {required String password}) async {
    // Phase 8 / DEC-06: this path is owner provisioning support,
    // never a public registration route. Only a signed-in active
    // admin may call it, inputs are validated, and the created
    // account still has no trusted role until the owner provisions
    // it — the session cache never grants Admin by itself.
    final actor = _currentUser;
    if (actor == null ||
        actor.role != 'Admin' ||
        actor.status != AccountStatus.active) {
      throw StateError('Only an administrator can create accounts this way.');
    }
    if (user.role != 'Donor' && user.role != 'NGO' && user.role != 'Admin') {
      throw ArgumentError('Choose a valid account role.');
    }
    if (user.name.trim().isEmpty || user.name.trim().length > 100) {
      throw ArgumentError('Enter a name of 100 characters or fewer.');
    }
    if (!AuthRepository.isValidEmail(user.email.trim().toLowerCase())) {
      throw ArgumentError('Please enter a valid email address.');
    }
    if (password.length < 8 ||
        !password.contains(RegExp(r'[A-Za-z]')) ||
        !password.contains(RegExp(r'[0-9]'))) {
      throw ArgumentError(
        'Password must be at least 8 characters with a letter and '
        'a number.',
      );
    }
    final cleanEmail = user.email.trim().toLowerCase();
    if (_profiles.values.any((u) => u.email.toLowerCase() == cleanEmail)) {
      throw StateError('An account with this email already exists.');
    }
    // Creating a user with the primary Auth instance would sign the
    // creating admin out and sign the new admin in (Firebase signs in
    // every newly created user). A secondary app keeps the creator's
    // session untouched; it is created per call and deleted afterwards
    // so repeated creations never collide on the app name.
    final secondary = _secondaryAuthOverride ?? await _createSecondaryAuth();
    try {
      final credential = await secondary.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      final fbUser = credential.user!;
      try {
        await fbUser.updateDisplayName(user.name);
      } catch (_) {
        // Display name is auxiliary: the profile record holds the name.
      }
      final stored = user.copyWith(
        id: fbUser.uid,
        email: cleanEmail,
        // An Admin shell carries an empty donor type and no NGO
        // profile, which the provisioning-shell inference reads
        // as "no inferable role": a sign-in before owner
        // provisioning stays pending and never auto-provisions
        // the account as Donor/NGO (DEC-06).
        donorType: user.role == 'Admin' ? '' : user.donorType,
      );
      _profiles[fbUser.uid] = stored;
      // Phase 4: persist the client-owned profile fields. The
      // document carries no role — an admin account's role is set
      // only by owner provisioning (DEC-06), so the new admin
      // cannot sign in until the owner provisions them (the
      // `provisionAdmin` Function, or an owner-run script).
      await _writeProfileBestEffort((repo) => repo.createProfile(stored));
      return stored;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        throw StateError('An account with this email already exists.');
      }
      throw ArgumentError('Could not create the account. Please try again.');
    } finally {
      if (_secondaryAuthOverride == null) {
        try {
          await secondary.app.delete();
        } catch (_) {
          // Cleanup only; a leaked secondary app is harmless.
        }
      }
    }
  }

  Future<FirebaseAuth> _createSecondaryAuth() async {
    final app = await Firebase.initializeApp(
      name:
          'foodlink-admin-create-'
          '${DateTime.now().millisecondsSinceEpoch}',
      options: DefaultFirebaseOptions.currentPlatform,
    );
    return FirebaseAuth.instanceFor(app: app);
  }

  /// Maps a Firebase sign-in failure to the app's error shapes. A wrong
  /// password and an unknown email fail with the same generic message
  /// (FR-09: no existence leak). Firebase's email-enumeration
  /// protection already returns `invalid-credential` for both; the
  /// older codes are mapped the same way in case it is ever off.
  ArgumentError _mapLoginError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'invalid-login-credentials':
      case 'user-not-found':
      case 'wrong-password':
        return ArgumentError('Incorrect email or password.');
      case 'user-disabled':
        return ArgumentError('This account is suspended.');
      case 'too-many-requests':
        return ArgumentError(
          'Too many sign-in attempts. Please try again later.',
        );
      case 'network-request-failed':
        return ArgumentError(
          'No connection. Please check your network and try again.',
        );
      case 'invalid-email':
        return AccountFieldError(
          AccountField.email,
          'Please enter a valid email address.',
        );
      case 'operation-not-allowed':
        return ArgumentError(
          'Email/password sign-in is not available. '
          'Please contact support.',
        );
      default:
        return ArgumentError('You could not be signed in. Please try again.');
    }
  }

  /// Maps a Firebase registration failure to the app's error shapes.
  ArgumentError _mapRegisterError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return AccountFieldError(
          AccountField.email,
          AuthRepository.duplicateEmailMessage,
        );
      case 'invalid-email':
        return AccountFieldError(
          AccountField.email,
          'Please enter a valid email address.',
        );
      case 'weak-password':
        return AccountFieldError(
          AccountField.password,
          'Password must be at least 6 characters with a letter and '
          'a number.',
        );
      case 'operation-not-allowed':
        return ArgumentError(
          'Email/password registration is not available. '
          'Please contact support.',
        );
      case 'network-request-failed':
        return ArgumentError(
          'No connection. Please check your network and try again.',
        );
      default:
        return ArgumentError(
          'Your account could not be created. Please try again.',
        );
    }
  }

  /// Maps a Firebase verification-email failure to the app's error
  /// shapes.
  ArgumentError _mapVerificationError(FirebaseAuthException e) {
    switch (e.code) {
      case 'too-many-requests':
        return ArgumentError(
          'Too many verification emails. Please try again later.',
        );
      case 'network-request-failed':
        return ArgumentError(
          'No connection. Please check your network and try again.',
        );
      default:
        return ArgumentError(
          'The verification email could not be sent. Please try again.',
        );
    }
  }

  /// Maps a Firebase password-reset failure to the app's error shapes.
  /// `user-not-found` never reaches here — it is swallowed in
  /// [sendPasswordResetEmail] so the response cannot reveal whether
  /// the email is registered (FR-09).
  ArgumentError _mapResetError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return AccountFieldError(
          AccountField.email,
          'Please enter a valid email address.',
        );
      case 'too-many-requests':
        return ArgumentError('Too many reset emails. Please try again later.');
      case 'network-request-failed':
        return ArgumentError(
          'No connection. Please check your network and try again.',
        );
      default:
        return ArgumentError(
          'The reset email could not be sent. Please try again.',
        );
    }
  }
}
