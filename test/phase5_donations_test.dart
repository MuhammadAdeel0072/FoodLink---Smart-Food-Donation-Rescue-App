import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/repositories/firestore_donation_repository.dart';
import 'package:foodlink/screens/admin/admin_more_screen.dart';
import 'package:foodlink/screens/admin_dashboard.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Phase 5: Firestore donation management, DEC-18 demo removal and
/// DEC-06 in-app Admin creation removal.
///
/// Firestore is a [FakeFirebaseFirestore] throughout: no test
/// touches a live project, and rules enforcement itself needs the
/// Emulator Suite (see `test/firestore_rules_test.dart` for the
/// static invariants and `docs/firebase/firestore-rules.md` for the
/// emulator checklist).
void main() {
  late FakeFirebaseFirestore firestore;
  late FirestoreDonationRepository repo;

  DonationModel donation({
    String id = 'don-x',
    String donorId = 'donor-a',
    DonationStatus status = DonationStatus.available,
  }) {
    final now = DateTime.now();
    return DonationModel(
      id: id,
      donorId: donorId,
      donorName: 'Donor A',
      foodName: 'Cooked Rice',
      category: 'Cooked Food',
      quantity: 10,
      unit: 'portions',
      safeUseDeadline: now.add(const Duration(days: 1)),
      pickupStart: now.add(const Duration(hours: 1)),
      pickupEnd: now.add(const Duration(hours: 5)),
      pickupArea: 'G-9, Islamabad',
      notes: 'Still warm',
      status: status,
      createdAt: now,
      updatedAt: now,
      divisible: true,
      foodInfo: const FoodInfo(
        foodTypeState: 'Cooked, warm',
        storageMethod: 'Insulated containers',
        packagingCondition: 'Sealed',
      ),
      declarationAccepted: true,
      imageRefs: ['donations/$donorId/$id/images/img-1.jpg'],
    );
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = FirestoreDonationRepository(firestore: firestore);
  });

  group('FirestoreDonationRepository', () {
    test('create persists the SRS fields with server timestamps', () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      final data =
          (await firestore.collection('donations').doc('don-x').get()).data()!;
      expect(data['donorUid'], 'donor-a');
      expect(data['foodName'], 'Cooked Rice');
      expect(data['description'], 'Still warm');
      expect(data['category'], 'Cooked Food');
      expect(data['totalQuantity'], 10);
      expect(data['unit'], 'portions');
      expect(data['generalArea'], 'G-9, Islamabad');
      expect(data['status'], 'available');
      expect(data['imageRefs'], ['donations/donor-a/don-x/images/img-1.jpg']);
      expect(data['createdAt'], isA<Timestamp>());
      expect(data['updatedAt'], isA<Timestamp>());
      // No exact address or donor contact is ever persisted on the
      // browse-readable document.
      expect(data.containsKey('exactAddress'), isFalse);
      expect(data.containsKey('address'), isFalse);
      expect(data.containsKey('phone'), isFalse);
      expect(data.containsKey('contact'), isFalse);
    });

    test('create as another donor is refused (donorUid spoofing)', () async {
      await expectLater(
        repo.createDonation(donation(donorId: 'donor-b'), actorUid: 'donor-a'),
        throwsStateError,
      );
      expect((await firestore.collection('donations').get()).docs, isEmpty);
    });

    test('duplicate donation ID is refused', () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      await expectLater(
        repo.createDonation(donation(), actorUid: 'donor-a'),
        throwsStateError,
      );
    });

    test('edit own donation persists; details read back', () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      final edited = donation().copyWith(
        foodName: 'Vegetable Biryani',
        quantity: 8,
      );
      await repo.updateDonation(edited, actorUid: 'donor-a');
      final read = await repo.getDonationById('don-x');
      expect(read!.foodName, 'Vegetable Biryani');
      expect(read.quantity, 8);
      expect(read.donorId, 'donor-a');
      expect(read.pickupArea, 'G-9, Islamabad');
      expect(read.imageRefs, ['donations/donor-a/don-x/images/img-1.jpg']);
    });

    test("edit another donor's donation is refused", () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      await expectLater(
        repo.updateDonation(
          donation().copyWith(foodName: 'Hijacked'),
          actorUid: 'donor-b',
        ),
        throwsStateError,
      );
      expect((await repo.getDonationById('don-x'))!.foodName, 'Cooked Rice');
    });

    test('owner cannot drive allocation transitions', () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      await expectLater(
        repo.updateDonation(
          donation(status: DonationStatus.reserved),
          actorUid: 'donor-a',
        ),
        throwsStateError,
      );
    });

    test('publish a draft updates availability', () async {
      await repo.createDonation(
        donation(status: DonationStatus.draft),
        actorUid: 'donor-a',
      );
      expect(await repo.listAvailable(), isEmpty);
      await repo.updateDonation(donation(), actorUid: 'donor-a');
      expect((await repo.listAvailable()).single.id, 'don-x');
    });

    test('listByDonor returns only own; listAvailable only open', () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      await repo.createDonation(
        donation(id: 'don-y', donorId: 'donor-b'),
        actorUid: 'donor-b',
      );
      await repo.createDonation(
        donation(id: 'don-z', status: DonationStatus.draft),
        actorUid: 'donor-a',
      );
      expect(
        (await repo.listByDonor('donor-a')).map((d) => d.id),
        containsAll(['don-x', 'don-z']),
      );
      expect(
        (await repo.listAvailable()).map((d) => d.id),
        containsAll(['don-x', 'don-y']),
      );
      expect((await repo.listAll()), hasLength(3));
    });

    test('cancel own donation persists status and reason', () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      final cancelled = await repo.cancelDonation(
        'don-x',
        actorUid: 'donor-a',
        reason: 'No longer available',
      );
      expect(cancelled.status, DonationStatus.cancelled);
      final read = await repo.getDonationById('don-x');
      expect(read!.status, DonationStatus.cancelled);
      expect(read.cancellationReason, 'No longer available');
    });

    test("cancel another donor's donation is refused", () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      await expectLater(
        repo.cancelDonation('don-x', actorUid: 'donor-b', reason: 'Hijack'),
        throwsStateError,
      );
      expect(
        (await repo.getDonationById('don-x'))!.status,
        DonationStatus.available,
      );
    });

    test('cancel a reserved donation is refused', () async {
      await firestore.collection('donations').doc('don-r').set({
        'donorUid': 'donor-a',
        'foodName': 'Reserved Food',
        'status': 'reserved',
      });
      await expectLater(
        repo.cancelDonation('don-r', actorUid: 'donor-a', reason: 'Changed'),
        throwsStateError,
      );
    });
  });

  group('InMemoryDonationRepository store (test fake)', () {
    test('ownership is enforced the same way', () async {
      final fake = InMemoryDonationRepository();
      await fake.createDonation(donation(), actorUid: 'donor-a');
      await expectLater(
        fake.updateDonation(donation(), actorUid: 'donor-b'),
        throwsStateError,
      );
      await expectLater(
        fake.cancelDonation('don-x', actorUid: 'donor-b', reason: 'x'),
        throwsStateError,
      );
      expect((await fake.listByDonor('donor-b')), isEmpty);
    });
  });

  group('DonorState wiring', () {
    DonorState stateWithStore() => DonorState(
      auth: testAuthRepository(),
      donationStore: repo,
      seed: false,
    );

    test('create, edit and cancel persist through the state', () async {
      final s = stateWithStore();
      final donor = await s.auth.register(
        name: 'Real Donor',
        email: 'real@foodlink.test',
        phone: '',
        password: 'secret1',
      );
      final now = DateTime.now();
      final created = s.createDonation(
        foodName: 'Fresh Bread',
        category: 'Bakery',
        quantity: 5,
        unit: 'pieces',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 4)),
        pickupArea: 'F-7, Islamabad',
        divisible: false,
        foodInfo: const FoodInfo(
          foodTypeState: 'Baked today',
          storageMethod: 'Room temperature',
          packagingCondition: 'Sealed bags',
        ),
        declarationAccepted: true,
      );
      await s.flushDonationWrites();
      expect(s.donationSyncError, isNull);
      final stored = await repo.getDonationById(created.id);
      expect(stored!.donorId, donor.id);
      expect(stored.foodName, 'Fresh Bread');

      s.updateDonation(
        created,
        foodName: 'Fresh Bread (updated)',
        category: 'Bakery',
        quantity: 4,
        unit: 'pieces',
        safeUseDeadline: created.safeUseDeadline,
        pickupStart: created.pickupStart,
        pickupEnd: created.pickupEnd,
        pickupArea: created.pickupArea,
      );
      await s.flushDonationWrites();
      expect(
        (await repo.getDonationById(created.id))!.foodName,
        'Fresh Bread (updated)',
      );

      s.cancelDonation(created.id, reason: 'Collected by family');
      await s.flushDonationWrites();
      expect(
        (await repo.getDonationById(created.id))!.status,
        DonationStatus.cancelled,
      );
    });

    test('loadDonations merges persisted donations for NGO browse',
        () async {
      await repo.createDonation(donation(), actorUid: 'donor-a');
      final s = stateWithStore();
      loginAsSampleNgo(s);
      await s.loadDonations();
      expect(s.donationsLoaded, isTrue);
      expect(s.ngoAvailableDonations.map((d) => d.id), contains('don-x'));
    });

    test('production instance has no seed data and no demo session', () {
      // DonorState.instance is the production wiring (Firestore
      // store, seed: false). Constructing it must not sign anyone
      // in or seed sample donations.
      expect(DonorState.instance.donationStore, isNotNull);
      expect(DonorState.instance.donationRepository.getAll(), isEmpty);
    });
  });

  group('DEC-06: no in-app Admin creation surface', () {
    testWidgets('admin dashboard and More show no Create Admin entry',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = testState();
      loginAsSampleAdmin(s);
      await tester.pumpWidget(
        MaterialApp(home: AdminDashboard(state: s)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create Admin Account'), findsNothing);
      await tester.pumpWidget(
        MaterialApp(home: AdminMoreScreen(state: s)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create Admin Account'), findsNothing);
    });
  });
}
