import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/auth_gate_screen.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/dashboard_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Auth gate (Phase 2): loading, signed-out, signed-in and logout
/// routing, driven through the [AuthRepository] contract with the test
/// fake — no network, no method channel, no live project.
///
/// The gate is the only place that decides the top-level screen, so
/// these tests pump it directly (and, for the demo-preview flow, the
/// full app on the shared singleton).

Future<void> pumpGate(WidgetTester tester, DonorState state) async {
  await tester.pumpWidget(MaterialApp(home: AuthGateScreen(state: state)));
  await tester.pumpAndSettle();
}

void main() {
  group('Auth gate routing', () {
    testWidgets('loading shows first, then Welcome when signed out', (
      tester,
    ) async {
      final state = testState();
      expect(state.currentDonor, isNull);
      await tester.pumpWidget(MaterialApp(home: AuthGateScreen(state: state)));
      // The first frame is the loading state: the gate has subscribed
      // but the first auth-state event has not arrived yet.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Get Started'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
    });

    testWidgets('signed-in Donor goes to the Donor dashboard', (tester) async {
      final state = testState();
      loginAsSampleDonor(state);
      await pumpGate(tester, state);
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
    });

    testWidgets('signed-in NGO goes to the NGO dashboard', (tester) async {
      final state = testState();
      loginAsSampleNgo(state);
      await pumpGate(tester, state);
      expect(find.text('FoodLink NGO'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
    });

    testWidgets('signed-in Admin goes to the Admin dashboard', (tester) async {
      final state = testState();
      loginAsSampleAdmin(state);
      await pumpGate(tester, state);
      expect(find.text('FoodLink Admin'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
    });

    testWidgets('password login routes to the dashboard, logout returns '
        'to Welcome', (tester) async {
      final state = testState();
      await pumpGate(tester, state);
      expect(find.text('Get Started'), findsOneWidget);
      await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      await tester.pumpAndSettle();
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
      await state.auth.logout();
      await tester.pumpAndSettle();
      expect(find.text('Get Started'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
    });

    testWidgets('registration routes to the verification gate, then '
        'to the dashboard once verified', (tester) async {
      final state = testState();
      await pumpGate(tester, state);
      await state.auth.register(
        name: 'Gate NGO',
        email: 'gate@foodlink.test',
        phone: '03001234567',
        password: 'Pass1234',
        role: UserRole.ngo,
      );
      await tester.pumpAndSettle();
      // Unverified: the verification screen, never the dashboard.
      expect(find.text('Verify your email address'), findsOneWidget);
      expect(find.text('FoodLink NGO'), findsNothing);
      expect(find.text('Get Started'), findsNothing);
      await verifyTestEmail(state, 'gate@foodlink.test');
      await tester.pumpAndSettle();
      expect(find.text('FoodLink NGO'), findsOneWidget);
      expect(find.text('Verify your email address'), findsNothing);
    });

    testWidgets('an authenticated account with a missing role document '
        'shows an error state, never a dashboard', (tester) async {
      // A restored Firebase session with no local profile reaches the
      // gate as a user with an empty role (Phase 1 fail-closed shape):
      // the trusted role document is missing, so no role is resolved.
      // The fake reproduces it through the public contract: add a
      // role-less account and sign in to it. The sign-in starts from
      // a pushed AuthScreen, so this also covers the gate dismissing
      // pushed routes when the error state takes over.
      final state = testState();
      await pumpGate(tester, state);
      final context = tester.element(find.text('Get Started'));
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => AuthScreen(state: state)));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      await state.auth.addUser(
        const UserModel(
          id: 'roleless-1',
          name: 'No Role',
          email: 'norole@foodlink.test',
          phone: '',
          role: '',
        ),
        password: 'Pass1234',
      );
      await state.auth.login(
        email: 'norole@foodlink.test',
        password: 'Pass1234',
      );
      await tester.pumpAndSettle();
      // Fail closed and visible: no dashboard of any role, the
      // pushed AuthScreen is dismissed, the unusable session is
      // ended — and the error screen stays instead of silently
      // bouncing to Welcome.
      expect(find.text('Donor Dashboard'), findsNothing);
      expect(find.text('FoodLink NGO'), findsNothing);
      expect(find.text('FoodLink Admin'), findsNothing);
      expect(find.text('Welcome back'), findsNothing);
      expect(find.text('Get Started'), findsNothing);
      expect(find.text("We couldn't open your account."), findsOneWidget);
      expect(
        find.text(
          "We couldn't establish a role for your account, so no "
          'dashboard can be shown. Your session has been ended.',
        ),
        findsOneWidget,
      );
      expect(find.text('Back to Welcome'), findsOneWidget);
      expect(state.auth.currentUser, isNull);
      // The action returns to Welcome.
      await tester.tap(find.text('Back to Welcome'));
      await tester.pumpAndSettle();
      expect(find.text("We couldn't open your account."), findsNothing);
      expect(find.text('Get Started'), findsOneWidget);
      expect(state.auth.currentUser, isNull);
    });

    testWidgets('a fresh sign-in clears the unresolvable-role error '
        'state', (tester) async {
      final state = testState();
      await pumpGate(tester, state);
      await state.auth.addUser(
        const UserModel(
          id: 'roleless-2',
          name: 'No Role',
          email: 'norole2@foodlink.test',
          phone: '',
          role: '',
        ),
        password: 'Pass1234',
      );
      await state.auth.login(
        email: 'norole2@foodlink.test',
        password: 'Pass1234',
      );
      await tester.pumpAndSettle();
      expect(find.text("We couldn't open your account."), findsOneWidget);
      expect(state.auth.currentUser, isNull);
      // A fresh sign-in with an established role clears the error
      // state without needing the button first.
      await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      await tester.pumpAndSettle();
      expect(find.text("We couldn't open your account."), findsNothing);
      expect(find.text('Donor Dashboard'), findsOneWidget);
    });

    testWidgets('failed login shows the error and the gate stays '
        'signed out', (tester) async {
      // Authentication errors must not route anywhere: a wrong
      // password shows the repository's generic error on the login
      // form, the session stays empty, and no dashboard is reached.
      // The login form is pushed over the gate with the test state
      // injected — the welcome screen's own Log In button opens the
      // form on the app singleton (the Firebase repository, which has
      // no Firebase app in tests); that navigation is covered by
      // widget_test instead.
      final state = testState();
      await pumpGate(tester, state);
      final context = tester.element(find.text('Get Started'));
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => AuthScreen(state: state)));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('auth-email-field')),
        'adeel@foodlink.demo',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password-field')),
        'wrong-password',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Log In'));
      await tester.pumpAndSettle();
      expect(find.text('Incorrect email or password.'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(state.auth.currentUser, isNull);
    });

    testWidgets('unknown role renders the safe screen, never a role '
        'shell', (tester) async {
      final state = testState();
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(role: 'Superuser', state: state),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("We couldn't open your account."), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
      expect(find.text('FoodLink NGO'), findsNothing);
      expect(find.text('FoodLink Admin'), findsNothing);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(state.auth.currentUser, isNull);
    });

    testWidgets('sign-in opens exactly one dashboard and Back '
        'cannot reach Welcome while signed in', (tester) async {
      // Phase 5 (DEC-18): no demo entry exists; a real session
      // (test fake here) routes through the gate — no screen pushes
      // a dashboard of its own.
      final state = testState();
      await tester.pumpWidget(FoodLinkApp(state: state));
      await tester.pumpAndSettle();
      expect(find.text('Get Started'), findsOneWidget);
      expect(find.text('Demo preview (sample data)'), findsNothing);
      await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      await tester.pumpAndSettle();
      // Exactly one dashboard: a second pushed dashboard would leave
      // a second 'Donor Dashboard' in the tree.
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
      // System Back from the dashboard must not reveal Welcome while
      // the session is live: the dashboard is the gate's home, so
      // there is no Welcome route underneath it. (tester.pageBack
      // taps an on-screen back button, which a first route has none
      // of — the system pop route is what the Back gesture sends.)
      final popped = await tester.binding.handlePopRoute();
      expect(popped, isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Donor Dashboard'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
      await state.auth.logout();
    });
    testWidgets('provisioning-pending account with no established role '
        'sees the pending-setup screen with a retry, not an error '
        'sign-out', (tester) async {
      final state = testState();
      await state.auth.addUser(
        const UserModel(
          id: 'pending-1',
          name: 'Pending User',
          email: 'pending@foodlink.test',
          phone: '',
          role: '',
          provisioningPending: true,
        ),
        password: 'Pass1234',
      );
      await pumpGate(tester, state);
      await state.auth.login(
        email: 'pending@foodlink.test',
        password: 'Pass1234',
      );
      await tester.pumpAndSettle();

      expect(find.text('Your account is being set up.'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
      expect(find.text("We couldn't open your account."), findsNothing);
      expect(find.text('Donor Dashboard'), findsNothing);
      // The session is kept so Check again can retry provisioning.
      expect(state.auth.currentUser?.provisioningPending, isTrue);
    });
  });
}
