import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/issue_report_model.dart';
import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/donation_image_store.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Phase 8: security rules and authorization audit — regression
/// tests for the holes the audit found and fixed in-repo. Rules
/// enforcement itself is emulator-tested on Windows
/// (tests/rules/); here the Dart layers and the static rules text
/// are pinned so a hole cannot silently reopen.
void main() {
  group('fail-closed parsing', () {
    test('unknown donation status throws instead of Available', () {
      expect(() => DonationStatusX.parse('bogus'), throwsFormatException);
      expect(DonationStatusX.parse('available'), DonationStatus.available);
      // DEC-12 legacy migrations still work.
      expect(DonationStatusX.parse('requested'), DonationStatus.available);
      expect(DonationStatusX.parse('removed'), DonationStatus.cancelled);
    });

    test('unknown request status throws instead of Pending', () {
      expect(() => PickupRequestStatusX.parse('bogus'), throwsFormatException);
      expect(
        PickupRequestStatusX.parse('pending'),
        PickupRequestStatus.pending,
      );
    });

    test('unknown role/status in a user map throws', () {
      final base = <String, dynamic>{
        'id': 'u1',
        'name': 'Test',
        'email': 't@example.com',
        'phone': '',
        'role': 'Donor',
        'status': 'active',
        'verificationStatus': 'notSubmitted',
      };
      expect(UserModel.fromMap(base).role, 'Donor');
      expect(
        () => UserModel.fromMap({...base, 'role': 'SuperUser'}),
        throwsFormatException,
      );
      expect(
        () => UserModel.fromMap({...base, 'role': null}),
        throwsFormatException,
      );
      expect(
        () => UserModel.fromMap({...base, 'status': 'banned'}),
        throwsFormatException,
      );
    });
  });

  group('request creation hardening (state layer)', () {
    test('self-request is refused', () async {
      final s = testState();
      loginAsSampleDonor(s);
      // don-1 belongs to the sample donor; even switching role
      // labels cannot make the owner its own NGO.
      expect(() => s.requestPickup('don-1'), throwsStateError);
    });

    test('non-divisible partial request is refused', () async {
      final s = testState();
      loginAsSampleDonor(s);
      final now = DateTime.now();
      final d = s.createDonation(
        foodName: 'Chapati',
        category: 'Bakery',
        quantity: 12,
        unit: 'pieces',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 4)),
        pickupArea: 'G-10 Markaz',
        divisible: false,
        foodInfo: const FoodInfo(
          foodTypeState: 'Cooked',
          storageMethod: 'Room temperature',
          packagingCondition: 'Sealed',
        ),
        declarationAccepted: true,
      );
      await s.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
      expect(() => s.requestPickup(d.id, quantity: 4), throwsArgumentError);
      // Whole-lot request is allowed.
      final whole = s.requestPickup(d.id, quantity: 12);
      expect(whole.requestedQuantity, 12);
    });

    test('proposed time outside the pickup window is refused', () async {
      final s = testState();
      await s.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
      final donation = s.donationRepository.getById('don-2')!;
      expect(
        () => s.requestPickup(
          'don-2',
          quantity: 5,
          proposedPickupTime: donation.pickupEnd.add(const Duration(hours: 2)),
        ),
        throwsArgumentError,
      );
    });

    test('proposed time in the past is refused', () async {
      final s = testState();
      await s.auth.login(
        email: 'community@foodlink.demo',
        password: 'demo1234',
      );
      expect(
        () => s.requestPickup(
          'don-2',
          quantity: 5,
          proposedPickupTime: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        throwsArgumentError,
      );
    });
  });

  group('image store hardening', () {
    test('slot references parse strictly; foreign refs refused', () {
      // Spark base64 slots: refs name a position in one
      // donation's image document, nothing else parses.
      expect(parseDonationImageRef('donationImages/don-1/image3'), (
        donationId: 'don-1',
        slot: 3,
      ));
      for (final bad in [
        'donationImages/don-1/image0',
        'donationImages/don-1/image6',
        'donationImages/don-1/images/x.jpg',
        'donations/donor-a/don-1/images/img-1.jpg',
        'https://example.com/photo.jpg',
        'donationImages//image1',
      ]) {
        expect(parseDonationImageRef(bad), isNull, reason: bad);
        expect(isDonationImageRef(bad, donationId: 'don-1'), isFalse);
      }
      expect(
        isDonationImageRef('donationImages/don-2/image1', donationId: 'don-1'),
        isFalse,
      );
    });

    test('EXIF APP1 segment is stripped from JPEG bytes', () async {
      final store = InMemoryDonationImageStore();
      // SOI, APP1 (FFE1 len 8 'Exif\0\0'), then scan-ish bytes.
      final bytes = Uint8List.fromList([
        0xFF, 0xD8, // SOI
        0xFF, 0xE1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00,
        0xFF, 0xDA, 1, 2, 3,
      ]);
      final ref = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: bytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      final stored = store.objects[ref]!;
      expect(stored, isNot(contains(0xE1)));
      expect(String.fromCharCodes(stored), isNot(contains('Exif')));
      expect(await store.downloadBytes(ref), stored);
    });

    test('PNG eXIf chunk is stripped', () {
      Uint8List chunk(String type, List<int> data) {
        final len = data.length;
        return Uint8List.fromList([
          (len >> 24) & 0xFF, (len >> 16) & 0xFF, (len >> 8) & 0xFF,
          len & 0xFF,
          ...type.codeUnits,
          ...data,
          0, 0, 0, 0, // CRC (not verified by the stripper)
        ]);
      }

      final bytes = Uint8List.fromList([
        ...pngHeader,
        ...chunk('IHDR', List.filled(13, 0)),
        ...chunk('eXIf', [1, 2, 3, 4]),
        ...chunk('IEND', []),
      ]);
      final clean = sanitizeDonationImageBytes(bytes, AttachmentType.png);
      expect(String.fromCharCodes(clean), isNot(contains('eXIf')));
      expect(String.fromCharCodes(clean), contains('IHDR'));
    });

    test('deleteDonationImages attempts every ref on error', () async {
      final store = InMemoryDonationImageStore();
      final ref = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: Uint8List.fromList([...jpegHeader, 1]),
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      await expectLater(
        store.deleteDonationImages(
          actorUid: 'donor-a',
          donorUid: 'donor-a',
          donationId: 'don-1',
          refs: ['donationImages/other-don/image1', ref],
        ),
        throwsStateError,
      );
      // The valid ref was still deleted despite the first failure.
      expect(store.objects, isEmpty);
    });

    test('no bearer download URL API remains in lib', () {
      final lib = Directory('lib');
      for (final f in lib.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        expect(text.contains('getDownloadURL'), isFalse, reason: f.path);
        expect(text.contains('downloadUrl'), isFalse, reason: f.path);
        expect(text.contains('Image.network'), isFalse, reason: f.path);
      }
    });
  });

  group('static rules invariants (Phase 8)', () {
    final firestore = File('firestore.rules')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    final storage = File('storage.rules')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');

    test('guests get no existence oracle', () {
      // Every resource == null read requires sign-in.
      expect(firestore.contains('resource == null ||'), isFalse);
      expect(firestore, contains('(resource == null && isSignedIn())'));
    });

    test('admin is document-based only (Spark, no claims)', () {
      expect(
        firestore,
        contains("function isAdmin() { return hasActiveRole('Admin'); }"),
      );
      expect(firestore.contains('hasAdminClaim'), isFalse);
      expect(storage, contains("hasActiveRole('Admin')"));
    });

    test('donation workflow writes name the causing request', () {
      expect(firestore, contains('lastWorkflowRequestId'));
      expect(firestore, contains('namedWorkflowDeltaMatches'));
    });

    test('released lock grants nothing', () {
      expect(firestore, contains("get('status', '') == 'active'"));
      expect(storage, contains("get('status', '') == 'active'"));
    });

    test('storage binds reads to referenced images, NGO never lists', () {
      expect(storage, contains('isReferencedImage'));
      expect(storage, contains('allow list:'));
      expect(storage, contains('firebaseStorageDownloadTokens'));
    });

    test('no permissive development rules in firebase.json', () {
      final config = File('firebase.json').readAsStringSync();
      expect(config.contains('allow read, write: if true'), isFalse);
      expect(firestore.contains('if true'), isFalse);
      expect(storage.contains('if true'), isFalse);
    });

    test('storage NGO read uses claims, never ngoProfiles doc', () {
      // Production Storage rules read at most 2 unique Firestore
      // documents per evaluation; donations (+ lock when closed)
      // already spend that budget, so NGO authorisation must come
      // from the mirrored claims triple alone.
      expect(storage, contains('hasVerifiedNgoClaim()'));
      expect(storage, contains("request.auth.token.get('role', '') == 'NGO'"));
      expect(
        storage,
        contains("request.auth.token.get('accountStatus', '') == 'active'"),
      );
      expect(
        storage,
        contains("request.auth.token.get('verificationStatus', '')"),
      );
      expect(storage, isNot(contains('documents/ngoProfiles')));
    });

    test('indexes file wired; only the expiry-sweep composite', () {
      final config = File('firebase.json')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(config, contains('"rules": "firestore.rules"'));
      expect(config, contains('"indexes": "firestore.indexes.json"'));
      // Spark-only demo: no Storage/Functions deploy sections, so a
      // bare deploy can never attempt a Blaze-gated service.
      expect(config, isNot(contains('"rules": "storage.rules"')));
      expect(config, isNot(contains('"functions"')));
      expect(config, isNot(contains('"hosting"')));
      final indexes = File('firestore.indexes.json')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(indexes, contains('"collectionGroup": "donations"'));
      expect(indexes, contains('"fieldPath": "status"'));
      expect(indexes, contains('"fieldPath": "safeUseDeadline"'));
      expect(indexes, contains('"fieldOverrides": []'));
    });

    test('.firebaserc defaults to dev, never demo', () {
      final rc = File('.firebaserc')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      expect(rc, contains('"default": "foodlink-donor-app-dev-2026"'));
      expect(rc, contains('"dev": "foodlink-donor-app-dev-2026"'));
      expect(rc, contains('"demo": "foodlink-donor-app-2026"'));
    });
  });

  group('unguessable ids (state layer)', () {
    test('issue report reference is random hex, not sequential', () {
      final s = testState();
      loginAsSampleDonor(s);
      final r = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'Something is wrong with this listing.',
        donationId: 'don-1',
      );
      expect(r.reference, matches(RegExp(r'^RPT-[0-9a-f]{32}$')));
    });
  });
}
