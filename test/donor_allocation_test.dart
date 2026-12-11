import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/donor/donation_details_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/handover.dart';
import 'support/test_auth.dart';

/// Divisible allocations (SRS FR-11, FR-14, FR-34 – FR-37, BR-05 – BR-07,
/// BR-12), reschedule (FR-47), no-show (FR-46), expiry (FR-48, BR-14) and
/// privacy of the related notifications (FR-59, BR-15).
///
/// Seed: req-3 (City Food Bank, don-3) is approved and scheduled, with a
/// demo reschedule proposal from the NGO waiting for the donor.

const food = FoodInfo(
  foodTypeState: 'Cooked',
  storageMethod: 'Room temperature',
  packagingCondition: 'Sealed',
);

void asDonor(DonorState s) => loginAsSampleDonor(s);

Future<void> asNgo(DonorState s, String who) async {
  switch (who) {
    case 'iqtedar':
      loginAsSampleNgo(s);
    case 'community':
      await s.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
    case 'hope':
      await s.auth.login(email: 'hope@foodlink.demo', password: 'demo1234');
    case 'city':
      await s.auth.login(email: 'cityfood@foodlink.demo', password: 'demo1234');
  }
}

DonationModel createListing(DonorState s, {bool divisible = true}) {
  asDonor(s);
  final now = DateTime.now();
  return s.createDonation(
    foodName: 'Chapati',
    category: 'Bakery',
    quantity: 12,
    unit: 'pieces',
    safeUseDeadline: now.add(const Duration(days: 1)),
    pickupStart: now.add(const Duration(hours: 1)),
    pickupEnd: now.add(const Duration(hours: 4)),
    pickupArea: 'G-10 Markaz',
    divisible: divisible,
    foodInfo: food,
    declarationAccepted: true,
  );
}

Future<PickupRequestModel> ask(
  DonorState s,
  String ngo,
  String id,
  double qty,
) async {
  await asNgo(s, ngo);
  final r = s.requestPickup(id, quantity: qty);
  asDonor(s);
  return r;
}

DonationModel don(DonorState s, String id) => s.donationRepository.getById(id)!;
PickupRequestModel req(DonorState s, String id) =>
    s.requestRepository.getById(id)!;

void main() {
  group('Divisible allocations (FR-36, BR-06, FR-34)', () {
    test('several NGOs share one donation within its quantity', () async {
      final s = testState();
      final d = createListing(s);
      final a = await ask(s, 'community', d.id, 5);
      final b = await ask(s, 'hope', d.id, 4);
      final c = await ask(s, 'city', d.id, 6);

      s.approveRequest(a.id);
      expect(s.remainingQuantity(don(s, d.id)), 7);
      // DEC-12: stored §6.3 status.
      expect(don(s, d.id).status, DonationStatus.partiallyReserved);
      expect(s.partialStageLabel(don(s, d.id)), 'Partially reserved');
      // Still open to NGOs while quantity remains.
      expect(s.ngoAvailableDonations.any((x) => x.id == d.id), isTrue);

      s.approveRequest(b.id);
      expect(s.remainingQuantity(don(s, d.id)), 3);

      // 6 > 3 remaining: refused, nothing changes.
      expect(() => s.approveRequest(c.id), throwsStateError);
      expect(req(s, c.id).status, PickupRequestStatus.pending);

      final q = s.quantitiesFor(don(s, d.id));
      expect(q.total, 12);
      expect(q.reserved, 9);
      expect(q.availableToNgos, 3);
      expect(q.requested, 6);
      expect(s.activeAllocations(d.id).map((r) => r.id), [a.id, b.id]);
    });

    test('new requests cannot exceed the unallocated quantity', () async {
      final s = testState();
      final d = createListing(s);
      s.approveRequest((await ask(s, 'community', d.id, 9)).id);
      await asNgo(s, 'hope');
      expect(() => s.requestPickup(d.id, quantity: 4), throwsArgumentError);
      // Default request is the remaining quantity.
      final rest = s.requestPickup(d.id);
      expect(rest.requestedQuantity, 3);
      asDonor(s);
      s.approveRequest(rest.id);
      expect(don(s, d.id).status, DonationStatus.reserved);
      expect(s.quantitiesFor(don(s, d.id)).availableToNgos, 0);
      expect(s.ngoAvailableDonations.any((x) => x.id == d.id), isFalse);
    });

    test('conflicting approvals can never over-reserve', () async {
      final s = testState();
      final d = createListing(s);
      final first = await ask(s, 'community', d.id, 7);
      final second = await ask(s, 'hope', d.id, 7);
      // Both approvals are attempted "at the same time".
      final results = await Future.wait([
        Future(() => s.approveRequest(first.id)).then((_) => true),
        Future(() => s.approveRequest(second.id))
            .then((_) => true)
            .catchError((Object _) => false),
      ]);
      expect(results.where((ok) => ok), hasLength(1));
      expect(s.quantitiesFor(don(s, d.id)).reserved, 7);
      expect(
        s.quantitiesFor(don(s, d.id)).reserved,
        lessThanOrEqualTo(don(s, d.id).quantity),
      );
    });

    test('the same NGO cannot hold two allocations', () async {
      final s = testState();
      final d = createListing(s);
      final a = await ask(s, 'community', d.id, 3);
      s.approveRequest(a.id);
      // The NGO cannot even ask again while its allocation is active.
      await asNgo(s, 'community');
      expect(() => s.requestPickup(d.id, quantity: 2), throwsStateError);
    });

    test('rejecting and cancelling keep totals consistent', () async {
      final s = testState();
      final d = createListing(s);
      final a = await ask(s, 'community', d.id, 5);
      final b = await ask(s, 'hope', d.id, 4);
      s.approveRequest(a.id);
      s.rejectRequest(b.id, reason: 'Enough taken');
      expect(s.quantitiesFor(don(s, d.id)).reserved, 5);
      // DEC-12: 5 of 12 reserved is the stored §6.3 Partially Reserved.
      expect(don(s, d.id).status, DonationStatus.partiallyReserved);
      s.cancelApprovedPickup(a.id, reason: 'Plans changed');
      expect(don(s, d.id).status, DonationStatus.available);
      final q = s.quantitiesFor(don(s, d.id));
      expect(q.reserved, 0);
      expect(q.availableToNgos, 12);
      expect(s.partialStageLabel(don(s, d.id)), isNull);
      expect(s.history.last.eventType, 'pickupCancelled');
      expect(s.history.last.description, contains('5 pieces released'));
    });

    test('editing and cancelling are locked while part is reserved', () async {
      final s = testState();
      final d = createListing(s);
      s.approveRequest((await ask(s, 'community', d.id, 5)).id);
      final current = don(s, d.id);
      expect(s.canEditOrCancel(current), isFalse);
      expect(
        () => s.cancelDonation(d.id, reason: 'No longer needed'),
        throwsStateError,
      );
      final now = DateTime.now();
      expect(
        () => s.updateDonation(
          current,
          foodName: 'Changed',
          category: current.category,
          quantity: 12,
          unit: current.unit,
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now.add(const Duration(hours: 1)),
          pickupEnd: now.add(const Duration(hours: 2)),
          pickupArea: current.pickupArea,
        ),
        throwsStateError,
      );
      loginAsSampleAdmin(s);
      expect(
        () => s.removeDonation(d.id, reason: 'Policy check'),
        throwsStateError,
      );
    });

    test('non-divisible donations still take a single approval', () async {
      final s = testState();
      final d = createListing(s, divisible: false);
      // Phase 8: non-divisible requests are whole-lot.
      final a = await ask(s, 'community', d.id, 12);
      final b = await ask(s, 'hope', d.id, 12);
      s.approveRequest(a.id);
      expect(don(s, d.id).status, DonationStatus.reserved);
      expect(s.remainingQuantity(don(s, d.id)), 0);
      expect(() => s.approveRequest(b.id), throwsStateError);
    });
  });

  group('Collection and distribution per allocation (FR-43, FR-50, BR-12)', () {
    test('partial collection, then completion', () async {
      final s = testState();
      final d = createListing(s);
      final a = await ask(s, 'community', d.id, 5);
      final b = await ask(s, 'hope', d.id, 7);
      s.approveRequest(a.id);
      s.approveRequest(b.id);
      expect(don(s, d.id).status, DonationStatus.reserved);

      // DEC-03: the donor confirms each pickup (Scheduled, code issued).
      await scheduleAsDonor(s, a.id);
      await scheduleAsDonor(s, b.id);
      await asNgo(s, 'community');
      expect(
        () => s.markRequestCollected(
          a.id,
          actualQuantity: 6,
          pickupCode: req(s, a.id).pickupCode,
        ),
        throwsArgumentError,
      );
      expect(() => s.markRequestDelivered(a.id), throwsStateError);
      await collectWithCode(s, a.id, actualQuantity: 4);
      expect(req(s, a.id).collectedQuantity, 4);
      // SRS §6.3 "Partially Collected: some allocated quantity has been
      // collected" — b is still waiting (DEC-12 stored status).
      expect(don(s, d.id).status, DonationStatus.partiallyCollected);
      expect(
        () => s.markRequestDelivered(a.id, distributedQuantity: 5),
        throwsArgumentError,
      );
      s.markRequestDelivered(
        a.id,
        distributedQuantity: 4,
        beneficiaryCount: 12,
      );

      await collectWithCode(s, b.id);
      expect(don(s, d.id).status, DonationStatus.collected);
      s.markRequestDelivered(b.id);
      expect(don(s, d.id).status, DonationStatus.completed);

      asDonor(s);
      final q = s.quantitiesFor(don(s, d.id));
      expect(q.collected, 11); // 4 + 7
      expect(q.reserved, 0);
      expect(req(s, a.id).beneficiaryCount, 12);
    });

    test(
      'a divisible donation with quantity left is partially collected',
      () async {
        final s = testState();
        final d = createListing(s);
        final a = await ask(s, 'community', d.id, 5);
        s.approveRequest(a.id);
        await collectWithCode(s, a.id);
        asDonor(s);
        expect(don(s, d.id).status, DonationStatus.partiallyCollected);
        expect(s.partialStageLabel(don(s, d.id)), 'Partially collected');
        expect(s.quantitiesFor(don(s, d.id)).availableToNgos, 7);
        // A collected pickup can no longer be cancelled.
        expect(
          () => s.cancelApprovedPickup(a.id, reason: 'Too late'),
          throwsStateError,
        );
      },
    );
  });

  group('Reschedule (FR-47)', () {
    test('donor accepts the seeded NGO proposal', () {
      final s = testState();
      asDonor(s);
      final proposal = req(s, 'req-3').rescheduleProposal!;
      expect(s.rescheduleProposalsForDonor.map((r) => r.id), ['req-3']);
      s.respondToReschedule('req-3', accept: true);
      final r = req(s, 'req-3');
      expect(r.confirmedPickupTime, proposal.proposedTime);
      expect(r.rescheduleProposal, isNull);
      expect(r.isPickupConfirmed, isTrue);
      expect(s.notificationsFor('ngo-3').first.type, 'rescheduleAccepted');
      expect(s.history.last.eventType, 'rescheduleAccepted');
    });

    test('donor declines with a reason; the time stays', () {
      final s = testState();
      asDonor(s);
      final before = req(s, 'req-3').confirmedPickupTime;
      s.respondToReschedule('req-3', accept: false, reason: 'Shop closes at 2');
      expect(req(s, 'req-3').confirmedPickupTime, before);
      expect(req(s, 'req-3').rescheduleProposal, isNull);
      expect(
        s.notificationsFor('ngo-3').first.body,
        contains('Shop closes at 2'),
      );
    });

    test(
      'only the other participant can reply; one proposal at a time',
      () async {
        final s = testState();
        // Inside don-3's pickup window (Phase 8 window validation).
        final soon = don(
          s,
          'don-3',
        ).pickupStart.add(const Duration(minutes: 90));
        // A second proposal while one is open is refused.
        await asNgo(s, 'city');
        expect(
          () => s.proposeReschedule('req-3', newTime: soon),
          throwsStateError,
        );
        // The proposer cannot accept their own proposal.
        expect(
          () => s.respondToReschedule('req-3', accept: true),
          throwsStateError,
        );
        // An unrelated NGO cannot touch the pickup.
        await asNgo(s, 'hope');
        expect(
          () => s.respondToReschedule('req-3', accept: true),
          throwsStateError,
        );
        asDonor(s);
        s.respondToReschedule('req-3', accept: false);
        // The donor proposes; the NGO replies.
        s.proposeReschedule(
          'req-3',
          newTime: soon,
          reason: 'Earlier is better',
        );
        expect(s.notificationsFor('ngo-3').first.type, 'rescheduleProposed');
        expect(
          () => s.respondToReschedule('req-3', accept: true),
          throwsStateError,
        );
        await asNgo(s, 'city');
        s.respondToReschedule('req-3', accept: true);
        expect(req(s, 'req-3').confirmedPickupTime, soon);
      },
    );

    test('a proposal must be before the safe-use deadline', () async {
      final s = testState();
      asDonor(s);
      s.respondToReschedule('req-3', accept: false);
      await asNgo(s, 'city');
      expect(
        () => s.proposeReschedule(
          'req-3',
          newTime: DateTime.now().add(const Duration(days: 10)),
        ),
        throwsArgumentError,
      );
    });
  });

  group('No-show (FR-46, §6.4)', () {
    test('only after the scheduled time, once, without closing the pickup', () {
      final s = testState();
      asDonor(s);
      expect(s.canReportNoShow(req(s, 'req-3')), isFalse);
      expect(() => s.reportNoShow('req-3'), throwsStateError);
      // Move the scheduled time into the past.
      s.requestRepository.update(
        req(s, 'req-3').copyWith(
          confirmedPickupTime: DateTime.now().subtract(
            const Duration(hours: 1),
          ),
        ),
      );
      expect(s.canReportNoShow(req(s, 'req-3')), isTrue);
      s.reportNoShow('req-3', notes: 'Waited 40 minutes');
      final r = req(s, 'req-3');
      expect(r.noShowReport!.reportedByRole, 'Donor');
      expect(r.noShowReport!.notes, 'Waited 40 minutes');
      // DEC-12: stored §6.2 No-show; the allocation is kept.
      expect(r.status, PickupRequestStatus.noShow);
      expect(r.status.holdsAllocation, isTrue);
      expect(() => s.reportNoShow('req-3'), throwsStateError);
      final note = s.notificationsFor('ngo-3').first;
      expect(note.type, 'noShowReported');
      expect(note.body, isNot(contains('community hall')));
      expect(s.history.last.requestFromStatus, 'Scheduled');
      expect(s.history.last.requestToStatus, 'No-show');
    });
  });

  group('Expiry (FR-48, BR-14)', () {
    void pastDeadline(DonorState s, String id) {
      s.donationRepository.update(
        don(s, id).copyWith(
          safeUseDeadline: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
    }

    test('pending requests lapse and everyone is told, once', () async {
      final s = testState();
      asDonor(s);
      pastDeadline(s, 'don-1');
      expect(s.processExpiry(), 1);
      for (final id in ['req-1', 'req-2']) {
        final r = req(s, id);
        expect(r.status, PickupRequestStatus.expired);
        expect(r.isExpiredRequest, isTrue);
        expect(r.decisionReason, contains('safe-use deadline'));
      }
      expect(don(s, 'don-1').expiredAt, isNotNull);
      expect(s.myNotifications.first.type, 'donationExpired');
      expect(s.notificationsFor('ngo-1').first.type, 'requestExpired');
      final entry = s.history.last;
      expect(entry.eventType, 'donationExpired');
      expect(entry.actorName, 'FoodLink');
      expect(entry.toStatus, 'Expired');
      // Idempotent.
      expect(s.processExpiry(), 0);
      // Expired food cannot be newly requested.
      await asNgo(s, 'hope');
      expect(() => s.requestPickup('don-1'), throwsStateError);
    });

    test('approved but uncollected allocations close at the deadline '
        '(DEC-04)', () async {
      final s = testState();
      final d = createListing(s);
      final a = await ask(s, 'community', d.id, 5);
      final b = await ask(s, 'hope', d.id, 3);
      s.approveRequest(a.id);
      expect(s.quantitiesFor(don(s, d.id)).reserved, 5);
      pastDeadline(s, d.id);
      s.processExpiry();
      final expired = req(s, a.id);
      expect(expired.status, PickupRequestStatus.expired);
      expect(expired.decisionReason, contains('safe-use deadline'));
      expect(expired.expiredAt, isNotNull);
      expect(req(s, b.id).isExpiredRequest, isTrue);
      // Quantity released; the listing itself is Expired.
      expect(don(s, d.id).status, DonationStatus.expired);
      expect(s.quantitiesFor(don(s, d.id)).reserved, 0);
      expect(s.quantitiesFor(don(s, d.id)).availableToNgos, 0);
      expect(s.notificationsFor('ngo-1').first.type, 'pickupExpired');
      expect(s.notificationsFor('admin-1').first.type, 'pickupExpired');
    });
  });

  group('Privacy and verification (FR-16, FR-59, BR-15)', () {
    test('no notification ever carries pickup details', () {
      final s = testState();
      asDonor(s);
      s.approveRequest('req-1');
      s.confirmPickup(
        'req-1',
        // Inside don-1's seeded pickup window at any time of day.
        pickupTime: inWindowPickupTime(don(s, 'don-1')),
        instructions: 'Flat 7B, Lane 3, call on arrival',
      );
      s.respondToReschedule('req-3', accept: true);
      s.cancelApprovedPickup('req-1', reason: 'Plans changed');
      for (final user in ['donor-1', 'ngo-1', 'ngo-2', 'ngo-3']) {
        for (final n in s.notificationsFor(user)) {
          expect(n.body, isNot(contains('Flat 7B')));
          expect(n.body, isNot(contains('community hall')));
          expect(n.title, isNot(contains('Flat 7B')));
        }
      }
      for (final h in s.history) {
        expect(h.description, isNot(contains('Flat 7B')));
      }
    });

    test('donors see each NGO verification status', () async {
      final s = testState();
      // Seeded NGOs are demo-verified and always labelled as demo data
      // (NGO module, FR-22); a newly registered NGO is not verified.
      expect(s.ngoVerificationLabel('ngo-1'), 'Verified NGO (demo)');
      expect(s.ngoVerificationLabel('donor-1'), isNull);
      final fresh = await s.auth.register(
        name: 'Fresh NGO',
        email: 'fresh@foodlink.demo',
        phone: '0300-1231231',
        password: 'password1',
        role: UserRole.ngo,
      );
      expect(s.ngoVerificationLabel(fresh.id), 'Not verified');
    });
  });

  group('Donor UI', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
    }

    testWidgets('accept the NGO reschedule from donation details', (
      tester,
    ) async {
      final s = testState();
      asDonor(s);
      await pump(tester, DonationDetailsScreen(donationId: 'don-3', state: s));
      final accept = find.widgetWithText(FilledButton, 'Accept');
      await tester.ensureVisible(accept);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('City Food Bank asks to move the pickup'),
        findsOneWidget,
      );
      await tester.tap(accept);
      await tester.pumpAndSettle();
      expect(find.text('New pickup time accepted.'), findsOneWidget);
      expect(req(s, 'req-3').rescheduleProposal, isNull);
    });

    testWidgets('divisible donation lists every approved pickup', (
      tester,
    ) async {
      final s = testState();
      final d = createListing(s);
      s.approveRequest((await ask(s, 'community', d.id, 5)).id);
      s.approveRequest((await ask(s, 'hope', d.id, 4)).id);
      await pump(tester, DonationDetailsScreen(donationId: d.id, state: s));
      expect(find.text('Partially reserved'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Approved pickups'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('2 NGOs are collecting parts of this donation'),
        findsOneWidget,
      );
      // Both allocation cards are listed (the list builds lazily, so the
      // second one is checked after scrolling to it).
      expect(find.text('Awaiting your confirmation'), findsWidgets);
      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Confirm pickup').last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(s.activeAllocations(d.id), hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('no-show can be reported after the scheduled time', (
      tester,
    ) async {
      final s = testState();
      asDonor(s);
      s.respondToReschedule('req-3', accept: false);
      s.requestRepository.update(
        req(s, 'req-3').copyWith(
          confirmedPickupTime: DateTime.now().subtract(
            const Duration(hours: 1),
          ),
        ),
      );
      await pump(tester, DonationDetailsScreen(donationId: 'don-3', state: s));
      final button = find.text('Report no-show');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report No-show'));
      await tester.pumpAndSettle();
      expect(req(s, 'req-3').noShowReport, isNotNull);
      expect(find.text('No-show reported.'), findsOneWidget);
    });
  });
}
