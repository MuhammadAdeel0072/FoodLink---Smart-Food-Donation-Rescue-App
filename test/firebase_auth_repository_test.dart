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
import 'package:foodlink/repositories/registration_provisioning.dart';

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

  FirebaseAuthRepository repository({RegistrationProvisioner? provisioner}) =>
      FirebaseAuthRepository(
        auth: FirebaseAuth.instance,
        provisioner: provisioner,
        // In tests the secondary app is the same fake-backed instance; the
        // repository logic (UID mapping, creator session untouched) is what
        // is under test, not the secondary-app dance itself.
        secondaryAuth: FirebaseAuth.instance,
        // The Firestore profile store is the fake: no test touches a live
        // project, and no test needs the emulator to run.
        profiles: FirestoreProfileRepository(firestore: firestoreFake),
      );

  /// Simulates trusted provisioning (the `completeRegistration`
  /// Function): writes the trusted fields into the fake Firestore
  /// document for [uid]. A test that needs a successful re-login
  /// must call this after registration — an unprovisioned account
  /// fails closed at login by design (Phase 4, DEC-10).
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

  /// Phase 8: trusted-field changes and addUser require a signed-in
  /// active admin. Registers an account, provisions it as Admin
  /// (trusted write), and signs back in as that admin.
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
      // Phase 4: the re-login resolves the role from the document,
      // so the account must be provisioned first (as the
      // `completeRegistration` Function would).
      await provisionFakeProfile(created.id);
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
      // Phase 4: a suspension is a trusted-field change — it goes
      // through updateTrustedFields now (updateUser refuses it).
      repo.updateTrustedFields(
        created.copyWith(status: AccountStatus.suspended),
      );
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
      // Phase 4 (DEC-06): the new admin's document carries no role
      // until the owner provisions them — provision it here, as the
      // `provisionAdmin` Function would, before they can sign in.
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
    });

    test('login syncs the verified flag from Firebase', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Syncer',
        email: 'sync@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      authFake.setEmailVerified('sync@foodlink.demo', true);
      // Phase 4: the re-login resolves from the document.
      await provisionFakeProfile(created.id);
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
    test('registration writes the profile document with client '
        'fields only', () async {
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
      // Trusted fields are never in a client write (DEC-10).
      expect(data.containsKey('role'), isFalse);
      expect(data.containsKey('accountStatus'), isFalse);
      expect(data.containsKey('emailVerified'), isFalse);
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
      expect(ngoDoc.data()!.containsKey('verificationStatus'), isFalse);
    });

    test('login before provisioning stays pending with a retry path', () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Unprovisioned',
        email: 'unprov@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      // No provisioner is injected and Functions are not deployed
      // in this process, so registration itself stays pending.
      expect(created.provisioningPending, isTrue);
      await repo.logout();
      // The shell exists but carries no trusted role. Login keeps
      // the provisioning-pending session (requested role shown,
      // no dashboard) so "Check again" can retry the callable,
      // instead of signing the account out into a dead end.
      final user = await repo.login(
        email: 'unprov@foodlink.demo',
        password: 'secret1',
      );
      expect(user.id, created.id);
      expect(user.provisioningPending, isTrue);
      expect(user.role, 'Donor');
      expect(repo.currentUser?.provisioningPending, isTrue);
      expect(FirebaseAuth.instance.currentUser?.uid, created.id);
      final doc =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(doc.containsKey('role'), isFalse);
    });

    test('login resolves the role from the document after '
        'provisioning', () async {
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

    test('a suspension applied in-session survives a re-login', () async {
      final repo = repository();
      await signInFakeAdmin(repo, 'boss-sess@foodlink.demo');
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
      await provisionFakeProfile(created.id);
      // The admin suspends in-session: the session record changes,
      // the document does not (the durable write is the
      // `setAccountStatus` Function, not deployed yet).
      repo.updateTrustedFields(
        created.copyWith(status: AccountStatus.suspended),
      );
      final docData =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(docData['accountStatus'], 'active');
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

    test('updateTrustedFields never writes trusted fields to the '
        'document', () async {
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
      await provisionFakeProfile(created.id);
      repo.updateTrustedFields(
        created.copyWith(status: AccountStatus.suspended),
      );
      // Session record changed; document untouched: the provisioned
      // status is still what provisioning wrote.
      expect(repo.getUserById(created.id)?.status, AccountStatus.suspended);
      final docData =
          (await firestoreFake.collection('users').doc(created.id).get())
              .data()!;
      expect(docData['accountStatus'], 'active');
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

    test('addUser writes a role-less profile document', () async {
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
        password: 'AdminPass1',
      );
      final data = (await firestoreFake.collection('users').doc(admin.id).get())
          .data()!;
      expect(data['displayName'], 'Third Admin');
      expect(data.containsKey('role'), isFalse);
      // DEC-06: the new admin reaches no dashboard until the owner
      // provisions them. The session stays provisioning-pending
      // with NO inferred role, so it can never auto-provision
      // itself as Donor/NGO and block owner provisioning.
      await repo.logout();
      final pending = await repo.login(
        email: 'admin3@foodlink.demo',
        password: 'AdminPass1',
      );
      expect(pending.provisioningPending, isTrue);
      expect(pending.role, isEmpty);
      final after =
          (await firestoreFake.collection('users').doc(admin.id).get()).data()!;
      expect(after.containsKey('role'), isFalse);
    });
  });
  group('completeRegistration provisioning (callable seam)', () {
    test('donor registration calls the callable, refreshes the token '
        'and resolves the role', () async {
      final provisioner = _FakeProvisioner(firestoreFake);
      final repo = repository(provisioner: provisioner);
      final user = await repo.register(
        name: 'Callable Donor',
        email: 'callable@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret1',
      );
      expect(provisioner.calls, hasLength(1));
      expect(provisioner.calls.single.role, UserRole.donor);
      expect(provisioner.calls.single.displayName, 'Callable Donor');
      expect(provisioner.calls.single.phone, '0300-1234567');
      expect(provisioner.calls.single.donorType, 'Household');
      // The mirrored custom claim only applies after a forced
      // ID-token refresh.
      expect(authFake.idTokenRequests, [true]);
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'Donor');
      expect(repo.currentUser?.provisioningPending, isFalse);
      final doc = (await firestoreFake.collection('users').doc(user.id).get())
          .data()!;
      expect(doc['role'], 'Donor');
      expect(doc['accountStatus'], 'active');
    });

    test('NGO registration provisions as NGO with no donor type', () async {
      final provisioner = _FakeProvisioner(firestoreFake);
      final repo = repository(provisioner: provisioner);
      final user = await repo.register(
        name: 'Callable NGO',
        email: 'callablengo@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret123',
        role: UserRole.ngo,
      );
      expect(provisioner.calls.single.role, UserRole.ngo);
      expect(provisioner.calls.single.donorType, '');
      expect(authFake.idTokenRequests, [true]);
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'NGO');
      expect(user.verificationStatus, NgoVerificationStatus.notSubmitted);
    });

    test('callable unavailable leaves provisioningPending, and '
        'Check again (refresh) retries to success', () async {
      final provisioner = _FakeProvisioner(firestoreFake)
        ..throwCode = 'unavailable';
      final repo = repository(provisioner: provisioner);
      final user = await repo.register(
        name: 'Pending Donor',
        email: 'pending@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      // Functions not deployed: no crash, no dead end, no role
      // granted locally.
      expect(user.provisioningPending, isTrue);
      expect(repo.currentUser?.provisioningPending, isTrue);
      expect(authFake.idTokenRequests, isEmpty);
      final doc = (await firestoreFake.collection('users').doc(user.id).get())
          .data()!;
      expect(doc.containsKey('role'), isFalse);

      // Functions deploy; the gate's "Check again" retries.
      provisioner.throwCode = null;
      final refreshed = await repo.refreshCurrentUser();
      expect(provisioner.calls, hasLength(2));
      expect(authFake.idTokenRequests, [true]);
      expect(refreshed?.provisioningPending, isFalse);
      expect(refreshed?.role, 'Donor');
      expect(repo.currentUser?.provisioningPending, isFalse);
    });

    test('login retries provisioning for an unprovisioned account', () async {
      final provisioner = _FakeProvisioner(firestoreFake)
        ..throwCode = 'not-found';
      final repo = repository(provisioner: provisioner);
      final created = await repo.register(
        name: 'Retry NGO',
        email: 'retryngo@foodlink.demo',
        phone: '0300-1234567',
        password: 'secret123',
        role: UserRole.ngo,
      );
      expect(created.provisioningPending, isTrue);
      await repo.logout();

      provisioner.throwCode = null;
      final user = await repo.login(
        email: 'retryngo@foodlink.demo',
        password: 'secret123',
      );
      // The retry inferred NGO from the registration shell.
      expect(provisioner.calls.last.role, UserRole.ngo);
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'NGO');
    });

    test('already-exists falls through to the document re-read', () async {
      final provisioner = _FakeProvisioner(firestoreFake)
        ..throwCode = 'already-exists'
        ..writeBeforeThrow = true;
      final repo = repository(provisioner: provisioner);
      final user = await repo.register(
        name: 'Already Donor',
        email: 'already@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(authFake.idTokenRequests, [true]);
      expect(user.provisioningPending, isFalse);
      expect(user.role, 'Donor');
    });

    test('emailVerified mirror sync runs on login and refresh, and '
        'its failure never breaks either', () async {
      final provisioner = _FakeProvisioner(firestoreFake);
      final repo = repository(provisioner: provisioner);
      final created = await repo.register(
        name: 'Mirror Donor',
        email: 'mirror@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(created.provisioningPending, isFalse);
      await repo.logout();

      provisioner.syncThrowCode = 'unavailable';
      final user = await repo.login(
        email: 'mirror@foodlink.demo',
        password: 'secret1',
      );
      expect(user.role, 'Donor');
      // Fire-and-forget: let the sync attempt land.
      await Future<void>.delayed(Duration.zero);
      expect(provisioner.syncCalls, greaterThanOrEqualTo(1));

      final before = provisioner.syncCalls;
      final refreshed = await repo.refreshCurrentUser();
      expect(refreshed?.role, 'Donor');
      await Future<void>.delayed(Duration.zero);
      expect(provisioner.syncCalls, greaterThan(before));
    });
  });
}

/// Fake [RegistrationProvisioner]: records calls and, on success,
/// writes the trusted fields into the fake Firestore exactly as
/// the `completeRegistration` Function would (role, accountStatus,
/// emailVerified mirror, NGO verificationStatus). [throwCode]
/// forces a callable failure (e.g. `unavailable` when Functions
/// are not deployed); [writeBeforeThrow] simulates a role that was
/// provisioned by an earlier attempt (`already-exists`).
class _FakeProvisioner implements RegistrationProvisioner {
  _FakeProvisioner(this._firestore);

  final FakeFirebaseFirestore _firestore;
  final List<
    ({UserRole role, String displayName, String phone, String? donorType})
  >
  calls = [];
  String? throwCode;
  bool writeBeforeThrow = false;
  int syncCalls = 0;
  String? syncThrowCode;

  @override
  Future<ProvisioningResult> completeRegistration({
    required UserRole role,
    required String displayName,
    required String phone,
    String? donorType,
  }) async {
    calls.add((
      role: role,
      displayName: displayName,
      phone: phone,
      donorType: donorType,
    ));
    final uid = FirebaseAuth.instance.currentUser!.uid;
    if (throwCode == null || writeBeforeThrow) {
      await _firestore.collection('users').doc(uid).set({
        'role': role.label,
        'accountStatus': 'active',
        'emailVerified': false,
      }, SetOptions(merge: true));
      if (role == UserRole.ngo) {
        await _firestore.collection('ngoProfiles').doc(uid).set({
          'verificationStatus': 'notSubmitted',
        }, SetOptions(merge: true));
      }
    }
    final code = throwCode;
    if (code != null) throw ProvisioningException(code, 'fake failure');
    return ProvisioningResult(
      uid: uid,
      role: role.label,
      accountStatus: 'active',
    );
  }

  @override
  Future<bool> syncEmailVerified() async {
    syncCalls++;
    final code = syncThrowCode;
    if (code != null) throw ProvisioningException(code, 'fake failure');
    return FirebaseAuth.instance.currentUser?.emailVerified ?? false;
  }
}
