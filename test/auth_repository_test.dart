import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/repositories/auth_repository.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';

import 'support/test_auth.dart';

/// Contract tests for [AuthRepository], run against the test fake
/// ([InMemoryLocalAuthRepository]). The same behaviours are expected
/// from [FirebaseAuthRepository] (see firebase_auth_repository_test.dart,
/// which drives it through a fake Firebase platform).
void main() {
  group('AuthRepository contract (fake)', () {
    test('successful login signs in the sample donor', () async {
      final state = testState();
      final user = await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      expect(user.role, 'Donor');
      expect(user.email, 'adeel@foodlink.demo');
      expect(state.currentDonor?.email, 'adeel@foodlink.demo');
    });

    test('registration creates a donor and signs it in', () async {
      final state = testState();
      final user = await state.auth.register(
        name: 'New Donor',
        email: 'new@foodlink.demo',
        phone: '0300-9999999',
        password: 'secret1',
      );
      expect(user.role, 'Donor');
      expect(user.email, 'new@foodlink.demo');
      expect(state.currentDonor?.email, 'new@foodlink.demo');
      // The registered account can sign in again with its password.
      await state.auth.logout();
      final again = await state.auth.login(
        email: 'new@foodlink.demo',
        password: 'secret1',
      );
      expect(again.id, user.id);
    });

    test('logout clears the session', () async {
      final state = testState();
      state.auth.loginAsSampleDonor();
      expect(state.currentDonor, isNotNull);
      await state.auth.logout();
      expect(state.currentDonor, isNull);
    });

    test('invalid credentials fail with one generic message', () async {
      final state = testState();
      // Phase 2: the state starts signed out (no auto-sign-in); sign the
      // sample donor in explicitly first, so a failed login must not
      // change that session.
      state.auth.loginAsSampleDonor();
      final signedInBefore = state.currentDonor;
      expect(signedInBefore, isNotNull);
      // Wrong password for a real account…
      await expectLater(
        state.auth.login(email: 'adeel@foodlink.demo', password: 'wrong'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'Incorrect email or password.',
          ),
        ),
      );
      // …and an unknown email fail identically (FR-09: no leak).
      await expectLater(
        state.auth.login(email: 'nobody@foodlink.demo', password: 'wrong'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'Incorrect email or password.',
          ),
        ),
      );
      expect(state.currentDonor, signedInBefore);
    });

    test('duplicate email is rejected without leaking the account', () async {
      final state = testState();
      await expectLater(
        state.auth.register(
          name: 'Again',
          email: 'adeel@foodlink.demo',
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

    test('registration rejects invalid email, short password, Admin role',
        () async {
      final state = testState();
      await expectLater(
        state.auth.register(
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
        state.auth.register(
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
        state.auth.register(
          name: 'Sneaky Admin',
          email: 'sneaky@foodlink.demo',
          phone: '',
          password: 'password1',
          role: UserRole.admin,
        ),
        throwsArgumentError,
      );
    });

    test('a suspended account cannot log in', () async {
      final state = testState();
      state.auth.loginAsSampleAdmin();
      state.suspendUser('ngo-1', reason: 'Policy check');
      await state.auth.logout();
      await expectLater(
        state.auth.login(
          email: 'community@foodlink.demo',
          password: 'demo1234',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'This account is suspended.',
          ),
        ),
      );
    });

    test('authStateChanges emits sign-in and sign-out', () async {
      final state = testState();
      final seen = <UserModel?>[];
      final sub = state.auth.authStateChanges.listen(seen.add);
      // Let the async* stream run its first yield (the current session,
      // null while signed out) before signing in: the yield reads the
      // session when the generator starts, so a sign-in issued in the
      // same synchronous block would otherwise become the "initial"
      // emission.
      await Future<void>.delayed(Duration.zero);
      await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      await state.auth.logout();
      // Let the broadcast stream deliver. Each hop (repository
      // controller -> yield* -> listener) takes its own event turn, so
      // one zero delay is not enough for the sign-out null to arrive.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      // The stream emits the current session on subscribe (Firebase
      // parity): null while signed out, then the user on sign-in, then
      // null again on sign-out.
      expect(seen, hasLength(3));
      expect(seen.first, isNull);
      expect(seen[1]?.email, 'adeel@foodlink.demo');
      expect(seen.last, isNull);
    });

    test('demo preview sign-in needs no password', () {
      final state = testState();
      expect(state.auth.loginAsSampleDonor().role, 'Donor');
      expect(state.auth.loginAsSampleNgo().role, 'NGO');
      expect(state.auth.loginAsSampleAdmin().role, 'Admin');
      expect(state.auth.users, hasLength(6));
    });

    test('updateUser refuses role and email changes', () {
      final state = testState();
      final donor = state.auth.getUserById('donor-1')!;
      // copyWith has no role parameter, so a changed role is built by
      // constructing a new record — the repository must still refuse it.
      expect(
        () => state.auth.updateUser(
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
        () => state.auth.updateUser(
          donor.copyWith(email: 'other@foodlink.demo'),
        ),
        throwsArgumentError,
      );
      // Profile fields may still change.
      final renamed = state.auth.updateUser(
        donor.copyWith(name: 'Adeel Renamed'),
      );
      expect(renamed.name, 'Adeel Renamed');
      expect(state.auth.getUserById('donor-1')!.name, 'Adeel Renamed');
    });

    test('updateUser refuses status and verification changes; '
        'updateTrustedFields allows them', () {
      final state = testState();
      final donor = state.auth.getUserById('donor-1')!;
      expect(
        () => state.auth.updateUser(
          donor.copyWith(status: AccountStatus.suspended),
        ),
        throwsArgumentError,
      );
      final ngo = state.auth.getUserById('ngo-iqtedar')!;
      // The sample NGO is already verified, so the refused change
      // must be to a different state.
      expect(
        () => state.auth.updateUser(
          ngo.copyWith(verificationStatus: NgoVerificationStatus.rejected),
        ),
        throwsArgumentError,
      );
      // The guarded workflow path may change them.
      final suspended = state.auth.updateTrustedFields(
        donor.copyWith(status: AccountStatus.suspended),
      );
      expect(suspended.status, AccountStatus.suspended);
      // ...but even it cannot change a role or the verification flag.
      expect(
        () => state.auth.updateTrustedFields(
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
        () => state.auth.updateTrustedFields(
          donor.copyWith(emailVerified: false),
        ),
        throwsArgumentError,
      );
    });

    test('the model never carries a password', () async {
      final state = testState();
      final user = await state.auth.register(
        name: 'No Password',
        email: 'nopass@foodlink.demo',
        phone: '',
        password: 'secret1',
      );
      expect(user.toMap().containsKey('password'), isFalse);
      expect(user.toMap()['email'], 'nopass@foodlink.demo');
    });
  });
}
