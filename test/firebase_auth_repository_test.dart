import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/repositories/auth_repository.dart';
import 'package:foodlink/repositories/firebase_auth_repository.dart';
import 'package:foodlink/repositories/profile_repository.dart';
import 'package:foodlink/state/donor_state.dart';

/// Minimal fake Firebase platform: records `initializeApp` calls and
/// serves the created app back. It never touches a network, a method
/// channel, or a real Firebase project.
class _FakeFirebasePlatform extends FirebasePlatform {
  final List<FirebaseAppPlatform> _apps = [];

  @override
  List<FirebaseAppPlatform> get apps => List.unmodifiable(_apps);

  @override
  Future<FirebaseAppPlatform> initializeApp({
    String? name,
    FirebaseOptions? options,
  }) async {
    final app = FirebaseAppPlatform(name ?? defaultFirebaseAppName, options!);
    _apps.add(app);
    return app;
  }

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) {
    return _apps.firstWhere((app) => app.name == name);
  }
}

/// One fake Firebase Auth user: credentials plus the profile fields the
/// platform layer knows about.
class _FakeAuthRecord {
  _FakeAuthRecord({
    required this.uid,
    required this.email,
    required this.password,
  });

  final String uid;
  final String email;
  final String password;
  String? displayName;
  bool disabled = false;

  /// Whether the user has verified this email (Phase 3). Tests flip
  /// it through [ _FakeFirebaseAuthPlatform.setEmailVerified] to
  /// simulate the user clicking the link in a real inbox.
  bool emailVerified = false;
}

class _FakeMultiFactor extends MultiFactorPlatform {
  _FakeMultiFactor(super.auth);
}

/// A [UserPlatform] backed by a [_FakeAuthRecord]. Only the profile
/// surface the repository uses is implemented.
class _FakeUserPlatform extends UserPlatform {
  _FakeUserPlatform(
    FirebaseAuthPlatform auth,
    InternalUserDetails details,
    this._record,
  ) : _details = details,
      _displayName = details.userInfo.displayName,
      super(auth, _FakeMultiFactor(auth), details);

  final InternalUserDetails _details;
  final _FakeAuthRecord _record;
  String? _displayName;

  @override
  String? get displayName => _displayName;

  @override
  Future<void> updateProfile(Map<String, String?> profile) async {
    final name = profile['displayName'];
    if (name != null) {
      _displayName = name;
      _details.userInfo.displayName = name;
    }
  }

  @override
  Future<String?> getIdToken(bool forceRefresh) async {
    (auth as _FakeFirebaseAuthPlatform).idTokenRequests.add(forceRefresh);
    return 'fake-id-token';
  }

  @override
  Future<void> reload() async {
    // The record is the server state: re-read the verification flag
    // from it, mirroring a real reload from Firebase.
    _details.userInfo.isEmailVerified = _record.emailVerified;
  }

  @override
  Future<void> sendEmailVerification([
    ActionCodeSettings? actionCodeSettings,
  ]) async {
    final platform = auth as _FakeFirebaseAuthPlatform;
    final forced = platform.throwNextVerificationCode;
    platform.throwNextVerificationCode = null;
    if (forced != null) {
      // ignore: invalid_use_of_protected_member — a test fake
      // simulating the platform layer, which constructs this exception
      // the same way.
      throw FirebaseAuthException(code: forced);
    }
    platform.verificationEmailsSent.add(_record.email);
  }
}

/// Concrete [UserCredentialPlatform] for the fake platform to return.
class _FakeUserCredentialPlatform extends UserCredentialPlatform {
  _FakeUserCredentialPlatform({required super.auth, super.user});
}

/// In-memory fake Firebase Auth platform: no network, no method
/// channel, no real project. [throwNextCode] forces the next
/// create/sign-in call to fail with that [FirebaseAuthException] code,
/// so the repository's error mapping can be driven code by code.
class _FakeFirebaseAuthPlatform extends FirebaseAuthPlatform {
  final Map<String, _FakeAuthRecord> _byEmail = {};
  final Map<String, _FakeAuthRecord> _byUid = {};
  UserPlatform? _currentUser;
  final StreamController<UserPlatform?> _changes =
      StreamController<UserPlatform?>.broadcast();
  int _uidSeq = 0;

  /// Set by a test to force the next create/sign-in failure.
  String? throwNextCode;

  /// Set by a test to force the next verification-email send to fail.
  String? throwNextVerificationCode;

  /// Set by a test to force the next password-reset send to fail.
  String? throwNextResetCode;

  /// Emails a verification email was "sent" to, in order (Phase 3).
  final List<String> verificationEmailsSent = <String>[];

  /// Emails a password-reset email was "sent" to, in order (Phase 3).
  final List<String> passwordResetEmailsSent = <String>[];

  /// Every getIdToken forceRefresh flag, in order: provisioning
  /// must force a refresh so the mirrored role claim applies.
  final List<bool> idTokenRequests = <bool>[];

  /// Simulates the user clicking the verification link in a real
  /// inbox: flips the server-side flag, which the repository only
  /// sees after a `reload()` (see `refreshCurrentUser`).
  void setEmailVerified(String email, bool verified) {
    final record = _byEmail[email.trim().toLowerCase()];
    if (record != null) record.emailVerified = verified;
  }

  void reset() {
    _byEmail.clear();
    _byUid.clear();
    _currentUser = null;
    throwNextCode = null;
    throwNextVerificationCode = null;
    throwNextResetCode = null;
    verificationEmailsSent.clear();
    passwordResetEmailsSent.clear();
    idTokenRequests.clear();
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;

  @override
  UserPlatform? get currentUser => _currentUser;

  @override
  Stream<UserPlatform?> authStateChanges() => _changes.stream;

  void _setCurrentUser(UserPlatform? user) {
    _currentUser = user;
    // Real Firebase delivers auth-state changes asynchronously (native
    // layer → method channel); deferring the emission mirrors that, so
    // a profile stored right after sign-in is visible to the mapper.
    scheduleMicrotask(() => _changes.add(user));
  }

  UserPlatform _platformUserFor(_FakeAuthRecord record) {
    return _FakeUserPlatform(
      this,
      InternalUserDetails(
        userInfo: InternalUserInfo(
          uid: record.uid,
          email: record.email,
          displayName: record.displayName,
          isAnonymous: false,
          isEmailVerified: record.emailVerified,
        ),
        providerData: const [],
      ),
      record,
    );
  }

  @override
  Future<void> sendPasswordResetEmail(
    String email, [
    ActionCodeSettings? actionCodeSettings,
  ]) async {
    final forced = throwNextResetCode;
    throwNextResetCode = null;
    if (forced != null) {
      // ignore: invalid_use_of_protected_member — see _throwIfForced.
      throw FirebaseAuthException(code: forced);
    }
    final clean = email.trim().toLowerCase();
    if (!_byEmail.containsKey(clean)) {
      // Real Firebase throws `user-not-found` here when enumeration
      // protection is off; the repository must swallow it (FR-09).
      // ignore: invalid_use_of_protected_member — see _throwIfForced.
      throw FirebaseAuthException(code: 'user-not-found');
    }
    passwordResetEmailsSent.add(clean);
  }

  void _throwIfForced() {
    final code = throwNextCode;
    if (code == null) return;
    throwNextCode = null;
    // ignore: invalid_use_of_protected_member — a test fake simulating
    // the platform layer, which constructs this exception the same way.
    throw FirebaseAuthException(code: code);
  }

  @override
  Future<UserCredentialPlatform> createUserWithEmailAndPassword(
    String email,
    String password,
  ) async {
    _throwIfForced();
    final clean = email.trim().toLowerCase();
    if (_byEmail.containsKey(clean)) {
      // ignore: invalid_use_of_protected_member — see _throwIfForced.
      throw FirebaseAuthException(code: 'email-already-in-use');
    }
    if (password.length < 6) {
      // ignore: invalid_use_of_protected_member — see _throwIfForced.
      throw FirebaseAuthException(code: 'weak-password');
    }
    _uidSeq++;
    final record = _FakeAuthRecord(
      uid: 'fake-uid-$_uidSeq',
      email: clean,
      password: password,
    );
    _byEmail[clean] = record;
    _byUid[record.uid] = record;
    final user = _platformUserFor(record);
    _setCurrentUser(user);
    return _FakeUserCredentialPlatform(auth: this, user: user);
  }

  @override
  Future<UserCredentialPlatform> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    _throwIfForced();
    final clean = email.trim().toLowerCase();
    final record = _byEmail[clean];
    if (record == null || record.password != password) {
      // ignore: invalid_use_of_protected_member — see _throwIfForced.
      throw FirebaseAuthException(code: 'invalid-credential');
    }
    if (record.disabled) {
      // ignore: invalid_use_of_protected_member — see _throwIfForced.
      throw FirebaseAuthException(code: 'user-disabled');
    }
    final user = _platformUserFor(record);
    _setCurrentUser(user);
    return _FakeUserCredentialPlatform(auth: this, user: user);
  }

  @override
  Future<void> signOut() async {
    _setCurrentUser(null);
  }
}

/// ProfileRepository wrapper counting resolution reads (Phase 4
/// performance: the shared auth stream must resolve a restored
/// session once, however many listeners subscribe).
class _CountingProfileRepository implements ProfileRepository {
  _CountingProfileRepository(this._inner);

  final ProfileRepository _inner;
  int fetchProfileCalls = 0;
  int fetchAllProfilesCalls = 0;

  @override
  Future<UserModel?> fetchProfile(String uid, {required bool emailVerified}) {
    fetchProfileCalls++;
    return _inner.fetchProfile(uid, emailVerified: emailVerified);
  }

  @override
  Future<List<UserModel>> fetchAllProfiles() {
    fetchAllProfilesCalls++;
    return _inner.fetchAllProfiles();
  }

  @override
  Future<void> createProfile(UserModel user) => _inner.createProfile(user);

  @override
  Future<ProvisioningShell?> fetchProvisioningShell(String uid) =>
      _inner.fetchProvisioningShell(uid);

  @override
  Future<void> updateClientFields(UserModel user) =>
      _inner.updateClientFields(user);

  @override
  Future<void> adminSetAccountStatus(
    String uid,
    AccountStatus status, {
    required String actorUid,
    required String reason,
  }) => _inner.adminSetAccountStatus(
    uid,
    status,
    actorUid: actorUid,
    reason: reason,
  );

  @override
  Future<void> adminSetNgoVerification(
    String uid,
    NgoVerificationStatus status, {
    required String actorUid,
    required String reason,
  }) => _inner.adminSetNgoVerification(
    uid,
    status,
    actorUid: actorUid,
    reason: reason,
  );

  @override
  Future<void> submitNgoVerification(String uid) =>
      _inner.submitNgoVerification(uid);
}

void main() {
  late _FakeFirebasePlatform coreFake;
  late _FakeFirebaseAuthPlatform authFake;
  late FirebaseAuthPlatform originalAuthPlatform;
  late FakeFirebaseFirestore firestoreFake;

  setUpAll(() async {
    coreFake = _FakeFirebasePlatform();
    Firebase.delegatePackingProperty = coreFake;
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'test-api-key',
        appId: '1:1:test:fake',
        messagingSenderId: '1',
        projectId: 'foodlink-test',
      ),
    );
    originalAuthPlatform = FirebaseAuthPlatform.instance;
    authFake = _FakeFirebaseAuthPlatform();
    FirebaseAuthPlatform.instance = authFake;
  });

  tearDownAll(() {
    FirebaseAuthPlatform.instance = originalAuthPlatform;
    Firebase.delegatePackingProperty = null;
  });

  setUp(() {
    authFake.reset();
    firestoreFake = FakeFirebaseFirestore();
  });

  FirebaseAuthRepository repository() => FirebaseAuthRepository(
    auth: FirebaseAuth.instance,
    // In tests the secondary app is the same fake-backed instance; the
    // repository logic (UID mapping, creator session untouched) is what
    // is under test, not the secondary-app dance itself.
    secondaryAuth: FirebaseAuth.instance,
    // The Firestore profile store is the fake: no test touches a live
    // project, and no test needs the emulator to run.
    profiles: FirestoreProfileRepository(firestore: firestoreFake),
  );

  /// Simulates an owner write outside the app (Admin provisioning,
  /// DEC-06): merges role/status into the fake Firestore document
  /// for [uid]. Donor/NGO registration writes its own document, so
  /// only Admin setup and malformed/suspended documents need this.
  Future<void> provisionFakeProfile(
    String uid, {
    String role = 'Donor',
    String accountStatus = 'active',
  }) async {
    await firestoreFake.collection('users').doc(uid).set({
      'role': role,
      'accountStatus': accountStatus,
    }, SetOptions(merge: true));
  }

  /// Status/verification changes and addUser require a signed-in
  /// active admin. Registers an account, owner-provisions it as
  /// Admin (document write outside the app), and signs back in.
  Future<UserModel> signInFakeAdmin(
    FirebaseAuthRepository repo,
    String email,
  ) async {
    final created = await repo.register(
      name: 'Fake Admin',
      email: email,
      phone: '',
      password: 'AdminPass1',
    );
    await provisionFakeProfile(created.id, role: 'Admin');
    await repo.logout();
    return repo.login(email: email, password: 'AdminPass1');
  }

  group('FirebaseAuthRepository (fake platform)', () {
    test('registration uses the Firebase UID as the stable ID', () async {
      final repo = repository();
      final user = await repo.register(
        name: 'New Donor',
        email: 'new@foodlink.demo',
        phone: '0300-9999999',
        password: 'secret1',
      );
      expect(user.id, startsWith('fake-uid-'));
      expect(user.role, 'Donor');
      expect(user.email, 'new@foodlink.demo');
      expect(repo.currentUser?.id, user.id);
      expect(FirebaseAuth.instance.currentUser?.uid, user.id);
    });

    test('registration sets the Firebase display name', () async {
      final repo = repository();
      final user = await repo.register(
        name: 'Named Donor',
        email: 'named@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(FirebaseAuth.instance.currentUser?.displayName, 'Named Donor');
      expect(user.name, 'Named Donor');
    });

    test('login succeeds for an account registered in this session', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Returning Donor',
        email: 'back@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      // Registration wrote the full document, so the re-login
      // resolves the role from it directly.
      await repo.logout();
      final user = await repo.login(
        email: 'back@foodlink.demo',
        password: 'secret1',
      );
      expect(user.id, created.id);
      expect(user.role, 'Donor');
    });

    test('login with no profile document stays provisioning-pending, '
        'never a dashboard and never a dead end', () async {
      final repo = repository();
      // A Firebase account created outside the repository (an earlier
      // session, another device): the credential is valid, but there
      // is no profile document for it. The session is kept in the
      // provisioning-pending state (gate pending-setup screen, no
      // dashboard, retry offered) instead of the old sign-out dead
      // end; no role is guessed.
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: 'ghost@foodlink.demo',
        password: 'ghost123',
      );
      await FirebaseAuth.instance.signOut();
      final user = await repo.login(
        email: 'ghost@foodlink.demo',
        password: 'ghost123',
      );
      expect(user.provisioningPending, isTrue);
      expect(user.role, isEmpty);
      expect(repo.currentUser?.provisioningPending, isTrue);
      expect(FirebaseAuth.instance.currentUser?.uid, user.id);
    });

    test('wrong password and unknown email fail identically', () async {
      final repo = repository();
      await repo.register(
        name: 'Known',
        email: 'known@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      await repo.logout();
      for (final attempt in [
        ('known@foodlink.demo', 'wrong'),
        ('nobody@foodlink.demo', 'secret1'),
      ]) {
        await expectLater(
          repo.login(email: attempt.$1, password: attempt.$2),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              'Incorrect email or password.',
            ),
          ),
        );
      }
      expect(repo.currentUser, isNull);
    });

    test('duplicate registration is a field error without a leak', () async {
      final repo = repository();
      await repo.register(
        name: 'First',
        email: 'dup@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      await expectLater(
        repo.register(
          name: 'Second',
          email: 'dup@foodlink.demo',
          phone: '',
          password: 'secret1',
        ),
        throwsA(
          isA<AccountFieldError>()
              .having((e) => e.field, 'field', AccountField.email)
              .having(
                (e) => e.message,
                'message',
                AuthRepository.duplicateEmailMessage,
              ),
        ),
      );
    });

    test('registration validation still names the field', () async {
      final repo = repository();
      await expectLater(
        repo.register(
          name: 'Bad',
          email: 'not-an-email',
          phone: '',
          password: 'secret12',
        ),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.email,
          ),
        ),
      );
      await expectLater(
        repo.register(
          name: 'Bad',
          email: 'bad@foodlink.demo',
          phone: '',
          password: '123',
        ),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.password,
          ),
        ),
      );
      await expectLater(
        repo.register(
          name: 'Sneaky Admin',
          email: 'sneaky@foodlink.demo',
          phone: '',
          password: 'password1',
          role: UserRole.admin,
        ),
        throwsArgumentError,
      );
    });

    test('logout clears the repository session and Firebase', () async {
      final repo = repository();
      await repo.register(
        name: 'Leaving',
        email: 'leaving@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(FirebaseAuth.instance.currentUser, isNotNull);
      await repo.logout();
      expect(repo.currentUser, isNull);
      // The deferred stream emission has landed by now.
      await Future<void>.delayed(Duration.zero);
      expect(FirebaseAuth.instance.currentUser, isNull);
    });

    test('a suspended profile cannot log in', () async {
      final repo = repository();
      await signInFakeAdmin(repo, 'boss-suspend@foodlink.demo');
      final created = await repo.addUser(
        const UserModel(
          id: 'local',
          name: 'To Suspend',
          email: 'suspend@foodlink.demo',
          phone: '',
          role: 'Donor',
        ),
        password: 'Secret12',
      );
      await provisionFakeProfile(created.id);
      // A suspension goes through updateTrustedFields (updateUser
      // refuses it) and is then persisted durably.
      final suspended = created.copyWith(status: AccountStatus.suspended);
      repo.updateTrustedFields(suspended);
      await repo.persistAccountStatus(suspended, reason: 'Policy breach');
      await repo.logout();
      await expectLater(
        repo.login(email: 'suspend@foodlink.demo', password: 'Secret12'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'This account is suspended.',
          ),
        ),
      );
    });

    test('Firebase error codes map to understandable messages', () async {
      final repo = repository();
      final cases = <(String, String, Type)>[
        ('user-disabled', 'This account is suspended.', ArgumentError),
        (
          'too-many-requests',
          'Too many sign-in attempts. Please try again later.',
          ArgumentError,
        ),
        (
          'network-request-failed',
          'No connection. Please check your network and try again.',
          ArgumentError,
        ),
        (
          'operation-not-allowed',
          'Email/password sign-in is not available. Please contact support.',
          ArgumentError,
        ),
        ('user-not-found', 'Incorrect email or password.', ArgumentError),
        ('wrong-password', 'Incorrect email or password.', ArgumentError),
      ];
      for (final (code, message, _) in cases) {
        authFake.throwNextCode = code;
        await expectLater(
          repo.login(email: 'any@foodlink.demo', password: 'secret1'),
          throwsA(
            isA<ArgumentError>().having((e) => e.message, 'message', message),
          ),
        );
      }
      // Registration-side mapping: invalid email names the field, a
      // weak password names the password field, a taken email is the
      // generic duplicate message.
      authFake.throwNextCode = 'invalid-email';
      await expectLater(
        repo.register(
          name: 'Bad',
          email: 'bad@foodlink.demo',
          phone: '',
          password: 'secret1',
        ),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.email,
          ),
        ),
      );
      authFake.throwNextCode = 'weak-password';
      await expectLater(
        repo.register(
          name: 'Weak',
          email: 'weak@foodlink.demo',
          phone: '',
          password: 'secret1',
        ),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.password,
          ),
        ),
      );
      authFake.throwNextCode = 'email-already-in-use';
      await expectLater(
        repo.register(
          name: 'Taken',
          email: 'taken@foodlink.demo',
          phone: '',
          password: 'secret1',
        ),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.message,
            'message',
            AuthRepository.duplicateEmailMessage,
          ),
        ),
      );
    });

    test('authStateChanges emits sign-in and sign-out', () async {
      final repo = repository();
      final seen = <UserModel?>[];
      final sub = repo.authStateChanges.listen(seen.add);
      await repo.register(
        name: 'Stream User',
        email: 'stream@foodlink.demo',
        phone: '',
        password: 'password1',
      );
      await repo.logout();
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(seen, hasLength(2));
      expect(seen.first?.email, 'stream@foodlink.demo');
      expect(seen.first?.role, 'Donor');
      expect(seen.last, isNull);
    });

    test('authStateChanges is one shared stream: two listeners, one '
        'profile resolution, late listener replayed', () async {
      // Register through one repository instance, then build a
      // fresh one (empty session cache, as after a cold start)
      // over a counting profile store.
      final first = repository();
      await first.register(
        name: 'Shared Stream',
        email: 'shared@foodlink.demo',
        phone: '',
        password: 'SharedPass1',
      );
      await FirebaseAuth.instance.signOut();

      final counting = _CountingProfileRepository(
        FirestoreProfileRepository(firestore: firestoreFake),
      );
      final repo = FirebaseAuthRepository(
        auth: FirebaseAuth.instance,
        secondaryAuth: FirebaseAuth.instance,
        profiles: counting,
      );
      // Memoized: every access is the same broadcast stream.
      expect(identical(repo.authStateChanges, repo.authStateChanges), isTrue);

      // Gate + DonorState both subscribe before the session
      // appears; a direct platform sign-in is the restored
      // session signal the Firebase leg resolves.
      final seenA = <UserModel?>[];
      final seenB = <UserModel?>[];
      final subA = repo.authStateChanges.listen(seenA.add);
      final subB = repo.authStateChanges.listen(seenB.add);
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: 'shared@foodlink.demo',
        password: 'SharedPass1',
      );
      for (var i = 0; i < 20 && seenA.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(seenA.single?.email, 'shared@foodlink.demo');
      expect(seenB.single?.email, 'shared@foodlink.demo');
      // One resolution for both listeners (before: one Firebase
      // leg per listener, each resolving the profile).
      expect(counting.fetchProfileCalls, 1);

      // A late listener is replayed the current session
      // immediately, with no new resolution.
      final seenC = <UserModel?>[];
      final subC = repo.authStateChanges.listen(seenC.add);
      await Future<void>.delayed(Duration.zero);
      expect(seenC.single?.email, 'shared@foodlink.demo');
      expect(counting.fetchProfileCalls, 1);

      await subA.cancel();
      await subB.cancel();
      await subC.cancel();
    });

    test('no sample accounts exist in the production repository', () {
      // Phase 5 (DEC-18): the demo preview is removed; the
      // production repository starts empty and every session needs
      // a real Firebase credential check.
      final repo = repository();
      expect(repo.users, isEmpty);
      expect(repo.currentUser, isNull);
      expect(repo.getUserById('donor-1'), isNull);
      expect(repo.getUserById('admin-1'), isNull);
      expect(FirebaseAuth.instance.currentUser, isNull);
    });

    test('updateUser refuses role and email changes', () async {
      final repo = repository();
      final donor = await repo.register(
        name: 'Guard Donor',
        email: 'guard@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(
        () => repo.updateUser(
          UserModel(
            id: donor.id,
            name: donor.name,
            email: donor.email,
            phone: donor.phone,
            role: 'Admin',
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => repo.updateUser(donor.copyWith(email: 'other@foodlink.demo')),
        throwsArgumentError,
      );
      // Phase 4: account status and NGO verification status are
      // trusted fields too — updateUser refuses them; only
      // updateTrustedFields (the guarded workflow path) may change
      // them.
      expect(
        () => repo.updateUser(donor.copyWith(status: AccountStatus.suspended)),
        throwsArgumentError,
      );
      final ngo = await repo.register(
        name: 'Guard NGO',
        email: 'guardngo@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret123',
        role: UserRole.ngo,
      );
      // The registered NGO is not submitted yet, so the refused
      // change must be to a different state.
      expect(
        () => repo.updateUser(
          ngo.copyWith(verificationStatus: NgoVerificationStatus.rejected),
        ),
        throwsArgumentError,
      );
    });

    test('addUser creates an admin with a Firebase UID', () async {
      final repo = repository();
      final creator = await signInFakeAdmin(repo, 'boss-add@foodlink.demo');
      final admin = await repo.addUser(
        const UserModel(
          id: 'admin-local',
          name: 'Second Admin',
          email: 'admin2@foodlink.demo',
          phone: '0300-7777777',
          role: 'Admin',
        ),
        password: 'AdminPass1',
      );
      expect(admin.id, startsWith('fake-uid-'));
      expect(admin.id, isNot('admin-local'));
      expect(admin.role, 'Admin');
      // addUser never signs the new account in (owner provisioning
      // path only; no in-app Admin creation, DEC-06); the creating
      // admin's session is untouched.
      expect(repo.currentUser?.id, creator.id);
      expect(repo.getUserById(admin.id)?.email, 'admin2@foodlink.demo');
      // DEC-06: no client-written Admin document exists until the
      // owner provisions it outside the app — provision it here
      // before they can sign in.
      await provisionFakeProfile(admin.id, role: 'Admin');
      // The new admin can sign in with the password it was given.
      await repo.logout();
      final signedIn = await repo.login(
        email: 'admin2@foodlink.demo',
        password: 'AdminPass1',
      );
      expect(signedIn.id, admin.id);
      expect(signedIn.role, 'Admin');
    });
  });

  group('FirebaseAuthRepository email verification + reset (Phase 3)', () {
    test(
      'registration sends the verification email; user starts unverified',
      () async {
        final repo = repository();
        final user = await repo.register(
          name: 'Unverified Donor',
          email: 'unverified@foodlink.demo',
          phone: '',
          password: 'secret1',
        );
        expect(user.emailVerified, isFalse);
        expect(
          authFake.verificationEmailsSent,
          contains('unverified@foodlink.demo'),
        );
      },
    );

    test('sendEmailVerification sends again; signed out throws', () async {
      final repo = repository();
      await repo.register(
        name: 'Resender',
        email: 'resend@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(authFake.verificationEmailsSent, hasLength(1));
      await repo.sendEmailVerification();
      expect(authFake.verificationEmailsSent, hasLength(2));
      await repo.logout();
      await expectLater(repo.sendEmailVerification(), throwsStateError);
    });

    test('reload reflects the verified flag without a re-login', () async {
      final repo = repository();
      await repo.register(
        name: 'Clicker',
        email: 'click@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(repo.currentUser?.emailVerified, isFalse);
      // The user clicks the link in a real inbox (server-side flip);
      // the app only sees it after a reload.
      authFake.setEmailVerified('click@foodlink.demo', true);
      expect(repo.currentUser?.emailVerified, isFalse);
      final updated = await repo.refreshCurrentUser();
      expect(updated?.emailVerified, isTrue);
      expect(repo.currentUser?.emailVerified, isTrue);
      // The ID token must be force-refreshed so Firestore rules
      // see email_verified=true, not the stale cached claim.
      expect(authFake.idTokenRequests, contains(true));
    });

    test('login syncs the verified flag from Firebase', () async {
      final repo = repository();
      await repo.register(
        name: 'Syncer',
        email: 'sync@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      authFake.setEmailVerified('sync@foodlink.demo', true);
      // The re-login resolves from the document; the verified flag
      // comes from the Auth user only.
      await repo.logout();
      final user = await repo.login(
        email: 'sync@foodlink.demo',
        password: 'secret1',
      );
      expect(user.emailVerified, isTrue);
    });

    test('refresh returns null when signed out and never signs in', () async {
      final repo = repository();
      expect(await repo.refreshCurrentUser(), isNull);
      expect(repo.currentUser, isNull);
    });

    test('password reset never reveals whether the email exists', () async {
      final repo = repository();
      await repo.register(
        name: 'Known',
        email: 'known-reset@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      // Known and unknown emails succeed identically (FR-09).
      await repo.sendPasswordResetEmail('known-reset@foodlink.demo');
      await repo.sendPasswordResetEmail('nobody@foodlink.demo');
      expect(
        authFake.passwordResetEmailsSent,
        contains('known-reset@foodlink.demo'),
      );
      expect(repo.currentUser?.email, 'known-reset@foodlink.demo');
    });

    test('password reset maps invalid email and throttling', () async {
      final repo = repository();
      await expectLater(
        repo.sendPasswordResetEmail('not-an-email'),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.email,
          ),
        ),
      );
      authFake.throwNextResetCode = 'too-many-requests';
      await expectLater(
        repo.sendPasswordResetEmail('known@foodlink.demo'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'Too many reset emails. Please try again later.',
          ),
        ),
      );
    });

    test('verification send maps throttling', () async {
      final repo = repository();
      await repo.register(
        name: 'Throttled',
        email: 'throttled@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      authFake.throwNextVerificationCode = 'too-many-requests';
      await expectLater(
        repo.sendEmailVerification(),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'Too many verification emails. Please try again later.',
          ),
        ),
      );
    });
  });

  group('FirebaseAuthRepository Firestore profiles (Phase 4)', () {
    test('registration writes the full profile document with role '
        'and status, no callable involved', () async {
      final repo = repository();
      final user = await repo.register(
        name: 'Doc Donor',
        email: 'doc@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret1',
      );
      final data = (await firestoreFake.collection('users').doc(user.id).get())
          .data()!;
      expect(data['displayName'], 'Doc Donor');
      expect(data['phone'], '0300-1234567');
      expect(data['email'], 'doc@foodlink.demo');
      expect(data['role'], 'Donor');
      expect(data['accountStatus'], 'active');
      expect(data.containsKey('emailVerified'), isFalse);
      expect(data.keys.toSet(), {
        'displayName',
        'phone',
        'email',
        'donorType',
        'role',
        'accountStatus',
        'createdAt',
        'updatedAt',
      });
      // The session resolved from the re-read document, and no
      // ID-token refresh was needed (there are no custom claims).
      expect(user.provisioningPending, isFalse);
      expect(authFake.idTokenRequests, isEmpty);
    });

    test('registration of an NGO writes the NGO profile document', () async {
      final repo = repository();
      final user = await repo.register(
        name: 'Doc NGO',
        email: 'docngo@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret12',
        role: UserRole.ngo,
      );
      final ngoDoc = await firestoreFake
          .collection('ngoProfiles')
          .doc(user.id)
          .get();
      expect(ngoDoc.exists, isTrue);
      expect(ngoDoc.data()!['organizationName'], 'Doc NGO');
      expect(ngoDoc.data()!['verificationStatus'], 'notSubmitted');
      expect(user.provisioningPending, isFalse);
      expect(user.verificationStatus, NgoVerificationStatus.notSubmitted);
    });

    test('login completes a legacy role-less donor shell', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Legacy Donor',
        email: 'legacy@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(created.provisioningPending, isFalse);
      // Rewind the document to a pre-redesign shell: client fields
      // only, no role/accountStatus.
      await firestoreFake.collection('users').doc(created.id).set({
        'displayName': 'Legacy Donor',
        'phone': '',
        'email': 'legacy@foodlink.demo',
        'donorType': 'Household',
      });
      await repo.logout();
      final user = await repo.login(
        email: 'legacy@foodlink.demo',
        password: 'secret1',
      );
      expect(user.id, created.id);
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'Donor');
      final doc =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(doc['role'], 'Donor');
      expect(doc['accountStatus'], 'active');
    });

    test('login completes a legacy NGO shell as NGO', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Legacy NGO',
        email: 'legacyngo@foodlink.demo',
        phone: '0300-1234567',
        password: 'Secret12',
        role: UserRole.ngo,
      );
      await firestoreFake.collection('users').doc(created.id).set({
        'displayName': 'Legacy NGO',
        'phone': '0300-1234567',
        'email': 'legacyngo@foodlink.demo',
        'donorType': '',
      });
      await repo.logout();
      final user = await repo.login(
        email: 'legacyngo@foodlink.demo',
        password: 'Secret12',
      );
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'NGO');
      final doc =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(doc['role'], 'NGO');
      expect(doc['donorType'], '');
    });

    test('an ambiguous shell is never auto-completed', () async {
      final repo = repository();
      // An account whose shell has an empty donor type and no NGO
      // profile: exactly what an owner-provisioned Admin shell
      // looks like. Login must stay pending and write nothing.
      final credential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
            email: 'ambig@foodlink.demo',
            password: 'secret1',
          );
      final uid = credential.user!.uid;
      await firestoreFake.collection('users').doc(uid).set({
        'displayName': 'Maybe Admin',
        'phone': '',
        'email': 'ambig@foodlink.demo',
        'donorType': '',
      });
      await FirebaseAuth.instance.signOut();
      final user = await repo.login(
        email: 'ambig@foodlink.demo',
        password: 'secret1',
      );
      expect(user.provisioningPending, isTrue);
      expect(user.role, isEmpty);
      // "Check again" also completes nothing.
      final refreshed = await repo.refreshCurrentUser();
      expect(refreshed?.provisioningPending, isTrue);
      final doc = (await firestoreFake.collection('users').doc(uid).get())
          .data()!;
      expect(doc.containsKey('role'), isFalse);
      // Once the owner provisions the Admin document, Check again
      // resolves it.
      await provisionFakeProfile(uid, role: 'Admin');
      final resolved = await repo.refreshCurrentUser();
      expect(resolved?.provisioningPending, isFalse);
      expect(resolved?.role, 'Admin');
    });

    test('login resolves role and verification from the documents', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Provisioned NGO',
        email: 'provngo@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret12',
        role: UserRole.ngo,
      );
      await provisionFakeProfile(created.id, role: 'NGO');
      await firestoreFake.collection('ngoProfiles').doc(created.id).set({
        'verificationStatus': 'verified',
      }, SetOptions(merge: true));
      await repo.logout();
      final user = await repo.login(
        email: 'provngo@foodlink.demo',
        password: 'secret12',
      );
      expect(user.id, created.id);
      expect(user.role, 'NGO');
      expect(user.verificationStatus, NgoVerificationStatus.verified);
    });

    test('login fails closed on a malformed role document', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Malformed',
        email: 'malformed@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      await provisionFakeProfile(created.id, role: 'SuperUser');
      await repo.logout();
      await expectLater(
        repo.login(email: 'malformed@foodlink.demo', password: 'secret1'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('couldn\'t find your account profile'),
          ),
        ),
      );
      expect(repo.currentUser, isNull);
    });

    test('a suspended document blocks login', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Doc Suspended',
        email: 'docsusp@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      await provisionFakeProfile(created.id, accountStatus: 'suspended');
      await repo.logout();
      await expectLater(
        repo.login(email: 'docsusp@foodlink.demo', password: 'secret1'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'This account is suspended.',
          ),
        ),
      );
    });

    test('a durable suspension survives a re-login and is audited', () async {
      final repo = repository();
      final admin = await signInFakeAdmin(repo, 'boss-sess@foodlink.demo');
      final created = await repo.addUser(
        const UserModel(
          id: 'local',
          name: 'Session Suspended',
          email: 'sesssusp@foodlink.demo',
          phone: '',
          role: 'Donor',
        ),
        password: 'Secret12',
      );
      final suspended = created.copyWith(status: AccountStatus.suspended);
      repo.updateTrustedFields(suspended);
      await repo.persistAccountStatus(suspended, reason: 'Abuse reports');
      final docData =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(docData['accountStatus'], 'suspended');
      final audit = await firestoreFake.collection('auditLogs').get();
      expect(audit.docs, hasLength(1));
      final entry = audit.docs.single.data();
      expect(entry.keys.toSet(), {
        'actorUid',
        'action',
        'targetUid',
        'reason',
        'createdAt',
      });
      expect(entry['actorUid'], admin.id);
      expect(entry['action'], 'accountSuspended');
      expect(entry['targetUid'], created.id);
      expect(entry['reason'], 'Abuse reports');
      await repo.logout();
      await expectLater(
        repo.login(email: 'sesssusp@foodlink.demo', password: 'Secret12'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'This account is suspended.',
          ),
        ),
      );
    });

    test('updateTrustedFields is session-only until persist writes '
        'it durably', () async {
      final repo = repository();
      await signInFakeAdmin(repo, 'boss-trusted@foodlink.demo');
      final created = await repo.addUser(
        const UserModel(
          id: 'local',
          name: 'Trusted Fields',
          email: 'trusted@foodlink.demo',
          phone: '',
          role: 'Donor',
        ),
        password: 'Secret12',
      );
      final suspended = created.copyWith(status: AccountStatus.suspended);
      repo.updateTrustedFields(suspended);
      expect(repo.getUserById(created.id)?.status, AccountStatus.suspended);
      var docData =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(docData['accountStatus'], 'active');
      await repo.persistAccountStatus(suspended, reason: 'Policy');
      docData = (await firestoreFake.collection('users').doc(created.id).get())
          .data()!;
      expect(docData['accountStatus'], 'suspended');
    });

    test('admin login loads the user directory from Firestore', () async {
      final repo = repository();
      final donor = await repo.register(
        name: 'Listed Donor',
        email: 'listed@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      await repo.logout();
      final admin = await signInFakeAdmin(repo, 'boss-list@foodlink.demo');
      // The directory came from the users collection, not from
      // whoever signed in on this device.
      expect(repo.users.map((u) => u.id), containsAll([donor.id, admin.id]));
      expect(repo.getUserById(donor.id)?.role, 'Donor');
    });

    test('DonorState suspend and NGO review persist durably', () async {
      final repo = repository();
      final ngo = await repo.register(
        name: 'Reviewed NGO',
        email: 'reviewed@foodlink.demo',
        phone: '0300-1234567',
        password: 'Secret12',
        role: UserRole.ngo,
      );
      // NGO submits verification (owner write to pending).
      final submitted = ngo.copyWith(
        verificationStatus: NgoVerificationStatus.pending,
      );
      repo.updateTrustedFields(submitted);
      await repo.persistNgoVerification(
        submitted,
        reason: '',
        adminDecision: false,
      );
      var ngoData =
          (await firestoreFake.collection('ngoProfiles').doc(ngo.id).get())
              .data()!;
      expect(ngoData['verificationStatus'], 'pending');
      await repo.logout();

      await signInFakeAdmin(repo, 'boss-state@foodlink.demo');
      final state = DonorState(auth: repo);
      addTearDown(state.dispose);
      // Admin review through the workflow layer.
      state.reviewNgoVerification(
        ngo.id,
        decision: NgoVerificationStatus.verified,
        reason: 'Documents checked',
      );
      await Future<void>.delayed(Duration.zero);
      ngoData =
          (await firestoreFake.collection('ngoProfiles').doc(ngo.id).get())
              .data()!;
      expect(ngoData['verificationStatus'], 'verified');
      expect(state.trustedPersistError, isNull);

      // Admin suspension through the workflow layer.
      state.suspendUser(ngo.id, reason: 'Policy breach');
      await Future<void>.delayed(Duration.zero);
      final userData =
          (await firestoreFake.collection('users').doc(ngo.id).get()).data()!;
      expect(userData['accountStatus'], 'suspended');
      expect(state.trustedPersistError, isNull);
      final audit = await firestoreFake.collection('auditLogs').get();
      expect(
        audit.docs.map((d) => d.data()['action']),
        containsAll(['ngoVerificationApproved', 'accountSuspended']),
      );
    });

    test('refreshCurrentUser picks up a document change without a '
        're-login', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Before Rename',
        email: 'rename@foodlink.demo',
        phone: '',
        password: 'Secret12',
      );
      await provisionFakeProfile(created.id);
      // The document changes elsewhere (another device, the owner
      // script): the display name is edited directly.
      await firestoreFake.collection('users').doc(created.id).set({
        'displayName': 'After Rename',
      }, SetOptions(merge: true));
      final updated = await repo.refreshCurrentUser();
      expect(updated?.name, 'After Rename');
      expect(repo.currentUser?.name, 'After Rename');
    });

    test('addUser writes no Admin document; sign-in stays pending '
        'with no inferred role', () async {
      final repo = repository();
      await signInFakeAdmin(repo, 'boss-doc@foodlink.demo');
      final admin = await repo.addUser(
        const UserModel(
          id: 'admin-local',
          name: 'Third Admin',
          email: 'admin3@foodlink.demo',
          phone: '0300-7777777',
          role: 'Admin',
        ),
        password: 'Secret12',
      );
      // No client-written Admin document (DEC-06).
      expect(
        (await firestoreFake.collection('users').doc(admin.id).get()).exists,
        isFalse,
      );
      await repo.logout();
      final pending = await repo.login(
        email: 'admin3@foodlink.demo',
        password: 'Secret12',
      );
      expect(pending.provisioningPending, isTrue);
      expect(pending.role, isEmpty);
      // Still nothing written: never auto-completed as Donor/NGO.
      expect(
        (await firestoreFake.collection('users').doc(admin.id).get()).exists,
        isFalse,
      );
    });
  });
  group('client-side registration completion (Spark redesign)', () {
    test('donor registration resolves immediately from its own '
        'document', () async {
      final repo = repository();
      final user = await repo.register(
        name: 'Direct Donor',
        email: 'direct@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret1',
      );
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'Donor');
      expect(repo.currentUser?.provisioningPending, isFalse);
      expect(authFake.idTokenRequests, isEmpty);
      final doc = (await firestoreFake.collection('users').doc(user.id).get())
          .data()!;
      expect(doc['role'], 'Donor');
      expect(doc['accountStatus'], 'active');
      expect(doc['donorType'], 'Household');
    });

    test('NGO registration resolves as NGO with no donor type', () async {
      final repo = repository();
      final user = await repo.register(
        name: 'Direct NGO',
        email: 'directngo@foodlink.demo',
        phone: '0300-1234567',
        password: 'Secret12',
        role: UserRole.ngo,
      );
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'NGO');
      expect(user.verificationStatus, NgoVerificationStatus.notSubmitted);
      final doc = (await firestoreFake.collection('users').doc(user.id).get())
          .data()!;
      expect(doc['donorType'], '');
      final ngoDoc =
          (await firestoreFake.collection('ngoProfiles').doc(user.id).get())
              .data()!;
      expect(ngoDoc['verificationStatus'], 'notSubmitted');
    });

    test('emailVerified comes from the Auth user only, never the '
        'document', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Token Donor',
        email: 'token@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(created.emailVerified, isFalse);
      // A stale/forged document mirror must be ignored both ways.
      await firestoreFake.collection('users').doc(created.id).set({
        'emailVerified': true,
      }, SetOptions(merge: true));
      var refreshed = await repo.refreshCurrentUser();
      expect(refreshed?.emailVerified, isFalse);
      authFake.setEmailVerified('token@foodlink.demo', true);
      await firestoreFake.collection('users').doc(created.id).set({
        'emailVerified': false,
      }, SetOptions(merge: true));
      refreshed = await repo.refreshCurrentUser();
      expect(refreshed?.emailVerified, isTrue);
      await repo.logout();
      final user = await repo.login(
        email: 'token@foodlink.demo',
        password: 'secret1',
      );
      expect(user.emailVerified, isTrue);
    });
  });
}
