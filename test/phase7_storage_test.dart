import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/repositories/donation_image_store.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/repositories/firestore_donation_image_store.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/donor/attachment_widgets.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Phase 7 (Spark revision): donation photos as base64 slots in
/// Firestore `donationImages/{donationId}` — no Storage bucket
/// (Blaze-only). Both store implementations are exercised: the
/// production [FirestoreDonationImageStore] over a
/// [FakeFirebaseFirestore] and the [InMemoryDonationImageStore]
/// fake, which must keep the same reference format and caps.
/// Rules enforcement itself is covered by the rules tests; here
/// the document shape the rules demand is pinned directly.
///
/// Caps: per slot 180,000 binary bytes / 240,000 base64 chars,
/// total 900,000 base64 chars across slots (5 full slots would
/// exceed Firestore's 1 MiB document limit), at most 5 photos.
void main() {
  final jpegBytes = Uint8List.fromList([...jpegHeader, 1, 2, 3]);
  final pngBytes = Uint8List.fromList([...pngHeader, 1, 2, 3]);
  final pdfBytes = Uint8List.fromList([...pdfHeader, 1, 2, 3]);

  Uint8List jpegOfSize(int size, {int fill = 7}) {
    final bytes = Uint8List(size)..fillRange(0, size, fill);
    bytes.setRange(0, jpegHeader.length, jpegHeader);
    return bytes;
  }

  // Both implementations behind one seam, same expectations.
  for (final (name, makeStore) in <(String, DonationImageStore Function())>[
    (
      'FirestoreDonationImageStore',
      () {
        return FirestoreDonationImageStore(firestore: FakeFirebaseFirestore());
      },
    ),
    ('InMemoryDonationImageStore', InMemoryDonationImageStore.new),
  ]) {
    group(name, () {
      late DonationImageStore store;
      setUp(() => store = makeStore());

      Future<String> upload(
        Uint8List bytes, {
        String actorUid = 'donor-a',
        String donorUid = 'donor-a',
        String donationId = 'don-1',
        AttachmentType type = AttachmentType.jpeg,
        int existingCount = 0,
        void Function(double)? onProgress,
      }) => store.uploadImage(
        actorUid: actorUid,
        donorUid: donorUid,
        donationId: donationId,
        bytes: bytes,
        type: type,
        existingCount: existingCount,
        onProgress: onProgress,
      );

      test('upload appends slots, reports progress, returns slot '
          'references; download round-trips', () async {
        final progress = <double>[];
        final first = await upload(jpegBytes, onProgress: progress.add);
        expect(first, 'donationImages/don-1/image1');
        expect(progress.last, 1.0);
        final second = await upload(
          pngBytes,
          type: AttachmentType.png,
          existingCount: 1,
        );
        expect(second, 'donationImages/don-1/image2');
        expect(await store.downloadBytes(first), jpegBytes);
        expect(await store.downloadBytes(second), pngBytes);
      });

      test('non-JPEG/PNG content is refused before upload', () async {
        await expectLater(
          upload(pdfBytes, type: AttachmentType.pdf),
          throwsArgumentError,
        );
        // Declared type must match the sniffed content (§13.3).
        await expectLater(
          upload(pngBytes, type: AttachmentType.jpeg),
          throwsArgumentError,
        );
        await expectLater(
          store.downloadBytes('donationImages/don-1/image1'),
          throwsStateError,
        );
      });

      test('per-slot cap: 180,000 bytes accepted, 180,001 refused '
          'as too large after compression', () async {
        final ref = await upload(jpegOfSize(maxDonationImageBytes));
        expect((await store.downloadBytes(ref)).length, maxDonationImageBytes);
        await expectLater(
          upload(jpegOfSize(maxDonationImageBytes + 1), existingCount: 1),
          throwsA(
            isA<ArgumentError>().having(
              (e) => '${e.message}',
              'message',
              contains('too large after compression'),
            ),
          ),
        );
      });

      test('total cap: slots together may not exceed 900,000 '
          'base64 chars', () async {
        // Three full slots = 720,000 chars; a fourth full slot
        // would reach 960,000 and is refused even though it is
        // within the per-slot and count caps.
        for (var i = 0; i < 3; i++) {
          await upload(jpegOfSize(maxDonationImageBytes), existingCount: i);
        }
        await expectLater(
          upload(jpegOfSize(maxDonationImageBytes), existingCount: 3),
          throwsA(
            isA<ArgumentError>().having(
              (e) => '${e.message}',
              'message',
              contains('too large together'),
            ),
          ),
        );
        // A smaller fourth photo that fits the total is accepted:
        // 720,000 + base64(135,000)=180,000 -> exactly 900,000.
        final ref = await upload(jpegOfSize(135000), existingCount: 3);
        expect(ref, 'donationImages/don-1/image4');
      });

      test('the 6th image is refused (DEC-19 count)', () async {
        await expectLater(
          upload(jpegBytes, existingCount: 5),
          throwsStateError,
        );
        for (var i = 0; i < 5; i++) {
          await upload(jpegBytes, existingCount: i);
        }
        // Also refused against the slots actually stored, even
        // if the caller under-reports existingCount.
        await expectLater(upload(jpegBytes), throwsStateError);
      });

      test('another donor cannot upload, replace or delete', () async {
        final ref = await upload(jpegBytes);
        await expectLater(
          upload(jpegBytes, actorUid: 'donor-b', existingCount: 1),
          throwsStateError,
        );
        // Claiming to be the owner of a document another donor
        // created is refused too.
        await expectLater(
          upload(
            jpegBytes,
            actorUid: 'donor-b',
            donorUid: 'donor-b',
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
        expect(await store.downloadBytes(ref), jpegBytes);
      });

      test('replace overwrites the same slot and keeps the '
          'reference', () async {
        final first = await upload(jpegBytes);
        final second = await upload(jpegBytes, existingCount: 1);
        final replaced = await store.replaceImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          donationId: 'don-1',
          oldRef: first,
          bytes: pngBytes,
          type: AttachmentType.png,
        );
        expect(replaced, first);
        expect(await store.downloadBytes(first), pngBytes);
        expect(await store.downloadBytes(second), jpegBytes);
        // Replacing a missing slot is refused, not created.
        await expectLater(
          store.replaceImage(
            actorUid: 'donor-a',
            donorUid: 'donor-a',
            donationId: 'don-1',
            oldRef: 'donationImages/don-1/image5',
            bytes: jpegBytes,
            type: AttachmentType.jpeg,
          ),
          throwsStateError,
        );
      });

      test('replace respects the total cap', () async {
        await upload(jpegOfSize(maxDonationImageBytes));
        await upload(jpegOfSize(maxDonationImageBytes), existingCount: 1);
        await upload(jpegOfSize(maxDonationImageBytes), existingCount: 2);
        final small = await upload(jpegBytes, existingCount: 3);
        // 720,000 stored; replacing the small slot with a full
        // one would reach 960,000.
        await expectLater(
          store.replaceImage(
            actorUid: 'donor-a',
            donorUid: 'donor-a',
            donationId: 'don-1',
            oldRef: small,
            bytes: jpegOfSize(maxDonationImageBytes),
            type: AttachmentType.jpeg,
          ),
          throwsArgumentError,
        );
      });

      test('delete compacts later slots down', () async {
        final a = await upload(Uint8List.fromList([...jpegHeader, 1]));
        await upload(Uint8List.fromList([...jpegHeader, 2]), existingCount: 1);
        await upload(Uint8List.fromList([...jpegHeader, 3]), existingCount: 2);
        await store.deleteImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          ref: a,
        );
        // Slot 2's photo is now image1, slot 3's is image2.
        expect(
          await store.downloadBytes('donationImages/don-1/image1'),
          Uint8List.fromList([...jpegHeader, 2]),
        );
        expect(
          await store.downloadBytes('donationImages/don-1/image2'),
          Uint8List.fromList([...jpegHeader, 3]),
        );
        await expectLater(
          store.downloadBytes('donationImages/don-1/image3'),
          throwsStateError,
        );
      });

      test('delete is idempotent for missing photos/documents', () async {
        await store.deleteImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          ref: 'donationImages/don-1/image1',
        );
        final ref = await upload(jpegBytes);
        await store.deleteImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          ref: ref,
        );
        await store.deleteImage(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          ref: ref,
        );
        await expectLater(store.downloadBytes(ref), throwsStateError);
      });

      test('deleteDonationImages batches compaction and reports '
          'foreign refs after deleting valid ones', () async {
        await upload(Uint8List.fromList([...jpegHeader, 1]));
        await upload(Uint8List.fromList([...jpegHeader, 2]), existingCount: 1);
        await upload(Uint8List.fromList([...jpegHeader, 3]), existingCount: 2);
        // Remove slots 1 and 3 as they are before the call: only
        // the middle photo remains, compacted to image1. A
        // sequential delete would have removed the wrong photo.
        await expectLater(
          store.deleteDonationImages(
            actorUid: 'donor-a',
            donorUid: 'donor-a',
            donationId: 'don-1',
            refs: [
              'donationImages/other/image1',
              'donationImages/don-1/image1',
              'donationImages/don-1/image3',
            ],
          ),
          throwsStateError,
        );
        expect(
          await store.downloadBytes('donationImages/don-1/image1'),
          Uint8List.fromList([...jpegHeader, 2]),
        );
        await expectLater(
          store.downloadBytes('donationImages/don-1/image2'),
          throwsStateError,
        );
      });
    });
  }

  group('Firestore document shape (rules contract)', () {
    late FakeFirebaseFirestore firestore;
    late FirestoreDonationImageStore store;

    setUp(() {
      firestore = FakeFirebaseFirestore();
      store = FirestoreDonationImageStore(firestore: firestore);
    });

    Future<Map<String, dynamic>?> docData() async =>
        (await firestore.collection('donationImages').doc('don-1').get())
            .data();

    test('exactly the rules keys, contiguous slots, server '
        'timestamp, no createdAt', () async {
      await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: pngBytes,
        type: AttachmentType.png,
        existingCount: 1,
      );
      final data = (await docData())!;
      expect(data.keys.toSet(), {
        'donorUid',
        'count',
        'data1',
        'data2',
        'data3',
        'data4',
        'data5',
        'type1',
        'type2',
        'type3',
        'type4',
        'type5',
        'updatedAt',
      });
      expect(data['donorUid'], 'donor-a');
      expect(data['count'], 2);
      expect(data['data1'], base64Encode(jpegBytes));
      expect(data['type1'], 'image/jpeg');
      expect(data['data2'], base64Encode(pngBytes));
      expect(data['type2'], 'image/png');
      for (var i = 3; i <= 5; i++) {
        expect(data['data$i'], '');
        expect(data['type$i'], '');
      }
      expect(data['updatedAt'], isA<Timestamp>());
      expect(data.containsKey('createdAt'), isFalse);
    });

    test('deleting the last slot deletes the document', () async {
      final ref = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      await store.deleteDonationImages(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        refs: [ref],
      );
      expect(await docData(), isNull);
    });

    test('EXIF is stripped before the bytes reach Firestore', () async {
      final bytes = Uint8List.fromList([
        0xFF,
        0xD8,
        0xFF,
        0xE1,
        0x00,
        0x08,
        0x45,
        0x78,
        0x69,
        0x66,
        0x00,
        0x00,
        0xFF,
        0xDA,
        1,
        2,
        3,
      ]);
      await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: bytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      final stored = base64Decode((await docData())!['data1'] as String);
      expect(String.fromCharCodes(stored), isNot(contains('Exif')));
    });
  });

  group('DonorState photo sync', () {
    late InMemoryDonationImageStore images;
    late InMemoryDonationRepository donations;
    late DonorState state;

    // Distinct bytes per file name, so slot contents are
    // distinguishable after compaction.
    Uint8List bytesFor(LocalAttachment photo) =>
        Uint8List.fromList([...jpegHeader, photo.fileName.codeUnitAt(0)]);

    setUp(() {
      images = InMemoryDonationImageStore();
      donations = InMemoryDonationRepository();
      state = DonorState(
        auth: testAuthRepository(),
        donationStore: donations,
        imageStore: images,
        photoBytesReader: (photo) async => bytesFor(photo),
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

    void editPhotos(
      String donationId, {
      required List<LocalAttachment> newPhotos,
      required List<String> keptImageRefs,
    }) {
      final current = state.donationRepository.getById(donationId)!;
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
        photos: newPhotos,
        newPhotos: newPhotos,
        keptImageRefs: keptImageRefs,
      );
    }

    test('create uploads photos and stores slot references on '
        'the donation', () async {
      final donation = await createWithPhotos([
        attachment('a.jpg'),
        attachment('b.jpg'),
      ]);
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, [
        'donationImages/${donation.id}/image1',
        'donationImages/${donation.id}/image2',
      ]);
      expect(images.objects.keys, containsAll(stored.imageRefs));
      expect(
        await images.downloadBytes(stored.imageRefs[0]),
        bytesFor(attachment('a.jpg')),
      );
      // The persisted donation carries the same references.
      final persisted = await donations.getDonationById(donation.id);
      expect(persisted!.imageRefs, stored.imageRefs);
      expect(state.donationSyncError, isNull);
      expect(state.imageUploadProgress, isNull);
    });

    test('failed upload surfaces the error and leaves no '
        'dangling reference', () async {
      images.failNextUpload = StateError('network down');
      final donation = await createWithPhotos([attachment('a.jpg')]);
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, isEmpty);
      expect(images.objects, isEmpty);
      expect(state.donationSyncError, isNotNull);
    });

    test('edit removing a kept photo compacts slots; the new '
        'photo lands in the freed position', () async {
      final donation = await createWithPhotos([attachment('a.jpg')]);
      editPhotos(
        donation.id,
        newPhotos: [attachment('c.jpg')],
        keptImageRefs: const [],
      );
      await state.flushDonationWrites();
      final stored = state.donationRepository.getById(donation.id)!;
      // Slot references name positions: the replacement is
      // image1 again, but its bytes are the new photo's.
      expect(stored.imageRefs, ['donationImages/${donation.id}/image1']);
      expect(images.objects.keys, stored.imageRefs);
      expect(
        await images.downloadBytes(stored.imageRefs.single),
        bytesFor(attachment('c.jpg')),
      );
      expect(state.donationSyncError, isNull);
    });

    test('edit swapping photos on a full 5-photo donation '
        'works (delete before append)', () async {
      final donation = await createWithPhotos([
        for (var i = 0; i < 5; i++) attachment('p$i.jpg'),
      ]);
      final refs = state.donationRepository.getById(donation.id)!.imageRefs;
      expect(refs, hasLength(5));
      editPhotos(
        donation.id,
        newPhotos: [attachment('x.jpg'), attachment('y.jpg')],
        keptImageRefs: refs.sublist(2),
      );
      await state.flushDonationWrites();
      final stored = state.donationRepository.getById(donation.id)!;
      expect(stored.imageRefs, [
        for (var i = 1; i <= 5; i++) 'donationImages/${donation.id}/image$i',
      ]);
      // Kept photos compacted first, then the new ones appended.
      expect(
        await images.downloadBytes(stored.imageRefs[0]),
        bytesFor(attachment('p2.jpg')),
      );
      expect(
        await images.downloadBytes(stored.imageRefs[3]),
        bytesFor(attachment('x.jpg')),
      );
      expect(
        await images.downloadBytes(stored.imageRefs[4]),
        bytesFor(attachment('y.jpg')),
      );
      expect(state.donationSyncError, isNull);
    });

    test('failed upload during edit keeps the kept photos '
        'coherent', () async {
      final donation = await createWithPhotos([
        attachment('a.jpg'),
        attachment('b.jpg'),
      ]);
      final refs = state.donationRepository.getById(donation.id)!.imageRefs;
      images.failNextUpload = StateError('network down');
      editPhotos(
        donation.id,
        newPhotos: [attachment('c.jpg')],
        keptImageRefs: [refs[1]],
      );
      await state.flushDonationWrites();
      final stored = state.donationRepository.getById(donation.id)!;
      expect(state.donationSyncError, isNotNull);
      // The removed photo is gone (the donor asked for that),
      // the kept photo compacted to image1, no orphan tail.
      expect(stored.imageRefs, ['donationImages/${donation.id}/image1']);
      expect(images.objects.keys, stored.imageRefs);
      expect(
        await images.downloadBytes(stored.imageRefs.single),
        bytesFor(attachment('b.jpg')),
      );
    });

    test('edit beyond 5 photos total is refused', () async {
      final donation = await createWithPhotos([
        for (var i = 0; i < 5; i++) attachment('p$i.jpg'),
      ]);
      final current = state.donationRepository.getById(donation.id)!;
      expect(current.imageRefs, hasLength(5));
      expect(
        () => editPhotos(
          donation.id,
          newPhotos: [attachment('extra.jpg')],
          keptImageRefs: current.imageRefs,
        ),
        throwsArgumentError,
      );
    });

    test('cancel clears references and deletes the image '
        'document', () async {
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

  group('Spark dependency invariants', () {
    test('no firebase_storage / firebase_messaging in lib or '
        'pubspec', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('firebase_storage')));
      expect(pubspec, isNot(contains('firebase_messaging')));
      for (final f in Directory(
        'lib',
      ).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        expect(text.contains('firebase_storage'), isFalse, reason: f.path);
        expect(text.contains('firebase_messaging'), isFalse, reason: f.path);
        expect(text.contains('FirebaseStorage'), isFalse, reason: f.path);
        expect(text.contains('FirebaseMessaging'), isFalse, reason: f.path);
      }
    });

    test('picker compresses donation photos to 1280px / '
        'quality 70', () {
      final picker = File('lib/services/attachment_picker.dart')
          .readAsStringSync();
      expect(picker, contains('photoMaxDimension = 1280'));
      expect(picker, contains('photoQuality = 70'));
      expect(picker, contains('maxWidth: photoMaxDimension'));
      expect(picker, contains('maxHeight: photoMaxDimension'));
      expect(picker, contains('imageQuality: photoQuality'));
    });
  });

  testWidgets('photo strip shows uploaded photos from slot '
      'references', (tester) async {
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
