import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../core/strings/account_strings.dart';
import '../firebase_options.dart';
import '../models/user_model.dart';
import '../models/user_role.dart';
import 'auth_repository.dart';
import 'profile_repository.dart';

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
/// Spark free-plan redesign (no Cloud Functions): profiles persist
/// in Firestore ([ProfileRepository]) and `users/{uid}.role` is the
/// role source of truth. [register] creates the Auth user, writes
/// the account's own Donor/NGO profile document directly
/// (`firestore.rules` allows exactly that create, never `Admin`),
/// then re-reads the document for the session profile. [login] and
/// a restored session resolve the profile from the document; a
/// legacy role-less shell whose registered role can be inferred
/// (NGO shell, or donor type with no NGO shell) is completed
/// client-side the same way, while an ambiguous shell — an
/// owner-provisioned Admin shell looks like that — stays
/// provisioning-pending and is never auto-completed as Donor/NGO.
/// A malformed document fails closed and a suspended document
/// cannot sign in. `emailVerified` comes from the Firebase Auth
/// user only; it is never stored in or read from Firestore.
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
  /// Firestore profile store (tests inject a fake-backed one). All
  /// default to the real Firebase instances, resolved lazily.
  FirebaseAuthRepository({
    FirebaseAuth? auth,
    FirebaseAuth? secondaryAuth,
    ProfileRepository? profiles,
  }) : _authOverride = auth,
       _secondaryAuthOverride = secondaryAuth,
       _profilesOverride = profiles,
       _profiles = <String, UserModel>{};

  final FirebaseAuth? _authOverride;
  final FirebaseAuth? _secondaryAuthOverride;
  final ProfileRepository? _profilesOverride;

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

  /// The one shared [authStateChanges] stream (Phase 4
  /// performance), built on first access and reused for the
  /// repository's lifetime.
  Stream<UserModel?>? _authStateChanges;

  /// Broadcast hub every listener of [_authStateChanges] is fed
  /// from, plus the last event it carried. The upstream merged
  /// stream (Firebase leg + local leg) is subscribed exactly
  /// once, on the first listen, so the auth gate and DonorState
  /// no longer each start their own Firebase leg — on a cold
  /// start that meant the restored profile (and, for an admin,
  /// the user directory) was resolved twice, once per listener.
  final StreamController<UserModel?> _sharedAuthChanges =
      StreamController<UserModel?>.broadcast();
  bool _sharedAuthStarted = false;
  UserModel? _lastAuthEvent;
  bool _hasAuthEvent = false;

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
    //
    // The merged stream is built and subscribed once (see
    // [_sharedAuthChanges]); every listener shares that single
    // resolution. A listener that arrives after the first event
    // (the gate subscribing after DonorState, or a gate rebuild)
    // is replayed the latest session immediately, then follows
    // live changes — the same first event the Firebase leg would
    // have produced for a fresh subscription.
    return _authStateChanges ??= Stream<UserModel?>.multi((listener) {
      _startSharedAuthChanges();
      if (_hasAuthEvent) listener.add(_lastAuthEvent);
      final sub = _sharedAuthChanges.stream.listen(
        listener.add,
        onError: listener.addError,
      );
      listener.onCancel = () => sub.cancel();
    });
  }

  /// Subscribes the single upstream merged stream feeding
  /// [_sharedAuthChanges]. Runs on the first listen only; the
  /// subscription lives for the repository's lifetime (the app
  /// session), so a listener leaving and returning never
  /// re-resolves the profile.
  void _startSharedAuthChanges() {
    if (_sharedAuthStarted) return;
    _sharedAuthStarted = true;
    final upstream = Firebase.apps.isEmpty
        ? _mergeStreams(
            Stream<UserModel?>.value(_currentUser),
            _localChanges.stream,
          ).distinct()
        : _mergeStreams(_firebaseLeg(), _localChanges.stream).distinct();
    upstream.listen((user) {
      _lastAuthEvent = user;
      _hasAuthEvent = true;
      _sharedAuthChanges.add(user);
    }, onError: _sharedAuthChanges.addError);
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
            controller.add(_withAuthEmailVerified(cached, fbUser));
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
  UserModel _withAuthEmailVerified(UserModel profile, User fbUser) {
    if (profile.emailVerified == fbUser.emailVerified) return profile;
    final synced = profile.copyWith(emailVerified: fbUser.emailVerified);
    _profiles[fbUser.uid] = synced;
    return synced;
  }

  /// Resolves a restored Firebase session (cold start) from the
  /// Firestore profile document.
  ///
  /// * Legacy role-less shell with an inferable registered role:
  ///   completed client-side (see [_attemptClientCompletion]) and
  ///   resolved to the completed document.
  /// * No document, or an ambiguous shell (empty donor type, no
  ///   NGO shell — possibly an owner-provisioned Admin): a
  ///   provisioning-pending profile. The gate shows its
  ///   pending-setup screen — no dashboard — and "Check again"
  ///   retries; the account is never auto-completed as Donor/NGO.
  /// * Malformed document (a role value is present but the
  ///   document does not parse): a minimal profile with no role
  ///   (`role: ''`, not pending). The gate treats that as
  ///   unresolvable — it ends the session and shows its error
  ///   screen instead of silently bouncing to Welcome. The profile
  ///   is not cached.
  /// * Suspended document: the session is ended here (local session
  ///   cleared, Firebase sign-out best effort) and null is returned,
  ///   so no dashboard is ever shown for a suspended account. The
  ///   next sign-in reports the suspension precisely (see [login]).
  /// * Valid document: the resolved profile, cached for the
  ///   session. An admin session also loads the user directory.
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
      if (shell?.requestedRole == null) return pending;
      // Legacy shell with a known registered role: complete it
      // now instead of parking the account on the pending screen.
      final completed = await _attemptClientCompletion(fbUser, pending);
      if (completed.status == AccountStatus.suspended) {
        _profiles.remove(fbUser.uid);
        _setCurrentUser(null);
        await _signOutBestEffort();
        return null;
      }
      return completed;
    }
    if (resolved.status == AccountStatus.suspended) {
      if (_auth.currentUser?.uid == fbUser.uid) {
        _setCurrentUser(null);
        await _signOutBestEffort();
      }
      return null;
    }
    _profiles[fbUser.uid] = resolved;
    _currentUser = resolved;
    await _loadAdminDirectory(resolved);
    return resolved;
  }

  /// A provisioning-pending profile for [fbUser]: the requested
  /// role and client fields come from the registration [shell]
  /// when one exists. Without a shell — or with an ambiguous one —
  /// the role is unknown (`''`): the gate still shows the pending
  /// screen (never a dashboard) and "Check again" re-reads the
  /// document, but nothing is completed until a document with a
  /// role exists (owner provisioning for an Admin).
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

  /// Attempts client-side completion for a provisioning-pending
  /// [pending] session whose registered role is known (Donor/NGO
  /// from the registration form or inferred from a legacy shell):
  /// writes/completes the profile document via
  /// [ProfileRepository.createProfile], then re-reads it. Returns
  /// the resolved profile on success (cached and emitted as the
  /// session), or [pending] unchanged when completion cannot land
  /// yet — no Firestore in this process, no known role (ambiguous
  /// shell: never auto-completed), or the write/read failed. The
  /// gate's "Check again" retries the same path. Never throws and
  /// never grants a role locally: the resolved profile comes from
  /// the document or not at all.
  Future<UserModel> _attemptClientCompletion(
    User fbUser,
    UserModel pending,
  ) async {
    final repo = _profileRepo;
    if (repo == null ||
        (pending.role != 'Donor' && pending.role != 'NGO') ||
        pending.name.trim().isEmpty) {
      return pending;
    }
    try {
      await repo.createProfile(pending.copyWith(provisioningPending: false));
    } catch (_) {
      return pending;
    }
    final resolved = await repo.fetchProfile(
      fbUser.uid,
      emailVerified: fbUser.emailVerified,
    );
    if (resolved == null) return pending;
    _profiles[fbUser.uid] = resolved;
    if (_auth.currentUser?.uid == fbUser.uid) {
      _setCurrentUser(resolved);
    }
    return resolved;
  }

  /// Loads every account profile into the session cache for an
  /// admin session, so the admin screens (which read [users])
  /// show real accounts instead of only whoever signed in on this
  /// device. Rules allow an active Admin to read each profile
  /// document; for anyone else this is a no-op. Best effort: a
  /// failed directory read must not break the admin's sign-in —
  /// the directory reloads on the next refresh. The admin's own
  /// record (with its Auth email-verification flag) is never
  /// overwritten by the listed copy.
  Future<void> _loadAdminDirectory(UserModel admin) async {
    if (admin.role != 'Admin' || admin.status != AccountStatus.active) {
      return;
    }
    final repo = _profileRepo;
    if (repo == null) return;
    try {
      final all = await repo.fetchAllProfiles();
      for (final profile in all) {
        if (profile.id != admin.id) _profiles[profile.id] = profile;
      }
      _profiles[admin.id] = admin;
    } catch (_) {
      // Best effort only — see above.
    }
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
      donorType: donorType,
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
      // An NGO document carries an empty donor type; that is also
      // how a later sign-in tells a legacy NGO shell from a donor
      // shell when completing it (see ProvisioningShell).
      donorType: role == UserRole.ngo ? '' : (donorType?.trim() ?? 'Household'),
      emailVerified: fbUser.emailVerified,
      provisioningPending: true,
    );
    _profiles[fbUser.uid] = user;
    // No session emission yet: completion below emits the resolved
    // profile (or the pending one if the write could not land),
    // so the gate never flashes the pending screen on a normal
    // registration.
    _currentUser = user;
    // Write the account's own profile document (full Donor/NGO
    // registration document; rules allow exactly this create),
    // then re-read it for the session profile. If the write or
    // re-read fails, the session stays provisioning-pending and
    // the gate's "Check again" retries the same completion —
    // registration itself never fails here, because the Auth
    // account already exists either way.
    final provisioned = await _attemptClientCompletion(fbUser, user);
    if (provisioned.provisioningPending) {
      _setCurrentUser(provisioned);
    }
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
    // verification email goes out with the registration. The
    // account already exists at this point, so a send failure must
    // not fail the registration — but it is recorded and surfaced
    // on the verification screen (never claimed as sent), where
    // the resend action can retry it.
    try {
      await fbUser.sendEmailVerification();
      _verificationSendFailure = null;
    } on FirebaseAuthException catch (e) {
      _verificationSendFailure =
          '${AccountStrings.verificationSendFailedOnRegister} '
          '(${_mapVerificationError(e).message})';
    } catch (_) {
      _verificationSendFailure =
          AccountStrings.verificationSendFailedOnRegister;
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
    // it, and the role comes from the document.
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
      // * Registered but role not written yet (a legacy shell, or
      //   no document): NOT a dead end. Establish the
      //   provisioning-pending session and attempt client-side
      //   completion when the shell establishes the registered
      //   role; an ambiguous shell (possibly an Admin awaiting
      //   owner provisioning) is never auto-completed, and the
      //   gate's "Check again" retries.
      // * Malformed document (a role value is present but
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
        // nothing to complete against (Phase 1 behaviour).
        await _signOutBestEffort();
        throw ArgumentError(
          'We couldn\'t find your account profile on this device. '
          'Please register again.',
        );
      }
      final pending = _pendingProfile(fbUser, shell);
      _profiles[fbUser.uid] = pending;
      // Emit only the outcome (resolved or still pending), so a
      // legacy-shell completion does not flash the pending screen.
      _currentUser = pending;
      final provisioned = await _attemptClientCompletion(fbUser, pending);
      if (provisioned.provisioningPending) {
        _setCurrentUser(provisioned);
      }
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
    // A fresh sign-in is not a registration: no stale send failure.
    _verificationSendFailure = null;
    _setCurrentUser(profile);
    // An admin session loads the full user directory so the
    // admin screens list real accounts (best effort).
    await _loadAdminDirectory(profile);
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

  /// Session-record snapshots taken by [updateTrustedFields],
  /// keyed by UID, so a durable persist that fails can roll the
  /// session record back to the pre-decision values instead of
  /// showing a decision that never landed in Firestore.
  final Map<String, UserModel> _preTrustedChange = <String, UserModel>{};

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
      return _withAuthEmailVerified(cached, fbUser);
    }
    return repo.fetchProfile(fbUser.uid, emailVerified: fbUser.emailVerified);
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
    _preTrustedChange.clear();
    _verificationSendFailure = null;
    _setCurrentUser(null);
  }

  String? _verificationSendFailure;

  @override
  String? get verificationSendFailure => _verificationSendFailure;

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
      _verificationSendFailure = null;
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
    try {
      await fbUser.reload();
    } on FirebaseAuthException catch (e) {
      // Mapped (throttling / network / disabled) so the
      // verification screen can show why the check failed instead
      // of a raw platform error.
      throw _mapVerificationError(e);
    }
    // `reload()` refreshes the user in place; re-read it for the
    // current verification flag.
    final fresh = _auth.currentUser;
    // Force-refresh the ID token too: Firestore rules read the
    // token's `email_verified` claim, and `reload()` alone leaves
    // the cached token (up to an hour old) claiming unverified —
    // the gate would open on the fresh flag while every protected
    // query is still denied (Admin dashboard load error).
    if (fresh != null) {
      try {
        await fresh.getIdToken(true);
      } on FirebaseAuthException catch (e) {
        throw _mapVerificationError(e);
      }
    }
    if (fresh == null) return null;
    // Re-read the profile document as well, so a role written
    // since sign-in (owner provisioning for an Admin) or an admin
    // decision made elsewhere reaches the session without a
    // re-login; the document wins. An explicitly suspended
    // document ends the session here; a missing document (which a
    // read failure also produces) does not, so a network blip
    // cannot sign the user out. `emailVerified` comes from the
    // reloaded Auth user only.
    final repo = _profileRepo;
    final docProfile = repo == null
        ? null
        : await repo.fetchProfile(
            fresh.uid,
            emailVerified: fresh.emailVerified,
          );
    if (docProfile != null && docProfile.status == AccountStatus.suspended) {
      _profiles.remove(fresh.uid);
      _preTrustedChange.remove(fresh.uid);
      _setCurrentUser(null);
      await _signOutBestEffort();
      return null;
    }
    final profile = _profiles[fresh.uid];
    if (docProfile == null && profile != null && profile.provisioningPending) {
      // The gate's "Check again" on the pending-setup screen:
      // retry client-side completion, not just the document
      // re-read. A shell that has appeared since sign-in may now
      // establish the registered role; an ambiguous shell still
      // completes nothing. A failed attempt leaves the pending
      // session exactly as it was — retryable, never a dead end.
      var pending = _withAuthEmailVerified(profile, fresh);
      if (pending.role.isEmpty && repo != null) {
        final shell = await repo.fetchProvisioningShell(fresh.uid);
        if (shell != null &&
            !shell.hasTrustedRole &&
            shell.requestedRole != null) {
          pending = _pendingProfile(fresh, shell);
        }
      }
      _profiles[fresh.uid] = pending;
      final provisioned = await _attemptClientCompletion(fresh, pending);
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
        // reach the session (the gate/guard read it).
        _setCurrentUser(provisioned);
      }
      return provisioned;
    }
    final UserModel updated;
    if (docProfile != null) {
      updated = docProfile;
      // Keep the admin user directory current too.
      await _loadAdminDirectory(updated);
    } else if (profile != null) {
      updated = _withAuthEmailVerified(profile, fresh);
    } else {
      // Restored session with no local profile: report the live flag
      // without changing the session — the gate already fails such
      // sessions closed.
      return _minimalProfile(fresh);
    }
    if (profile != null && _sameProfile(profile, updated)) return profile;
    _profiles[fresh.uid] = updated;
    // Emit so the gate, the verification screen and the NGO request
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
    // Status/verification changes require an active admin,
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
    // Snapshot for rollback if the durable persist fails (see
    // [_preTrustedChange]); the workflow calls persistAccountStatus
    // / persistNgoVerification immediately after this.
    _preTrustedChange[user.id] = existing;
    _profiles[user.id] = user;
    if (_currentUser?.id == user.id) {
      _setCurrentUser(user);
    }
    return user;
  }

  @override
  Future<void> persistAccountStatus(
    UserModel user, {
    required String reason,
  }) async {
    final actor = _currentUser;
    final repo = _profileRepo;
    if (actor == null ||
        actor.role != 'Admin' ||
        actor.status != AccountStatus.active ||
        repo == null) {
      _rollbackTrustedChange(user);
      throw StateError(
        'Only an administrator can change account status or '
        'verification.',
      );
    }
    try {
      await repo.adminSetAccountStatus(
        user.id,
        user.status,
        actorUid: actor.id,
        reason: reason,
      );
      _preTrustedChange.remove(user.id);
    } catch (_) {
      _rollbackTrustedChange(user);
      rethrow;
    }
  }

  @override
  Future<void> persistNgoVerification(
    UserModel user, {
    required String reason,
    required bool adminDecision,
  }) async {
    final actor = _currentUser;
    final repo = _profileRepo;
    final allowed =
        actor != null &&
        repo != null &&
        (adminDecision
            ? actor.role == 'Admin' && actor.status == AccountStatus.active
            : actor.id == user.id &&
                  actor.role == 'NGO' &&
                  user.verificationStatus == NgoVerificationStatus.pending);
    if (!allowed) {
      _rollbackTrustedChange(user);
      throw StateError(
        'Only an administrator can change account status or '
        'verification.',
      );
    }
    try {
      if (adminDecision) {
        await repo.adminSetNgoVerification(
          user.id,
          user.verificationStatus,
          actorUid: actor.id,
          reason: reason,
        );
      } else {
        await repo.submitNgoVerification(user.id);
      }
      _preTrustedChange.remove(user.id);
    } catch (_) {
      _rollbackTrustedChange(user);
      rethrow;
    }
  }

  /// Restores the session record snapshot taken by
  /// [updateTrustedFields] after a failed durable persist, so the
  /// app never shows a status/verification decision that did not
  /// land in Firestore. A newer change to the same record (the
  /// cached record no longer matches [attempted]) is left alone.
  void _rollbackTrustedChange(UserModel attempted) {
    final previous = _preTrustedChange.remove(attempted.id);
    if (previous == null) return;
    final cached = _profiles[attempted.id];
    if (cached == null ||
        cached.status != attempted.status ||
        cached.verificationStatus != attempted.verificationStatus) {
      return;
    }
    _profiles[attempted.id] = previous;
    if (_currentUser?.id == attempted.id) {
      _setCurrentUser(previous);
    }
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
    // DEC-06: this path is owner provisioning support, never a
    // public registration route. Only a signed-in active admin
    // may call it and inputs are validated. An Admin account gets
    // no client-written document at all — the owner creates its
    // `users/{uid}` document (role Admin) outside the app — so the
    // session cache never grants Admin by itself.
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
        donorType: user.role == 'Donor' ? user.donorType : '',
      );
      _profiles[fbUser.uid] = stored;
      if (user.role != 'Admin') {
        // Donor/NGO: attempt the profile document. Rules only
        // allow an account to create its OWN document, so in
        // production this write is denied and the new account
        // stays provisioning-pending until the owner creates its
        // document (or the person self-registers instead); the
        // attempt keeps the session record and document coherent
        // wherever the write is allowed.
        await _writeProfileBestEffort((repo) => repo.createProfile(stored));
      }
      // Admin: no document is written here. A sign-in before the
      // owner creates the Admin document finds no shell, stays
      // provisioning-pending with no inferred role, and is never
      // auto-completed as Donor/NGO (DEC-06).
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
      case 'invalid-email':
        return ArgumentError(
          'The email address on this account is not valid, so a '
          'verification email cannot be sent to it. Please sign out '
          'and register with a valid email address.',
        );
      case 'user-disabled':
        return ArgumentError('This account is suspended.');
      case 'requires-recent-login':
        return ArgumentError(
          'Please sign out and sign in again, then resend the '
          'verification email.',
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
