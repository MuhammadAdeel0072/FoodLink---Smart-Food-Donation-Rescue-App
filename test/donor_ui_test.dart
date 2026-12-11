import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/screens/add_donation_screen.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/donor/donation_details_screen.dart';
import 'package:foodlink/screens/donor/donation_history_screen.dart';
import 'package:foodlink/screens/donor/donor_dashboard_screen.dart';
import 'package:foodlink/screens/donor/donor_profile_screen.dart';
import 'package:foodlink/screens/donor/edit_donation_screen.dart';
import 'package:foodlink/screens/donor/edit_profile_screen.dart';
import 'package:foodlink/screens/donor/donor_notifications_screen.dart';
import 'package:foodlink/screens/donor/my_donations_screen.dart';
import 'package:foodlink/screens/donor/pickup_coordination_screen.dart';
import 'package:foodlink/screens/donor/pickup_requests_screen.dart';
import 'package:foodlink/screens/donor/request_details_screen.dart';
import 'package:foodlink/screens/role_selection_screen.dart';
import 'package:foodlink/screens/welcome_screen.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/donor/donor_cards.dart';

/// Donor UI/UX redesign checks: every Donor screen renders without
/// layout errors on small, normal and large screens (and with larger
/// text), and the redesigned interactions still drive the real
/// [DonorState] workflows.
///
/// Seed data: don-1 Cooked Rice (Requested, req-1 + req-2 pending),
/// don-2 Fresh Bread (Available), don-3 Vegetable Biryani (Reserved,
/// req-3 approved), don-4 Chicken Curry (Delivered), don-5 Seasonal
/// Fruit Box (Cancelled).

/// A button label inside the Fresh Bread (don-2) card. Since DEC-12 the
/// "Available" filter also lists Cooked Rice (pending requests hold no
/// quantity, BR-09), so actions are looked up within the right card.
Finder inBreadCard(String label) => find.descendant(
  of: find.ancestor(
    of: find.text('Fresh Bread'),
    matching: find.byType(DonorDonationCard),
  ),
  matching: find.text(label),
);

Future<void> tapInBreadCard(WidgetTester tester, String label) async {
  await tester.ensureVisible(inBreadCard(label));
  await tester.pumpAndSettle();
  await tester.tap(inBreadCard(label));
}

void main() {
  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: screen,
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Widget> donorScreens(DonorState state) => [
    const WelcomeScreen(),
    const RoleSelectionScreen(),
    const AuthScreen(),
    const AuthScreen(role: 'Donor', isSignup: true),
    DonorDashboardScreen(state: state),
    AddDonationScreen(state: state),
    EditDonationScreen(donationId: 'don-2', state: state),
    EditDonationScreen(donationId: 'don-3', state: state),
    MyDonationsScreen(state: state),
    DonationDetailsScreen(donationId: 'don-1', state: state),
    DonationDetailsScreen(donationId: 'don-3', state: state),
    DonationDetailsScreen(donationId: 'don-4', state: state),
    DonationDetailsScreen(donationId: 'don-5', state: state),
    PickupRequestsScreen(state: state),
    RequestDetailsScreen(requestId: 'req-1', state: state),
    RequestDetailsScreen(requestId: 'req-3', state: state),
    DonationHistoryScreen(state: state),
    DonorProfileScreen(state: state),
    EditProfileScreen(state: state),
    PickupCoordinationScreen(requestId: 'req-3', state: state),
    DonorNotificationsScreen(state: state),
  ];

  group('Donor screens fit common Android sizes', () {
    for (final size in const [
      Size(320, 640),
      Size(360, 740),
      Size(412, 915),
      Size(800, 1280),
    ]) {
      testWidgets('no layout errors at ${size.width}x${size.height}', (
        tester,
      ) async {
        await setSize(tester, size);
        final state = DonorState();
        for (final screen in donorScreens(state)) {
          await pump(tester, screen);
          expect(tester.takeException(), isNull, reason: '$screen');
        }
      });
    }

    testWidgets('no layout errors with 1.3x text at 360px', (tester) async {
      await setSize(tester, const Size(360, 740));
      final state = DonorState();
      for (final screen in donorScreens(state)) {
        await pump(tester, screen, textScale: 1.3);
        expect(tester.takeException(), isNull, reason: '$screen');
      }
    });
  });

  group('Donor workflows through the redesigned UI', () {
    testWidgets('dashboard shows pending prompt and opens filtered inbox', (
      tester,
    ) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      await pump(tester, DonorDashboardScreen(state: state));
      expect(find.text('2 requests need your decision'), findsOneWidget);
      await tester.tap(find.text('2 requests need your decision'));
      await tester.pumpAndSettle();
      expect(find.text('Pickup Requests'), findsOneWidget);
      // Only the two pending requests are listed.
      expect(find.text('Community Kitchen'), findsOneWidget);
      expect(find.text('City Food Bank'), findsNothing);
    });

    testWidgets('cancel from My Donations asks first, then cancels', (
      tester,
    ) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      await pump(
        tester,
        MyDonationsScreen(state: state, initialFilter: 'Available'),
      );
      expect(find.text('Fresh Bread'), findsOneWidget);
      await tapInBreadCard(tester, 'Cancel');
      await tester.pumpAndSettle();
      expect(find.text('Cancel this donation?'), findsOneWidget);
      // Dismissing keeps the donation.
      await tester.tap(find.text('Keep donation'));
      await tester.pumpAndSettle();
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.available,
      );
      await tapInBreadCard(tester, 'Cancel');
      await tester.pumpAndSettle();
      // SRS BR-13: a reason is required before the donation is cancelled.
      await tester.tap(find.text('Cancel Donation'));
      await tester.pumpAndSettle();
      expect(find.text('Please give a reason.'), findsOneWidget);
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.available,
      );
      await tester.tap(find.text('Food no longer available'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel Donation'));
      await tester.pumpAndSettle();
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.cancelled,
      );
      expect(
        state.donationRepository.getById('don-2')!.cancellationReason,
        'Food no longer available',
      );
      expect(find.text('“Fresh Bread” cancelled.'), findsOneWidget);
    });

    testWidgets('edit donation saves through DonorState', (tester) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      await pump(
        tester,
        MyDonationsScreen(state: state, initialFilter: 'Available'),
      );
      await tapInBreadCard(tester, 'Edit');
      await tester.pumpAndSettle();
      expect(find.text('Edit Donation'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Whole-wheat Bread');
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(
        state.donationRepository.getById('don-2')!.foodName,
        'Whole-wheat Bread',
      );
      expect(find.text('Donation updated.'), findsOneWidget);
    });

    testWidgets('form shows inline validation instead of submitting', (
      tester,
    ) async {
      final state = DonorState();
      final before = state.totalDonations;
      await pump(tester, AddDonationScreen(state: state));
      await tester.tap(find.text('Create Donation'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter the food name.'), findsOneWidget);
      expect(find.text('Enter a number.'), findsOneWidget);
      expect(state.totalDonations, before);
    });

    testWidgets('reject in the inbox asks first, then rejects', (tester) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      await pump(
        tester,
        PickupRequestsScreen(state: state, initialFilter: 'Pending'),
      );
      await tester.tap(find.text('Reject').first);
      await tester.pumpAndSettle();
      expect(find.text('Reject this request?'), findsOneWidget);
      await tester.tap(find.text('Reject').last);
      await tester.pumpAndSettle();
      final rejected = state.myRequests
          .where((r) => r.status == PickupRequestStatus.rejected)
          .length;
      expect(rejected, 2); // seeded req-4 + the one just rejected
      expect(find.textContaining('rejected.'), findsOneWidget);
    });

    testWidgets('approval is locked with a reason once one NGO is approved', (
      tester,
    ) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      state.approveRequest('req-1');
      await pump(
        tester,
        RequestDetailsScreen(requestId: 'req-2', state: state),
      );
      expect(
        find.textContaining('Another NGO is already approved'),
        findsOneWidget,
      );
      final approve = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Approve'),
      );
      expect(approve.onPressed, isNull);
    });

    testWidgets('request details approves after confirmation', (tester) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      await pump(
        tester,
        RequestDetailsScreen(requestId: 'req-1', state: state),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await tester.pumpAndSettle();
      expect(find.text('Approve this request?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pumpAndSettle();
      expect(
        state.requestRepository.getById('req-1')!.status,
        PickupRequestStatus.approved,
      );
      expect(
        state.donationRepository.getById('don-1')!.status,
        DonationStatus.reserved,
      );
    });

    testWidgets('reserved donation details explain the edit lock', (
      tester,
    ) async {
      final state = DonorState();
      await pump(
        tester,
        DonationDetailsScreen(donationId: 'don-3', state: state),
      );
      expect(find.textContaining('locked because'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
    });

    testWidgets('history lists only the donor’s own donations', (tester) async {
      final state = DonorState();
      state.auth.loginAsSampleNgo();
      state.updateNgoProfile(
        fullName: 'Iqtedar NGO',
        phone: '0333-4445556',
        description: 'Test',
        workingArea: 'G-9',
        communitiesServed: 'Families',
      );
      state.auth.loginAsSampleDonor();
      await pump(tester, DonationHistoryScreen(state: state));
      expect(find.text('Profile updated'), findsNothing);
      // The seeded "created" events are hours old; depending on the time
      // of day they sit below the first screen of the lazy list, so
      // scroll to them instead of assuming they are already built.
      for (
        var i = 0;
        i < 10 && find.text('Donation created').evaluate().isEmpty;
        i++
      ) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(find.text('Donation created'), findsWidgets);
      expect(find.text('Profile updated'), findsNothing);
    });

    testWidgets('profile log out asks first and signs out', (tester) async {
      final state = DonorState();
      state.auth.loginAsSampleDonor();
      await pump(tester, DonorProfileScreen(state: state));
      await tester.scrollUntilVisible(
        find.text('Log out'),
        200,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();
      expect(state.currentDonor, isNull);
    });
  });
}
