import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/ngo_request_stage.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/ngo/ngo_about_screen.dart';
import 'package:foodlink/screens/ngo/ngo_browse_donations_screen.dart';
import 'package:foodlink/screens/ngo/ngo_dashboard_screen.dart';
import 'package:foodlink/screens/ngo/ngo_donation_details_screen.dart';
import 'package:foodlink/screens/ngo/ngo_my_requests_screen.dart';
import 'package:foodlink/screens/ngo/ngo_profile_screen.dart';
import 'package:foodlink/screens/ngo/ngo_request_details_screen.dart';
import 'package:foodlink/screens/ngo/ngo_request_pickup_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/handover.dart';
import 'support/test_auth.dart';

/// Required food information for test listings (SRS FR-12).
const testFoodInfo = FoodInfo(
  foodTypeState: 'Cooked, still warm',
  storageMethod: 'Room temperature',
  packagingCondition: 'Sealed containers',
);

/// Seeded state (see DonorState._seedSampleData): don-1 Requested
/// (req-1, req-2 pending from other NGOs), don-2 Available, don-3
/// Reserved (req-3 approved for ngo-3), don-4 Delivered, don-5
/// Cancelled. The sample NGO is ngo-iqtedar with no requests.
DonorState ngoState() {
  final state = testState();
  loginAsSampleNgo(state);
  return state;
}

DonationModel _donation(
  String id, {
  DonationStatus status = DonationStatus.available,
  Duration deadlineIn = const Duration(days: 2),
  String category = 'Bakery',
  String area = 'G-9 Markaz, Islamabad',
  String food = 'Test Food',
}) {
  final now = DateTime.now();
  return DonationModel(
    id: id,
    donorId: 'donor-1',
    donorName: 'Adeel Khan',
    foodName: food,
    category: category,
    quantity: 10,
    unit: 'portions',
    safeUseDeadline: now.add(deadlineIn),
    pickupStart: now.add(const Duration(hours: 1)),
    pickupEnd: now.add(const Duration(hours: 3)),
    pickupArea: area,
    status: status,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('Pickup request submission (FR-13, FR-14)', () {
    test('custom quantity, proposed time and message are stored', () {
      final state = ngoState();
      // Inside don-2's seeded pickup window at any time of day
      // (fixed clock window; now + 2h alone fails before 07:00).
      final time = inWindowPickupTime(
        state.donationRepository.getById('don-2')!,
      );
      final request = state.requestPickup(
        'don-2',
        quantity: 10,
        proposedPickupTime: time,
        message: '  Our van arrives at 2pm.  ',
      );
      expect(request.requestedQuantity, 10);
      expect(request.proposedPickupTime, time);
      expect(request.message, 'Our van arrives at 2pm.');
      expect(request.ngoContact, contains('iqtedarNGO@gmail.com'));
      expect(request.ngoContact, contains('+923001112223'));
      // BR-09 / DEC-12: a pending request holds no quantity, so the
      // listing stays Available.
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.available,
      );
      expect(
        state.sortedHistory.first.description,
        'Pickup request received from Iqtedar NGO.',
      );
    });

    test('invalid quantity, time and message are rejected', () {
      final state = ngoState();
      final deadline = state.donationRepository
          .getById('don-2')!
          .safeUseDeadline;
      expect(
        () => state.requestPickup('don-2', quantity: 0),
        throwsArgumentError,
      );
      expect(
        () => state.requestPickup('don-2', quantity: -1),
        throwsArgumentError,
      );
      expect(
        () => state.requestPickup('don-2', quantity: 26),
        throwsArgumentError,
      );
      expect(
        () => state.requestPickup(
          'don-2',
          proposedPickupTime: DateTime.now().subtract(const Duration(hours: 1)),
        ),
        throwsArgumentError,
      );
      expect(
        () => state.requestPickup(
          'don-2',
          proposedPickupTime: deadline.add(const Duration(minutes: 1)),
        ),
        throwsArgumentError,
      );
      expect(
        () => state.requestPickup('don-2', message: 'x' * 301),
        throwsArgumentError,
      );
      // Nothing was created by the failed attempts.
      expect(state.myNgoRequests, isEmpty);
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.available,
      );
    });

    test('ineligible donations cannot receive new requests', () {
      final state = ngoState();
      for (final status in [
        DonationStatus.draft,
        DonationStatus.cancelled,
        DonationStatus.reserved,
        DonationStatus.collected,
        DonationStatus.completed,
        DonationStatus.expired,
        DonationStatus.underReview,
      ]) {
        state.donationRepository.create(_donation('d-$status', status: status));
        expect(
          () => state.requestPickup('d-$status'),
          throwsStateError,
          reason: '$status must not accept requests',
        );
      }
      state.donationRepository.create(
        _donation('d-expired', deadlineIn: const Duration(minutes: -5)),
      );
      expect(() => state.requestPickup('d-expired'), throwsStateError);
      expect(() => state.requestPickup('missing'), throwsStateError);
    });

    test('a suspended NGO cannot request, cancel or update', () async {
      final state = ngoState();
      final request = state.requestPickup('don-2');
      loginAsSampleAdmin(state);
      state.suspendUser('ngo-iqtedar', reason: 'Policy check');
      await state.auth.logout();
      await expectLater(
        state.auth.login(email: 'iqtedarNGO@gmail.com', password: 'Pass1234'),
        throwsArgumentError,
      );
      // loginAsSampleNgo skips the suspension check, so the state
      // guards themselves must reject the in-flight session.
      loginAsSampleNgo(state);
      final suspended = throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('suspended'),
        ),
      );
      expect(() => state.requestPickup('don-1'), suspended);
      expect(
        () => state.cancelPickupRequest(request.id, reason: 'No longer needed'),
        suspended,
      );
      expect(
        () => state.updateNgoProfile(
          fullName: 'X',
          description: '',
          workingArea: 'Islamabad',
          communitiesServed: '',
        ),
        suspended,
      );
      expect(
        state.requestRepository.getById(request.id)!.status,
        PickupRequestStatus.pending,
      );
    });
  });

  // SRS v2.0 FR-32 / BR-13: cancelling a pending request now needs a
  // reason, so every call below passes one. The assertions are unchanged.
  group('Cancelling own requests (FR-15)', () {
    test('NGO cancels its pending request; donation returns to Available', () {
      final state = ngoState();
      final request = state.requestPickup('don-2');
      state.cancelPickupRequest(request.id, reason: 'No longer needed');
      expect(
        state.requestRepository.getById(request.id)!.status,
        PickupRequestStatus.cancelled,
      );
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.available,
      );
      expect(
        state.requestStage(state.myNgoRequests.first),
        NgoRequestStage.cancelled,
      );
      expect(state.sortedHistory.first.eventLabel, 'Request cancelled');
      // A cancelled request does not block a fresh request.
      expect(state.requestPickup('don-2').status, PickupRequestStatus.pending);
    });

    test('donation stays Requested while other NGOs are pending', () {
      final state = ngoState();
      final request = state.requestPickup('don-1');
      state.cancelPickupRequest(request.id, reason: 'No longer needed');
      expect(
        state.donationRepository.getById('don-1')!.status,
        DonationStatus.available,
      );
    });

    test('cannot cancel another NGO\'s request or a non-pending one', () {
      final state = ngoState();
      expect(
        () => state.cancelPickupRequest('req-1', reason: 'No longer needed'),
        throwsStateError,
      );
      final request = state.requestPickup('don-2');
      loginAsSampleDonor(state);
      expect(
        () => state.cancelPickupRequest(request.id, reason: 'No longer needed'),
        throwsStateError,
      );
      state.approveRequest(request.id);
      loginAsSampleNgo(state);
      expect(
        () => state.cancelPickupRequest(request.id, reason: 'No longer needed'),
        throwsStateError,
      );
      expect(
        () => state.cancelPickupRequest('nope', reason: 'No longer needed'),
        throwsStateError,
      );
    });
  });

  group('Full Donor → NGO → Admin workflow (FR-12 – FR-18, FR-22, FR-26)', () {
    test(
      'create, browse, request, approve, collect, deliver, monitor',
      () async {
        final state = testState();
        // 1. Donor creates a donation.
        loginAsSampleDonor(state);
        final now = DateTime.now();
        final created = state.createDonation(
          foodName: 'Lentil Soup',
          category: 'Cooked Food',
          quantity: 12,
          unit: 'portions',
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now.add(const Duration(hours: 1)),
          pickupEnd: now.add(const Duration(hours: 4)),
          pickupArea: 'F-6, Islamabad',
          divisible: false,
          foodInfo: testFoodInfo,
          declarationAccepted: true,
        );

        // 2. NGO browses and finds it.
        loginAsSampleNgo(state);
        expect(
          state.ngoAvailableDonations.any((d) => d.id == created.id),
          isTrue,
        );
        final found = DonorState.filterNgoDonations(
          state.ngoAvailableDonations,
          query: 'lentil',
        );
        expect(found.single.id, created.id);

        // 3. NGO submits a whole-lot request (non-divisible, Phase 8).
        final request = state.requestPickup(
          created.id,
          quantity: 12,
          proposedPickupTime: now.add(const Duration(hours: 2)),
        );
        expect(state.requestStage(request), NgoRequestStage.pending);
        expect(state.ngoPendingCount, 1);

        // A second NGO requests too.
        await state.auth.login(
          email: 'hope@foodlink.demo',
          password: 'demo1234',
        );
        final competing = state.requestPickup(created.id);

        // 4. Only the owning donor may decide.
        await state.auth.register(
          name: 'Other Donor',
          email: 'other@foodlink.demo',
          phone: '0300-0000000',
          password: 'secret1',
          role: UserRole.donor,
        );
        expect(() => state.approveRequest(request.id), throwsStateError);
        expect(() => state.rejectRequest(request.id), throwsStateError);
        loginAsSampleAdmin(state);
        expect(() => state.approveRequest(request.id), throwsStateError);

        loginAsSampleDonor(state);
        state.approveRequest(request.id);
        expect(
          state.donationRepository.getById(created.id)!.status,
          DonationStatus.reserved,
        );
        // Only one approved active request per donation.
        expect(() => state.approveRequest(competing.id), throwsStateError);
        state.rejectRequest(competing.id);
        // Reserved donation stays reserved after rejecting the other one.
        expect(
          state.donationRepository.getById(created.id)!.status,
          DonationStatus.reserved,
        );

        // 5. NGO sees the approval; donation left the browse list.
        loginAsSampleNgo(state);
        expect(
          state.requestStage(state.myNgoRequests.first),
          NgoRequestStage.approved,
        );
        expect(state.ngoApprovedCount, 1);
        expect(
          state.ngoAvailableDonations.any((d) => d.id == created.id),
          isFalse,
        );
        // A third NGO cannot request a reserved donation.
        await state.auth.login(
          email: 'cityfood@foodlink.demo',
          password: 'demo1234',
        );
        expect(() => state.requestPickup(created.id), throwsStateError);
        // The rejected NGO sees Rejected as a final status.
        await state.auth.login(
          email: 'hope@foodlink.demo',
          password: 'demo1234',
        );
        final hopeView = state.myNgoRequests.firstWhere(
          (r) => r.id == competing.id,
        );
        expect(state.requestStage(hopeView), NgoRequestStage.rejected);
        expect(state.ngoPastRequests.any((r) => r.id == competing.id), isTrue);
        // Hope cannot collect someone else's approved request.
        expect(() => state.markRequestCollected(request.id), throwsStateError);

        // 6. The requesting NGO collects, then delivers.
        loginAsSampleNgo(state);
        expect(() => state.markRequestDelivered(request.id), throwsStateError);
        // DEC-03: approved is not enough; the donor schedules the pickup and
        // the NGO enters the one-time code.
        expect(() => state.markRequestCollected(request.id), throwsStateError);
        await collectWithCode(state, request.id);
        expect(
          state.donationRepository.getById(created.id)!.status,
          DonationStatus.collected,
        );
        expect(
          state.requestStage(state.myNgoRequests.first),
          NgoRequestStage.collected,
        );
        expect(state.ngoCollectedCount, 1);
        expect(() => state.markRequestCollected(request.id), throwsStateError);
        state.markRequestDelivered(request.id);
        expect(
          state.donationRepository.getById(created.id)!.status,
          DonationStatus.completed,
        );
        expect(() => state.markRequestDelivered(request.id), throwsStateError);
        expect(state.ngoDeliveredCount, 1);
        expect(state.ngoActiveRequests, isEmpty);
        expect(state.ngoPastRequests.single.id, request.id);

        // 7. Donor and Admin see the same final records.
        loginAsSampleDonor(state);
        final history = state.sortedHistory
            .where((h) => h.donationId == created.id)
            .map((h) => h.eventType)
            .toList();
        expect(
          history,
          containsAll(<String>[
            'created',
            'requestReceived',
            'requestApproved',
            'requestRejected',
            'donationCollected',
            'donationDelivered',
          ]),
        );
        loginAsSampleAdmin(state);
        expect(state.donationCountByStatus(DonationStatus.completed), 2);
        expect(
          state.allRequests.firstWhere((r) => r.id == request.id).status,
          PickupRequestStatus.delivered,
        );
        expect(
          state.allRequests.firstWhere((r) => r.id == competing.id).status,
          PickupRequestStatus.rejected,
        );
      },
    );

    test('donor and admin cannot mark collection or delivery', () async {
      final state = testState();
      loginAsSampleDonor(state);
      expect(() => state.markRequestCollected('req-3'), throwsStateError);
      loginAsSampleAdmin(state);
      expect(() => state.markRequestCollected('req-3'), throwsStateError);
      expect(() => state.markRequestDelivered('req-3'), throwsStateError);
      // ngo-3 (City Food Bank) owns req-3 and can collect it with the
      // donor's pickup code.
      await collectWithCode(state, 'req-3');
      expect(
        state.donationRepository.getById('don-3')!.status,
        DonationStatus.collected,
      );
    });

    test(
      'pending requests cannot be collected; expired food is refused',
      () async {
        final state = ngoState();
        final request = state.requestPickup('don-2');
        expect(() => state.markRequestCollected(request.id), throwsStateError);
        loginAsSampleDonor(state);
        state.approveRequest(request.id);
        await scheduleAsDonor(state, request.id);
        // Simulate the deadline passing after the pickup was scheduled.
        final donation = state.donationRepository.getById('don-2')!;
        state.donationRepository.update(
          donation.copyWith(
            safeUseDeadline: DateTime.now().subtract(
              const Duration(minutes: 1),
            ),
          ),
        );
        loginAsSampleNgo(state);
        expect(
          () => state.markRequestCollected(
            request.id,
            pickupCode: state.requestRepository.getById(request.id)!.pickupCode,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('safe-use deadline'),
            ),
          ),
        );
      },
    );

    test('approval is refused for removed or expired donations', () {
      final state = ngoState();
      final request = state.requestPickup('don-2');
      loginAsSampleDonor(state);
      final donation = state.donationRepository.getById('don-2')!;
      state.donationRepository.update(
        donation.copyWith(
          safeUseDeadline: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      expect(() => state.approveRequest(request.id), throwsStateError);
      state.donationRepository.update(
        donation.copyWith(status: DonationStatus.cancelled),
      );
      expect(() => state.approveRequest(request.id), throwsStateError);
    });

    test('admin removal cancels the NGO\'s pending request', () {
      final state = ngoState();
      final request = state.requestPickup('don-2');
      loginAsSampleAdmin(state);
      state.removeDonation('don-2', reason: 'Policy check');
      loginAsSampleNgo(state);
      expect(
        state.requestStage(state.myNgoRequests.single),
        NgoRequestStage.cancelled,
      );
      expect(
        state.requestRepository.getById(request.id)!.status,
        PickupRequestStatus.cancelled,
      );
    });
  });

  group('Browsing, statistics and profile (FR-04, FR-12, FR-19, FR-20)', () {
    test('filterNgoDonations: search, category, location, deadline', () {
      final now = DateTime.now();
      final list = <DonationModel>[
        _donation(
          'a',
          food: 'Fresh Bread',
          deadlineIn: const Duration(hours: 5),
        ),
        _donation(
          'b',
          food: 'Chicken Rice',
          category: 'Cooked Food',
          area: 'F-7 Markaz, Islamabad',
          deadlineIn: const Duration(days: 2),
        ),
        _donation(
          'c',
          food: 'Apples',
          category: 'Fruits',
          deadlineIn: const Duration(days: 5),
        ),
      ];
      List<String> ids(List<DonationModel> l) => l.map((d) => d.id).toList();
      expect(ids(DonorState.filterNgoDonations(list)), ['a', 'b', 'c']);
      expect(ids(DonorState.filterNgoDonations(list, query: 'RICE')), ['b']);
      expect(ids(DonorState.filterNgoDonations(list, query: 'f-7')), ['b']);
      expect(ids(DonorState.filterNgoDonations(list, category: 'Fruits')), [
        'c',
      ]);
      expect(
        ids(DonorState.filterNgoDonations(list, area: 'G-9 Markaz, Islamabad')),
        ['a', 'c'],
      );
      expect(
        ids(
          DonorState.filterNgoDonations(
            list,
            deadlineWithin: const Duration(hours: 24),
            now: now,
          ),
        ),
        ['a'],
      );
      expect(
        ids(
          DonorState.filterNgoDonations(
            list,
            deadlineWithin: const Duration(days: 3),
            now: now,
          ),
        ),
        ['a', 'b'],
      );
      expect(DonorState.filterNgoDonations(list, query: 'pizza'), isEmpty);
    });

    test('pickup areas and open-request lookup', () {
      final state = ngoState();
      expect(state.ngoPickupAreas, [
        'F-7 Markaz, Islamabad',
        'G-9 Markaz, Islamabad',
      ]);
      expect(state.myOpenRequestFor('don-2'), isNull);
      final request = state.requestPickup('don-2');
      expect(state.myOpenRequestFor('don-2')?.id, request.id);
    });

    test('NGO statistics are computed live', () {
      final state = ngoState();
      expect(state.ngoPendingCount, 0);
      final r1 = state.requestPickup('don-1');
      final r2 = state.requestPickup('don-2');
      expect(state.ngoPendingCount, 2);
      loginAsSampleDonor(state);
      state.rejectRequest(r1.id);
      state.approveRequest(r2.id);
      loginAsSampleNgo(state);
      expect(state.ngoPendingCount, 0);
      expect(state.ngoApprovedCount, 1);
      expect(state.ngoRejectedCount, 1);
      expect(state.ngoActiveRequests.length, 1);
      expect(state.ngoPastRequests.length, 1);
    });

    test('profile update saves phone and validates it', () {
      final state = ngoState();
      state.updateNgoProfile(
        fullName: 'Iqtedar NGO',
        description: 'Food rescue.',
        workingArea: 'Islamabad',
        communitiesServed: 'Families',
        phone: '0333-4445556',
      );
      expect(state.currentDonor?.phone, '0333-4445556');
      expect(state.auth.getUserById('ngo-iqtedar')?.phone, '0333-4445556');
      expect(
        () => state.updateNgoProfile(
          fullName: 'Changed',
          description: '',
          workingArea: 'Islamabad',
          communitiesServed: '',
          phone: '123',
        ),
        throwsStateError,
      );
      // Invalid phone leaves the profile untouched.
      expect(state.currentDonor?.name, 'Iqtedar NGO');
    });
  });

  group('NGO screens (widget)', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
    }

    void tall(WidgetTester tester, [double width = 800]) {
      tester.view.physicalSize = Size(width, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('dashboard shows live statistics and updates on approval', (
      tester,
    ) async {
      tall(tester);
      final state = ngoState();
      final request = state.requestPickup('don-2');
      await pump(tester, NgoDashboardScreen(state: state));
      expect(find.text('FoodLink NGO'), findsOneWidget);
      expect(find.text('Welcome, Iqtedar NGO!'), findsOneWidget);
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Needs your action'), findsNothing);
      loginAsSampleDonor(state);
      state.approveRequest(request.id);
      // DEC-03: collection opens once the donor schedules the pickup.
      await scheduleAsDonor(state, request.id);
      loginAsSampleNgo(state);
      state.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Needs your action'), findsOneWidget);
      expect(find.text('Mark Collected'), findsOneWidget);
    });

    testWidgets('browse search narrows results and shows empty state', (
      tester,
    ) async {
      tall(tester);
      final state = ngoState();
      await pump(tester, NgoBrowseDonationsScreen(state: state));
      expect(find.text('Cooked Rice'), findsOneWidget);
      expect(find.text('Fresh Bread'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'bread');
      await tester.pumpAndSettle();
      expect(find.text('Cooked Rice'), findsNothing);
      expect(find.text('Fresh Bread'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'pizza');
      await tester.pumpAndSettle();
      expect(find.text('No matching donations'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Cooked Rice'), findsOneWidget);
    });

    testWidgets('request form validates quantity and submits a request', (
      tester,
    ) async {
      tall(tester);
      final state = ngoState();
      await pump(
        tester,
        NgoDonationDetailsScreen(donationId: 'don-2', state: state),
      );
      expect(find.text('Pickup window'), findsOneWidget);
      expect(find.text('Safe-use deadline'), findsOneWidget);
      await tester.tap(find.text('Request Pickup'));
      await tester.pumpAndSettle();
      expect(find.byType(NgoRequestPickupScreen), findsOneWidget);
      final quantity = find.widgetWithText(TextFormField, 'Quantity needed');
      await tester.enterText(quantity, '99');
      await tester.tap(find.text('Submit Request'));
      await tester.pumpAndSettle();
      expect(find.text('Cannot exceed 25 pieces.'), findsOneWidget);
      expect(state.myNgoRequests, isEmpty);
      await tester.enterText(quantity, '12');
      await tester.tap(find.text('Submit Request'));
      await tester.pumpAndSettle();
      expect(
        find.text('Pickup request submitted successfully.'),
        findsOneWidget,
      );
      expect(find.text('Request Submitted'), findsOneWidget);
      expect(find.text('You have requested this donation'), findsOneWidget);
      expect(state.myNgoRequests.single.requestedQuantity, 12);
    });

    testWidgets('My Requests: cancel a pending request through the dialog', (
      tester,
    ) async {
      tall(tester);
      final state = ngoState();
      state.requestPickup('don-2');
      await pump(tester, NgoMyRequestsScreen(state: state));
      expect(find.text('Current (1)'), findsOneWidget);
      await tester.tap(find.text('Cancel Request'));
      await tester.pumpAndSettle();
      // Dismissing the dialog keeps the request.
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(state.ngoPendingCount, 1);
      await tester.tap(find.text('Cancel Request'));
      await tester.pumpAndSettle();
      // FR-32: a reason is required; confirming without one keeps the
      // dialog open and the request pending.
      await tester.tap(find.text('Cancel Request').last);
      await tester.pumpAndSettle();
      expect(state.ngoPendingCount, 1);
      await tester.tap(find.text('No longer needed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel Request').last);
      await tester.pumpAndSettle();
      expect(find.text('Pickup request cancelled.'), findsOneWidget);
      expect(find.text('Current (0)'), findsOneWidget);
      expect(find.text('Previous (1)'), findsOneWidget);
      expect(state.ngoCancelledCount, 1);
    });

    testWidgets('request details: collect then deliver with confirmation', (
      tester,
    ) async {
      tall(tester);
      final state = ngoState();
      final request = state.requestPickup('don-2');
      loginAsSampleDonor(state);
      state.approveRequest(request.id);
      final code = (await scheduleAsDonor(state, request.id)).pickupCode;
      loginAsSampleNgo(state);
      await pump(
        tester,
        NgoRequestDetailsScreen(requestId: request.id, state: state),
      );
      // Donor contact is shared after approval.
      expect(find.text('Donor phone'), findsOneWidget);
      await tester.tap(find.text('Mark Collected'));
      await tester.pumpAndSettle();
      // Without the code the form refuses (DEC-03).
      await tester.tap(find.text('Mark Collected').last);
      await tester.pumpAndSettle();
      expect(find.text('Enter the 6-digit pickup code.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('pickup-code-field')),
        code,
      );
      await tester.tap(find.text('Mark Collected').last);
      await tester.pumpAndSettle();
      expect(find.text('Donation marked as collected.'), findsOneWidget);
      await tester.tap(find.text('Mark Delivered'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark Delivered').last);
      await tester.pumpAndSettle();
      expect(
        state.donationRepository.getById('don-2')!.status,
        DonationStatus.completed,
      );
      expect(find.text('Mark Delivered'), findsNothing);
      expect(find.text('Delivered'), findsWidgets);
    });

    testWidgets('pending request hides donor contact', (tester) async {
      tall(tester);
      final state = ngoState();
      final request = state.requestPickup('don-2');
      await pump(
        tester,
        NgoRequestDetailsScreen(requestId: request.id, state: state),
      );
      expect(find.text('Donor phone'), findsNothing);
      expect(
        find.text(
          'Donor contact details are shared once your request is approved.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('profile edit validates and saves contact details', (
      tester,
    ) async {
      tall(tester);
      final state = ngoState();
      await pump(tester, NgoProfileScreen(state: state));
      expect(find.text('+923001112223'), findsOneWidget);
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      final phone = find.widgetWithText(TextFormField, 'Contact phone');
      await tester.enterText(phone, '12');
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      await tester.enterText(phone, '0345-1234567');
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.text('NGO profile saved.'), findsOneWidget);
      expect(find.text('0345-1234567'), findsOneWidget);
      expect(state.currentDonor?.phone, '0345-1234567');
    });

    for (final width in [320.0, 800.0]) {
      testWidgets('all NGO screens render at ${width}px without overflow', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final state = ngoState();
        final request = state.requestPickup('don-1');
        for (final screen in <Widget>[
          NgoDashboardScreen(state: state),
          NgoBrowseDonationsScreen(state: state),
          NgoDonationDetailsScreen(donationId: 'don-2', state: state),
          NgoRequestPickupScreen(donationId: 'don-2', state: state),
          NgoMyRequestsScreen(state: state),
          NgoRequestDetailsScreen(requestId: request.id, state: state),
          NgoProfileScreen(state: state),
          NgoEditProfileScreen(state: state),
          const NgoAboutScreen(),
        ]) {
          await tester.pumpWidget(MaterialApp(home: screen));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$screen');
        }
      });
    }
  });
}
