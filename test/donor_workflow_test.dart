import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/screens/add_donation_screen.dart';
import 'package:foodlink/screens/donor/donation_details_screen.dart';
import 'package:foodlink/screens/donor/donor_dashboard_screen.dart';
import 'package:foodlink/screens/donor/donor_notifications_screen.dart';
import 'package:foodlink/screens/donor/pickup_requests_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/handover.dart';
import 'support/test_auth.dart';

/// Remaining Donor scope (SRS v2.0): divisibility (FR-11), food details
/// and declaration (FR-12), quantities (FR-14, FR-34), edit/cancel rules
/// with reasons (FR-15, BR-13), rejection reasons (FR-17), pickup
/// coordination (FR-18, FR-42), cancelling an approved pickup (FR-45),
/// transition history (FR-19, FR-39) and in-app notifications (FR-55,
/// FR-57, FR-59).
///
/// Seed data: don-1 Cooked Rice (Requested; req-1 Community Kitchen 6,
/// req-2 Hope Foundation 4, both pending), don-2 Fresh Bread (Available,
/// divisible), don-3 Vegetable Biryani (Reserved; req-3 City Food Bank
/// approved, pickup confirmed), don-4 Delivered, don-5 Cancelled.

const food = FoodInfo(
  foodTypeState: 'Cooked, still warm',
  storageMethod: 'Room temperature',
  packagingCondition: 'Sealed containers',
);

DonationModel create(
  DonorState state, {
  FoodInfo info = food,
  bool declared = true,
  bool divisible = false,
  DateTime? pickupStart,
  DateTime? pickupEnd,
}) {
  final now = DateTime.now();
  return state.createDonation(
    foodName: 'Lentil Soup',
    category: 'Cooked Food',
    quantity: 12,
    unit: 'portions',
    safeUseDeadline: now.add(const Duration(days: 1)),
    pickupStart: pickupStart ?? now.add(const Duration(hours: 1)),
    pickupEnd: pickupEnd ?? now.add(const Duration(hours: 3)),
    pickupArea: 'F-6 Markaz',
    divisible: divisible,
    foodInfo: info,
    declarationAccepted: declared,
  );
}

PickupRequestModel request(DonorState state, String id) =>
    state.requestRepository.getById(id)!;

DonationModel donation(DonorState state, String id) =>
    state.donationRepository.getById(id)!;

void main() {
  group('Listing creation (FR-10, FR-11, FR-12, BR-01)', () {
    test('stores divisibility, food details and the declaration', () {
      final state = testState();
      loginAsSampleDonor(state);
      final created = create(
        state,
        divisible: true,
        info: FoodInfo(
          foodTypeState: '  Cooked ',
          storageMethod: 'Fridge',
          packagingCondition: 'Sealed',
          preparedOrPackedAt: DateTime.now().subtract(const Duration(hours: 2)),
          allergens: 'Nuts',
        ),
      );
      final stored = donation(state, created.id);
      expect(stored.divisible, isTrue);
      expect(stored.declarationAccepted, isTrue);
      expect(stored.foodInfo!.foodTypeState, 'Cooked');
      expect(stored.foodInfo!.allergens, 'Nuts');
    });

    test('requires food type, storage and packaging', () {
      final state = testState();
      loginAsSampleDonor(state);
      for (final info in const [
        FoodInfo(
          foodTypeState: ' ',
          storageMethod: 'a',
          packagingCondition: 'b',
        ),
        FoodInfo(
          foodTypeState: 'a',
          storageMethod: '',
          packagingCondition: 'b',
        ),
        FoodInfo(
          foodTypeState: 'a',
          storageMethod: 'b',
          packagingCondition: '',
        ),
      ]) {
        expect(() => create(state, info: info), throwsArgumentError);
      }
      expect(state.totalDonations, 5);
    });

    test('rejects a future preparation time', () {
      final state = testState();
      loginAsSampleDonor(state);
      final info = FoodInfo(
        foodTypeState: 'Cooked',
        storageMethod: 'Fridge',
        packagingCondition: 'Sealed',
        preparedOrPackedAt: DateTime.now().add(const Duration(hours: 3)),
      );
      expect(() => create(state, info: info), throwsArgumentError);
    });

    test('requires the safety declaration', () {
      final state = testState();
      loginAsSampleDonor(state);
      expect(
        () => create(state, declared: false),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('declaration'),
          ),
        ),
      );
    });

    test('rejects a pickup window that has already ended', () {
      final state = testState();
      loginAsSampleDonor(state);
      final now = DateTime.now();
      expect(
        () => create(
          state,
          pickupStart: now.subtract(const Duration(hours: 3)),
          pickupEnd: now.subtract(const Duration(hours: 1)),
        ),
        throwsArgumentError,
      );
    });

    test('an NGO cannot create a donation', () {
      final state = testState();
      loginAsSampleNgo(state);
      expect(() => create(state), throwsStateError);
    });
  });

  group('Edit and cancel rules (FR-15, BR-13)', () {
    test('quantity cannot drop below a pending request', () {
      final state = testState();
      loginAsSampleDonor(state);
      final rice = donation(state, 'don-1'); // req-1 asks for 6
      final now = DateTime.now();
      DonationModel edit(double quantity) => state.updateDonation(
        rice,
        foodName: rice.foodName,
        category: rice.category,
        quantity: quantity,
        unit: rice.unit,
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 2)),
        pickupArea: rice.pickupArea,
      );
      expect(() => edit(5), throwsArgumentError);
      expect(edit(6).quantity, 6);
    });

    test('edit keeps food details and notifies pending NGOs', () {
      final state = testState();
      loginAsSampleDonor(state);
      final rice = donation(state, 'don-1');
      final now = DateTime.now();
      final updated = state.updateDonation(
        rice,
        foodName: 'Cooked Rice (plain)',
        category: rice.category,
        quantity: 10,
        unit: rice.unit,
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 2)),
        pickupArea: rice.pickupArea,
      );
      expect(updated.foodInfo, rice.foodInfo);
      expect(state.notificationsFor('ngo-1').first.type, 'donationUpdated');
    });

    test('only the owner donor can edit or cancel', () {
      final state = testState();
      final bread = donation(state, 'don-2');
      loginAsSampleNgo(state);
      expect(
        () => state.cancelDonation(bread.id, reason: 'x'),
        throwsStateError,
      );
      final now = DateTime.now();
      expect(
        () => state.updateDonation(
          bread,
          foodName: 'Changed',
          category: bread.category,
          quantity: 1,
          unit: bread.unit,
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now.add(const Duration(hours: 1)),
          pickupEnd: now.add(const Duration(hours: 2)),
          pickupArea: bread.pickupArea,
        ),
        throwsStateError,
      );
    });

    test('cancellation needs a reason', () {
      final state = testState();
      loginAsSampleDonor(state);
      expect(
        () => state.cancelDonation('don-2', reason: '   '),
        throwsArgumentError,
      );
      expect(donation(state, 'don-2').status, DonationStatus.available);
    });

    test('cancellation records the reason and notifies affected NGOs', () {
      final state = testState();
      loginAsSampleDonor(state);
      state.cancelDonation('don-1', reason: 'Food quality changed');
      expect(
        donation(state, 'don-1').cancellationReason,
        'Food quality changed',
      );
      for (final id in ['req-1', 'req-2']) {
        expect(request(state, id).status, PickupRequestStatus.cancelled);
        expect(request(state, id).decisionReason, 'Food quality changed');
      }
      expect(state.notificationsFor('ngo-1').first.type, 'donationCancelled');
      expect(state.notificationsFor('ngo-2').first.type, 'donationCancelled');
      // history is in insertion order, so the last entry is the newest.
      final entry = state.history.lastWhere((h) => h.donationId == 'don-1');
      expect(entry.eventType, 'donationCancelled');
      // BR-09: pending requests hold no quantity, so it was Available.
      expect(entry.fromStatus, 'Available');
      expect(entry.toStatus, 'Cancelled');
      expect(entry.reason, 'Food quality changed');
      expect(entry.actorName, 'Adeel Khan');
    });
  });

  group('Request decisions (FR-16, FR-17, FR-39)', () {
    test('rejection stores an optional reason and tells the NGO', () {
      final state = testState();
      loginAsSampleDonor(state);
      state.rejectRequest('req-1', reason: 'Already promised elsewhere');
      expect(
        request(state, 'req-1').decisionReason,
        'Already promised elsewhere',
      );
      final note = state.notificationsFor('ngo-1').first;
      expect(note.type, 'requestRejected');
      expect(note.body, contains('Already promised elsewhere'));
      state.rejectRequest('req-2');
      expect(request(state, 'req-2').decisionReason, isEmpty);
      // history is in insertion order, so the last entry is the newest.
      final entry = state.history.lastWhere((h) => h.donationId == 'don-1');
      // FR-39 / DEC-12: the request's own transition is recorded; the
      // listing stays Available (pending requests hold nothing, BR-09).
      expect(entry.requestFromStatus, 'Pending');
      expect(entry.requestToStatus, 'Rejected');
      expect(entry.fromStatus, 'Available');
      expect(entry.toStatus, 'Available');
    });

    test('approval notifies the NGO and reserves the quantity', () {
      final state = testState();
      loginAsSampleDonor(state);
      state.approveRequest('req-1');
      expect(state.notificationsFor('ngo-1').first.type, 'requestApproved');
      final q = state.quantitiesFor(donation(state, 'don-1'));
      expect(q.total, 10);
      expect(q.reserved, 6);
      expect(q.collected, 0);
      expect(q.availableToNgos, 0);
    });

    test('quantities for open and delivered donations', () {
      final state = testState();
      final open = state.quantitiesFor(donation(state, 'don-2'));
      expect(open.availableToNgos, 25);
      expect(open.reserved, 0);
      final reserved = state.quantitiesFor(donation(state, 'don-3'));
      expect(reserved.reserved, 10);
      expect(reserved.availableToNgos, 0);
    });
  });

  group('Pickup coordination (FR-18, FR-42, FR-59)', () {
    test('donor confirms time and private details after approval', () {
      final state = testState();
      loginAsSampleDonor(state);
      state.approveRequest('req-1');
      expect(state.pickupsAwaitingConfirmation.map((r) => r.id), ['req-1']);
      // Inside don-1's seeded pickup window at any time of day.
      final time = inWindowPickupTime(donation(state, 'don-1'));
      state.confirmPickup(
        'req-1',
        pickupTime: time,
        instructions: 'House 12, Street 4. Ring the side bell.',
      );
      final r = request(state, 'req-1');
      expect(r.isPickupConfirmed, isTrue);
      expect(r.confirmedPickupTime, time);
      expect(r.pickupInstructions, 'House 12, Street 4. Ring the side bell.');
      expect(state.pickupsAwaitingConfirmation, isEmpty);
      // FR-59: private details never appear in notification text, and
      // BR-15: they are not in the public request map.
      final note = state.notificationsFor('ngo-1').first;
      expect(note.type, 'pickupConfirmed');
      expect(note.body, isNot(contains('House 12')));
      expect(r.toMap().values, isNot(contains(r.pickupInstructions)));
      expect(
        state.history.where(
          (h) => h.eventType == 'pickupConfirmed' && h.requestId == 'req-1',
        ),
        hasLength(1),
      );
    });

    test('updating confirmed details records an update', () {
      final state = testState();
      loginAsSampleDonor(state);
      // req-3 is seeded with an open NGO reschedule proposal. Since Phase A
      // (FR-47) the donor must reply to it before changing the time.
      state.respondToReschedule('req-3', accept: false);
      state.confirmPickup(
        'req-3',
        // Inside don-3's pickup window (Phase 8).
        pickupTime: state.donationRepository
            .getById('don-3')!
            .pickupStart
            .add(const Duration(minutes: 90)),
        instructions: 'Back entrance.',
      );
      expect(state.notificationsFor('ngo-3').first.type, 'pickupUpdated');
      expect(state.history.last.eventType, 'pickupUpdated');
    });

    test('confirmation is validated', () {
      final state = testState();
      loginAsSampleDonor(state);
      final soon = DateTime.now().add(const Duration(hours: 1));
      // Pending request: not approved yet.
      expect(
        () => state.confirmPickup('req-1', pickupTime: soon, instructions: 'x'),
        throwsStateError,
      );
      state.approveRequest('req-1');
      expect(
        () => state.confirmPickup('req-1', pickupTime: soon, instructions: ' '),
        throwsArgumentError,
      );
      expect(
        () => state.confirmPickup(
          'req-1',
          pickupTime: DateTime.now().add(const Duration(days: 5)),
          instructions: 'x',
        ),
        throwsArgumentError,
      );
      expect(
        () => state.confirmPickup(
          'req-1',
          pickupTime: DateTime.now().subtract(const Duration(hours: 1)),
          instructions: 'x',
        ),
        throwsArgumentError,
      );
      // Another user cannot manage the donor's pickup.
      loginAsSampleNgo(state);
      expect(
        () => state.confirmPickup('req-1', pickupTime: soon, instructions: 'x'),
        throwsStateError,
      );
    });
  });

  group('Cancelling an approved pickup (FR-45, BR-13)', () {
    test('needs a reason, releases the reservation and notifies', () {
      final state = testState();
      loginAsSampleDonor(state);
      expect(
        () => state.cancelApprovedPickup('req-3', reason: ''),
        throwsArgumentError,
      );
      state.cancelApprovedPickup('req-3', reason: 'NGO did not respond');
      expect(request(state, 'req-3').status, PickupRequestStatus.cancelled);
      expect(request(state, 'req-3').decisionReason, 'NGO did not respond');
      expect(donation(state, 'don-3').status, DonationStatus.available);
      expect(state.notificationsFor('ngo-3').first.type, 'pickupCancelled');
      final entry = state.history.last;
      expect(entry.eventType, 'pickupCancelled');
      expect(entry.fromStatus, 'Reserved');
      expect(entry.toStatus, 'Available');
    });

    test('goes back to Available while other requests are pending', () {
      final state = testState();
      loginAsSampleDonor(state);
      state.approveRequest('req-1');
      state.cancelApprovedPickup('req-1', reason: 'Time no longer works');
      expect(donation(state, 'don-1').status, DonationStatus.available);
      // The remaining pending request can now be approved.
      state.approveRequest('req-2');
      expect(request(state, 'req-2').status, PickupRequestStatus.approved);
    });

    test('is not possible after collection', () async {
      final state = testState();
      await collectWithCode(state, 'req-3');
      loginAsSampleDonor(state);
      expect(
        () => state.cancelApprovedPickup('req-3', reason: 'Too late'),
        throwsStateError,
      );
    });
  });

  group('Notifications (FR-55, FR-57)', () {
    test('donor is told about new requests, collection and delivery', () async {
      final state = testState();
      loginAsSampleDonor(state);
      // Seeded: req-1, req-2 and the City Food Bank reschedule proposal.
      expect(state.unreadNotificationCount, 3);
      await collectWithCode(state, 'req-3');
      state.markRequestDelivered('req-3');
      loginAsSampleNgo(state);
      state.requestPickup('don-2', quantity: 5);
      loginAsSampleDonor(state);
      final types = state.myNotifications.map((n) => n.type).toList();
      expect(types.take(3), [
        'requestReceived',
        'donationDelivered',
        'donationCollected',
      ]);
      expect(state.unreadNotificationCount, 6);
    });

    test('mark one and mark all as read; only own notifications', () {
      final state = testState();
      loginAsSampleDonor(state);
      final first = state.myNotifications.first;
      state.markNotificationRead(first.id);
      expect(state.unreadNotificationCount, 2);
      loginAsSampleNgo(state);
      expect(() => state.markNotificationRead(first.id), throwsStateError);
      loginAsSampleDonor(state);
      state.markAllNotificationsRead();
      expect(state.unreadNotificationCount, 0);
    });
  });

  group('Model compatibility', () {
    test('donation map round-trips the new fields', () {
      final state = testState();
      final original = donation(state, 'don-5');
      final copy = DonationModel.fromMap(original.toMap());
      expect(copy.divisible, original.divisible);
      // Map times are stored in milliseconds, so compare at that precision.
      expect(copy.foodInfo!.foodTypeState, original.foodInfo!.foodTypeState);
      expect(copy.foodInfo!.storageMethod, original.foodInfo!.storageMethod);
      expect(
        copy.foodInfo!.packagingCondition,
        original.foodInfo!.packagingCondition,
      );
      expect(copy.foodInfo!.ingredients, original.foodInfo!.ingredients);
      expect(copy.foodInfo!.allergens, original.foodInfo!.allergens);
      expect(
        copy.foodInfo!.preparedOrPackedAt!.millisecondsSinceEpoch,
        original.foodInfo!.preparedOrPackedAt!.millisecondsSinceEpoch,
      );
      expect(copy.declarationAccepted, isTrue);
      expect(copy.cancellationReason, original.cancellationReason);
    });

    test('old maps without the new fields still load', () {
      final state = testState();
      final map = donation(state, 'don-2').toMap()
        ..remove('divisible')
        ..remove('foodType')
        ..remove('storageMethod')
        ..remove('packagingCondition')
        ..remove('declarationAccepted');
      final copy = DonationModel.fromMap(map);
      expect(copy.divisible, isFalse);
      expect(copy.foodInfo, isNull);
      expect(copy.declarationAccepted, isFalse);
    });
  });

  group('Donor UI flows', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
    }

    testWidgets('form asks for divisibility and the declaration', (
      tester,
    ) async {
      final state = testState();
      loginAsSampleDonor(state);
      await pump(tester, AddDonationScreen(state: state));
      await tester.tap(find.text('Create Donation'));
      await tester.pumpAndSettle();
      expect(
        find.text('Choose whether this donation can be split.'),
        findsOneWidget,
      );
      expect(
        find.text('Please confirm the food safety declaration.'),
        findsWidgets,
      );
      expect(
        find.text('Please describe the food type and state.'),
        findsOneWidget,
      );
      expect(state.totalDonations, 5);
    });

    testWidgets('donor confirms pickup from donation details', (tester) async {
      final state = testState();
      loginAsSampleDonor(state);
      state.approveRequest('req-1');
      await pump(
        tester,
        DonationDetailsScreen(donationId: 'don-1', state: state),
      );
      expect(find.text('Awaiting your confirmation'), findsOneWidget);
      await tester.ensureVisible(find.text('Confirm pickup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm pickup'));
      await tester.pumpAndSettle();
      // Empty instructions are not accepted.
      await tester.tap(find.text('Confirm Pickup'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please add the pickup address and instructions.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Exact address and instructions'),
        'Shop 3, Main Road. Ask for Bilal.',
      );
      await tester.tap(find.text('Confirm Pickup'));
      await tester.pumpAndSettle();
      expect(request(state, 'req-1').isPickupConfirmed, isTrue);
      expect(
        find.text('Pickup confirmed with Community Kitchen.'),
        findsOneWidget,
      );
      expect(find.text('Shop 3, Main Road. Ask for Bilal.'), findsOneWidget);
    });

    testWidgets('reject with a reason from the inbox', (tester) async {
      final state = testState();
      loginAsSampleDonor(state);
      await pump(
        tester,
        PickupRequestsScreen(state: state, initialFilter: 'Pending'),
      );
      await tester.tap(find.text('Reject').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quantity doesn’t match'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reject').last);
      await tester.pumpAndSettle();
      final rejected = state.myRequests.firstWhere(
        (r) => r.decisionReason == 'Quantity doesn’t match',
      );
      expect(rejected.status, PickupRequestStatus.rejected);
    });

    testWidgets('bell shows unread count and opens notifications', (
      tester,
    ) async {
      final state = testState();
      loginAsSampleDonor(state);
      await pump(tester, DonorDashboardScreen(state: state));
      expect(find.byTooltip('Notifications, 3 unread'), findsOneWidget);
      await tester.tap(find.byTooltip('Notifications, 3 unread'));
      await tester.pumpAndSettle();
      expect(find.byType(DonorNotificationsScreen), findsOneWidget);
      expect(find.text('New pickup request'), findsNWidgets(2));
      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      expect(state.unreadNotificationCount, 0);
      expect(find.text('Mark all read'), findsNothing);
    });

    testWidgets('pages appear without animation under reduced motion', (
      tester,
    ) async {
      final state = testState();
      loginAsSampleDonor(state);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: DonorDashboardScreen(state: state),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Notifications, 3 unread'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // No fade or slide wraps the new page while reduced motion is on.
      final page = find.byType(DonorNotificationsScreen);
      expect(page, findsOneWidget);
      expect(
        find.ancestor(of: page, matching: find.byType(FadeTransition)),
        findsNothing,
      );
      await tester.pumpAndSettle();
    });
  });
}
