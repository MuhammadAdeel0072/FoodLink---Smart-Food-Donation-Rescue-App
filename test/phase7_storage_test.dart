import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/repositories/donation_image_store.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/donor/attachment_widgets.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Phase 7: Firebase Storage donation photos (FR-13, DEC-19).
///
/// The store under test is [InMemoryDonationImageStore] (the seam
/// fake): no test touches a live bucket. `storage.rules`
/// enforcement itself needs the Emulator Suite, which cannot run in
/// this VM (no Firebase CLI/Java); the static invariants below pin
/// the rules text, and `docs/firebase/storage.md` carries the
/// owner/Windows checklist.
void main() {
  final jpegBytes = Uint8List.fromList([...jpegHeader, 1, 2, 3]);
  final pngBytes = Uint8List.fromList([...pngHeader, 1, 2, 3]);
  final pdfBytes = Uint8List.fromList([...pdfHeader, 1, 2, 3]);

  group('InMemoryDonationImageStore', () {
    late InMemoryDonationImageStore store;
    setUp(() => store = InMemoryDonationImageStore());

    test('upload stores the object, reports progress, returns the '
        'UID-structured reference', () async {
      final progress = <double>[];
      final ref = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
        onProgress: progress.add,
      );
      expect(ref, startsWith('donations/donor-a/don-1/images/'));
      expect(ref, endsWith('.jpg'));
      expect(store.objects[ref], jpegBytes);
      expect(progress.last, 1.0);
      expect(await store.downloadBytes(ref), jpegBytes);
    });

    test('non-JPEG/PNG content is refused before upload', () async {
      await expectLater(
        store.uploadImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          donationId: 'don-1',
          bytes: pdfBytes,
          type: AttachmentType.pdf,
          existingCount: 0,
        ),
        throwsArgumentError,
      );
      // Declared type must match the sniffed content (§13.3).
      await expectLater(
        store.uploadImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          donationId: 'don-1',
          bytes: pngBytes,
          type: AttachmentType.jpeg,
          existingCount: 0,
        ),
        throwsArgumentError,
      );
      expect(store.objects, isEmpty);
    });

    test('over 5 MB is refused before upload', () async {
      final big = Uint8List(5 * 1024 * 1024 + 1)
        ..setRange(0, jpegHeader.length, jpegHeader);
      await expectLater(
        store.uploadImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          donationId: 'don-1',
          bytes: big,
          type: AttachmentType.jpeg,
          existingCount: 0,
        ),
        throwsArgumentError,
      );
      expect(store.objects, isEmpty);
    });

    test('the 6th image is refused (DEC-19 count)', () async {
      await expectLater(
        store.uploadImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          donationId: 'don-1',
          bytes: jpegBytes,
          type: AttachmentType.jpeg,
          existingCount: 5,
        ),
        throwsStateError,
      );
      expect(store.objects, isEmpty);
    });

    test('another donor cannot upload, replace or delete', () async {
      final ref = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      await expectLater(
        store.uploadImage(
          actorUid: 'donor-b',
          donorUid: 'donor-a',
          donationId: 'don-1',
          bytes: jpegBytes,
          type: AttachmentType.jpeg,
          existingCount: 1,
        ),
        throwsStateError,
      );
      await expectLater(
        store.replaceImage(
          actorUid: 'donor-b',
          donorUid: 'donor-a',
          donationId: 'don-1',
          oldRef: ref,
          bytes: pngBytes,
          type: AttachmentType.png,
        ),
        throwsStateError,
      );
      await expectLater(
        store.deleteImage(actorUid: 'donor-b', donorUid: 'donor-a', ref: ref),
        throwsStateError,
      );
      expect(store.objects.keys, [ref]);
    });

    test('replace uploads the new object and deletes the old', () async {
      final oldRef = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      final newRef = await store.replaceImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        oldRef: oldRef,
        bytes: pngBytes,
        type: AttachmentType.png,
      );
      expect(newRef, endsWith('.png'));
      expect(store.objects.keys, [newRef]);
    });

    test('delete removes the object and is idempotent', () async {
      final ref = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      await store.deleteImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        ref: ref,
      );
      expect(store.objects, isEmpty);
      await store.deleteImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        ref: ref,
      );
    });
  });

  group('DonorState photo sync', () {
    late InMemoryDonationImageStore images;
    late InMemoryDonationRepository donations;
    late DonorState state;

    setUp(() {
      images = InMemoryDonationImageStore();
      donations = InMemoryDonationRepository();
      state = DonorState(
        auth: testAuthRepository(),
        donationStore: donations,
        imageStore: images,
        photoBytesReader: (_) async => jpegBytes,
      );
      loginAsSampleDonor(state);
    });

    Future<dynamic> createWithPhotos(List<LocalAttachment> photos) async {
      final now = DateTime.now();
      final donation = state.createDonation(
        foodName: 'Lentil Soup',
        category: 'Cooked Food',
        quantity: 12,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(minutes: 10)),
        pickupEnd: now.add(const Duration(hours: 5)),
        pickupArea: 'F-8 Markaz, Islamabad',
        divisible: true,
        foodInfo: const FoodInfo(
          foodTypeState: 'Cooked, warm',
          storageMethod: 'Insulated containers',
          packagingCondition: 'Sealed',
        ),
        declarationAccepted: true,
        photos: photos,
      );
      await state.flushDonationWrites();
      return donation;
    }

    test('create uploads photos and stores references on the '
        'donation', () async {
      final donation = await createWithPhotos([
        attachment('a.jpg'),
        attachment('b.jpg'),
      ]);
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, hasLength(2));
      expect(images.objects.keys, containsAll(stored.imageRefs));
      // The persisted donation carries the same references.
      final persisted = await donations.getDonationById(donation.id);
      expect(persisted!.imageRefs, stored.imageRefs);
      expect(state.donationSyncError, isNull);
      expect(state.imageUploadProgress, isNull);
    });

    test('failed upload surfaces the error and leaves no dangling '
        'reference', () async {
      images.failNextUpload = StateError('network down');
      final donation = await createWithPhotos([attachment('a.jpg')]);
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, isEmpty);
      expect(images.objects, isEmpty);
      expect(state.donationSyncError, isNotNull);
    });

    test('edit removing a kept photo deletes its object; adding '
        'uploads the new one', () async {
      final donation = await createWithPhotos([attachment('a.jpg')]);
      final firstRef = state.donationRepository
          .getById(donation.id)!
          .imageRefs
          .single;
      final current = state.donationRepository.getById(donation.id)!;
      state.updateDonation(
        current,
        foodName: current.foodName,
        category: current.category,
        quantity: current.quantity,
        unit: current.unit,
        safeUseDeadline: current.safeUseDeadline,
        pickupStart: current.pickupStart,
        pickupEnd: current.pickupEnd,
        pickupArea: current.pickupArea,
        photos: [attachment('c.jpg')],
        newPhotos: [attachment('c.jpg')],
        keptImageRefs: const [],
      );
      await state.flushDonationWrites();
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, hasLength(1));
      expect(stored.imageRefs.single, isNot(firstRef));
      expect(images.objects.keys, stored.imageRefs);
    });

    test('edit beyond 5 photos total is refused', () async {
      final donation = await createWithPhotos([
        for (var i = 0; i < 5; i++) attachment('p$i.jpg'),
      ]);
      final current = state.donationRepository.getById(donation.id)!;
      expect(current.imageRefs, hasLength(5));
      expect(
        () => state.updateDonation(
          current,
          foodName: current.foodName,
          category: current.category,
          quantity: current.quantity,
          unit: current.unit,
          safeUseDeadline: current.safeUseDeadline,
          pickupStart: current.pickupStart,
          pickupEnd: current.pickupEnd,
          pickupArea: current.pickupArea,
          newPhotos: [attachment('extra.jpg')],
          keptImageRefs: current.imageRefs,
        ),
        throwsArgumentError,
      );
    });

    test('cancel clears references and deletes the objects', () async {
      final donation = await createWithPhotos([attachment('a.jpg')]);
      expect(images.objects, hasLength(1));
      state.cancelDonation(donation.id, reason: 'No longer available');
      await state.flushDonationWrites();
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, isEmpty);
      expect(stored.photos, isEmpty);
      expect(images.objects, isEmpty);
    });
  });

  group('storage.rules invariants', () {
    final rules = File('storage.rules')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');

    test('deny by default with a catch-all', () {
      expect(rules, contains('match /{allPaths=**}'));
      expect(rules, contains('allow read, write: if false;'));
    });

    test('owner-only write under the donor UID path', () {
      expect(
        rules,
        contains('match /donations/{donorUid}/{donationId}/images/{imageId}'),
      );
      expect(rules, contains('request.auth.uid == donorUid'));
    });

    test('DEC-19 type and size limits in rules', () {
      expect(rules, contains("request.resource.contentType == 'image/jpeg'"));
      expect(rules, contains("request.resource.contentType == 'image/png'"));
      expect(rules, contains('5 * 1024 * 1024'));
    });

    test('no public upload permission', () {
      expect(rules, isNot(contains('allow read, write: if true')));
      expect(rules, isNot(contains('allow write: if true')));
    });

    test('verified NGO read is claims-only (2-document limit)', () {
      // Exact mirrored-claims triple (DEC-10): the NGO photo read
      // must not cross-read users/ngoProfiles, or the production
      // Storage limit of 2 unique Firestore documents per
      // evaluation denies it (donations + lock already use both).
      expect(rules, contains('hasVerifiedNgoClaim()'));
      expect(
        rules,
        contains("request.auth.token.get('role', '') == 'NGO'"),
      );
      expect(
        rules,
        contains(
          "request.auth.token.get('accountStatus', '') == 'active'",
        ),
      );
      expect(
        rules,
        contains(
          "request.auth.token.get('verificationStatus', '')",
        ),
      );
      expect(rules, contains("== 'verified'"));
      expect(rules, isNot(contains('documents/ngoProfiles')));
      expect(rules, isNot(contains('ngoProfileData')));
      expect(rules, isNot(contains('isVerifiedNgo()')));
    });

    test('admin read keeps claim + trusted document check', () {
      expect(
        rules,
        contains("request.auth.token.get('role', '') == 'Admin'"),
      );
      expect(rules, contains("hasActiveRole('Admin')"));
    });
  });

  testWidgets('photo strip shows uploaded photos from references', (
    tester,
  ) async {
    final store = InMemoryDonationImageStore();
    final ref = await store.uploadImage(
      actorUid: 'donor-a',
      donorUid: 'donor-a',
      donationId: 'don-1',
      bytes: jpegBytes,
      type: AttachmentType.jpeg,
      existingCount: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DonationPhotoStrip(
            photos: const [],
            imageRefs: [ref],
            store: store,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StoredPhoto), findsOneWidget);
    expect(find.text('No photographs provided.'), findsNothing);
  });
}
