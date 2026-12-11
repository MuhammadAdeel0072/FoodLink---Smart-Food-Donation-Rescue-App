import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_options.dart';
import '../models/user_model.dart';
import '../models/user_role.dart';
import 'auth_repository.dart';
import 'sample_users.dart';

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
/// The demo preview ([loginAsSampleDonor]/[loginAsSampleNgo]/
/// [loginAsSampleAdmin]) is local in this implementation too: it signs
/// in to a seeded sample profile with no credential check and never
/// touches Firebase, preserving the DEC-18 interim demo entry. Its
/// removal belongs to Phase 5.
///
/// The constructor never touches Firebase, so constructing the
/// repository is safe before Firebase is initialized (for example in
/// widget tests that pump the app without `main()`). Every method that
/// needs Firebase reaches it lazily through [_auth].
class FirebaseAuthRepository implements AuthRepository {
  /// [auth] is the Firebase Auth instance to use (tests inject the
  /// fake-platform instance); [secondaryAuth] is the Auth instance
  /// used for admin creation (see [addUser]). Both default to the real
  /// Firebase instances.
  FirebaseAuthRepository({FirebaseAuth? auth, FirebaseAuth? secondaryAuth})
    : _authOverride = auth,
      _secondaryAuthOverride = secondaryAuth,
      _profiles = <String, UserModel>{
        for (final user in sampleUsers) user.id: user,
      };

  final FirebaseAuth? _authOverride;
  final FirebaseAuth? _secondaryAuthOverride;

  /// Profiles known in this session: the seeded sample accounts plus
  /// accounts registered (or added) in this session, keyed by user ID.
  final Map<String, UserModel> _profiles;

  UserModel? _currentUser;

  /// Local session changes (sign-in, registration, demo sign-in,
  /// sign-out, profile updates). The auth gate must see these even
  /// though they never touch Firebase — a demo-preview sign-in, for
  /// example, is local-only and the Firebase session stream stays
  /// silent for it.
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
    // * local cache changes — the only signal for demo-preview and
    //   other local-only sign-ins, which never touch Firebase.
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
    return _mergeStreams(
      _auth.authStateChanges().map(_fromFirebaseUser),
      _localChanges.stream,
    ).distinct();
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
        subSecond = second.listen(
          controller.add,
          onError: controller.addError,
        );
      },
      onCancel: () async {
        await subFirst?.cancel();
        await subSecond?.cancel();
      },
    );
    return controller.stream;
  }

  /// Maps a Firebase user to the app's [UserModel]. A profile created in
  /// this session is returned as stored; a restored session with no
  /// local profile (Phase 1: profiles are session-only) yields a minimal
  /// profile with no role, so no role-gated UI treats it as a role.
  /// Role resolution for restored sessions lands in Phase 4. The
  /// verification flag is always read from the Firebase user itself
  /// (Phase 3), so a stored profile is re-synced to it here.
  UserModel? _fromFirebaseUser(User? user) {
    if (user == null) return null;
    final profile = _profiles[user.uid];
    if (profile != null) {
      if (profile.emailVerified == user.emailVerified) return profile;
      final synced = profile.copyWith(emailVerified: user.emailVerified);
      _profiles[user.uid] = synced;
      return synced;
    }
    return UserModel(
      id: user.uid,
      name: user.displayName ?? '',
      email: user.email ?? '',
      phone: '',
      role: '',
      emailVerified: user.emailVerified,
    );
  }

  @override
  Future<UserModel> register({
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
    if (_profiles.values.any(
      (u) => u.email.toLowerCase() == cleanEmail,
    )) {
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
      donorType: donorType ?? 'Household',
    );
    _profiles[fbUser.uid] = user;
    _setCurrentUser(user);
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
    return user;
  }

  @override
  Future<UserModel> login({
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
    final profile = _profiles[fbUser.uid];
    if (profile == null) {
      // The Firebase credential is valid, but the app's profile for
      // this account was created in an earlier session and is not on
      // this device (Phase 1: profiles are session-only; Phase 4
      // persists them in Firestore). Fail closed rather than guess a
      // role, and end the Firebase session we just opened.
      await _signOutBestEffort();
      throw ArgumentError(
        'We couldn\'t find your account profile on this device. '
        'Please register again.',
      );
    }
    if (profile.status == AccountStatus.suspended) {
      await _signOutBestEffort();
      throw ArgumentError('This account is suspended.');
    }
    // Phase 3: the verification flag is read from the Firebase user,
    // so a verification completed since the profile was stored is
    // visible immediately after sign-in.
    final synced = profile.emailVerified == fbUser.emailVerified
        ? profile
        : profile.copyWith(emailVerified: fbUser.emailVerified);
    if (!identical(synced, profile)) _profiles[fbUser.uid] = synced;
    _setCurrentUser(synced);
    return synced;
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

  UserModel _loginAsSample(String id) {
    // Looked up by the seeded ID. The user-facing Demo preview
    // (DonorState.startDemoPreview) additionally refuses any account
    // that is not flagged as a sample account, so it can never open a
    // registered account.
    final user = _profiles[id];
    if (user == null) {
      throw StateError('The demo preview is not available.');
    }
    // No suspension check here on purpose: tests use these to put a
    // suspended session in place and prove the state guards reject it.
    // The user-facing Demo preview checks suspension itself
    // (DonorState.startDemoPreview).
    _setCurrentUser(user);
    return user;
  }

  @override
  UserModel loginAsSampleDonor() => _loginAsSample('donor-1');

  @override
  UserModel loginAsSampleNgo() => _loginAsSample('ngo-iqtedar');

  @override
  UserModel loginAsSampleAdmin() => _loginAsSample('admin-1');

  @override
  Future<void> logout() async {
    _setCurrentUser(null);
    // No Firebase app in this process (for example widget tests that
    // pump the app without main()): there is no Firebase session to
    // end. In the real app Firebase is always initialized in main()
    // before anything runs, so this never skips a real sign-out.
    if (Firebase.apps.isEmpty) return;
    await _auth.signOut();
  }

  @override
  Future<void> sendEmailVerification() async {
    // The Firebase user is the authority here, not the cached
    // profile: a demo-preview session never has a Firebase user.
    final fbUser = _auth.currentUser;
    if (fbUser == null) {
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
    final profile = _profiles[fresh.uid];
    if (profile == null) {
      // Restored session with no local profile (Phase 1 profiles are
      // session-only): report the live flag without changing the
      // session — the gate already fails such sessions closed.
      return _fromFirebaseUser(fresh);
    }
    if (profile.emailVerified == fresh.emailVerified) return profile;
    final updated = profile.copyWith(emailVerified: fresh.emailVerified);
    _profiles[fresh.uid] = updated;
    // Emit so the gate, the verification banner and the NGO request
    // guard see the new flag without a re-login. This never signs
    // the user out: the session is untouched.
    _setCurrentUser(updated);
    return updated;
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
    return updated;
  }

  @override
  UserModel updateUser(UserModel user) {
    final existing = _profiles[user.id];
    if (existing == null) {
      throw StateError('User not found.');
    }
    AuthRepository.checkUpdateAllowed(existing: existing, updated: user);
    _profiles[user.id] = user;
    if (_currentUser?.id == user.id) {
      _setCurrentUser(user);
    }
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
    return updated;
  }

  @override
  Future<UserModel> addUser(UserModel user, {required String password}) async {
    final cleanEmail = user.email.trim().toLowerCase();
    if (_profiles.values.any(
      (u) => u.email.toLowerCase() == cleanEmail,
    )) {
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
      final stored = user.copyWith(id: fbUser.uid, email: cleanEmail);
      _profiles[fbUser.uid] = stored;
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
      name: 'foodlink-admin-create-'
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
        return ArgumentError(
          'Too many reset emails. Please try again later.',
        );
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
