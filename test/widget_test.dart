import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/dashboard_screen.dart';
import 'package:foodlink/screens/add_donation_screen.dart';
import 'package:foodlink/screens/ngo/ngo_dashboard_screen.dart';
import 'package:foodlink/screens/role_selection_screen.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/screens/welcome_screen.dart';

void main() {
  testWidgets('welcome opens role selection', (tester) async {
    await tester.pumpWidget(const FoodLinkApp());
    expect(find.text('FoodLink'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Choose Your Role'), findsOneWidget);
  });

  testWidgets('welcome login opens the preview form', (tester) async {
    await tester.pumpWidget(const FoodLinkApp());
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('View Demo'), findsOneWidget);
  });

  for (final role in ['Donor', 'NGO', 'Admin']) {
    testWidgets('$role selection opens its dashboard and returns home', (
      tester,
    ) async {
      await tester.pumpWidget(const FoodLinkApp());
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(role));
      await tester.pumpAndSettle();
      // 'Log In' appears twice on the Admin auth screen — the
      // AppBar title and the submit button — while 'Sign Up'
      // appears once (AppBar title only; its submit button reads
      // 'Create Account'). Both are genuine UI, not a duplication
      // bug, so the Admin case expects both widgets.
      expect(
        find.text(role == 'Admin' ? 'Log In' : 'Sign Up'),
        role == 'Admin' ? findsWidgets : findsOneWidget,
      );
      await tester.ensureVisible(find.text('View Demo'));
      await tester.tap(find.text('View Demo'));
      await tester.pumpAndSettle();
      // NGO / Admin now sign in as their seeded demo accounts and open
      // their real dashboards (no longer the legacy preview screen).
      expect(
        find.text(
          role == 'Donor'
              ? 'Donor Dashboard'
              : role == 'NGO'
              ? 'FoodLink NGO'
              : 'FoodLink - Admin',
        ),
        findsOneWidget,
      );
      // All three dashboards ask for logout confirmation.
      await tester.tap(
        find.byTooltip(role == 'Donor' ? 'Back to welcome' : 'Log out'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();
      expect(find.text('Get Started'), findsOneWidget);
    });
  }

  // Updated for Phase 1: the donor form now really creates a donation
  // (the old test asserted the preview message "Nothing was saved").
  testWidgets('donor form creates a donation', (tester) async {
    // The role-selection test above logs the shared DonorState
    // singleton out; creating a donation requires a signed-in donor
    // (DonorState.createDonation throws otherwise), so sign the
    // sample donor back in first.
    DonorState.instance.auth.loginAsSampleDonor();
    await tester.pumpWidget(
      const MaterialApp(home: DashboardScreen(role: 'Donor')),
    );
    await tester.tap(find.text('Add Donation'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Rice');
    await tester.enterText(find.byType(TextField).at(1), '5');
    await tester.enterText(find.byType(TextField).at(2), 'F-7, Islamabad');
    // The form's ListView is the scrollable to drag: picking
    // `find.byType(Scrollable).last` selects a TextField's internal
    // scrollable (viewport 72, range 0..0), which can never reveal
    // the submit button.
    // The submit button sits below the fold and ListView builds
    // children lazily, so it is not in the element tree yet: drag
    // the form's ListView up until the button is built and visible.
    // (scrollUntilVisible cannot target the ListView's Scrollable:
    // every TextField inside it has its own internal Scrollable.)
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Create Donation'), findsOneWidget);
    await tester.tap(find.text('Create Donation'));
    await tester.pumpAndSettle();
    expect(find.text('Donation created.'), findsOneWidget);
    expect(find.text('Donor Dashboard'), findsOneWidget);
  });

  // Updated for the NGO/Admin integration: the NGO pickup button now
  // creates a real request in the shared repository instead of
  // showing the old preview message.
  testWidgets('NGO pickup button creates a real request', (tester) async {
    // The role-selection test above logs the shared DonorState
    // singleton out; requesting a pickup requires a signed-in NGO.
    DonorState.instance.auth.loginAsSampleNgo();
    await tester.pumpWidget(
      const MaterialApp(home: DashboardScreen(role: 'NGO')),
    );
    await tester.pumpAndSettle();
    // The redesigned NGO dashboard is taller (hero + six-stat
    // overview), so the donation cards sit below the fold of the
    // default 800x600 test viewport and the ListView has not built
    // them yet. Scroll first, exactly as a user would — the same
    // pattern the donor-form test below uses to reveal its submit
    // button. The request flow itself is unchanged.
    await tester.drag(
      find.descendant(
        of: find.byType(NgoDashboardScreen),
        matching: find.byType(ListView),
      ),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    // The button sits below the fold of the default 800x600 test
    // viewport — the NGO dashboard is a scrollable list — so scroll
    // it into view first, exactly as a user would scroll. The
    // request itself is still created by the real shared state.
    await tester.ensureVisible(find.text('Request Pickup').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request Pickup').first);
    await tester.pumpAndSettle();
    // NGO module: Request Pickup now opens the request form (quantity
    // and proposed pickup time, SRS FR-13 / FR-14), pre-filled with
    // valid defaults. Submitting it creates the request and returns
    // to the dashboard with the same success message as before.
    expect(find.text('Quantity needed'), findsOneWidget);
    await tester.ensureVisible(find.text('Submit Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit Request'));
    await tester.pumpAndSettle();
    expect(find.text('Pickup request submitted successfully.'), findsOneWidget);
    expect(find.text('Request Submitted'), findsWidgets);
  });

  for (final width in [320.0, 800.0]) {
    testWidgets('simple screens fit at ${width}px', (tester) async {
      tester.view.physicalSize = Size(width, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final screen in [
        const WelcomeScreen(),
        const RoleSelectionScreen(),
        const AuthScreen(),
        const AuthScreen(role: 'NGO', isSignup: true),
        const DashboardScreen(role: 'Donor'),
        const DashboardScreen(role: 'NGO'),
        const DashboardScreen(role: 'Admin'),
        const AddDonationScreen(),
      ]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
