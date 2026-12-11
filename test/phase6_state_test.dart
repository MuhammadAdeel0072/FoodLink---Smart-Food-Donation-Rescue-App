import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/firestore_donation_repository.dart';
import 'package:foodlink/repositories/firestore_pickup_request_repository.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Phase 6 state integration: separate Donor/NGO/Admin [DonorState]
/// instances (separate devices) sharing one [FakeFirebaseFirestore],
/// proving the workflow syncs through Firestore repositories rather
/// than shared memory. No test touches a live project.
void main() {
  late FakeFirebaseFirestore firestore;

  DonorState device() => DonorState(
    auth: testAuthRepository(),
    donationStore: FirestoreDonationRepository(firestore: firestore),
    requestStore: FirestorePickupRequestRepository(firestore: firestore),
  );

  Future<void> settle(DonorState s) async {
    await Future<void>.delayed(Duration.zero);
    await s.flushPickupWrites();
    await s.loadDonations();
    await s.loadPickupData();
    await s.flushPickupWrites();
  }

  DonationModel createDonation(DonorState donor, {bool divisible = true}) {
    final now = DateTime.now();
    return donor.createDonation(
      foodName: 'Cooked Rice',
      category: 'Cooked Food',
      quantity: 10,
      unit: 'portions',
      safeUseDeadline: now.add(const Duration(days: 1)),
      pickupStart: now.add(const Duration(hours: 1)),
      pickupEnd: now.add(const Duration(hours: 5)),
      pickupArea: 'G-9, Islamabad',
      divisible: divisible,
      foodInfo: const FoodInfo(
        foodTypeState: 'Cooked, warm',
        storageMethod: 'Insulated containers',
        packagingCondition: 'Sealed',
      ),
      declarationAccepted: true,
    );
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  test(
    'donor/NGO workflow persists across devices with private split',
    () async {
      final donor = device();
      loginAsSampleDonor(donor);
      await settle(donor);
      final donation = createDonation(donor);
      await donor.flushPickupWrites();
      expect(donor.pickupSyncError, isNull);
      expect(donor.donationSyncError, isNull);

      // NGO device: browse comes from Firestore, request persists.
      final ngo = device();
      await ngo.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
      await settle(ngo);
      expect(ngo.ngoAvailableDonations.map((d) => d.id), contains(donation.id));
      final request = ngo.requestPickup(donation.id, quantity: 6);
      await ngo.flushPickupWrites();
      expect(ngo.pickupSyncError, isNull);
      final requestDoc =
          (await firestore.collection('pickupRequests').doc(request.id).get())
              .data()!;
      expect(requestDoc['status'], 'pending');
      expect(requestDoc['donorUid'], 'donor-1');
      expect(requestDoc['ngoUid'], 'ngo-1');
      expect(requestDoc.containsKey('pickupInstructions'), isFalse);
      expect(requestDoc.containsKey('pickupCode'), isFalse);
      // Exact address does not exist anywhere yet.
      expect(
        (await firestore.collection('donationPrivate').get()).docs,
        isEmpty,
      );
      // Duplicate request refused locally and by the lock.
      expect(() => ngo.requestPickup(donation.id), throwsStateError);

      // Donor device: incoming request loads, approve + confirm.
      await settle(donor);
      expect(donor.myRequests.map((r) => r.id), contains(request.id));
      donor.approveRequest(request.id);
      await donor.flushPickupWrites();
      expect(donor.pickupSyncError, isNull);
      var donationDoc =
          (await firestore.collection('donations').doc(donation.id).get())
              .data()!;
      expect(donationDoc['status'], 'partiallyReserved');
      expect(donationDoc['allocatedQuantity'], 6);
      expect(donationDoc['reservedQuantity'], 6);
      expect(donationDoc['remainingQuantity'], 4);
      expect(donationDoc.containsKey('exactAddress'), isFalse);

      const instructions = 'House 12, Street 3, G-9. Call on arrival.';
      donor.confirmPickup(
        request.id,
        pickupTime: DateTime.now().add(const Duration(hours: 2)),
        instructions: instructions,
      );
      await donor.flushPickupWrites();
      expect(donor.pickupSyncError, isNull);
      final privateDoc =
          (await firestore.collection('donationPrivate').doc(donation.id).get())
              .data()!;
      expect(privateDoc['exactAddress'], instructions);
      final codeDoc =
          (await firestore
                  .collection('pickupRequestPrivate')
                  .doc(request.id)
                  .get())
              .data()!;
      final code = codeDoc['pickupCode'] as String;
      expect(code, matches(RegExp(r'^\d{6}$')));

      // NGO device: instructions revealed, code never merged.
      await settle(ngo);
      final ngoRequest = ngo.requestRepository.getById(request.id)!;
      expect(ngoRequest.status, PickupRequestStatus.scheduled);
      expect(ngoRequest.pickupInstructions, instructions);
      expect(ngoRequest.pickupCode, isEmpty);

      // Correct code collects cross-device (the NGO never held it);
      // the attempt is recorded in pickupCodeAttempts and the
      // private code document is untouched by the NGO. A wrong
      // code is refused by the collect rule comparing the attempt
      // server-side — FakeFirebaseFirestore cannot enforce rules,
      // so that refusal is covered by the repository fake tests
      // and the rules emulator checklist, not here.
      ngo.markRequestCollected(request.id, pickupCode: code);
      await ngo.flushPickupWrites();
      expect(ngo.pickupSyncError, isNull);
      final attemptDoc =
          (await firestore
                  .collection('pickupCodeAttempts')
                  .doc(request.id)
                  .get())
              .data()!;
      expect(attemptDoc['attemptCount'], 1);
      final codeDocAfter =
          (await firestore
                  .collection('pickupRequestPrivate')
                  .doc(request.id)
                  .get())
              .data()!;
      expect(codeDocAfter['pickupCode'], code);
      ngo.markRequestDelivered(
        request.id,
        distributedQuantity: 6,
        beneficiaryCount: 12,
      );
      await ngo.flushPickupWrites();
      expect(ngo.pickupSyncError, isNull);

      donationDoc =
          (await firestore.collection('donations').doc(donation.id).get())
              .data()!;
      expect(donationDoc['collectedQuantity'], 6);
      expect(donationDoc['reservedQuantity'], 0);
      expect(donationDoc['allocatedQuantity'], 6);
      expect(donationDoc['remainingQuantity'], 4);
      final allocation =
          (await firestore.collection('allocations').doc(request.id).get())
              .data()!;
      expect(allocation['status'], 'delivered');
      final distribution =
          (await firestore
                  .collection('distributionRecords')
                  .doc(request.id)
                  .get())
              .data()!;
      expect(distribution['quantityDistributed'], 6);
      expect(distribution['beneficiaryCount'], 12);

      // History/notifications persisted without private text.
      final events = await firestore.collection('pickupEvents').get();
      expect(events.docs.length, greaterThanOrEqualTo(6));
      for (final doc in events.docs) {
        expect(doc.data().toString(), isNot(contains(instructions)));
        expect(doc.data().toString(), isNot(contains(code)));
        expect(doc.data()['actorUid'], isNotEmpty);
      }
      final notifications = await firestore.collection('notifications').get();
      expect(notifications.docs, isNotEmpty);
      for (final doc in notifications.docs) {
        expect(doc.data().toString(), isNot(contains(instructions)));
        expect(doc.data().toString(), isNot(contains(code)));
      }

      // Donor reload sees delivered request and history timeline.
      await settle(donor);
      expect(
        donor.requestRepository.getById(request.id)!.status,
        PickupRequestStatus.delivered,
      );
      expect(
        donor.history.where((e) => e.donationId == donation.id),
        isNotEmpty,
      );
    },
  );

  test('approval recheck refuses suspended or unverified NGO', () async {
    final donor = device();
    loginAsSampleDonor(donor);
    await settle(donor);
    final donation = createDonation(donor);
    await donor.flushPickupWrites();

    final ngo = device();
    await ngo.auth.login(
      email: 'community@foodlink.demo',
      password: 'demo1234',
    );
    await settle(ngo);
    final request = ngo.requestPickup(donation.id, quantity: 4);
    await ngo.flushPickupWrites();

    await settle(donor);
    // NGO suspended after requesting (known snapshot in donor auth).
    final ngoUser = donor.userById('ngo-1')!;
    donor.auth.updateTrustedFields(
      ngoUser.copyWith(status: AccountStatus.suspended),
    );
    expect(() => donor.approveRequest(request.id), throwsStateError);
    await donor.flushPickupWrites();
    var doc =
        (await firestore.collection('pickupRequests').doc(request.id).get())
            .data()!;
    expect(doc['status'], 'pending');

    // Email unverified after requesting is also refused.
    donor.auth.updateTrustedFields(
      donor.userById('ngo-1')!.copyWith(status: AccountStatus.active),
    );
    (donor.auth as InMemoryLocalAuthRepository).setEmailVerified(
      email: 'community@foodlink.demo',
      verified: false,
    );
    expect(() => donor.approveRequest(request.id), throwsStateError);
    await donor.flushPickupWrites();
    doc = (await firestore.collection('pickupRequests').doc(request.id).get())
        .data()!;
    expect(doc['status'], 'pending');
    expect((await firestore.collection('allocations').get()).docs, isEmpty);
  });

  test('donor-triggered expiry persists request, donation and lock', () async {
    final donor = device();
    loginAsSampleDonor(donor);
    await settle(donor);
    final donation = createDonation(donor);
    await donor.flushPickupWrites();

    final ngo = device();
    await ngo.auth.login(
      email: 'community@foodlink.demo',
      password: 'demo1234',
    );
    await settle(ngo);
    final request = ngo.requestPickup(donation.id, quantity: 4);
    await ngo.flushPickupWrites();

    await settle(donor);
    // Deadline passes (stored + local), donor opens the app.
    final past = DateTime.now().subtract(const Duration(hours: 1));
    await firestore.collection('donations').doc(donation.id).update({
      'safeUseDeadline': Timestamp.fromDate(past),
    });
    final local = donor.donationRepository.getById(donation.id)!;
    donor.donationRepository.update(local.copyWith(safeUseDeadline: past));
    expect(donor.processExpiry(), 1);
    await donor.flushPickupWrites();
    expect(donor.pickupSyncError, isNull);

    final requestDoc =
        (await firestore.collection('pickupRequests').doc(request.id).get())
            .data()!;
    expect(requestDoc['status'], 'expired');
    final donationDoc =
        (await firestore.collection('donations').doc(donation.id).get())
            .data()!;
    expect(donationDoc['status'], 'expired');
    expect(donationDoc['expiredAt'], isNotNull);
    final lock =
        (await firestore
                .collection('activePickupRequests')
                .doc('${donation.id}_ngo-1')
                .get())
            .data()!;
    expect(lock['status'], 'released');
    final events = await firestore
        .collection('pickupEvents')
        .where('eventType', isEqualTo: 'donationExpired')
        .get();
    expect(events.docs, hasLength(1));
    expect(events.docs.single.data()['actorRole'], 'System');
  });

  test('admin stays monitoring-only; moderation persists', () async {
    final donor = device();
    loginAsSampleDonor(donor);
    await settle(donor);
    final donation = createDonation(donor);
    await donor.flushPickupWrites();

    final ngo = device();
    await ngo.auth.login(
      email: 'community@foodlink.demo',
      password: 'demo1234',
    );
    await settle(ngo);
    final request = ngo.requestPickup(donation.id, quantity: 4);
    await ngo.flushPickupWrites();
    // Refusal-free admin alert path is covered elsewhere; here the
    // admin loads all requests but cannot approve one.
    final admin = device();
    loginAsSampleAdmin(admin);
    await settle(admin);
    expect(admin.allRequests.map((r) => r.id), contains(request.id));
    expect(() => admin.approveRequest(request.id), throwsStateError);
    expect(() => admin.rejectRequest(request.id), throwsStateError);
    await admin.flushPickupWrites();
    var doc =
        (await firestore.collection('pickupRequests').doc(request.id).get())
            .data()!;
    expect(doc['status'], 'pending');

    admin.hideDonation(donation.id, reason: 'Checking details.');
    await admin.flushPickupWrites();
    expect(admin.pickupSyncError, isNull);
    var donationDoc =
        (await firestore.collection('donations').doc(donation.id).get())
            .data()!;
    expect(donationDoc['status'], 'underReview');

    admin.restoreDonation(donation.id, reason: 'Details verified.');
    await admin.flushPickupWrites();
    expect(admin.pickupSyncError, isNull);
    donationDoc =
        (await firestore.collection('donations').doc(donation.id).get())
            .data()!;
    expect(donationDoc['status'], 'available');

    admin.removeDonation(donation.id, reason: 'Unsafe listing.');
    await admin.flushPickupWrites();
    expect(admin.pickupSyncError, isNull);
    donationDoc =
        (await firestore.collection('donations').doc(donation.id).get())
            .data()!;
    expect(donationDoc['status'], 'cancelled');
    expect(donationDoc['cancelledByAdmin'], isTrue);
    doc = (await firestore.collection('pickupRequests').doc(request.id).get())
        .data()!;
    expect(doc['status'], 'cancelled');
  });

  test('production instance wires Firestore pickup store', () {
    expect(DonorState.instance.requestStore, isNotNull);
    expect(
      DonorState.instance.requestStore,
      isA<FirestorePickupRequestRepository>(),
    );
  });
}
