import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/core/strings/donor_strings.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/admin/admin_donation_details_screen.dart';
import 'package:foodlink/screens/admin/admin_verification_screens.dart';
import 'package:foodlink/screens/donor/donation_details_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/attachments.dart';
import 'support/handover.dart';
import 'support/test_auth.dart';

/// Phase A regression tests: reschedule decline (FR-33, FR-47), unrecorded
/// collected quantities (FR-34, FR-43), admin account auditing (FR-68),
/// history transition details (FR-39) and verification search (FR-64).

PickupRequestModel req(DonorState s, String id) =>
    s.requestRepository.getById(id)!;
DonationModel don(DonorState s, String id) => s.donationRepository.getById(id)!;

Future<void> loginCityFoodBank(DonorState s) async {
  await s.auth.login(email: 'cityfood@foodlink.demo', password: 'demo1234');
}

void main() {
  group('Reschedule (FR-33, FR-47)', () {
    // Seed: req-3 is approved and scheduled, and City Food Bank (NGO) has
    // an open proposal to move the pickup.
    test('donor declines the NGO proposal: previous time is preserved', () {
      final s = testState();
      loginAsSampleDonor(s);
      final before = req(s, 'req-3');
      expect(before.confirmedPickupTime, isNotNull);
      expect(before.rescheduleProposal, isNotNull);
      s.respondToReschedule('req-3', accept: false, reason: 'Kitchen closes');
      final after = req(s, 'req-3');
      expect(after.confirmedPickupTime, before.confirmedPickupTime);
      expect(after.pickupInstructions, before.pickupInstructions);
      expect(after.rescheduleProposal, isNull);
      // DEC-12: a donor-confirmed pickup is the stored §6.2 Scheduled.
      expect(after.status, PickupRequestStatus.scheduled);
      expect(after.isPickupConfirmed, isTrue);
      final h = s.history.last;
      expect(h.eventType, 'rescheduleDeclined');
      // FR-39: the request's own status is recorded and does not change.
      expect(h.requestFromStatus, 'Scheduled');
      expect(h.requestToStatus, 'Scheduled');
      expect(h.hasTransition, isFalse);
      expect(h.reason, 'Kitchen closes');
      expect(s.notificationsFor('ngo-3').first.type, 'rescheduleDeclined');
    });

    test('donor accepts the NGO proposal: proposed time becomes confirmed', () {
      final s = testState();
      loginAsSampleDonor(s);
      final proposed = req(s, 'req-3').rescheduleProposal!.proposedTime;
      s.respondToReschedule('req-3', accept: true);
      final after = req(s, 'req-3');
      expect(after.confirmedPickupTime, proposed);
      expect(after.rescheduleProposal, isNull);
      expect(s.history.last.eventType, 'rescheduleAccepted');
      expect(s.history.last.description, contains('→'));
    });

    test(
      'donor proposes, NGO declines: time preserved; NGO accepts later',
      () async {
        final s = testState();
        loginAsSampleDonor(s);
        s.respondToReschedule('req-3', accept: false);
        final confirmed = req(s, 'req-3').confirmedPickupTime;
        final newTime = don(
          s,
          'don-3',
        ).pickupStart.add(const Duration(minutes: 90));
        s.proposeReschedule(
          'req-3',
          newTime: newTime,
          reason: 'Earlier is fine',
        );
        expect(s.history.last.eventType, 'rescheduleProposed');
        expect(s.history.last.requestFromStatus, 'Scheduled');
        expect(s.history.last.requestToStatus, 'Scheduled');
        // The proposer cannot answer its own proposal.
        expect(
          () => s.respondToReschedule('req-3', accept: true),
          throwsStateError,
        );
        await loginCityFoodBank(s);
        s.respondToReschedule('req-3', accept: false);
        expect(req(s, 'req-3').confirmedPickupTime, confirmed);
        expect(req(s, 'req-3').rescheduleProposal, isNull);

        loginAsSampleDonor(s);
        s.proposeReschedule('req-3', newTime: newTime);
        await loginCityFoodBank(s);
        s.respondToReschedule('req-3', accept: true);
        expect(req(s, 'req-3').confirmedPickupTime, newTime);
      },
    );

    test('declining when no time was confirmed yet leaves it unset', () async {
      final s = testState();
      loginAsSampleDonor(s);
      s.approveRequest('req-1');
      await s.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
      s.proposeReschedule(
        'req-1',
        // Inside don-1's seeded pickup window at any time of day.
        newTime: inWindowPickupTime(don(s, 'don-1')),
      );
      loginAsSampleDonor(s);
      s.respondToReschedule('req-1', accept: false);
      expect(req(s, 'req-1').confirmedPickupTime, isNull);
      expect(req(s, 'req-1').rescheduleProposal, isNull);
    });

    test('confirmPickup cannot silently discard the NGO proposal', () {
      final s = testState();
      loginAsSampleDonor(s);
      final before = req(s, 'req-3');
      expect(
        () => s.confirmPickup(
          'req-3',
          pickupTime: don(
            s,
            'don-3',
          ).pickupStart.add(const Duration(minutes: 90)),
          instructions: 'Back entrance.',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Accept or decline'),
          ),
        ),
      );
      final unchanged = req(s, 'req-3');
      expect(unchanged.rescheduleProposal, isNotNull);
      expect(unchanged.confirmedPickupTime, before.confirmedPickupTime);
      expect(unchanged.pickupInstructions, before.pickupInstructions);
    });

    test('instructions-only update keeps the time and the open proposal', () {
      final s = testState();
      loginAsSampleDonor(s);
      final before = req(s, 'req-3');
      s.confirmPickup(
        'req-3',
        pickupTime: before.confirmedPickupTime!,
        instructions: 'Use the side gate.',
      );
      final after = req(s, 'req-3');
      expect(after.pickupInstructions, 'Use the side gate.');
      expect(after.confirmedPickupTime, before.confirmedPickupTime);
      expect(after.rescheduleProposal, isNotNull);
      expect(s.history.last.eventType, 'pickupUpdated');
      expect(s.history.last.requestFromStatus, 'Scheduled');
      expect(s.history.last.requestToStatus, 'Scheduled');
    });

    test("donor's own open proposal also blocks a time change", () {
      final s = testState();
      loginAsSampleDonor(s);
      s.respondToReschedule('req-3', accept: false);
      s.proposeReschedule(
        'req-3',
        newTime: don(s, 'don-3').pickupStart.add(const Duration(minutes: 90)),
      );
      expect(
        () => s.confirmPickup(
          'req-3',
          pickupTime: don(
            s,
            'don-3',
          ).pickupStart.add(const Duration(minutes: 100)),
          instructions: 'Back entrance.',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains("waiting for the NGO's reply"),
          ),
        ),
      );
    });

    test('with no proposal open, the donor may change the time', () {
      final s = testState();
      loginAsSampleDonor(s);
      s.respondToReschedule('req-3', accept: false);
      final previous = req(s, 'req-3').confirmedPickupTime!;
      final newTime = don(
        s,
        'don-3',
      ).pickupStart.add(const Duration(minutes: 90));
      s.confirmPickup('req-3', pickupTime: newTime, instructions: 'Gate 2.');
      expect(req(s, 'req-3').confirmedPickupTime, newTime);
      final h = s.history.last;
      expect(h.eventType, 'pickupUpdated');
      expect(h.description, contains('pickup time'));
      expect(previous, isNot(newTime));
    });
  });

  group('Collected quantities (FR-34, FR-43)', () {
    test('null collectedQuantity is not counted as the approved quantity', () {
      final s = testState();
      loginAsSampleDonor(s);
      // don-3 is non-divisible (15 portions) with req-3 approved for 10.
      // Older data: the listing is marked Collected but the NGO never
      // recorded a quantity.
      expect(don(s, 'don-3').divisible, isFalse);
      s.donationRepository.update(
        don(s, 'don-3').copyWith(status: DonationStatus.collected),
      );
      final r = req(s, 'req-3');
      expect(r.collectedQuantity, isNull);
      expect(s.isAllocationCollected(r, don(s, 'don-3')), isTrue);
      final q = s.quantitiesFor(don(s, 'don-3'));
      expect(q.collected, 0);
      expect(q.unrecordedCollections, 1);
      expect(q.reserved, 0);
      expect(q.availableToNgos, 0);
      expect(q.total, 15);
    });

    test(
      'recorded quantities are summed, including partial collection',
      () async {
        final s = testState();
        await collectWithCode(s, 'req-3', actualQuantity: 7);
        loginAsSampleDonor(s);
        final q = s.quantitiesFor(don(s, 'don-3'));
        expect(q.collected, 7);
        expect(q.unrecordedCollections, 0);
        expect(q.reserved, 0);
      },
    );

    test(
      'a zero collected quantity is recorded as zero, not unknown',
      () async {
        final s = testState();
        await collectWithCode(s, 'req-3', actualQuantity: 0);
        loginAsSampleDonor(s);
        final q = s.quantitiesFor(don(s, 'don-3'));
        expect(q.collected, 0);
        expect(q.unrecordedCollections, 0);
      },
    );

    test('before collection the approved quantity is reserved', () {
      final s = testState();
      loginAsSampleDonor(s);
      final q = s.quantitiesFor(don(s, 'don-3'));
      expect(q.reserved, 10); // the approved quantity of req-3
      expect(q.availableToNgos, 0); // non-divisible: nothing left to request
      expect(q.collected, 0);
      expect(q.unrecordedCollections, 0);
    });

    test('pending requests are "requested" and hold no quantity (BR-09)', () {
      final s = testState();
      loginAsSampleDonor(s);
      final q = s.quantitiesFor(don(s, 'don-1'));
      expect(q.requested, greaterThan(0));
      expect(q.reserved, 0);
      expect(q.collected, 0);
      expect(q.availableToNgos, don(s, 'don-1').quantity);
    });

    test('admin report and NGO impact ignore unrecorded quantities', () async {
      final s = testState();
      loginAsSampleDonor(s);
      s.donationRepository.update(
        don(s, 'don-3').copyWith(status: DonationStatus.completed),
      );
      loginAsSampleAdmin(s);
      final report = s.platformReport();
      // The allocation still counts as a collection and a distribution,
      // but its unknown quantity is not reported as 10 portions.
      expect(report.collections, greaterThanOrEqualTo(1));
      final collectedPortions = report.quantityCollected['portions'] ?? 0;
      final distributedPortions = report.quantityDistributed['portions'] ?? 0;
      expect(collectedPortions, isNot(greaterThanOrEqualTo(10)));
      expect(distributedPortions, isNot(greaterThanOrEqualTo(10)));
      await loginCityFoodBank(s);
      expect(s.ngoImpact.distributedByUnit['portions'] ?? 0, 0);
    });
  });

  group('Collected quantity display (FR-34, FR-43)', () {
    Finder collectedTile(String value) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Collected: $value',
    );

    Future<void> pumpDetails(
      WidgetTester tester,
      DonorState s,
      String donationId,
    ) async {
      // Tall view so the lazily built quantity tiles are on screen.
      tester.view.physicalSize = const Size(1000, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: DonationDetailsScreen(donationId: donationId, state: s),
        ),
      );
      await tester.pumpAndSettle();
    }

    test('Delivered listing with no pickup request: collected is unknown', () {
      final s = testState();
      loginAsSampleDonor(s);
      // Seed: don-4 "Chicken Curry" is Delivered and has no request.
      expect(don(s, 'don-4').status, DonationStatus.completed);
      expect(s.requestsFor('don-4'), isEmpty);
      final q = s.quantitiesFor(don(s, 'don-4'));
      expect(q.collectedUnknown, isTrue);
      expect(q.unrecordedCollections, 1);
      // Totals are unchanged: nothing is invented.
      expect(q.collected, 0);
      expect(q.total, 8);
      expect(q.reserved, 0);
      expect(q.availableToNgos, 0);
    });

    testWidgets('Delivered with no request shows "Not recorded", not 0', (
      tester,
    ) async {
      final s = testState();
      loginAsSampleDonor(s);
      await pumpDetails(tester, s, 'don-4');
      expect(collectedTile('Not recorded'), findsOneWidget);
      expect(collectedTile('0 portions'), findsNothing);
      expect(find.text('Not recorded'), findsOneWidget);
      // The tile already says it; the partial-total note is not added.
      expect(find.textContaining('no recorded quantity'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a genuinely recorded zero is shown as 0', (tester) async {
      final s = testState();
      await collectWithCode(s, 'req-3', actualQuantity: 0);
      loginAsSampleDonor(s);
      final q = s.quantitiesFor(don(s, 'don-3'));
      expect(q.collectedUnknown, isFalse);
      expect(q.recordedCollections, 1);
      await pumpDetails(tester, s, 'don-3');
      expect(collectedTile('0 portions'), findsOneWidget);
      expect(collectedTile('Not recorded'), findsNothing);
      expect(find.text('Not recorded'), findsNothing);
    });

    testWidgets('recorded and unrecorded together: total plus a note', (
      tester,
    ) async {
      final s = testState();
      loginAsSampleDonor(s);
      final now = DateTime.now();
      final d = s.createDonation(
        foodName: 'Lentil Soup',
        category: 'Cooked Food',
        quantity: 20,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(minutes: 10)),
        pickupEnd: now.add(const Duration(hours: 5)),
        pickupArea: 'F-8 Markaz, Islamabad',
        divisible: true,
        foodInfo: const FoodInfo(
          foodTypeState: 'Cooked, hot',
          storageMethod: 'Insulated containers',
          packagingCondition: 'Sealed',
        ),
        declarationAccepted: true,
      );
      loginAsSampleNgo(s);
      final a = s.requestPickup(d.id, quantity: 5);
      await s.auth.login(email: 'hope@foodlink.demo', password: 'demo1234');
      final b = s.requestPickup(d.id, quantity: 6);
      loginAsSampleDonor(s);
      s.approveRequest(a.id);
      s.approveRequest(b.id);
      await collectWithCode(s, a.id, actualQuantity: 4);
      // Older-style record for b: collected, quantity never recorded.
      s.requestRepository.update(
        req(s, b.id).copyWith(collectedAt: DateTime.now()),
      );
      loginAsSampleDonor(s);
      final q = s.quantitiesFor(don(s, d.id));
      expect(q.collected, 4);
      expect(q.unrecordedCollections, 1);
      expect(q.collectedUnknown, isFalse);
      await pumpDetails(tester, s, d.id);
      expect(collectedTile('4 portions'), findsOneWidget);
      expect(
        find.text(DonorStrings.unrecordedCollectionsNote(1)),
        findsOneWidget,
      );
    });

    testWidgets('admin donation details say "not recorded" too', (
      tester,
    ) async {
      final s = testState();
      loginAsSampleAdmin(s);
      tester.view.physicalSize = const Size(1000, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminDonationDetailsScreen(donationId: 'don-4', state: s),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('/ not recorded /'), findsOneWidget);
    });
  });

  group('Admin audit logging (FR-68)', () {
    test('no in-app admin creation exists to audit (DEC-06)', () async {
      // Phase 5: Admin accounts are owner-provisioned only. Public
      // registration refuses the Admin role and records no
      // admin-creation audit entry, whoever is signed in.
      final s = testState();
      loginAsSampleAdmin(s);
      await expectLater(
        s.auth.register(
          name: 'Second Admin',
          email: 'second.admin@foodlink.test',
          phone: '03007654321',
          password: 'VerySecret#99',
          role: UserRole.admin,
        ),
        throwsArgumentError,
      );
      expect(
        s.auditLog().where((e) => e.action == 'adminAccountCreated'),
        isEmpty,
      );
      expect(s.auth.users.where((u) => u.role == 'Admin'), hasLength(1));
    });

    test('a refused admin registration records nothing', () async {
      final s = testState();
      loginAsSampleDonor(s);
      await expectLater(
        s.auth.register(
          name: 'Sneaky',
          email: 'sneaky@foodlink.test',
          phone: '03000000000',
          password: 'password123',
          role: UserRole.admin,
        ),
        throwsArgumentError,
      );
      loginAsSampleAdmin(s);
      expect(
        s.auditLog().where((e) => e.action == 'adminAccountCreated'),
        isEmpty,
      );
    });

    test('admin profile update is audited; phone value is not logged', () {
      final s = testState();
      loginAsSampleAdmin(s);
      s.updateAdminProfile(name: 'Head Administrator', phone: '03119998887');
      final entry = s.auditFor('admin-1').last;
      expect(entry.action, 'adminProfileUpdated');
      expect(entry.actorId, 'admin-1');
      expect(entry.targetType.name, 'account');
      final h = s.history.last;
      expect(h.description, contains('"FoodLink Administrator"'));
      expect(h.description, contains('"Head Administrator"'));
      expect(h.description, contains('phone number changed'));
      expect(h.description, isNot(contains('03119998887')));
      expect(entry.toMap().values.join(' '), isNot(contains('03119998887')));
    });

    test('a no-op profile save adds no audit entry', () {
      final s = testState();
      loginAsSampleAdmin(s);
      final me = s.currentDonor!;
      final before = s.auditFor('admin-1').length;
      s.updateAdminProfile(name: me.name, phone: me.phone);
      expect(s.auditFor('admin-1').length, before);
    });

    test('actor is identified by stable ID, not by display name', () async {
      final s = testState();
      await s.auth.logout();
      // Another account whose display name equals the system label used
      // by automatic expiry, and one that copies a seeded NGO's name.
      await s.auth.register(
        name: 'FoodLink',
        email: 'impostor@foodlink.test',
        phone: '03001112233',
        password: 'password123',
        role: UserRole.donor,
      );
      await s.auth.logout();
      loginAsSampleDonor(s);
      s.donationRepository.update(
        don(s, 'don-1').copyWith(
          safeUseDeadline: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      expect(s.processExpiry(), 1);
      loginAsSampleAdmin(s);
      final expiry = s
          .auditFor('don-1')
          .lastWhere((e) => e.action == 'donationExpired');
      expect(expiry.actorId, '');
      expect(expiry.actorRole, 'System');
      expect(expiry.actorName, 'FoodLink');
      // Seeded events carry the real account ID.
      final received = s.auditFor('req-1').first;
      expect(received.action, 'requestReceived');
      expect(received.actorId, 'ngo-1');
      expect(received.actorRole, 'NGO');
    });
  });

  group('History transition details (FR-39)', () {
    test('donationUpdated records previous → new values', () {
      final s = testState();
      loginAsSampleDonor(s);
      final rice = don(s, 'don-1');
      final now = DateTime.now();
      s.updateDonation(
        rice,
        foodName: rice.foodName,
        category: rice.category,
        quantity: 8,
        unit: rice.unit,
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 2)),
        pickupArea: rice.pickupArea,
      );
      final h = s.history.last;
      expect(h.eventType, 'donationUpdated');
      expect(h.description, contains('quantity 10 portions → 8 portions'));
      expect(h.description, contains('safe-use deadline'));
      expect(h.description, isNot(contains('category')));
      // Editing does not change the listing status.
      expect(h.fromStatus, isNotEmpty);
      expect(h.fromStatus, h.toStatus);
      expect(h.hasTransition, isFalse);
    });

    test('NGO requestCancelled records Pending → Cancelled', () async {
      final s = testState();
      await s.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
      s.cancelPickupRequest('req-1', reason: 'Van unavailable');
      final h = s.history.last;
      expect(h.eventType, 'requestCancelled');
      // DEC-12: the request transition has its own fields; the listing
      // stays Available (pending requests hold no quantity, BR-09).
      expect(h.requestFromStatus, 'Pending');
      expect(h.requestToStatus, 'Cancelled');
      expect(h.hasRequestTransition, isTrue);
      expect(h.fromStatus, 'Available');
      expect(h.toStatus, 'Available');
      expect(h.reason, 'Van unavailable');
      loginAsSampleAdmin(s);
      final audit = s.auditFor('req-1').last;
      expect(audit.fromState, 'Pending');
      expect(audit.toState, 'Cancelled');
    });

    test('collection refusal closes the request as Cancelled with the '
        'outcome recorded', () async {
      final s = testState();
      await loginCityFoodBank(s);
      final listingBefore = don(s, 'don-3').status.label;
      s.refuseAtCollection(
        'req-3',
        reason: CollectionRejectionReason.values.first,
        note: 'Smelled off',
      );
      final r = req(s, 'req-3');
      // DEC-12: §6.2 has no "Refused" status. The scheduled request is
      // Cancelled and the refusal outcome is recorded on it (FR-49).
      expect(r.status, PickupRequestStatus.cancelled);
      expect(r.isRefusedAtCollection, isTrue);
      expect(r.decisionReason, contains('Not accepted at collection'));
      expect(r.collectedQuantity, 0);
      final h = s.history.last;
      expect(h.eventType, 'collectionRefused');
      expect(h.description, contains('Outcome recorded'));
      // from/to are the real listing statuses before and after.
      expect(h.fromStatus, listingBefore);
      expect(h.toStatus, don(s, 'don-3').status.label);
      expect(h.requestFromStatus, 'Scheduled');
      expect(h.requestToStatus, 'Cancelled');
      expect(h.toStatus, isNot('Refused'));
    });
  });

  group('Verification queue search (FR-64)', () {
    Future<void> registerNgo(DonorState s, String name, String email) async {
      await s.auth.register(
        name: name,
        email: email,
        phone: '03001234567',
        password: 'password123',
        role: UserRole.ngo,
      );
      s.updateNgoOrganizationProfile(
        name: name,
        contactPerson: 'Contact Person',
        officialEmail: email,
        phone: '03001234567',
        address: '1 Main Road',
        generalArea: 'G-9, Islamabad',
        serviceArea: 'Islamabad',
        description: 'Community food support.',
      );
      s.submitVerification(
        registrationNumber: 'REG-$name',
        registeringAuthority: 'SECP',
        documents: [verificationDoc('cert.pdf')],
      );
    }

    test('search by name combines with the status filter', () async {
      final s = testState();
      await registerNgo(s, 'Sunrise Meals', 'sunrise@foodlink.test');
      loginAsSampleAdmin(s);
      final pending = NgoVerificationStatus.pending;
      final verified = NgoVerificationStatus.verified;
      expect(
        s
            .searchVerifications(status: pending, query: 'sunrise')
            .map((u) => u.name),
        ['Sunrise Meals'],
      );
      // Case-insensitive, trimmed.
      expect(
        s.searchVerifications(status: pending, query: '  MEALS ').length,
        1,
      );
      // A verified seed NGO is not in the pending results…
      expect(
        s.searchVerifications(status: pending, query: 'Community'),
        isEmpty,
      );
      // …but is found under Verified, where Sunrise is not.
      expect(
        s
            .searchVerifications(status: verified, query: 'community')
            .map((u) => u.name),
        contains('Community Kitchen'),
      );
      expect(
        s.searchVerifications(status: verified, query: 'sunrise'),
        isEmpty,
      );
      // All NGOs + search.
      expect(s.searchVerifications(query: 'sunrise').map((u) => u.name), [
        'Sunrise Meals',
      ]);
      // Empty query = the plain filter.
      expect(
        s.searchVerifications(status: pending).length,
        s.verificationQueue.length,
      );
    });

    test('search is admin-only', () {
      final s = testState();
      loginAsSampleNgo(s);
      expect(() => s.searchVerifications(query: 'a'), throwsStateError);
    });

    testWidgets('queue screen filters by name together with status chips', (
      tester,
    ) async {
      final s = testState();
      await registerNgo(s, 'Sunrise Meals', 'sunrise@foodlink.test');
      await s.auth.logout();
      // Prototype account IDs use millisecondsSinceEpoch; wait so the two
      // registrations cannot get the same ID (known prototype limitation).
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await registerNgo(s, 'Harvest Hands', 'harvest@foodlink.test');
      loginAsSampleAdmin(s);
      await tester.pumpWidget(
        MaterialApp(home: AdminVerificationQueueScreen(state: s)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sunrise Meals'), findsOneWidget);
      expect(find.text('Harvest Hands'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'harvest');
      await tester.pumpAndSettle();
      expect(find.text('Harvest Hands'), findsOneWidget);
      expect(find.text('Sunrise Meals'), findsNothing);

      // Switch status: the name search is kept and applied together.
      await tester.tap(find.textContaining('Verified ('));
      await tester.pumpAndSettle();
      expect(find.text('Harvest Hands'), findsNothing);
      expect(find.text('No matching NGOs'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'kitchen');
      await tester.pumpAndSettle();
      expect(find.text('Community Kitchen'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
