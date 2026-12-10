import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/repositories/auth_repository.dart';
import 'package:foodlink/repositories/firebase_auth_repository.dart';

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
    final app = FirebaseAppPlatform(
      name ?? defaultFirebaseAppName,
      options!,
    );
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
}

class _FakeMultiFactor extends MultiFactorPlatform {
  _FakeMultiFactor(super.auth);
}

/// A [UserPlatform] backed by a [_FakeAuthRecord]. Only the profile
/// surface the repository uses is implemented.
class _FakeUserPlatform extends UserPlatform {
  _FakeUserPlatform(FirebaseAuthPlatform auth, InternalUserDetails details)
    : _details = details,
      _displayName = details.userInfo.displayName,
      super(auth, _FakeMultiFactor(auth), details);

  final InternalUserDetails _details;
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

  void reset() {
    _byEmail.clear();
    _byUid.clear();
    _currentUser = null;
    throwNextCode = null;
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) =>
      this;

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
          isEmailVerified: false,
        ),
        providerData: const [],
      ),
    );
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
  });

  FirebaseAuthRepository repository() => FirebaseAuthRepository(
    auth: FirebaseAuth.instance,
    // In tests the secondary app is the same fake-backed instance; the
    // repository logic (UID mapping, creator session untouched) is what
    // is under test, not the secondary-app dance itself.
    secondaryAuth: FirebaseAuth.instance,
  );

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

    test('login succeeds for an account registered in this session',
        () async {
      final repo = repository();
      final created = await repo.register(
        name: 'Returning Donor',
        email: 'back@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      await repo.logout();
      final user = await repo.login(
        email: 'back@foodlink.demo',
        password: 'secret1',
      );
      expect(user.id, created.id);
      expect(user.role, 'Donor');
    });

    test('login fails closed when the profile is not on this device',
        () async {
      final repo = repository();
      // A Firebase account created outside the repository (an earlier
      // session, another device): the credential is valid, but the
      // app's profile for it is not on this device.
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: 'ghost@foodlink.demo',
        password: 'ghost123',
      );
      await FirebaseAuth.instance.signOut();
      await expectLater(
        repo.login(email: 'ghost@foodlink.demo', password: 'ghost123'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('couldn\'t find your account profile'),
          ),
        ),
      );
      expect(repo.currentUser, isNull);
      expect(FirebaseAuth.instance.currentUser, isNull);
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
      final created = await repo.register(
        name: 'To Suspend',
        email: 'suspend@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      repo.updateUser(
        created.copyWith(status: AccountStatus.suspended),
      );
      await repo.logout();
      await expectLater(
        repo.login(email: 'suspend@foodlink.demo', password: 'secret1'),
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
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              message,
            ),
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

    test('demo preview sign-in needs no Firebase account', () {
      final repo = repository();
      expect(repo.loginAsSampleDonor().id, 'donor-1');
      expect(repo.loginAsSampleNgo().id, 'ngo-iqtedar');
      expect(repo.loginAsSampleAdmin().id, 'admin-1');
      expect(repo.users, hasLength(6));
      expect(FirebaseAuth.instance.currentUser, isNull);
    });

    test('updateUser refuses role and email changes', () {
      final repo = repository();
      final donor = repo.getUserById('donor-1')!;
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
        () => repo.updateUser(
          donor.copyWith(email: 'other@foodlink.demo'),
        ),
        throwsArgumentError,
      );
    });

    test('addUser creates an admin with a Firebase UID', () async {
      final repo = repository();
      repo.loginAsSampleAdmin();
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
      // The creating admin stays signed in at the repository level.
      expect(repo.currentUser?.id, 'admin-1');
      expect(repo.getUserById(admin.id)?.email, 'admin2@foodlink.demo');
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
}
