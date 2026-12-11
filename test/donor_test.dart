import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/screens/donor/donor_dashboard_screen.dart';
import 'package:foodlink/screens/donor/my_donations_screen.dart';
import 'package:foodlink/screens/donor/pickup_requests_screen.dart';
import 'package:foodlink/state/donor_state.dart';
import 'support/test_auth.dart';

/// Required food information for test listings (SRS FR-12).
const testFoodInfo = FoodInfo(
  foodTypeState: 'Cooked, still warm',
  storageMethod: 'Room temperature',
  packagingCondition: 'Sealed containers',
);

DonorState freshState() => testState();

void main() {
  group('Local prototype auth (FR-01, FR-02)', () {
    test('sample donor can log in', () async {
      final state = freshState();
      final user = await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      expect(user.role, 'Donor');
      expect(state.currentDonor?.email, 'adeel@foodlink.demo');
    });

    test('login with wrong password fails', () async {
      final state = freshState();
      await expectLater(
        state.auth.login(email: 'adeel@foodlink.demo', password: 'wrong'),
        throwsArgumentError,
      );
    });

    test('registration creates a donor and rejects duplicates', () async {
      final state = freshState();
      final user = await state.auth.register(
        name: 'New Donor',
        email: 'new@foodlink.demo',
        phone: '0300-9999999',
        password: 'secret1',
      );
      expect(user.role, 'Donor');
      expect(state.currentDonor?.email, 'new@foodlink.demo');
      await expectLater(
        state.auth.register(
          name: 'Again',
          email: 'new@foodlink.demo',
          phone: '',
          password: 'secret1',
        ),
        throwsArgumentError,
      );
    });

    test('registration rejects an invalid email and short password', () async {
      final state = freshState();
      await expectLater(
        state.auth.register(
          name: 'Bad',
          email: 'not-an-email',
          phone: '',
          password: 'secret12',
        ),
        throwsArgumentError,
      );
      await expectLater(
        state.auth.register(
          name: 'Bad',
          email: 'bad@foodlink.demo',
          phone: '',
          password: '123',
        ),
        throwsArgumentError,
      );
    });

    test('profile update changes the donor name', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      final updated = state.auth.updateProfile(
        name: 'Adeel Updated',
        phone: '0300-0000000',
      );
      expect(updated.name, 'Adeel Updated');
      expect(state.currentDonor?.name, 'Adeel Updated');
    });
  });

  group('Donation creation and validation (FR-10, BR-01)', () {
    test('creating a donation adds it and updates history', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      final before = state.totalDonations;
      final now = DateTime.now();
      final donation = state.createDonation(
        foodName: 'Test Soup',
        category: 'Cooked Food',
        quantity: 4,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 2)),
        pickupArea: 'F-7, Islamabad',
        divisible: false,
        foodInfo: testFoodInfo,
        declarationAccepted: true,
      );
      expect(donation.status, DonationStatus.available);
      expect(state.totalDonations, before + 1);
      expect(
        state.sortedHistory.any(
          (h) => h.donationId == donation.id && h.eventType == 'created',
        ),
        isTrue,
      );
    });

    test('creation rejects zero quantity, past deadline and bad window', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      final now = DateTime.now();
      expect(
        () => state.createDonation(
          foodName: 'Soup',
          category: 'Cooked Food',
          quantity: 0,
          unit: 'portions',
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now,
          pickupEnd: now.add(const Duration(hours: 1)),
          pickupArea: 'F-7',
          divisible: false,
          foodInfo: testFoodInfo,
          declarationAccepted: true,
        ),
        throwsArgumentError,
      );
      expect(
        () => state.createDonation(
          foodName: 'Soup',
          category: 'Cooked Food',
          quantity: 2,
          unit: 'portions',
          safeUseDeadline: now.subtract(const Duration(days: 1)),
          pickupStart: now,
          pickupEnd: now.add(const Duration(hours: 1)),
          pickupArea: 'F-7',
          divisible: false,
          foodInfo: testFoodInfo,
          declarationAccepted: true,
        ),
        throwsArgumentError,
      );
      expect(
        () => state.createDonation(
          foodName: 'Soup',
          category: 'Cooked Food',
          quantity: 2,
          unit: 'portions',
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now.add(const Duration(hours: 2)),
          pickupEnd: now.add(const Duration(hours: 1)),
          pickupArea: 'F-7',
          divisible: false,
          foodInfo: testFoodInfo,
          declarationAccepted: true,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Edit and cancel with status restrictions (FR-15)', () {
    test('an available donation can be edited', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      // don-2 (Fresh Bread). don-1 is also Available since DEC-12 (pending
      // requests hold nothing), so the listing is named explicitly.
      final donation = state.myDonations.firstWhere((d) => d.id == 'don-2');
      expect(donation.status, DonationStatus.available);
      final now = DateTime.now();
      final updated = state.updateDonation(
        donation,
        foodName: 'Fresh Bread (updated)',
        category: 'Bakery',
        quantity: 30,
        unit: 'pieces',
        safeUseDeadline: now.add(const Duration(days: 2)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 2)),
        pickupArea: 'G-9, Islamabad',
      );
      expect(updated.foodName, 'Fresh Bread (updated)');
      expect(updated.quantity, 30);
    });

    test('a reserved donation cannot be edited or cancelled', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      final donation = state.myDonations.firstWhere(
        (d) => d.status == DonationStatus.reserved,
      );
      final now = DateTime.now();
      expect(
        () => state.updateDonation(
          donation,
          foodName: 'Changed',
          category: 'Bakery',
          quantity: 1,
          unit: 'pieces',
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now,
          pickupEnd: now.add(const Duration(hours: 1)),
          pickupArea: 'F-7',
        ),
        throwsStateError,
      );
      expect(
        () => state.cancelDonation(
          donation.id,
          reason: 'Food no longer available',
        ),
        throwsStateError,
      );
    });

    test('cancelling an available donation cancels its pending requests', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      final donation = state.myDonations.firstWhere((d) => d.id == 'don-1');
      // BR-09: pending requests hold no quantity, so it stays Available.
      expect(donation.status, DonationStatus.available);
      expect(
        state
            .requestsFor(donation.id)
            .where((r) => r.status == PickupRequestStatus.pending),
        isNotEmpty,
      );
      state.cancelDonation(donation.id, reason: 'Food no longer available');
      final cancelled = state.donationRepository.getById('don-1')!;
      expect(cancelled.status, DonationStatus.cancelled);
      expect(
        state
            .requestsFor('don-1')
            .every((r) => r.status != PickupRequestStatus.pending),
        isTrue,
      );
    });
  });

  group('Pickup request approval and rejection (FR-16, FR-17, FR-37)', () {
    test('approving a pending request reserves the donation', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      state.approveRequest('req-1');
      final request = state.requestRepository.getById('req-1')!;
      expect(request.status, PickupRequestStatus.approved);
      final donation = state.donationRepository.getById('don-1')!;
      expect(donation.status, DonationStatus.reserved);
    });

    test('duplicate approval is prevented (FR-37, BR-07)', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      state.approveRequest('req-1');
      // don-1 now has an active approved request, so approving the
      // second pending request for the same donation must fail.
      expect(() => state.approveRequest('req-2'), throwsStateError);
      final second = state.requestRepository.getById('req-2')!;
      expect(second.status, PickupRequestStatus.pending);
    });

    test(
      'rejecting all pending requests returns the donation to Available',
      () {
        final state = freshState();
        state.auth.loginAsSampleDonor();
        state.rejectRequest('req-1');
        var donation = state.donationRepository.getById('don-1')!;
        expect(donation.status, DonationStatus.available);
        state.rejectRequest('req-2');
        donation = state.donationRepository.getById('don-1')!;
        expect(donation.status, DonationStatus.available);
      },
    );
  });

  group('Deadline filtering and sorting (BR-02, FR-28)', () {
    test('donations are sorted by earliest deadline first', () {
      final state = freshState();
      final deadlines = state.myDonationsByDeadline
          .map((d) => d.safeUseDeadline)
          .toList();
      for (var i = 0; i + 1 < deadlines.length; i++) {
        expect(
          deadlines[i].isBefore(deadlines[i + 1]) ||
              deadlines[i].isAtSameMomentAs(deadlines[i + 1]),
          isTrue,
        );
      }
    });

    test('expired and cancelled donations are excluded from eligible', () {
      final state = freshState();
      final now = DateTime.now();
      final expired = DonationModel(
        id: 'don-expired',
        donorId: 'donor-1',
        donorName: 'Adeel Khan',
        foodName: 'Old Soup',
        category: 'Cooked Food',
        quantity: 2,
        unit: 'portions',
        safeUseDeadline: now.subtract(const Duration(hours: 1)),
        pickupStart: now.subtract(const Duration(hours: 3)),
        pickupEnd: now.subtract(const Duration(hours: 2)),
        pickupArea: 'F-7',
        status: DonationStatus.available,
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      );
      state.donationRepository.create(expired);
      expect(
        state.eligibleDonations.any((d) => d.id == 'don-expired'),
        isFalse,
      );
      expect(
        state.eligibleDonations.any(
          (d) => d.status == DonationStatus.cancelled,
        ),
        isFalse,
      );
    });

    test('seeded dashboard counts match the sample data', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      expect(state.totalDonations, 5);
      // don-1 and don-2: pending requests hold no quantity (BR-09, DEC-12).
      expect(state.availableCount, 2);
      expect(state.pendingRequestCount, 2);
      expect(state.completedCount, 1);
    });
  });

  group('Donor dashboard and navigation (FR-05, FR-14, FR-16)', () {
    testWidgets('donor dashboard shows counts and opens My Donations', (
      tester,
    ) async {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      await tester.pumpWidget(
        MaterialApp(home: DonorDashboardScreen(state: state)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Donor Dashboard'), findsOneWidget);
      // The seeded reschedule proposal adds a "needs your attention"
      // prompt above the statistics, so scroll them into view first.
      await tester.scrollUntilVisible(
        find.text('Total donations'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Total donations'), findsOneWidget);
      expect(find.text('Pending requests'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('My Donations'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('My Donations'));
      await tester.pumpAndSettle();
      expect(find.text('My Donations'), findsWidgets);
      // The list is a lazily-built ListView, so items below the fold
      // are not built until scrolled into view.
      await tester.scrollUntilVisible(
        find.text('Cooked Rice'),
        200,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Cooked Rice'), findsWidgets);
    });

    testWidgets('pickup requests screen approves a pending request', (
      tester,
    ) async {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      await tester.pumpWidget(
        MaterialApp(home: PickupRequestsScreen(state: state)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Community Kitchen'), findsWidgets);
      await tester.tap(find.text('Approve').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Request approved'), findsOneWidget);
      expect(
        state.requestRepository.getById('req-2')?.status,
        PickupRequestStatus.approved,
      );
    });

    testWidgets('my donations screen lists seeded donations', (tester) async {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      await tester.pumpWidget(
        MaterialApp(home: MyDonationsScreen(state: state)),
      );
      await tester.pumpAndSettle();
      // Lazily-built ListView: scroll each seeded item into view
      // before asserting (they sit below the fold at 800x600).
      await tester.scrollUntilVisible(
        find.text('Fresh Bread'),
        200,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Fresh Bread'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Vegetable Biryani'),
        200,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Vegetable Biryani'), findsOneWidget);
    });
  });
}
