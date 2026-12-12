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
/// tests for the verification gate screen and the reset screen. No network, no method
/// channel, no real email delivery — the fake records sends, and the
/// Firebase-platform tests in `firebase_auth_repository_test.dart`
/// cover the real repository against the fake platform.
void main() {
  group('Verification sending (fake contract)', () {
    test(
      'registration sends the verification email; user starts unverified',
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
        expect(auth.verificationEmailsSent, contains('verify@foodlink.test'));
      },
    );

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
      await expectLater(state.auth.sendEmailVerification(), throwsStateError);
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
    test('reset succeeds identically for known and unknown emails', () async {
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
      auth.throwNextResetError =
          'Too many reset emails. Please try again later.';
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
      expect(
        state.currentDonor?.verificationStatus,
        NgoVerificationStatus.verified,
      );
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
      expect(
        state.currentDonor?.verificationStatus,
        NgoVerificationStatus.notSubmitted,
      );
      expect(
        state.myNgoRequestBlockedReason,
        contains('Submit your verification information first'),
      );
    });

    test(
      'unverified email is reported before the NGO verification state',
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
      },
    );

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
      expect(state.auth.getUserById(donor.id)?.emailVerified, isFalse);
    });
  });

  group('Verification gate screen (widget)', () {
    Future<void> pumpGate(WidgetTester tester, DonorState state) async {
      await tester.pumpWidget(MaterialApp(home: AuthGateScreen(state: state)));
      await tester.pumpAndSettle();
    }

    Future<DonorState> unverifiedDonor(String email) async {
      final state = testState();
      await state.auth.register(
        name: 'Gate Donor',
        email: email,
        phone: '',
        password: 'password1',
      );
      return state;
    }

    testWidgets('unverified user sees the verification screen instead '
        'of the dashboard', (tester) async {
      final state = await unverifiedDonor('gate@foodlink.test');
      await pumpGate(tester, state);
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('gate@foodlink.test'), findsOneWidget);
      expect(find.text('Resend verification email'), findsOneWidget);
      expect(find.text("I've verified — check again"), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      // No dashboard underneath, and no dismiss action.
      expect(find.text('Donor Dashboard'), findsNothing);
      expect(find.byTooltip('Dismiss'), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('Back cannot bypass the verification gate', (tester) async {
      final state = await unverifiedDonor('back@foodlink.test');
      await pumpGate(tester, state);
      // PopScope handles the Back press (pop refused): the gate
      // screen stays and no dashboard/Welcome is revealed.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
      expect(find.text('Get Started'), findsNothing);
    });

    testWidgets('resend reports success only after sending, then cools '
        'down; check-again routes to the dashboard once verified', (
      tester,
    ) async {
      final state = await unverifiedDonor('gate2@foodlink.test');
      await pumpGate(tester, state);
      await tester.ensureVisible(find.text('Resend verification email'));
      await tester.tap(find.text('Resend verification email'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Verification email sent'), findsOneWidget);
      // Cooldown: the resend button is disabled with a countdown.
      expect(
        find.textContaining('You can resend the verification email again in'),
        findsOneWidget,
      );
      final resendButton = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.textContaining('You can resend'),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(resendButton.onPressed, isNull);
      // The user clicks the link; check-again reloads and the gate
      // routes to the dashboard.
      (state.auth as InMemoryLocalAuthRepository).setEmailVerified(
        email: 'gate2@foodlink.test',
        verified: true,
      );
      await tester.ensureVisible(find.text("I've verified — check again"));
      await tester.tap(find.text("I've verified — check again"));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsNothing);
      expect(find.text('Donor Dashboard'), findsOneWidget);
    });

    testWidgets('check-again while still unverified shows the pending '
        'notice and stays gated', (tester) async {
      final state = await unverifiedDonor('pending@foodlink.test');
      await pumpGate(tester, state);
      await tester.ensureVisible(find.text("I've verified — check again"));
      await tester.tap(find.text("I've verified — check again"));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your email is not verified yet'),
        findsOneWidget,
      );
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
    });

    testWidgets('resend failure is surfaced, never claimed as sent', (
      tester,
    ) async {
      final state = await unverifiedDonor('throttled@foodlink.test');
      (state.auth as InMemoryLocalAuthRepository).throwNextVerificationError =
          'Too many verification emails. Please try again later.';
      await pumpGate(tester, state);
      await tester.ensureVisible(find.text('Resend verification email'));
      await tester.tap(find.text('Resend verification email'));
      await tester.pump();
      await tester.pump();
      expect(
        find.textContaining('Too many verification emails'),
        findsOneWidget,
      );
      expect(find.textContaining('Verification email sent'), findsNothing);
      // Throttling starts the local cooldown too.
      expect(find.textContaining('You can resend'), findsOneWidget);
      // Let the cooldown timer finish so none is left pending.
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('Resend verification email'), findsOneWidget);
    });

    testWidgets('registration send failure is surfaced on the gate '
        'screen', (tester) async {
      final state = testState();
      (state.auth as InMemoryLocalAuthRepository).throwNextVerificationError =
          'No connection. Please check your network and try again.';
      await state.auth.register(
        name: 'No Send Donor',
        email: 'nosend@foodlink.test',
        phone: '',
        password: 'password1',
      );
      final auth = state.auth as InMemoryLocalAuthRepository;
      expect(auth.verificationEmailsSent, isEmpty);
      expect(auth.verificationSendFailure, isNotNull);
      await pumpGate(tester, state);
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(
        find.textContaining('the verification email could not be sent'),
        findsOneWidget,
      );
      expect(find.textContaining('Verification email sent'), findsNothing);
      expect(find.text('Donor Dashboard'), findsNothing);
    });

    testWidgets('verified sample accounts see no verification screen', (
      tester,
    ) async {
      final state = testState();
      loginAsSampleDonor(state);
      await pumpGate(tester, state);
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Verify your email address'), findsNothing);
    });

    testWidgets('sign out from the gate returns to Welcome', (tester) async {
      final state = await unverifiedDonor('signout@foodlink.test');
      await pumpGate(tester, state);
      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsNothing);
      expect(find.text('Get Started'), findsOneWidget);
      expect(state.auth.currentUser, isNull);
    });

    testWidgets('login of an unverified account lands on the gate with '
        'resend available', (tester) async {
      final state = await unverifiedDonor('relogin@foodlink.test');
      await state.auth.logout();
      await pumpGate(tester, state);
      expect(find.text('Get Started'), findsOneWidget);
      await state.auth.login(
        email: 'relogin@foodlink.test',
        password: 'password1',
      );
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('Resend verification email'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
    });

    testWidgets('unverified Admin is gated exactly like other roles', (
      tester,
    ) async {
      final state = testState();
      await state.auth.addUser(
        const UserModel(
          id: 'admin-unverified',
          name: 'Unverified Admin',
          email: 'admin-unverified@foodlink.test',
          phone: '',
          role: 'Admin',
          emailVerified: false,
        ),
        password: 'Admin@12345',
      );
      await pumpGate(tester, state);
      await state.auth.login(
        email: 'admin-unverified@foodlink.test',
        password: 'Admin@12345',
      );
      await tester.pumpAndSettle();
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('FoodLink Admin'), findsNothing);
    });

    testWidgets('unverified NGO is gated; verified NGO reaches its '
        'dashboard', (tester) async {
      final state = testState();
      await state.auth.register(
        name: 'Gate NGO',
        email: 'gate.ngo2@foodlink.test',
        phone: '03001234567',
        password: 'password123',
        role: UserRole.ngo,
      );
      await pumpGate(tester, state);
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('FoodLink NGO'), findsNothing);
      await verifyTestEmail(state, 'gate.ngo2@foodlink.test');
      await tester.pumpAndSettle();
      expect(find.text('FoodLink NGO'), findsOneWidget);
    });
  });

  group('Forgot password screen (widget)', () {
    testWidgets('unknown email shows the same confirmation as a known one', (
      tester,
    ) async {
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
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
      expect(find.text(AccountStrings.resetEmailSent), findsNothing);
    });

    testWidgets('login form links to the reset screen', (tester) async {
      final state = testState();
      await tester.pumpWidget(MaterialApp(home: AuthScreen(state: state)));
      await tester.pumpAndSettle();
      expect(find.text('Forgot password?'), findsOneWidget);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('Reset your password'), findsWidgets);
    });
  });
}
