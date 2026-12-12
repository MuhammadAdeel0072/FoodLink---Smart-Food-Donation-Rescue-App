import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/repositories/firestore_donation_image_store.dart';
import 'package:foodlink/repositories/firestore_donation_repository.dart';
import 'package:foodlink/repositories/firestore_pickup_request_repository.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Phase 10 acceptance: logout -> sign-in persistence (Workflows A/B).
///
/// Earlier phases proved re-login identity and cross-device sync
/// separately; these tests close the remaining gap by asserting the
/// donor's donation + photo reference and the NGO's request +
/// notification survive a full logout and a fresh app-state instance
/// (simulated restart) over the same persisted backend. Fakes only —
/// no live Firebase project is touched.
void main() {
  late FakeFirebaseFirestore firestore;
  late FirestoreDonationImageStore images;
  final jpegBytes = Uint8List.fromList(<int>[...jpegHeader, 1, 2, 3]);

  DonorState device() => DonorState(
    auth: testAuthRepository(),
    donationStore: FirestoreDonationRepository(firestore: firestore),
    requestStore: FirestorePickupRequestRepository(firestore: firestore),
    imageStore: images,
    photoBytesReader: (_) async => jpegBytes,
  );

  Future<void> settle(DonorState s) async {
    await Future<void>.delayed(Duration.zero);
    await s.flushDonationWrites();
    await s.flushPickupWrites();
    await s.loadDonations();
    await s.loadPickupData();
    await s.flushPickupWrites();
  }

  Future<void> login(DonorState s, String email) =>
      s.auth.login(email: email, password: sampleTestCredentials[email]!);

  setUp(() {
    firestore = FakeFirebaseFirestore();
    images = FirestoreDonationImageStore(firestore: firestore);
  });

  test(
    'Workflow A: donor donation and photo survive logout and re-login',
    () async {
      final donor = device();
      await login(donor, 'adeel@foodlink.demo');
      await settle(donor);
      final now = DateTime.now();
      final donation = donor.createDonation(
        foodName: 'Phase 10 Rice',
        category: 'Cooked Food',
        quantity: 8,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 5)),
        pickupArea: 'G-9, Islamabad',
        divisible: true,
        foodInfo: const FoodInfo(
          foodTypeState: 'Cooked, warm',
          storageMethod: 'Insulated containers',
          packagingCondition: 'Sealed',
        ),
        declarationAccepted: true,
        photos: <LocalAttachment>[attachment('phase10.jpg')],
      );
      await donor.flushDonationWrites();
      await donor.flushPickupWrites();
      expect(donor.donationSyncError, isNull);
      final refsBefore = List<String>.of(
        donor.donationRepository.getById(donation.id)!.imageRefs,
      );
      expect(refsBefore, ['donationImages/${donation.id}/image1']);
      expect(await images.downloadBytes(refsBefore.single), jpegBytes);

      await donor.auth.logout();
      expect(donor.auth.currentUser, isNull);

      // Fresh state instance = app restart; same persisted backend.
      final restarted = device();
      await login(restarted, 'adeel@foodlink.demo');
      await settle(restarted);
      final restored = restarted.myDonations
          .where((d) => d.id == donation.id)
          .toList();
      expect(restored, hasLength(1));
      expect(restored.single.foodName, 'Phase 10 Rice');
      expect(restored.single.imageRefs, refsBefore);
      // The photo bytes themselves survive in the Firestore
      // donationImages document, readable after the restart.
      expect(
        await images.downloadBytes(restored.single.imageRefs.single),
        jpegBytes,
      );
    },
  );

  test('Workflow B: NGO request and approval notification survive '
      'logout and re-login', () async {
    final donor = device();
    await login(donor, 'adeel@foodlink.demo');
    await settle(donor);
    final now = DateTime.now();
    final donation = donor.createDonation(
      foodName: 'Phase 10 Soup',
      category: 'Cooked Food',
      quantity: 10,
      unit: 'portions',
      safeUseDeadline: now.add(const Duration(days: 1)),
      pickupStart: now.add(const Duration(hours: 1)),
      pickupEnd: now.add(const Duration(hours: 5)),
      pickupArea: 'G-9, Islamabad',
      divisible: true,
      foodInfo: const FoodInfo(
        foodTypeState: 'Cooked, warm',
        storageMethod: 'Insulated containers',
        packagingCondition: 'Sealed',
      ),
      declarationAccepted: true,
    );
    await donor.flushPickupWrites();

    final ngo = device();
    await login(ngo, 'community@foodlink.demo');
    await settle(ngo);
    final request = ngo.requestPickup(donation.id, quantity: 4);
    await ngo.flushPickupWrites();
    expect(ngo.pickupSyncError, isNull);

    await settle(donor);
    donor.approveRequest(request.id);
    await donor.flushPickupWrites();
    expect(donor.pickupSyncError, isNull);

    await ngo.auth.logout();
    expect(ngo.auth.currentUser, isNull);

    final restarted = device();
    await login(restarted, 'community@foodlink.demo');
    await settle(restarted);
    final restored = restarted.myNgoRequests
        .where((r) => r.id == request.id)
        .toList();
    expect(restored, hasLength(1));
    expect(restored.single.status, PickupRequestStatus.approved);
    expect(
      restarted.myNotifications.where((n) => n.relatedRequestId == request.id),
      isNotEmpty,
    );
    expect(
      restarted.history.where((e) => e.donationId == donation.id),
      isNotEmpty,
    );
  });
}
