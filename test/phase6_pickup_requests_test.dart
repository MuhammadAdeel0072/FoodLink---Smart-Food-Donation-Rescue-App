import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_history_model.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/notification_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/repositories/firestore_donation_repository.dart';
import 'package:foodlink/repositories/firestore_pickup_request_repository.dart';
import 'package:foodlink/repositories/pickup_request_repository.dart';

/// Phase 6 data layer: pickup requests, allocations, private
/// pickup details, pickup codes, events and notifications in
/// Firestore (FakeFirebaseFirestore throughout; no live project),
/// plus the in-memory fake enforcing the same validation.
void main() {
  late FakeFirebaseFirestore firestore;
  late FirestorePickupRequestRepository repo;
  late FirestoreDonationRepository donationRepo;
  var seq = 0;
  String nextId(String prefix) => '$prefix-${++seq}';

  UserModel user(
    String id,
    String role, {
    AccountStatus status = AccountStatus.active,
    NgoVerificationStatus verification = NgoVerificationStatus.verified,
    bool emailVerified = true,
  }) {
    return UserModel(
      id: id,
      name: 'User $id',
      email: '$id@foodlink.test',
      phone: '03000000000',
      role: role,
      status: status,
      verificationStatus: verification,
      emailVerified: emailVerified,
    );
  }

  final donor = user('donor-a', 'Donor');
  final otherDonor = user('donor-b', 'Donor');
  final ngo = user('ngo-a', 'NGO');
  final ngo2 = user('ngo-b', 'NGO');
  final admin = user('admin-a', 'Admin');

  DonationModel donationModel({
    String id = 'don-1',
    String donorId = 'donor-a',
    double quantity = 10,
    bool divisible = true,
  }) {
    final now = DateTime.now();
    return DonationModel(
      id: id,
      donorId: donorId,
      donorName: 'User $donorId',
      foodName: 'Cooked Rice',
      category: 'Cooked Food',
      quantity: quantity,
      unit: 'portions',
      safeUseDeadline: now.add(const Duration(days: 2)),
      pickupStart: now.add(const Duration(hours: 1)),
      pickupEnd: now.add(const Duration(hours: 5)),
      pickupArea: 'G-9, Islamabad',
      status: DonationStatus.available,
      createdAt: now,
      updatedAt: now,
      divisible: divisible,
      foodInfo: const FoodInfo(
        foodTypeState: 'Cooked, warm',
        storageMethod: 'Insulated containers',
        packagingCondition: 'Sealed',
      ),
      declarationAccepted: true,
      remainingQuantity: quantity,
    );
  }

  Future<DonationModel> seedDonation({
    String id = 'don-1',
    String donorId = 'donor-a',
    double quantity = 10,
    bool divisible = true,
  }) async {
    final model = donationModel(
      id: id,
      donorId: donorId,
      quantity: quantity,
      divisible: divisible,
    );
    await donationRepo.createDonation(model, actorUid: donorId);
    return model;
  }

  DonationHistoryModel event(
    DonationModel donation,
    PickupRequestModel? request,
    String type,
    UserModel actor, {
    String description = 'Something happened.',
    String fromStatus = '',
    String toStatus = '',
    String requestFrom = '',
    String requestTo = '',
    String reason = '',
  }) {
    return DonationHistoryModel(
      id: nextId('hist'),
      donationId: donation.id,
      donationName: donation.foodName,
      eventType: type,
      description: description,
      timestamp: DateTime.now(),
      actorName: actor.name,
      actorId: actor.id,
      actorRole: actor.role,
      fromStatus: fromStatus,
      toStatus: toStatus,
      reason: reason,
      requestId: request?.id ?? '',
      requestFromStatus: requestFrom,
      requestToStatus: requestTo,
    );
  }

  NotificationModel notification(
    String recipientId,
    String type,
    DonationModel donation,
    PickupRequestModel? request,
    UserModel actor,
  ) {
    return NotificationModel(
      id: nextId('ntf'),
      recipientId: recipientId,
      type: type,
      title: 'Update',
      body: 'There is an update on ${donation.foodName}.',
      createdAt: DateTime.now(),
      relatedDonationId: donation.id,
      relatedRequestId: request?.id ?? '',
      actorId: actor.id,
    );
  }

  PickupRequestModel requestModel(
    DonationModel donation,
    UserModel ngoUser, {
    String? id,
    double quantity = 4,
  }) {
    final now = DateTime.now();
    return PickupRequestModel(
      id: id ?? nextId('req'),
      donationId: donation.id,
      donorId: donation.donorId,
      donationName: donation.foodName,
      ngoId: ngoUser.id,
      ngoName: ngoUser.name,
      ngoContact: ngoUser.email,
      requestedQuantity: quantity,
      unit: donation.unit,
      proposedPickupTime: now.add(const Duration(hours: 2)),
      createdAt: now,
      message: 'We can collect.',
    );
  }

  Future<PickupRequestModel> createRequest(
    DonationModel donation,
    UserModel ngoUser, {
    String? id,
    double quantity = 4,
    PickupRequestStore? store,
  }) async {
    final request = requestModel(donation, ngoUser, id: id, quantity: quantity);
    await (store ?? repo).applyChanges(
      PickupSyncBatch(
        actor: ngoUser,
        requestChanges: [PickupRequestChange(after: request)],
        events: [
          event(
            donation,
            request,
            'requestReceived',
            ngoUser,
            description: 'Pickup request received from ${ngoUser.name}.',
            requestTo: 'Pending',
          ),
        ],
        notifications: [
          notification(
            donation.donorId,
            'requestReceived',
            donation,
            request,
            ngoUser,
          ),
        ],
      ),
    );
    return request;
  }

  DonationModel withCounters(
    DonationModel donation, {
    required DonationStatus status,
    required double allocated,
    required double reserved,
    required double collected,
  }) {
    return donation.copyWith(
      status: status,
      allocatedQuantity: allocated,
      reservedQuantity: reserved,
      collectedQuantity: collected,
      remainingQuantity: donation.quantity - allocated,
      updatedAt: DateTime.now(),
    );
  }

  Future<PickupRequestModel> approveRequest(
    PickupRequestModel request,
    DonationModel donationBefore,
    DonationModel donationAfter, {
    UserModel? actor,
    UserModel? requester,
    PickupRequestStore? store,
  }) async {
    final approved = request.copyWith(status: PickupRequestStatus.approved);
    final who = actor ?? donor;
    await (store ?? repo).applyChanges(
      PickupSyncBatch(
        actor: who,
        requester: requester,
        requestChanges: [PickupRequestChange(before: request, after: approved)],
        donationChanges: [
          DonationWorkflowChange(before: donationBefore, after: donationAfter),
        ],
        events: [
          event(
            donationBefore,
            approved,
            'requestApproved',
            who,
            description: 'Pickup request approved for ${request.ngoName}.',
            requestFrom: 'Pending',
            requestTo: 'Approved',
          ),
        ],
        notifications: [
          notification(
            request.ngoId,
            'requestApproved',
            donationBefore,
            approved,
            who,
          ),
        ],
      ),
    );
    return approved;
  }

  Future<PickupRequestModel> confirmRequest(
    PickupRequestModel request,
    DonationModel donation, {
    String instructions = 'House 12, Street 3, G-9. Ring the bell.',
    String code = '123456',
    PickupRequestStore? store,
  }) async {
    final scheduled = request.copyWith(
      status: PickupRequestStatus.scheduled,
      confirmedPickupTime: DateTime.now().add(const Duration(hours: 3)),
      pickupInstructions: instructions,
      pickupCode: code,
    );
    await (store ?? repo).applyChanges(
      PickupSyncBatch(
        actor: donor,
        requestChanges: [
          PickupRequestChange(before: request, after: scheduled),
        ],
        events: [
          event(
            donation,
            scheduled,
            'pickupConfirmed',
            donor,
            description: 'Pickup confirmed with ${request.ngoName}.',
            requestFrom: 'Approved',
            requestTo: 'Scheduled',
          ),
        ],
        notifications: [
          notification(
            request.ngoId,
            'pickupConfirmed',
            donation,
            scheduled,
            donor,
          ),
        ],
      ),
    );
    return scheduled;
  }

  Future<PickupRequestModel> collectRequest(
    PickupRequestModel request,
    DonationModel donationBefore,
    DonationModel donationAfter, {
    required double quantity,
    String? enteredCode,
    HandoverConfirmation? handover,
    UserModel? actor,
    PickupRequestStore? store,
  }) async {
    final who = actor ?? ngo;
    final collected = request.copyWith(
      status: PickupRequestStatus.collected,
      collectedQuantity: quantity,
      collectedAt: DateTime.now(),
      handover:
          handover ??
          HandoverConfirmation(
            method: HandoverMethod.pickupCode,
            confirmedAt: DateTime.now(),
            confirmedById: who.id,
          ),
    );
    await (store ?? repo).applyChanges(
      PickupSyncBatch(
        actor: who,
        requestChanges: [
          PickupRequestChange(before: request, after: collected),
        ],
        donationChanges: [
          DonationWorkflowChange(before: donationBefore, after: donationAfter),
        ],
        enteredPickupCodeByRequestId: enteredCode == null
            ? const {}
            : {request.id: enteredCode},
        events: [
          event(
            donationBefore,
            collected,
            'donationCollected',
            who,
            description: 'Collected by ${who.name}.',
            requestFrom: 'Scheduled',
            requestTo: 'Collected',
          ),
        ],
        notifications: [
          notification(
            donationBefore.donorId,
            'donationCollected',
            donationBefore,
            collected,
            who,
          ),
        ],
      ),
    );
    return collected;
  }

  Future<Map<String, dynamic>?> doc(String collection, String id) async {
    return (await firestore.collection(collection).doc(id).get()).data();
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = FirestorePickupRequestRepository(firestore: firestore);
    donationRepo = FirestoreDonationRepository(firestore: firestore);
  });

  group('models', () {
    test('request toMap excludes code and instructions, keeps donorId', () {
      final now = DateTime.now();
      final request = PickupRequestModel(
        id: 'req-1',
        donationId: 'don-1',
        donorId: 'donor-a',
        donationName: 'Rice',
        ngoId: 'ngo-a',
        ngoName: 'NGO',
        requestedQuantity: 4,
        unit: 'portions',
        proposedPickupTime: now,
        createdAt: now,
        pickupInstructions: 'Secret address',
        pickupCode: '123456',
        failedCodeAttempts: 2,
      );
      final map = request.toMap();
      expect(map['donorId'], 'donor-a');
      expect(map.containsKey('pickupInstructions'), isFalse);
      expect(map.containsKey('pickupCode'), isFalse);
      expect(map.values, isNot(contains('Secret address')));
      expect(map.values, isNot(contains('123456')));
    });

    test('donation counters round-trip through toMap/fromMap', () {
      final donation = withCounters(
        donationModel(),
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      final copy = DonationModel.fromMap(donation.toMap());
      expect(copy.allocatedQuantity, 4);
      expect(copy.reservedQuantity, 4);
      expect(copy.collectedQuantity, 0);
      expect(copy.remainingQuantity, 6);
    });

    test('role notification encodes recipientRole and maps back', () {
      final notification = NotificationModel(
        id: 'ntf-1',
        recipientId: 'role:Admin',
        type: 'noShowReported',
        title: 'No-show',
        body: 'A no-show was reported.',
        createdAt: DateTime.now(),
        actorId: 'ngo-a',
      );
      final map = notification.toMap();
      expect(map['recipientUid'], isNull);
      expect(map['recipientRole'], 'Admin');
      expect(map['actorUid'], 'ngo-a');
      final copy = NotificationModel.fromMap(map);
      expect(copy.recipientId, 'role:Admin');
      expect(copy.recipientRole, 'Admin');
      expect(copy.actorId, 'ngo-a');
    });
  });

  group('donation repository counters', () {
    test('create initializes counters; owner update preserves them', () async {
      final donation = await seedDonation();
      var data = await doc('donations', donation.id);
      expect(data!['allocatedQuantity'], 0);
      expect(data['reservedQuantity'], 0);
      expect(data['collectedQuantity'], 0);
      expect(data['remainingQuantity'], 10);
      expect(data['cancelledByAdmin'], isFalse);

      // Simulate workflow/moderation state, then an owner edit with
      // model defaults must not overwrite it.
      await firestore.collection('donations').doc(donation.id).update({
        'allocatedQuantity': 4,
        'reservedQuantity': 4,
        'collectedQuantity': 0,
        'remainingQuantity': 6,
        'moderationReason': 'Checked',
        'statusBeforeReview': 'available',
      });
      // Phase 8: quantity is frozen once allocated; edit content only.
      final edited = donationModel().copyWith(
        foodName: 'Vegetable Biryani',
      );
      final saved = await donationRepo.updateDonation(
        edited,
        actorUid: donor.id,
      );
      expect(saved.allocatedQuantity, 4);
      expect(saved.remainingQuantity, 6);
      expect(saved.moderationReason, 'Checked');
      data = await doc('donations', donation.id);
      expect(data!['allocatedQuantity'], 4);
      expect(data['remainingQuantity'], 6);
      expect(data['moderationReason'], 'Checked');
      expect(data['foodName'], 'Vegetable Biryani');
    });

    test(
      'in-memory donation store initializes and preserves counters',
      () async {
        final fake = InMemoryDonationRepository();
        final created = await fake.createDonation(
          donationModel(),
          actorUid: donor.id,
        );
        expect(created.remainingQuantity, 10);
        fake.replace(
          created.copyWith(
            allocatedQuantity: 4,
            reservedQuantity: 4,
            remainingQuantity: 6,
            moderationReason: 'Checked',
          ),
        );
        final saved = await fake.updateDonation(
          donationModel(quantity: 12),
          actorUid: donor.id,
        );
        expect(saved.allocatedQuantity, 4);
        expect(saved.remainingQuantity, 8);
        expect(saved.moderationReason, 'Checked');
      },
    );
  });

  group('create request', () {
    test(
      'eligible NGO creates request, lock, event and notification',
      () async {
        final donation = await seedDonation();
        final request = await createRequest(donation, ngo);

        final data = await doc('pickupRequests', request.id);
        expect(data!['donorUid'], donor.id);
        expect(data['ngoUid'], ngo.id);
        expect(data['status'], 'pending');
        // Model null semantics are preserved on the wire.
        expect(data['collectedQuantity'], isNull);
        expect(data['distributedQuantity'], isNull);
        expect(data['beneficiaryCount'], isNull);
        expect(data['remainingAfterDistribution'], isNull);
        expect(data['createdAt'], isA<Timestamp>());
        expect(data.containsKey('pickupInstructions'), isFalse);
        expect(data.containsKey('pickupCode'), isFalse);

        final lock = await doc(
          'activePickupRequests',
          '${donation.id}_${ngo.id}',
        );
        expect(lock!['status'], 'active');
        expect(lock['requestId'], request.id);
        expect(lock['donorUid'], donor.id);

        final events = await firestore.collection('pickupEvents').get();
        expect(events.docs, hasLength(1));
        expect(events.docs.single.data()['actorUid'], ngo.id);
        expect(events.docs.single.data()['donorUid'], donor.id);
        expect(events.docs.single.data()['ngoUid'], ngo.id);
        expect(events.docs.single.data()['quantity'], 4);

        final notifications = await firestore.collection('notifications').get();
        expect(notifications.docs, hasLength(1));
        expect(notifications.docs.single.data()['recipientUid'], donor.id);
        expect(notifications.docs.single.data()['recipientRole'], isNull);
        expect(
          notifications.docs.single.data()['relatedRequestId'],
          request.id,
        );
        expect(notifications.docs.single.data()['actorUid'], ngo.id);

        // No private documents exist before approval/confirmation.
        expect(await doc('donationPrivate', donation.id), isNull);
        expect(await doc('pickupRequestPrivate', request.id), isNull);
        expect(await doc('allocations', request.id), isNull);
      },
    );

    test(
      'unverified email, unverified NGO and suspended NGO are blocked',
      () async {
        final donation = await seedDonation();
        final unverifiedEmail = user('ngo-c', 'NGO', emailVerified: false);
        final unverifiedNgo = user(
          'ngo-d',
          'NGO',
          verification: NgoVerificationStatus.pending,
        );
        final suspended = user('ngo-e', 'NGO', status: AccountStatus.suspended);
        for (final blocked in [unverifiedEmail, unverifiedNgo, suspended]) {
          await expectLater(createRequest(donation, blocked), throwsStateError);
        }
        expect(
          (await firestore.collection('pickupRequests').get()).docs,
          isEmpty,
        );
        expect(
          (await firestore.collection('activePickupRequests').get()).docs,
          isEmpty,
        );
      },
    );

    test(
      'duplicate active lock is refused; released lock can re-request',
      () async {
        final donation = await seedDonation();
        final first = await createRequest(donation, ngo);
        await expectLater(createRequest(donation, ngo), throwsStateError);

        // NGO cancels the pending request: the lock is released.
        final cancelled = first.copyWith(
          status: PickupRequestStatus.cancelled,
          decisionReason: 'No transport today.',
        );
        await repo.applyChanges(
          PickupSyncBatch(
            actor: ngo,
            requestChanges: [
              PickupRequestChange(before: first, after: cancelled),
            ],
            events: [event(donation, cancelled, 'requestCancelled', ngo)],
            notifications: [
              notification(
                donor.id,
                'requestCancelled',
                donation,
                cancelled,
                ngo,
              ),
            ],
          ),
        );
        final lock = await doc(
          'activePickupRequests',
          '${donation.id}_${ngo.id}',
        );
        expect(lock!['status'], 'released');

        final second = await createRequest(donation, ngo);
        expect(second.id, isNot(first.id));
        final relocked = await doc(
          'activePickupRequests',
          '${donation.id}_${ngo.id}',
        );
        expect(relocked!['status'], 'active');
        expect(relocked['requestId'], second.id);
      },
    );

    test('spoofed ngoUid is refused', () async {
      final donation = await seedDonation();
      final spoofed = requestModel(donation, ngo2);
      await expectLater(
        repo.applyChanges(
          PickupSyncBatch(
            actor: ngo,
            requestChanges: [PickupRequestChange(after: spoofed)],
          ),
        ),
        throwsStateError,
      );
      expect(
        (await firestore.collection('pickupRequests').get()).docs,
        isEmpty,
      );
    });

    test('legacy donation without counters gains them in the '
        'request-creation transaction', () async {
      final now = DateTime.now();
      await firestore.collection('donations').doc('don-legacy').set({
        'donorUid': donor.id,
        'donorName': donor.name,
        'foodName': 'Cooked Rice',
        'description': '',
        'category': 'Cooked Food',
        'totalQuantity': 10,
        'unit': 'portions',
        'divisible': true,
        'safeUseDeadline': Timestamp.fromDate(now.add(const Duration(days: 2))),
        'pickupStart': Timestamp.fromDate(now.add(const Duration(hours: 1))),
        'pickupEnd': Timestamp.fromDate(now.add(const Duration(hours: 5))),
        'generalArea': 'G-9, Islamabad',
        'status': 'available',
        'cancellationReason': '',
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });
      final donation = donationModel(id: 'don-legacy');
      final request = await createRequest(donation, ngo);
      expect(request.status, PickupRequestStatus.pending);
      final data = await doc('donations', 'don-legacy');
      expect(data!['allocatedQuantity'], 0);
      expect(data['reservedQuantity'], 0);
      expect(data['collectedQuantity'], 0);
      expect(data['remainingQuantity'], 10);
      expect(data['status'], 'available');
    });

    test('over-remaining and expired donations cannot be requested', () async {
      final donation = await seedDonation();
      await expectLater(
        createRequest(donation, ngo, quantity: 11),
        throwsArgumentError,
      );
      await firestore.collection('donations').doc(donation.id).update({
        'status': 'expired',
      });
      await expectLater(createRequest(donation, ngo), throwsStateError);
    });
  });

  group('approval', () {
    test('owning donor approves; another donor and admin cannot', () async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final after = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      await expectLater(
        approveRequest(request, donation, after, actor: otherDonor),
        throwsStateError,
      );
      await expectLater(
        approveRequest(request, donation, after, actor: admin),
        throwsStateError,
      );
      final approved = await approveRequest(
        request,
        donation,
        after,
        requester: ngo,
      );
      expect(approved.status, PickupRequestStatus.approved);

      final allocation = await doc('allocations', request.id);
      expect(allocation!['status'], 'active');
      expect(allocation['reservedQuantity'], 4);
      expect(allocation['donorUid'], donor.id);
      expect(allocation['ngoUid'], ngo.id);

      final marker =
          (await firestore
                  .collection('donationPrivate')
                  .doc(donation.id)
                  .collection('approvedNgos')
                  .doc(ngo.id)
                  .get())
              .data();
      expect(marker!['active'], isTrue);
      expect(marker['requestId'], request.id);
      // The private document itself does not exist yet: no exact
      // address has been shared.
      expect(await doc('donationPrivate', donation.id), isNull);

      final donationData = await doc('donations', donation.id);
      expect(donationData!['status'], 'partiallyReserved');
      expect(donationData['allocatedQuantity'], 4);
      expect(donationData['reservedQuantity'], 4);
      expect(donationData['remainingQuantity'], 6);
    });

    test('approval recheck blocks suspended or unverified requester', () async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final after = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      await expectLater(
        approveRequest(
          request,
          donation,
          after,
          requester: user(ngo.id, 'NGO', status: AccountStatus.suspended),
        ),
        throwsStateError,
      );
      await expectLater(
        approveRequest(
          request,
          donation,
          after,
          requester: user(ngo.id, 'NGO', emailVerified: false),
        ),
        throwsStateError,
      );
      await expectLater(
        approveRequest(
          request,
          donation,
          after,
          requester: user(
            ngo.id,
            'NGO',
            verification: NgoVerificationStatus.suspended,
          ),
        ),
        throwsStateError,
      );
      expect((await doc('pickupRequests', request.id))!['status'], 'pending');
      expect(await doc('allocations', request.id), isNull);
    });

    test('exclusive donation refuses a second approval', () async {
      final donation = await seedDonation(divisible: false);
      final first = await createRequest(donation, ngo, quantity: 10);
      final second = await createRequest(donation, ngo2, quantity: 10);
      final reserved = withCounters(
        donation,
        status: DonationStatus.reserved,
        allocated: 10,
        reserved: 10,
        collected: 0,
      );
      await approveRequest(first, donation, reserved, requester: ngo);
      await expectLater(
        approveRequest(second, reserved, reserved, requester: ngo2),
        throwsStateError,
      );
      expect((await doc('pickupRequests', second.id))!['status'], 'pending');
    });

    test('divisible over-allocation is refused', () async {
      final donation = await seedDonation();
      final first = await createRequest(donation, ngo, quantity: 7);
      final second = await createRequest(donation, ngo2, quantity: 4);
      final afterFirst = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 7,
        reserved: 7,
        collected: 0,
      );
      await approveRequest(first, donation, afterFirst, requester: ngo);
      final afterSecond = withCounters(
        afterFirst,
        status: DonationStatus.reserved,
        allocated: 11,
        reserved: 11,
        collected: 0,
      );
      await expectLater(
        approveRequest(second, afterFirst, afterSecond, requester: ngo2),
        throwsStateError,
      );
      final donationData = await doc('donations', donation.id);
      expect(donationData!['allocatedQuantity'], 7);
      expect(donationData['remainingQuantity'], 3);
    });

    test('reject releases the lock and keeps counters at zero', () async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final rejected = request.copyWith(
        status: PickupRequestStatus.rejected,
        decisionReason: 'Already promised elsewhere.',
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: request, after: rejected),
          ],
          events: [event(donation, rejected, 'requestRejected', donor)],
          notifications: [
            notification(ngo.id, 'requestRejected', donation, rejected, donor),
          ],
        ),
      );
      expect(
        (await doc(
          'activePickupRequests',
          '${donation.id}_${ngo.id}',
        ))!['status'],
        'released',
      );
      expect((await doc('donations', donation.id))!['allocatedQuantity'], 0);
    });
  });

  group('private pickup details', () {
    test(
      'instructions absent pre-approval, present to approved NGO, '
      'absent to pending NGO, code never in NGO load or request doc',
      () async {
        final donation = await seedDonation();
        final approved = await createRequest(donation, ngo);
        final pending = await createRequest(donation, ngo2);

        // Before approval/confirmation nobody sees instructions.
        var ngoSnapshot = await repo.loadForUser(ngo);
        expect(ngoSnapshot.requests.single.pickupInstructions, isEmpty);
        expect(ngoSnapshot.requests.single.pickupCode, isEmpty);

        final afterApprove = withCounters(
          donation,
          status: DonationStatus.partiallyReserved,
          allocated: 4,
          reserved: 4,
          collected: 0,
        );
        final approvedRequest = await approveRequest(
          approved,
          donation,
          afterApprove,
          requester: ngo,
        );
        // Approved but not yet confirmed: still no instructions.
        ngoSnapshot = await repo.loadForUser(ngo);
        expect(ngoSnapshot.requests.single.pickupInstructions, isEmpty);

        final scheduled = await confirmRequest(approvedRequest, afterApprove);

        ngoSnapshot = await repo.loadForUser(ngo);
        expect(
          ngoSnapshot.requests.single.pickupInstructions,
          contains('House 12'),
        );
        expect(ngoSnapshot.requests.single.pickupCode, isEmpty);
        expect(ngoSnapshot.requests.single.failedCodeAttempts, 0);

        final pendingSnapshot = await repo.loadForUser(ngo2);
        expect(pendingSnapshot.requests.single.id, pending.id);
        expect(pendingSnapshot.requests.single.pickupInstructions, isEmpty);
        expect(pendingSnapshot.requests.single.pickupCode, isEmpty);

        final donorSnapshot = await repo.loadForUser(donor);
        final donorRequest = donorSnapshot.requests.firstWhere(
          (r) => r.id == scheduled.id,
        );
        expect(donorRequest.pickupInstructions, contains('House 12'));
        expect(donorRequest.pickupCode, '123456');

        final requestData = await doc('pickupRequests', scheduled.id);
        expect(requestData!.containsKey('pickupInstructions'), isFalse);
        expect(requestData.containsKey('pickupCode'), isFalse);
        expect(requestData.values, isNot(contains('123456')));

        final private = await doc('donationPrivate', donation.id);
        expect(private!['exactAddress'], contains('House 12'));
        expect(private['pickupInstructions'], contains('House 12'));
        expect(private['donorContact'], donor.phone);
        final requestPrivate = await doc('pickupRequestPrivate', scheduled.id);
        expect(requestPrivate!['pickupCode'], '123456');
        expect(requestPrivate['failedCodeAttempts'], 0);

        // Events/notifications carry no private text.
        final events = await firestore.collection('pickupEvents').get();
        for (final e in events.docs) {
          expect(e.data().values.join(' '), isNot(contains('House 12')));
          expect(e.data().values.join(' '), isNot(contains('123456')));
        }
        final notifications = await firestore.collection('notifications').get();
        for (final n in notifications.docs) {
          expect(n.data().values.join(' '), isNot(contains('House 12')));
          expect(n.data().values.join(' '), isNot(contains('123456')));
        }
      },
    );

    test('event or notification containing the code is refused', () async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final afterApprove = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      final approved = await approveRequest(
        request,
        donation,
        afterApprove,
        requester: ngo,
      );
      final scheduled = approved.copyWith(
        status: PickupRequestStatus.scheduled,
        confirmedPickupTime: DateTime.now().add(const Duration(hours: 3)),
        pickupInstructions: 'House 12, Street 3.',
        pickupCode: '123456',
      );
      await expectLater(
        repo.applyChanges(
          PickupSyncBatch(
            actor: donor,
            requestChanges: [
              PickupRequestChange(before: approved, after: scheduled),
            ],
            notifications: [
              NotificationModel(
                id: nextId('ntf'),
                recipientId: ngo.id,
                type: 'pickupConfirmed',
                title: 'Pickup confirmed',
                body: 'Your code is 123456.',
                createdAt: DateTime.now(),
                relatedDonationId: donation.id,
                relatedRequestId: scheduled.id,
                actorId: donor.id,
              ),
            ],
          ),
        ),
        throwsStateError,
      );
      expect(
        (await doc('pickupRequests', scheduled.id))!['status'],
        'approved',
      );
    });
  });

  group('collection and distribution', () {
    Future<
      ({
        DonationModel donation,
        DonationModel afterApprove,
        PickupRequestModel scheduled,
      })
    >
    scheduledSetup() async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final afterApprove = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      final approved = await approveRequest(
        request,
        donation,
        afterApprove,
        requester: ngo,
      );
      final scheduled = await confirmRequest(approved, afterApprove);
      return (
        donation: donation,
        afterApprove: afterApprove,
        scheduled: scheduled,
      );
    }

    test('wrong code is recorded on the attempt doc only and '
        'collection stays scheduled; correct code collects', () async {
      // FakeFirebaseFirestore cannot enforce the collect rule
      // that compares the attempt against the private code
      // server-side, so the wrong-code path is exercised as the
      // same-status batch the app sends after that refusal. The
      // in-memory fake test below covers planner-side refusal.
      final setup = await scheduledSetup();
      final afterCollect = withCounters(
        setup.afterApprove,
        status: DonationStatus.partiallyCollected,
        allocated: 4,
        reserved: 0,
        collected: 3,
      );
      final privateBefore = await doc(
        'pickupRequestPrivate',
        setup.scheduled.id,
      );

      final failed = setup.scheduled.copyWith(failedCodeAttempts: 1);
      await repo.applyChanges(
        PickupSyncBatch(
          actor: ngo,
          requestChanges: [
            PickupRequestChange(before: setup.scheduled, after: failed),
          ],
          enteredPickupCodeByRequestId: {setup.scheduled.id: '999999'},
          events: [
            event(
              setup.donation,
              failed,
              'pickupCodeFailed',
              ngo,
              description: 'A wrong pickup code was entered (1 of 5).',
            ),
          ],
        ),
      );
      var attempt = await doc('pickupCodeAttempts', setup.scheduled.id);
      expect(attempt!['attemptCount'], 1);
      expect(attempt['attemptedCode'], '999999');
      expect(attempt['ngoUid'], ngo.id);
      expect(
        (await doc('pickupRequests', setup.scheduled.id))!['status'],
        'scheduled',
      );
      // The NGO wrong-code batch never writes the private doc.
      final privateAfter = await doc(
        'pickupRequestPrivate',
        setup.scheduled.id,
      );
      expect(privateAfter!['failedCodeAttempts'], 0);
      expect(privateAfter['pickupCode'], privateBefore!['pickupCode']);
      expect(privateAfter['updatedAt'], privateBefore['updatedAt']);
      // Donor load derives the failed count from the attempt doc;
      // the NGO load still carries neither code nor count.
      final donorSnapshot = await repo.loadForUser(donor);
      expect(donorSnapshot.requests.single.failedCodeAttempts, 1);
      expect(donorSnapshot.requests.single.pickupCode, '123456');
      final ngoSnapshot = await repo.loadForUser(ngo);
      expect(ngoSnapshot.requests.single.failedCodeAttempts, 0);
      expect(ngoSnapshot.requests.single.pickupCode, isEmpty);

      final collected = await collectRequest(
        failed,
        setup.afterApprove,
        afterCollect,
        quantity: 3,
        enteredCode: '123456',
      );
      expect(collected.status, PickupRequestStatus.collected);
      attempt = await doc('pickupCodeAttempts', setup.scheduled.id);
      expect(attempt!['attemptCount'], 2);
      expect(attempt['attemptedCode'], '123456');
      // Private doc still untouched by the NGO collect.
      expect(
        (await doc(
          'pickupRequestPrivate',
          setup.scheduled.id,
        ))!['failedCodeAttempts'],
        0,
      );

      final donationData = await doc('donations', setup.donation.id);
      expect(donationData!['status'], 'partiallyCollected');
      expect(donationData['allocatedQuantity'], 4);
      expect(donationData['reservedQuantity'], 0);
      expect(donationData['collectedQuantity'], 3);
      expect(donationData['remainingQuantity'], 6);
      final allocation = await doc('allocations', setup.scheduled.id);
      expect(allocation!['status'], 'collected');
      expect(allocation['collectedQuantity'], 3);
    });

    test('five wrong codes lock the code; a sixth entry is refused '
        'before recording', () async {
      final setup = await scheduledSetup();
      for (var i = 1; i <= 5; i++) {
        final failed = setup.scheduled.copyWith(failedCodeAttempts: 1);
        await repo.applyChanges(
          PickupSyncBatch(
            actor: ngo,
            requestChanges: [
              PickupRequestChange(before: setup.scheduled, after: failed),
            ],
            enteredPickupCodeByRequestId: {setup.scheduled.id: '999999'},
            events: [
              event(
                setup.donation,
                failed,
                'pickupCodeFailed',
                ngo,
                description: 'A wrong pickup code was entered ($i of 5).',
              ),
            ],
          ),
        );
        final attempt = await doc('pickupCodeAttempts', setup.scheduled.id);
        expect(attempt!['attemptCount'], i);
        expect(
          (await doc(
            'pickupRequestPrivate',
            setup.scheduled.id,
          ))!['failedCodeAttempts'],
          0,
        );
      }
      final donorSnapshot = await repo.loadForUser(donor);
      expect(donorSnapshot.requests.single.failedCodeAttempts, 5);

      // Even the correct code is now refused at attempt recording.
      final afterCollect = withCounters(
        setup.afterApprove,
        status: DonationStatus.partiallyCollected,
        allocated: 4,
        reserved: 0,
        collected: 4,
      );
      await expectLater(
        collectRequest(
          setup.scheduled,
          setup.afterApprove,
          afterCollect,
          quantity: 4,
          enteredCode: '123456',
        ),
        throwsStateError,
      );
      expect(
        (await doc('pickupCodeAttempts', setup.scheduled.id))!['attemptCount'],
        5,
      );
      expect(
        (await doc('pickupRequests', setup.scheduled.id))!['status'],
        'scheduled',
      );
    });

    test('donor fallback confirmation lets the NGO collect', () async {
      final setup = await scheduledSetup();
      final handover = HandoverConfirmation(
        method: HandoverMethod.donorConfirmed,
        confirmedAt: DateTime.now(),
        confirmedById: donor.id,
        reason: 'Code could not be read.',
      );
      final confirmed = setup.scheduled.copyWith(handover: handover);
      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: setup.scheduled, after: confirmed),
          ],
          events: [
            event(
              setup.donation,
              confirmed,
              'handoverConfirmed',
              donor,
              description: 'Donor confirmed the handover.',
            ),
          ],
          notifications: [
            notification(
              ngo.id,
              'handoverConfirmed',
              setup.donation,
              confirmed,
              donor,
            ),
          ],
        ),
      );
      final afterCollect = withCounters(
        setup.afterApprove,
        status: DonationStatus.partiallyCollected,
        allocated: 4,
        reserved: 0,
        collected: 4,
      );
      final collected = await collectRequest(
        confirmed,
        setup.afterApprove,
        afterCollect,
        quantity: 4,
        handover: handover,
      );
      expect(collected.status, PickupRequestStatus.collected);
      expect(await doc('pickupCodeAttempts', setup.scheduled.id), isNull);
    });

    test('admin cannot collect; other NGO cannot collect', () async {
      final setup = await scheduledSetup();
      final afterCollect = withCounters(
        setup.afterApprove,
        status: DonationStatus.partiallyCollected,
        allocated: 4,
        reserved: 0,
        collected: 4,
      );
      await expectLater(
        collectRequest(
          setup.scheduled,
          setup.afterApprove,
          afterCollect,
          quantity: 4,
          enteredCode: '123456',
          actor: admin,
        ),
        throwsStateError,
      );
      await expectLater(
        collectRequest(
          setup.scheduled,
          setup.afterApprove,
          afterCollect,
          quantity: 4,
          enteredCode: '123456',
          actor: ngo2,
        ),
        throwsStateError,
      );
    });

    test('delivered writes the distribution record and history', () async {
      final setup = await scheduledSetup();
      final afterCollect = withCounters(
        setup.afterApprove,
        status: DonationStatus.partiallyCollected,
        allocated: 4,
        reserved: 0,
        collected: 4,
      );
      final collected = await collectRequest(
        setup.scheduled,
        setup.afterApprove,
        afterCollect,
        quantity: 4,
        enteredCode: '123456',
      );
      final delivered = collected.copyWith(
        status: PickupRequestStatus.delivered,
        deliveredAt: DateTime.now(),
        distributedQuantity: 3,
        remainingAfterDistribution: 1,
        distributionException: DistributionException.retained,
        beneficiaryCount: 12,
        distributionNote: 'Kept for tomorrow.',
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: ngo,
          requestChanges: [
            PickupRequestChange(before: collected, after: delivered),
          ],
          events: [
            event(
              setup.donation,
              delivered,
              'donationDelivered',
              ngo,
              description: 'Delivered by ${ngo.name}.',
              requestFrom: 'Collected',
              requestTo: 'Delivered',
            ),
          ],
          notifications: [
            notification(
              donor.id,
              'donationDelivered',
              setup.donation,
              delivered,
              ngo,
            ),
          ],
        ),
      );
      final record = await doc('distributionRecords', delivered.id);
      expect(record!['quantityDistributed'], 3);
      expect(record['quantityRemaining'], 1);
      expect(record['beneficiaryCount'], 12);
      expect(record['exceptionReason'], 'retained');
      expect(record['note'], 'Kept for tomorrow.');
      expect(record['donorUid'], donor.id);
      expect(record['ngoUid'], ngo.id);
      expect((await doc('allocations', delivered.id))!['status'], 'delivered');

      final donorSnapshot = await repo.loadForUser(donor);
      expect(
        donorSnapshot.events.map((e) => e.eventType),
        containsAll([
          'requestReceived',
          'requestApproved',
          'pickupConfirmed',
          'donationCollected',
          'donationDelivered',
        ]),
      );
      expect(
        donorSnapshot.notifications.map((n) => n.type),
        containsAll([
          'requestReceived',
          'donationCollected',
          'donationDelivered',
        ]),
      );
    });

    test(
      'cancel approved releases allocation, lock, marker and counters',
      () async {
        final setup = await scheduledSetup();
        final cancelled = setup.scheduled.copyWith(
          status: PickupRequestStatus.cancelled,
          decisionReason: 'Vehicle broke down.',
        );
        final afterCancel = withCounters(
          setup.afterApprove,
          status: DonationStatus.available,
          allocated: 0,
          reserved: 0,
          collected: 0,
        );
        await repo.applyChanges(
          PickupSyncBatch(
            actor: ngo,
            requestChanges: [
              PickupRequestChange(before: setup.scheduled, after: cancelled),
            ],
            donationChanges: [
              DonationWorkflowChange(
                before: setup.afterApprove,
                after: afterCancel,
              ),
            ],
            events: [event(setup.donation, cancelled, 'pickupCancelled', ngo)],
            notifications: [
              notification(
                donor.id,
                'pickupCancelled',
                setup.donation,
                cancelled,
                ngo,
              ),
            ],
          ),
        );
        expect((await doc('allocations', cancelled.id))!['status'], 'released');
        expect(
          (await doc(
            'activePickupRequests',
            '${setup.donation.id}_${ngo.id}',
          ))!['status'],
          'released',
        );
        final marker =
            (await firestore
                    .collection('donationPrivate')
                    .doc(setup.donation.id)
                    .collection('approvedNgos')
                    .doc(ngo.id)
                    .get())
                .data();
        expect(marker!['active'], isFalse);
        final donationData = await doc('donations', setup.donation.id);
        expect(donationData!['status'], 'available');
        expect(donationData['allocatedQuantity'], 0);
        expect(donationData['remainingQuantity'], 10);
        // The NGO no longer loads the instructions.
        final ngoSnapshot = await repo.loadForUser(ngo);
        expect(ngoSnapshot.requests.single.pickupInstructions, isEmpty);
      },
    );

    test('refusal keeps allocated quantity committed', () async {
      final setup = await scheduledSetup();
      final refused = setup.scheduled.copyWith(
        status: PickupRequestStatus.cancelled,
        collectedQuantity: 0,
        decisionReason: 'Not accepted at collection.',
        collectionRejection: CollectionRejection(
          reason: CollectionRejectionReason.conditionMismatch,
          recordedAt: DateTime.now(),
          note: 'Spoiled.',
        ),
      );
      final afterRefuse = withCounters(
        setup.afterApprove,
        status: DonationStatus.available,
        allocated: 4,
        reserved: 0,
        collected: 0,
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: ngo,
          requestChanges: [
            PickupRequestChange(before: setup.scheduled, after: refused),
          ],
          donationChanges: [
            DonationWorkflowChange(
              before: setup.afterApprove,
              after: afterRefuse,
            ),
          ],
          events: [event(setup.donation, refused, 'collectionRefused', ngo)],
          notifications: [
            notification(
              donor.id,
              'collectionRefused',
              setup.donation,
              refused,
              ngo,
            ),
            notification(
              'role:Admin',
              'collectionRefused',
              setup.donation,
              refused,
              ngo,
            ),
          ],
        ),
      );
      expect((await doc('allocations', refused.id))!['status'], 'refused');
      final donationData = await doc('donations', setup.donation.id);
      expect(donationData!['allocatedQuantity'], 4);
      expect(donationData['reservedQuantity'], 0);
      expect(donationData['remainingQuantity'], 6);
      final adminSnapshot = await repo.loadForUser(admin);
      expect(
        adminSnapshot.notifications.map((n) => n.recipientId),
        contains('role:Admin'),
      );
    });
  });

  group('load scopes and notification read state', () {
    test('donor, NGO and admin each load only their scope', () async {
      final donationA = await seedDonation(id: 'don-a');
      final donationB = await seedDonation(id: 'don-b', donorId: otherDonor.id);
      final requestA = await createRequest(donationA, ngo);
      final requestB = await createRequest(donationB, ngo2);

      final donorSnapshot = await repo.loadForUser(donor);
      expect(donorSnapshot.requests.map((r) => r.id), [requestA.id]);
      expect(donorSnapshot.donations.map((d) => d.id), [donationA.id]);
      expect(
        donorSnapshot.events.every((e) => e.donationId == donationA.id),
        isTrue,
      );
      expect(
        donorSnapshot.notifications.every((n) => n.recipientId == donor.id),
        isTrue,
      );

      final ngoSnapshot = await repo.loadForUser(ngo2);
      expect(ngoSnapshot.requests.map((r) => r.id), [requestB.id]);
      expect(ngoSnapshot.donations.map((d) => d.id), [donationB.id]);

      final adminSnapshot = await repo.loadForUser(admin);
      expect(
        adminSnapshot.requests.map((r) => r.id),
        containsAll([requestA.id, requestB.id]),
      );
      expect(adminSnapshot.events, hasLength(2));
    });

    test(
      'mark read is recipient-only; admin can mark role notification',
      () async {
        final donation = await seedDonation();
        final request = await createRequest(donation, ngo);
        final donorSnapshot = await repo.loadForUser(donor);
        final notificationId = donorSnapshot.notifications.single.id;

        await expectLater(
          repo.markNotificationRead(
            actor: ngo,
            notificationId: notificationId,
            readAt: DateTime.now(),
          ),
          throwsStateError,
        );
        await expectLater(
          repo.markNotificationRead(
            actor: admin,
            notificationId: notificationId,
            readAt: DateTime.now(),
          ),
          throwsStateError,
        );
        await repo.markNotificationRead(
          actor: donor,
          notificationId: notificationId,
          readAt: DateTime.now(),
        );
        final after = await repo.loadForUser(donor);
        expect(after.notifications.single.isRead, isTrue);
        expect(request.id, isNotEmpty);

        // Role-addressed notification for admins.
        final roleNotification = NotificationModel(
          id: nextId('ntf'),
          recipientId: 'role:Admin',
          type: 'noShowReported',
          title: 'No-show reported',
          body: 'A no-show was reported.',
          createdAt: DateTime.now(),
          relatedDonationId: donation.id,
          relatedRequestId: request.id,
          actorId: ngo2.id,
        );
        // Queue it with a coordination-free batch: a second pending
        // request from another NGO carries the admin notification.
        final other = requestModel(donation, ngo2);
        await repo.applyChanges(
          PickupSyncBatch(
            actor: ngo2,
            requestChanges: [PickupRequestChange(after: other)],
            notifications: [roleNotification],
          ),
        );
        final storedRole = await doc('notifications', roleNotification.id);
        expect(storedRole!['recipientUid'], isNull);
        expect(storedRole['recipientRole'], 'Admin');
        expect(storedRole['actorUid'], ngo2.id);

        final adminSnapshot = await repo.loadForUser(admin);
        final loaded = adminSnapshot.notifications.firstWhere(
          (n) => n.id == roleNotification.id,
        );
        expect(loaded.recipientId, 'role:Admin');
        await expectLater(
          repo.markNotificationRead(
            actor: donor,
            notificationId: roleNotification.id,
            readAt: DateTime.now(),
          ),
          throwsStateError,
        );
        await repo.markAllNotificationsRead(
          actor: admin,
          readAt: DateTime.now(),
        );
        final adminAfter = await repo.loadForUser(admin);
        expect(
          adminAfter.notifications
              .firstWhere((n) => n.id == roleNotification.id)
              .isRead,
          isTrue,
        );
      },
    );
  });

  group('moderation and dispute', () {
    test('admin hides and restores; donor cannot hide', () async {
      final donation = await seedDonation();
      final hidden = donation.copyWith(
        status: DonationStatus.underReview,
        moderationReason: 'Checking the listing.',
        statusBeforeReview: DonationStatus.available,
      );
      await expectLater(
        repo.applyChanges(
          PickupSyncBatch(
            actor: donor,
            donationChanges: [
              DonationWorkflowChange(before: donation, after: hidden),
            ],
          ),
        ),
        throwsStateError,
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: admin,
          donationChanges: [
            DonationWorkflowChange(before: donation, after: hidden),
          ],
          events: [event(donation, null, 'donationHidden', admin)],
          notifications: [
            notification(donor.id, 'donationHidden', donation, null, admin),
          ],
        ),
      );
      var data = await doc('donations', donation.id);
      expect(data!['status'], 'underReview');
      expect(data['statusBeforeReview'], 'available');
      expect(data['moderationReason'], 'Checking the listing.');

      // Requests cannot be created or approved while hidden.
      await expectLater(createRequest(donation, ngo), throwsStateError);

      final restored = hidden.copyWith(
        status: DonationStatus.available,
        moderationReason: 'Listing is fine.',
        clearStatusBeforeReview: true,
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: admin,
          donationChanges: [
            DonationWorkflowChange(before: hidden, after: restored),
          ],
          events: [event(donation, null, 'donationRestored', admin)],
          notifications: [
            notification(donor.id, 'donationRestored', donation, null, admin),
          ],
        ),
      );
      data = await doc('donations', donation.id);
      expect(data!['status'], 'available');
      expect(data['statusBeforeReview'], isNull);
    });

    test('dispute opens by participant and closes only by admin', () async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final afterApprove = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      final approved = await approveRequest(
        request,
        donation,
        afterApprove,
        requester: ngo,
      );
      final disputed = approved.copyWith(
        status: PickupRequestStatus.disputed,
        statusBeforeDispute: PickupRequestStatus.approved,
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: ngo,
          requestChanges: [
            PickupRequestChange(before: approved, after: disputed),
          ],
          events: [event(donation, disputed, 'disputeOpened', ngo)],
          notifications: [
            notification(donor.id, 'disputeOpened', donation, disputed, ngo),
            notification(
              'role:Admin',
              'disputeOpened',
              donation,
              disputed,
              ngo,
            ),
          ],
        ),
      );
      final cancelled = disputed.copyWith(
        status: PickupRequestStatus.cancelled,
        clearStatusBeforeDispute: true,
        decisionReason: 'Cancelled by an administrator after a dispute.',
      );
      final afterCancel = withCounters(
        afterApprove,
        status: DonationStatus.available,
        allocated: 0,
        reserved: 0,
        collected: 0,
      );
      await expectLater(
        repo.applyChanges(
          PickupSyncBatch(
            actor: donor,
            requestChanges: [
              PickupRequestChange(before: disputed, after: cancelled),
            ],
            donationChanges: [
              DonationWorkflowChange(before: afterApprove, after: afterCancel),
            ],
          ),
        ),
        throwsStateError,
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: admin,
          requestChanges: [
            PickupRequestChange(before: disputed, after: cancelled),
          ],
          donationChanges: [
            DonationWorkflowChange(before: afterApprove, after: afterCancel),
          ],
          events: [event(donation, cancelled, 'disputeResolved', admin)],
          notifications: [
            notification(ngo.id, 'disputeResolved', donation, cancelled, admin),
            notification(
              donor.id,
              'disputeResolved',
              donation,
              cancelled,
              admin,
            ),
          ],
        ),
      );
      expect((await doc('allocations', cancelled.id))!['status'], 'released');
      expect((await doc('donations', donation.id))!['allocatedQuantity'], 0);
    });
  });

  group('expiry, coordination and listing closure', () {
    test('expiry closes pending and approved requests in one batch', () async {
      final donation = await seedDonation();
      final approvedRequest = await createRequest(donation, ngo);
      final pendingRequest = await createRequest(donation, ngo2);
      final afterApprove = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      final approved = await approveRequest(
        approvedRequest,
        donation,
        afterApprove,
        requester: ngo,
      );
      final scheduled = await confirmRequest(approved, afterApprove);

      // The deadline passes.
      await firestore.collection('donations').doc(donation.id).update({
        'safeUseDeadline': Timestamp.fromDate(
          DateTime.now().subtract(const Duration(hours: 1)),
        ),
      });
      final expiredAt = DateTime.now();
      final expiredApproved = scheduled.copyWith(
        status: PickupRequestStatus.expired,
        decisionReason: 'Not collected before the safe-use deadline.',
        expiredAt: expiredAt,
      );
      final expiredPending = pendingRequest.copyWith(
        status: PickupRequestStatus.expired,
        decisionReason: 'The donation passed its safe-use deadline.',
        expiredAt: expiredAt,
      );
      final expiredDonation = withCounters(
        afterApprove,
        status: DonationStatus.expired,
        allocated: 0,
        reserved: 0,
        collected: 0,
      ).copyWith(expiredAt: expiredAt);
      DonationHistoryModel systemEvent(
        PickupRequestModel? request,
        String type,
      ) {
        return DonationHistoryModel(
          id: nextId('hist'),
          donationId: donation.id,
          donationName: donation.foodName,
          eventType: type,
          description: 'Expired at the safe-use deadline.',
          timestamp: expiredAt,
          actorName: 'FoodLink',
          requestId: request?.id ?? '',
        );
      }

      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: scheduled, after: expiredApproved),
            PickupRequestChange(before: pendingRequest, after: expiredPending),
          ],
          donationChanges: [
            DonationWorkflowChange(
              before: afterApprove,
              after: expiredDonation,
            ),
          ],
          events: [
            systemEvent(expiredApproved, 'pickupExpired'),
            systemEvent(expiredPending, 'requestExpired'),
            systemEvent(null, 'donationExpired'),
          ],
          notifications: [
            notification(
              ngo.id,
              'pickupExpired',
              donation,
              expiredApproved,
              donor,
            ),
            notification(
              ngo2.id,
              'requestExpired',
              donation,
              expiredPending,
              donor,
            ),
            notification(donor.id, 'donationExpired', donation, null, donor),
            notification('role:Admin', 'pickupExpired', donation, null, donor),
          ],
        ),
      );

      expect((await doc('pickupRequests', scheduled.id))!['status'], 'expired');
      expect(
        (await doc('pickupRequests', pendingRequest.id))!['status'],
        'expired',
      );
      expect((await doc('allocations', scheduled.id))!['status'], 'released');
      final donationData = await doc('donations', donation.id);
      expect(donationData!['status'], 'expired');
      expect(donationData['allocatedQuantity'], 0);
      expect(donationData['remainingQuantity'], 10);
      expect(donationData['expiredAt'], isNotNull);
      final events = await firestore.collection('pickupEvents').get();
      final system = events.docs.where(
        (e) => e.data()['actorName'] == 'FoodLink',
      );
      expect(system, hasLength(3));
      expect(system.first.data()['actorRole'], 'System');
      expect(system.first.data()['actorUid'], donor.id);
      // The expired NGO no longer loads instructions.
      final ngoSnapshot = await repo.loadForUser(ngo);
      expect(ngoSnapshot.requests.single.pickupInstructions, isEmpty);
    });

    test('reschedule propose/decline/accept and no-show report', () async {
      final donation = await seedDonation();
      final request = await createRequest(donation, ngo);
      final afterApprove = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      final approved = await approveRequest(
        request,
        donation,
        afterApprove,
        requester: ngo,
      );
      final scheduled = approved.copyWith(
        status: PickupRequestStatus.scheduled,
        confirmedPickupTime: DateTime.now().add(const Duration(minutes: 90)),
        pickupInstructions: 'House 12, Street 3.',
        pickupCode: '123456',
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: approved, after: scheduled),
          ],
          events: [event(donation, scheduled, 'pickupConfirmed', donor)],
          notifications: [
            notification(ngo.id, 'pickupConfirmed', donation, scheduled, donor),
          ],
        ),
      );

      final proposal = RescheduleProposal(
        proposedTime: DateTime.now().add(const Duration(hours: 2)),
        proposedByRole: 'NGO',
        proposedById: ngo.id,
        proposedByName: ngo.name,
        createdAt: DateTime.now(),
        reason: 'Traffic.',
      );
      final proposed = scheduled.copyWith(rescheduleProposal: proposal);
      await repo.applyChanges(
        PickupSyncBatch(
          actor: ngo,
          requestChanges: [
            PickupRequestChange(before: scheduled, after: proposed),
          ],
          events: [event(donation, proposed, 'rescheduleProposed', ngo)],
          notifications: [
            notification(
              donor.id,
              'rescheduleProposed',
              donation,
              proposed,
              ngo,
            ),
          ],
        ),
      );
      // The proposer cannot accept their own proposal.
      final selfAccepted = proposed.copyWith(
        confirmedPickupTime: proposal.proposedTime,
        clearRescheduleProposal: true,
      );
      await expectLater(
        repo.applyChanges(
          PickupSyncBatch(
            actor: ngo,
            requestChanges: [
              PickupRequestChange(before: proposed, after: selfAccepted),
            ],
          ),
        ),
        throwsStateError,
      );
      final declined = proposed.copyWith(clearRescheduleProposal: true);
      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: proposed, after: declined),
          ],
          events: [event(donation, declined, 'rescheduleDeclined', donor)],
          notifications: [
            notification(
              ngo.id,
              'rescheduleDeclined',
              donation,
              declined,
              donor,
            ),
          ],
        ),
      );

      // Time passes: the confirmed instant is now in the past
      // (stored document and model agree), so a no-show may be
      // reported. Phase 8 confirm validation forbids confirming
      // directly into the past.
      final past = DateTime.now().subtract(const Duration(hours: 1));
      await firestore.collection('pickupRequests').doc(declined.id).update({
        'confirmedPickupTime': Timestamp.fromDate(past),
      });
      final declinedPast = declined.copyWith(confirmedPickupTime: past);
      final noShow = declinedPast.copyWith(
        status: PickupRequestStatus.noShow,
        noShowReport: NoShowReport(
          reportedByRole: 'Donor',
          reportedById: donor.id,
          reportedAt: DateTime.now(),
          notes: 'Nobody arrived.',
        ),
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: declinedPast, after: noShow),
          ],
          events: [event(donation, noShow, 'noShowReported', donor)],
          notifications: [
            notification(ngo.id, 'noShowReported', donation, noShow, donor),
            notification(
              'role:Admin',
              'noShowReported',
              donation,
              noShow,
              donor,
            ),
          ],
        ),
      );
      expect((await doc('pickupRequests', noShow.id))!['status'], 'noShow');
      expect((await doc('allocations', noShow.id))!['status'], 'active');

      final reproposed = noShow.copyWith(rescheduleProposal: proposal);
      await repo.applyChanges(
        PickupSyncBatch(
          actor: ngo,
          requestChanges: [
            PickupRequestChange(before: noShow, after: reproposed),
          ],
          events: [event(donation, reproposed, 'rescheduleProposed', ngo)],
          notifications: [
            notification(
              donor.id,
              'rescheduleProposed',
              donation,
              reproposed,
              ngo,
            ),
          ],
        ),
      );
      final rescheduled = reproposed.copyWith(
        status: PickupRequestStatus.scheduled,
        confirmedPickupTime: proposal.proposedTime,
        clearRescheduleProposal: true,
      );
      await repo.applyChanges(
        PickupSyncBatch(
          actor: donor,
          requestChanges: [
            PickupRequestChange(before: reproposed, after: rescheduled),
          ],
          events: [event(donation, rescheduled, 'rescheduleAccepted', donor)],
          notifications: [
            notification(
              ngo.id,
              'rescheduleAccepted',
              donation,
              rescheduled,
              donor,
            ),
          ],
        ),
      );
      final data = await doc('pickupRequests', rescheduled.id);
      expect(data!['status'], 'scheduled');
      expect(data['rescheduleProposal'], isNull);
      expect(data['noShowReport'], isNotNull);
    });

    test(
      'admin removal and donor cancellation close pending requests',
      () async {
        final donation = await seedDonation(id: 'don-remove');
        final request = await createRequest(donation, ngo);
        final cancelledRequest = request.copyWith(
          status: PickupRequestStatus.cancelled,
          decisionReason: 'Listing removed by an administrator.',
        );
        // Donor cannot cancel a pending request on its own (that is
        // a rejection, or a donation cancellation).
        await expectLater(
          repo.applyChanges(
            PickupSyncBatch(
              actor: donor,
              requestChanges: [
                PickupRequestChange(before: request, after: cancelledRequest),
              ],
            ),
          ),
          throwsStateError,
        );
        final removed = donation.copyWith(
          status: DonationStatus.cancelled,
          moderationReason: 'Unsafe listing.',
          cancellationReason: 'Unsafe listing.',
          cancelledByAdmin: true,
        );
        await repo.applyChanges(
          PickupSyncBatch(
            actor: admin,
            requestChanges: [
              PickupRequestChange(before: request, after: cancelledRequest),
            ],
            donationChanges: [
              DonationWorkflowChange(before: donation, after: removed),
            ],
            events: [
              event(donation, cancelledRequest, 'requestCancelled', admin),
              event(donation, null, 'donationRemoved', admin),
            ],
            notifications: [
              notification(
                ngo.id,
                'donationRemoved',
                donation,
                cancelledRequest,
                admin,
              ),
              notification(donor.id, 'donationRemoved', donation, null, admin),
            ],
          ),
        );
        var data = await doc('donations', donation.id);
        expect(data!['status'], 'cancelled');
        expect(data['cancelledByAdmin'], isTrue);
        expect(data['moderationReason'], 'Unsafe listing.');
        expect(
          (await doc(
            'activePickupRequests',
            '${donation.id}_${ngo.id}',
          ))!['status'],
          'released',
        );

        final donation2 = await seedDonation(id: 'don-cancel');
        final request2 = await createRequest(donation2, ngo);
        final cancelled2 = request2.copyWith(
          status: PickupRequestStatus.cancelled,
          decisionReason: 'Food given away.',
        );
        final cancelledDonation = donation2.copyWith(
          status: DonationStatus.cancelled,
          cancellationReason: 'Food given away.',
        );
        await repo.applyChanges(
          PickupSyncBatch(
            actor: donor,
            requestChanges: [
              PickupRequestChange(before: request2, after: cancelled2),
            ],
            donationChanges: [
              DonationWorkflowChange(
                before: donation2,
                after: cancelledDonation,
              ),
            ],
            events: [
              event(donation2, cancelled2, 'requestCancelled', donor),
              event(donation2, null, 'donationCancelled', donor),
            ],
            notifications: [
              notification(
                ngo.id,
                'donationCancelled',
                donation2,
                cancelled2,
                donor,
              ),
            ],
          ),
        );
        data = await doc('donations', donation2.id);
        expect(data!['status'], 'cancelled');
        expect(data['cancelledByAdmin'], isFalse);
        expect(data['cancellationReason'], 'Food given away.');
      },
    );
  });

  group('in-memory fake', () {
    test('same validation, private merge and read state', () async {
      final donation = donationModel();
      final fake = InMemoryPickupRequestRepository(seedDonations: [donation]);
      final request = await createRequest(donation, ngo, store: fake);
      await expectLater(
        createRequest(donation, ngo, store: fake),
        throwsStateError,
      );
      final afterApprove = withCounters(
        donation,
        status: DonationStatus.partiallyReserved,
        allocated: 4,
        reserved: 4,
        collected: 0,
      );
      await expectLater(
        approveRequest(
          request,
          donation,
          afterApprove,
          actor: otherDonor,
          store: fake,
        ),
        throwsStateError,
      );
      final approved = await approveRequest(
        request,
        donation,
        afterApprove,
        requester: ngo,
        store: fake,
      );
      final scheduled = await confirmRequest(
        approved,
        afterApprove,
        store: fake,
      );

      var ngoSnapshot = await fake.loadForUser(ngo);
      expect(
        ngoSnapshot.requests.single.pickupInstructions,
        contains('House 12'),
      );
      expect(ngoSnapshot.requests.single.pickupCode, isEmpty);
      final donorSnapshot = await fake.loadForUser(donor);
      expect(donorSnapshot.requests.single.pickupCode, '123456');
      expect(donorSnapshot.donations.single.allocatedQuantity, 4);

      final afterCollect = withCounters(
        afterApprove,
        status: DonationStatus.partiallyCollected,
        allocated: 4,
        reserved: 0,
        collected: 4,
      );
      await expectLater(
        collectRequest(
          scheduled,
          afterApprove,
          afterCollect,
          quantity: 4,
          enteredCode: '999999',
          store: fake,
        ),
        throwsStateError,
      );
      expect(fake.workflowState.attempts[scheduled.id]!.attemptCount, 1);
      final collected = await collectRequest(
        scheduled,
        afterApprove,
        afterCollect,
        quantity: 4,
        enteredCode: '123456',
        store: fake,
      );
      expect(collected.status, PickupRequestStatus.collected);
      expect(fake.workflowState.attempts[scheduled.id]!.attemptCount, 2);

      ngoSnapshot = await fake.loadForUser(ngo);
      final notificationId = ngoSnapshot.notifications.first.id;
      await expectLater(
        fake.markNotificationRead(
          actor: donor,
          notificationId: notificationId,
          readAt: DateTime.now(),
        ),
        throwsStateError,
      );
      await fake.markNotificationRead(
        actor: ngo,
        notificationId: notificationId,
        readAt: DateTime.now(),
      );
      final afterRead = await fake.loadForUser(ngo);
      expect(
        afterRead.notifications
            .firstWhere((n) => n.id == notificationId)
            .isRead,
        isTrue,
      );
    });

    test('sync cache helpers upsert and replace', () {
      final donation = donationModel();
      final fake = InMemoryPickupRequestRepository(seedDonations: [donation]);
      final request = requestModel(donation, ngo);
      fake.create(request);
      expect(fake.getByNgo(ngo.id), hasLength(1));
      fake.upsertDonation(donation.copyWith(foodName: 'Biryani'));
      expect(fake.donations.single.foodName, 'Biryani');
      fake.replaceAllRequests(const []);
      expect(fake.getAll(), isEmpty);
      fake.replaceAllDonations([donation]);
      expect(fake.donations, hasLength(1));
    });
  });
}
