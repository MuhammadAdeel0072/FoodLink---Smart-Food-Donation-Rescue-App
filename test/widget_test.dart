import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/core/theme/donor_theme.dart';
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
    await tester.pumpAndSettle();
    expect(find.text('FoodLink'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Choose Your Role'), findsOneWidget);
  });

  // Phase C (Task 4): the login form is real login only. The old
  // "View Demo" shortcut and the demo-credentials panel are gone; sample
  // accounts are reached through the separate Demo preview.
  testWidgets('welcome login opens the login form without demo shortcuts', (
    tester,
  ) async {
    await tester.pumpWidget(const FoodLinkApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('View Demo'), findsNothing);
    expect(find.text('Demo accounts'), findsNothing);
    expect(find.textContaining('demo1234'), findsNothing);
  });

  for (final role in ['Donor', 'NGO', 'Admin']) {
    testWidgets('$role selection opens its dashboard and returns home', (
      tester,
    ) async {
      await tester.pumpWidget(const FoodLinkApp());
      await tester.pumpAndSettle();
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
      // Phase C: role selection leads to real sign-up / login only. The
      // role's dashboard is reached through the labelled Demo preview on
      // the welcome screen instead of a shortcut on the auth form.
      expect(find.text('View Demo'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo preview (sample data)'));
      await tester.pumpAndSettle();
      final tile = find.text(
        role == 'Donor'
            ? 'Preview as the sample donor'
            : role == 'NGO'
            ? 'Preview as the sample NGO'
            : 'Preview as the sample administrator',
      );
      await tester.dragUntilVisible(
        tile,
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        find.text('Demo preview · sample data, not a real account'),
        findsOneWidget,
      );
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
      await tester.tap(find.byTooltip('Log out'));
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
    // Fields are found by label: the form now also has the SRS FR-11
    // divisibility choice, FR-12 food details and the safety declaration.
    // Each one is scrolled into view before it is used.
    Future<void> reveal(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }

    Future<void> fill(String label, String text) async {
      final field = find.widgetWithText(TextFormField, label);
      await reveal(field);
      await tester.enterText(field, text);
    }

    await fill('Food name', 'Rice');
    await fill('Quantity', '5');
    await reveal(find.text('One lot'));
    await tester.tap(find.text('One lot'));
    await fill('Food type and state', 'Cooked, warm');
    await fill('Storage method', 'Room temperature');
    await fill('Packaging condition', 'Sealed boxes');
    await fill('General pickup area', 'F-7, Islamabad');
    // Close the keyboard like a user would: a focused field scrolls
    // itself back into view, and the Photos section (FR-13, DEC-19) now
    // sits between it and the declaration.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await reveal(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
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

  // Donor bottom bar redesign: four destinations plus a raised green
  // centre button for creating a donation; History is no longer a tab
  // (it stays reachable from the dashboard quick action).
  group('Donor bottom bar', () {
    Future<void> pumpDonorShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DonorState.instance.auth.loginAsSampleDonor();
      await tester.pumpWidget(
        const MaterialApp(home: DashboardScreen(role: 'Donor')),
      );
      await tester.pumpAndSettle();
    }

    Finder barItem(String label) => find.descendant(
      of: find.byKey(const ValueKey('donor_bottom_bar')),
      matching: find.text(label),
    );

    testWidgets('shows four destinations and a green create button', (
      tester,
    ) async {
      await pumpDonorShell(tester);
      expect(tester.takeException(), isNull);
      expect(barItem('Home'), findsOneWidget);
      expect(barItem('My Donations'), findsOneWidget);
      expect(barItem('Pickup Requests'), findsOneWidget);
      expect(barItem('Profile'), findsOneWidget);
      expect(barItem('History'), findsNothing);
      // The only 'History' on screen is the dashboard quick action.
      expect(find.text('History'), findsOneWidget);
      expect(find.byTooltip('New donation'), findsOneWidget);
      final fab = find.descendant(
        of: find.byTooltip('New donation'),
        matching: find.byType(Container),
      );
      expect(fab, findsOneWidget);
      final decoration = tester.widget<Container>(fab).decoration;
      expect(decoration, isA<BoxDecoration>());
      expect(
        (decoration as BoxDecoration).color,
        DonorColors.primary,
        reason: 'the + button is the committed Donor green',
      );
    });

    testWidgets('create button opens the add-donation flow', (tester) async {
      await pumpDonorShell(tester);
      await tester.tap(find.byTooltip('New donation'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsWidgets);
      expect(find.text('Donor Dashboard'), findsNothing);
      // The submit button sits below the fold of the form's ListView
      // and is only built once scrolled into view (same pattern as
      // the 'donor form creates a donation' test above).
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Create Donation'), findsOneWidget);
    });

    testWidgets('Pickup Requests tab switches to the inbox', (tester) async {
      await pumpDonorShell(tester);
      await tester.tap(barItem('Pickup Requests'));
      await tester.pumpAndSettle();
      expect(find.text('Donor Dashboard'), findsNothing);
      // The inbox is a lazily-built ListView, and earlier tests in this
      // file add items to the shared singleton state, so the seeded
      // request can sit below the fold — scroll until it is built,
      // the same pattern donor_test.dart uses for its lists.
      await tester.scrollUntilVisible(
        find.text('Community Kitchen'),
        200,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Community Kitchen'), findsWidgets);
    });

    testWidgets('History stays reachable from the dashboard', (tester) async {
      await pumpDonorShell(tester);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      // The history screen's AppBar title; the dashboard (offstage)
      // is skipped by the finder, so this is the pushed screen.
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Donor Dashboard'), findsNothing);
    });
  });
}
