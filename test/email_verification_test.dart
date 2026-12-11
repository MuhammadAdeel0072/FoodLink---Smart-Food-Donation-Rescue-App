import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/core/strings/account_strings.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/repositories/auth_repository.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/screens/auth_gate_screen.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/forgot_password_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Email verification + password reset (Phase 3, FR-03): contract
/// tests through the test fake, the NGO request gate, and widget
/// tests for the banner and the reset screen. No network, no method
/// channel, no real email delivery — the fake records sends, and the
/// Firebase-platform tests in `firebase_auth_repository_test.dart`
/// cover the real repository against the fake platform.
void main() {
  group('Verification sending (fake contract)', () {
    test('registration sends the verification email; user starts unverified',
        () async {
      final state = testState();
      final user = await state.auth.register(
        name: 'New Donor',
        email: 'verify@foodlink.test',
        phone: '',
        password: 'password1',
      );
      expect(user.emailVerified, isFalse);
      final auth = state.auth as InMemoryLocalAuthRepository;
      expect(
        auth.verificationEmailsSent,
        contains('verify@foodlink.test'),
      );
    });

    test('sendEmailVerification sends again; signed out throws', () async {
      final state = testState();
      await state.auth.register(
        name: 'Resender',
        email: 'resend@foodlink.test',
        phone: '',
        password: 'password1',
      );
      final auth = state.auth as InMemoryLocalAuthRepository;
      expect(auth.verificationEmailsSent, hasLength(1));
      await state.auth.sendEmailVerification();
      expect(auth.verificationEmailsSent, hasLength(2));
      await state.auth.logout();
      await expectLater(
        state.auth.sendEmailVerification(),
        throwsStateError,
      );
    });

    test('refresh shows the verified flag without a re-login', () async {
      final state = testState();
      await state.auth.register(
        name: 'Clicker',
        email: 'click@foodlink.test',
        phone: '',
        password: 'password1',
      );
      expect(state.currentDonor?.emailVerified, isFalse);
      // The user clicks the link in a real inbox; the app only sees
      // it after a reload.
      await verifyTestEmail(state, 'click@foodlink.test');
      expect(state.currentDonor?.emailVerified, isTrue);
    });

    test('refresh emits the verified user on the stream', () async {
      final state = testState();
      await state.auth.register(
        name: 'Streamer',
        email: 'stream@foodlink.test',
        phone: '',
        password: 'password1',
      );
      final seen = <UserModel?>[];
      final sub = state.auth.authStateChanges.listen(seen.add);
      await verifyTestEmail(state, 'stream@foodlink.test');
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(seen.any((u) => u?.emailVerified == true), isTrue);
    });

    test('refresh returns null when signed out', () async {
      final state = testState();
      expect(await state.auth.refreshCurrentUser(), isNull);
      expect(state.currentDonor, isNull);
    });

    test('refresh never signs the user out; logout still works', () async {
      final state = testState();
      await state.auth.register(
        name: 'Stayer',
        email: 'stay@foodlink.test',
        phone: '',
        password: 'password1',
      );
      await verifyTestEmail(state, 'stay@foodlink.test');
      expect(state.currentDonor, isNotNull);
      await state.auth.logout();
      expect(state.currentDonor, isNull);
    });
  });

  group('Password reset (fake contract)', () {
    test('reset succeeds identically for known and unknown emails',
        () async {
      final state = testState();
      await state.auth.register(
        name: 'Known',
        email: 'known-reset@foodlink.test',
        phone: '',
        password: 'password1',
      );
      final auth = state.auth as InMemoryLocalAuthRepository;
      // The unknown email succeeds exactly like the known one (FR-09):
      // the caller cannot tell them apart.
      await state.auth.sendPasswordResetEmail('known-reset@foodlink.test');
      await state.auth.sendPasswordResetEmail('nobody@foodlink.test');
      expect(
        auth.passwordResetEmailsSent,
        containsAll(<String>[
          'known-reset@foodlink.test',
          'nobody@foodlink.test',
        ]),
      );
    });

    test('reset rejects a malformed email as a field error', () async {
      final state = testState();
      await expectLater(
        state.auth.sendPasswordResetEmail('not-an-email'),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.email,
          ),
        ),
      );
    });

    test('reset failure surfaces a friendly message', () async {
      final state = testState();
      final auth = state.auth as InMemoryLocalAuthRepository;
      auth.throwNextResetError = 'Too many reset emails. Please try again later.';
      await expectLater(
        state.auth.sendPasswordResetEmail('known@foodlink.test'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'Too many reset emails. Please try again later.',
          ),
        ),
      );
    });
  });

  group('NGO pickup requests need a verified email (FR-03)', () {
    Future<DonorState> approvedNgoState() async {
      final state = testState();
      await state.auth.register(
        name: 'Gate NGO',
        email: 'gate.ngo@foodlink.test',
        phone: '03001234567',
        password: 'password123',
        role: UserRole.ngo,
      );
      state.updateNgoOrganizationProfile(
        name: 'Gate NGO',
        contactPerson: 'Sara Ali',
        officialEmail: 'office@gate.test',
        phone: '03001234567',
        address: '12 Street, Sector G-9',
        generalArea: 'G-9, Islamabad',
        serviceArea: 'Islamabad',
        description: 'Community kitchen serving families.',
      );
      state.submitVerification(
        registrationNumber: 'REG-1',
        registeringAuthority: 'SECP',
        yearEstablished: '2020',
        documents: [verificationDoc('registration.pdf')],
      );
      loginAsSampleAdmin(state);
      final ngo = state.userById(
        state.auth.users
            .firstWhere((u) => u.email == 'gate.ngo@foodlink.test')
            .id,
      )!;
      state.reviewNgoVerification(
        ngo.id,
        decision: NgoVerificationStatus.verified,
      );
      await state.auth.login(
        email: 'gate.ngo@foodlink.test',
        password: 'password123',
      );
      return state;
    }

    test('approved NGO with an unverified email cannot request', () async {
      final state = await approvedNgoState();
      expect(state.currentDonor?.verificationStatus,
          NgoVerificationStatus.verified);
      expect(state.currentDonor?.emailVerified, isFalse);
      expect(
        state.myNgoRequestBlockedReason,
        contains('verify your email address'),
      );
      expect(() => state.requestPickup('don-2', quantity: 1), throwsStateError);
    });

    test('the same NGO may request once its email is verified', () async {
      final state = await approvedNgoState();
      expect(() => state.requestPickup('don-2', quantity: 1), throwsStateError);
      await verifyTestEmail(state, 'gate.ngo@foodlink.test');
      expect(state.myNgoRequestBlockedReason, isNull);
      final request = state.requestPickup('don-2', quantity: 1);
      expect(request.status, PickupRequestStatus.pending);
    });

    test('verifying the email does not approve the NGO', () async {
      final state = testState();
      await state.auth.register(
        name: 'Separate NGO',
        email: 'separate.ngo@foodlink.test',
        phone: '03001234567',
        password: 'password123',
        role: UserRole.ngo,
      );
      await verifyTestEmail(state, 'separate.ngo@foodlink.test');
      expect(state.currentDonor?.emailVerified, isTrue);
      // Email verification is separate from NGO verification: the
      // organisation is still a Draft, and requests are still blocked
      // — now by the NGO verification state, not the email.
      expect(state.currentDonor?.verificationStatus,
          NgoVerificationStatus.notSubmitted);
      expect(
        state.myNgoRequestBlockedReason,
        contains('Submit your verification information first'),
      );
    });

    test('unverified email is reported before the NGO verification state',
        () async {
      final state = testState();
      await state.auth.register(
        name: 'Draft NGO',
        email: 'draft.ngo@foodlink.test',
        phone: '03001234567',
        password: 'password123',
        role: UserRole.ngo,
      );
      expect(
        state.myNgoRequestBlockedReason,
        contains('verify your email address'),
      );
    });

    test('updateUser cannot flip the verification flag', () async {
      final state = testState();
      final donor = await state.auth.register(
        name: 'Guarded Donor',
        email: 'guarded@foodlink.test',
        phone: '',
        password: 'password1',
      );
      expect(
        () => state.auth.updateUser(donor.copyWith(emailVerified: true)),
        throwsArgumentError,
      );
      expect(
        state.auth.getUserById(donor.id)?.emailVerified,
        isFalse,
      );
    });
  });

  group('Verification banner (widget)', () {
    Future<void> pumpGate(WidgetTester tester, DonorState state) async {
      await tester.pumpWidget(
        MaterialApp(home: AuthGateScreen(state: state)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('unverified user sees the banner above the dashboard',
        (tester) async {
      final state = testState();
      await state.auth.register(
        name: 'Banner Donor',
        email: 'banner@foodlink.test',
        phone: '',
        password: 'password1',
      );
      await pumpGate(tester, state);
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('Resend verification email'), findsOneWidget);
    });

    testWidgets('resend reports success; check-again clears the banner',
        (tester) async {
      final state = testState();
      await state.auth.register(
        name: 'Banner Donor',
        email: 'banner2@foodlink.test',
        phone: '',
        password: 'password1',
      );
      await pumpGate(tester, state);
      await tester.tap(find.text('Resend verification email'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Verification email sent'), findsOneWidget);
      // The user clicks the link, then checks again: the banner goes
      // away and the dashboard stays.
      await verifyTestEmail(state, 'banner2@foodlink.test');
      await tester.tap(find.text("I've verified — check again"));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsNothing);
      expect(find.text('Donor Dashboard'), findsOneWidget);
    });

    testWidgets('verified sample accounts see no banner', (tester) async {
      final state = testState();
      loginAsSampleDonor(state);
      await pumpGate(tester, state);
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Verify your email address'), findsNothing);
    });

    testWidgets('banner dismisses for the session', (tester) async {
      final state = testState();
      await state.auth.register(
        name: 'Banner Donor',
        email: 'banner3@foodlink.test',
        phone: '',
        password: 'password1',
      );
      await pumpGate(tester, state);
      expect(find.text('Verify your email address'), findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsNothing);
      expect(find.text('Donor Dashboard'), findsOneWidget);
    });
  });

  group('Forgot password screen (widget)', () {
    testWidgets('unknown email shows the same confirmation as a known one',
        (tester) async {
      final state = testState();
      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(state: state)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('reset-email-field')),
        'nobody@foodlink.test',
      );
      await tester.tap(find.text('Send reset email'));
      await tester.pumpAndSettle();
      expect(find.text(AccountStrings.resetEmailSent), findsOneWidget);
      expect(find.text('Back to log in'), findsOneWidget);
    });

    testWidgets('invalid email shows a field error', (tester) async {
      final state = testState();
      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(state: state)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('reset-email-field')),
        'not-an-email',
      );
      await tester.tap(find.text('Send reset email'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please enter a valid email address.'),
        findsOneWidget,
      );
      expect(find.text(AccountStrings.resetEmailSent), findsNothing);
    });

    testWidgets('login form links to the reset screen', (tester) async {
      final state = testState();
      await tester.pumpWidget(
        MaterialApp(home: AuthScreen(state: state)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Forgot password?'), findsOneWidget);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('Reset your password'), findsWidgets);
    });
  });
}
