import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/core/strings/admin_strings.dart';
import 'package:foodlink/core/strings/donor_strings.dart';
import 'package:foodlink/core/strings/ngo_strings.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/issue_report_model.dart';
import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/models/ngo_verification_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/add_donation_screen.dart';
import 'package:foodlink/screens/admin/admin_issue_screens.dart';
import 'package:foodlink/screens/admin/admin_verification_screens.dart';
import 'package:foodlink/screens/donor/donation_details_screen.dart';
import 'package:foodlink/screens/ngo/ngo_collection_screen.dart';
import 'package:foodlink/screens/ngo/ngo_donation_details_screen.dart';
import 'package:foodlink/screens/ngo/ngo_verification_screen.dart';
import 'package:foodlink/services/attachment_picker.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/donor/attachment_widgets.dart';

import 'support/attachments.dart';
import 'support/handover.dart';
import 'support/test_auth.dart';

/// Phase B: donation photos (FR-13), NGO verification documents (FR-21,
/// FR-23, FR-25), pickup handover (FR-43, FR-44, FR-49), expiry (FR-48,
/// BR-14) and the stored SRS §6.2/§6.3 statuses (FR-38, FR-39, FR-61).
/// Decisions DEC-03, DEC-04, DEC-12 and DEC-19.

const _food = FoodInfo(
  foodTypeState: 'Cooked, warm',
  storageMethod: 'Insulated containers',
  packagingCondition: 'Sealed',
);

// A real 1×1 PNG, used as the bytes of a "present" local photo.
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

DonationModel don(DonorState s, String id) => s.donationRepository.getById(id)!;
PickupRequestModel req(DonorState s, String id) =>
    s.requestRepository.getById(id)!;

void asDonor(DonorState s) => loginAsSampleDonor(s);
Future<void> asNgo(DonorState s, String who) async {
  await s.auth.login(email: '$who@foodlink.demo', password: 'demo1234');
}

DonationModel listing(
  DonorState s, {
  double quantity = 12,
  bool divisible = true,
  List<LocalAttachment> photos = const [],
  bool publish = true,
}) {
  asDonor(s);
  final now = DateTime.now();
  return s.createDonation(
    foodName: 'Lentil Soup',
    category: 'Cooked Food',
    quantity: quantity,
    unit: 'portions',
    safeUseDeadline: now.add(const Duration(days: 1)),
    pickupStart: now.add(const Duration(minutes: 10)),
    pickupEnd: now.add(const Duration(hours: 5)),
    pickupArea: 'F-8 Markaz, Islamabad',
    divisible: divisible,
    foodInfo: _food,
    declarationAccepted: true,
    photos: photos,
    publish: publish,
  );
}

Future<PickupRequestModel> ask(
  DonorState s,
  String who,
  String id,
  double qty,
) async {
  await asNgo(s, who);
  final r = s.requestPickup(id, quantity: qty);
  asDonor(s);
  return r;
}

void pastDeadline(DonorState s, String id) => s.donationRepository.update(
  don(s, id).copyWith(
    safeUseDeadline: DateTime.now().subtract(const Duration(minutes: 1)),
  ),
);

Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

/// A new NGO with a complete profile, signed in, verification not yet
/// submitted.
Future<UserModel> newNgo(DonorState s) async {
  await s.auth.register(
    name: 'Bright Futures Trust',
    email: 'bright@foodlink.test',
    phone: '03001234567',
    password: 'password123',
    role: UserRole.ngo,
  );
  return s.updateNgoOrganizationProfile(
    name: 'Bright Futures Trust',
    contactPerson: 'Hina Shah',
    officialEmail: 'info@bright.test',
    phone: '03001234567',
    address: '7 Park Road',
    generalArea: 'F-8, Islamabad',
    serviceArea: 'Islamabad',
    description: 'Feeding programme for schools.',
  );
}

void main() {
  late AttachmentPicker realPicker;
  late Future<Uint8List> Function(String) realLoader;

  setUp(() {
    realPicker = AttachmentPicker.instance;
    realLoader = LocalPhoto.loader;
    // Widget tests never touch the file system: "missing" files fail.
    LocalPhoto.loader = (path) async {
      if (path.contains('missing')) throw StateError('No such file');
      return _pngBytes;
    };
  });
  tearDown(() {
    AttachmentPicker.instance = realPicker;
    LocalPhoto.loader = realLoader;
  });

  // ------------------------------------------------------------------
  group('Task 1 — attachment validation (DEC-19)', () {
    test('content type is sniffed from bytes, not the extension', () {
      expect(sniffAttachmentType(jpegHeader), AttachmentType.jpeg);
      expect(sniffAttachmentType(pngHeader), AttachmentType.png);
      expect(sniffAttachmentType(pdfHeader), AttachmentType.pdf);
      expect(sniffAttachmentType(const [0x47, 0x49, 0x46, 0x38]), isNull);
      // A PDF renamed to .jpg is refused for photos.
      expect(
        () => attachment('cert.jpg', header: pdfHeader),
        throwsArgumentError,
      );
      // A JPEG named .png has mismatched content.
      expect(
        () => attachment('food.png', header: jpegHeader),
        throwsArgumentError,
      );
    });

    test('size limits: 180 KB per photo after compression, '
        '10 MB per document', () {
      const mb = 1024 * 1024;
      expect(attachment('a.jpg', sizeBytes: 180000).sizeBytes, 180000);
      expect(() => attachment('a.jpg', sizeBytes: 180001), throwsArgumentError);
      expect(() => attachment('a.jpg', sizeBytes: 0), throwsArgumentError);
      final doc = attachment(
        'cert.pdf',
        purpose: AttachmentPurpose.verificationDocument,
        sizeBytes: 10 * mb,
      );
      expect(doc.type, AttachmentType.pdf);
      expect(
        () => attachment(
          'cert.pdf',
          purpose: AttachmentPurpose.verificationDocument,
          sizeBytes: 10 * mb + 1,
        ),
        throwsArgumentError,
      );
      // PDFs are documents, never donation photos.
      expect(() => attachment('menu.pdf'), throwsArgumentError);
    });

    test('the map form never carries the device path', () {
      final photo = attachment('food.jpg');
      expect(photo.toMap().values, isNot(contains(photo.path)));
      expect(photo.toMap()['fileName'], 'food.jpg');
    });

    test(
      'pickAttachments: cancel, refused files, limits, picker errors',
      () async {
        final picker = FakeAttachmentPicker();
        // Cancelled picker: nothing happens, no error.
        var result = await pickAttachments(
          purpose: AttachmentPurpose.donationPhoto,
          alreadyAttached: 0,
          picker: picker,
        );
        expect(result.cancelled, isTrue);

        picker.photos = [
          picked('a.jpg'),
          picked('b.png', header: pngHeader),
          picked('fake.jpg', header: pdfHeader),
          picked('huge.jpg', sizeBytes: 6 * 1024 * 1024),
        ];
        result = await pickAttachments(
          purpose: AttachmentPurpose.donationPhoto,
          alreadyAttached: 0,
          picker: picker,
        );
        expect(result.accepted.map((a) => a.fileName), ['a.jpg', 'b.png']);
        expect(result.errors, hasLength(2));
        expect(result.errors.first, contains('fake.jpg'));

        // Only the remaining room is requested from the picker.
        picker.calls.clear();
        await pickAttachments(
          purpose: AttachmentPurpose.donationPhoto,
          alreadyAttached: 3,
          picker: picker,
        );
        expect(picker.calls, ['gallery:2']);
        // Full: the picker is not opened at all.
        result = await pickAttachments(
          purpose: AttachmentPurpose.donationPhoto,
          alreadyAttached: 5,
          picker: picker,
        );
        expect(result.errors.single, contains('at most 5'));

        // A denied permission becomes a message, not a crash.
        picker.error = StateError('permission denied');
        result = await pickAttachments(
          purpose: AttachmentPurpose.donationPhoto,
          alreadyAttached: 0,
          camera: true,
          picker: picker,
        );
        expect(result.accepted, isEmpty);
        expect(result.errors.single, contains('permission'));
      },
    );
  });

  group('Task 1 — donation photos (FR-13)', () {
    test('photos are stored on the listing; more than 5 are refused', () {
      final s = testState();
      final d = listing(s, photos: [attachment('a.jpg'), attachment('b.png')]);
      expect(don(s, d.id).photos.map((p) => p.fileName), ['a.jpg', 'b.png']);
      expect(
        () => listing(
          s,
          photos: [for (var i = 0; i < 6; i++) attachment('p$i.jpg')],
        ),
        throwsArgumentError,
      );
      // Editing replaces the photos (and keeps them validated).
      s.updateDonation(
        don(s, d.id),
        foodName: 'Lentil Soup',
        category: 'Cooked Food',
        quantity: 12,
        unit: 'portions',
        safeUseDeadline: don(s, d.id).safeUseDeadline,
        pickupStart: don(s, d.id).pickupStart,
        pickupEnd: don(s, d.id).pickupEnd,
        pickupArea: 'F-8 Markaz, Islamabad',
        photos: [attachment('c.jpg')],
      );
      expect(don(s, d.id).photos.single.fileName, 'c.jpg');
      // Seeded donations simply have none.
      expect(don(s, 'don-2').photos, isEmpty);
    });

    testWidgets('form: add from gallery, refused file listed, remove', (
      tester,
    ) async {
      final s = testState();
      loginAsSampleDonor(s);
      final picker = FakeAttachmentPicker(
        photos: [
          picked('rice.jpg'),
          picked('tray.png', header: pngHeader),
          picked('notes.jpg', header: pdfHeader),
        ],
      );
      AttachmentPicker.instance = picker;
      await pumpScreen(tester, AddDonationScreen(state: s));
      expect(find.text(DonorStrings.photosSectionTitle), findsOneWidget);
      await tester.tap(find.text('Add photos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(DonorStrings.photoFromGallery));
      await tester.pumpAndSettle();
      expect(find.byType(LocalPhoto), findsNWidgets(2));
      expect(find.textContaining('notes.jpg'), findsOneWidget);
      expect(find.text('Add photos (2 of 5)'), findsOneWidget);
      await tester.tap(find.byTooltip(DonorStrings.removePhoto('rice.jpg')));
      await tester.pumpAndSettle();
      expect(find.byType(LocalPhoto), findsOneWidget);
      // Cancelling the sheet changes nothing.
      await tester.tap(find.text('Add photos (1 of 5)'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(LocalPhoto), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('donor and NGO details show photos; a missing file is '
        'shown as unavailable', (tester) async {
      final s = testState();
      final d = listing(
        s,
        photos: [
          attachment('rice.jpg'),
          validateAttachment(
            purpose: AttachmentPurpose.donationPhoto,
            path: '/device/missing/gone.jpg',
            fileName: 'gone.jpg',
            sizeBytes: 1000,
            header: jpegHeader,
          ),
        ],
      );
      await pumpScreen(
        tester,
        DonationDetailsScreen(donationId: d.id, state: s),
      );
      expect(find.byType(LocalPhoto), findsNWidgets(2));
      expect(find.text(DonorStrings.photoUnavailable), findsOneWidget);
      expect(find.bySemanticsLabel('Donation photo rice.jpg'), findsOneWidget);

      await asNgo(s, 'community');
      await pumpScreen(
        tester,
        NgoDonationDetailsScreen(donationId: d.id, state: s),
      );
      expect(find.byType(LocalPhoto), findsNWidgets(2));
      // A seeded listing without photos says so.
      await pumpScreen(
        tester,
        NgoDonationDetailsScreen(donationId: 'don-2', state: s),
      );
      expect(find.text(DonorStrings.noPhotos), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // ------------------------------------------------------------------
  group('Task 2 — verification documents (FR-21, FR-23, FR-25)', () {
    test('a file name without a file is never accepted', () async {
      final s = testState();
      await newNgo(s);
      expect(
        () => s.submitVerification(
          registrationNumber: 'REG-778',
          registeringAuthority: 'SECP',
          documents: [
            VerificationDocument(
              fileName: 'cert.pdf',
              type: VerificationDocumentType.registrationCertificate,
              selectedAt: DateTime(2026, 12, 1),
            ),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => s.submitVerification(
          registrationNumber: 'REG-778',
          registeringAuthority: 'SECP',
          documents: [for (var i = 0; i < 6; i++) verificationDoc('d$i.pdf')],
        ),
        throwsArgumentError,
      );
      final record = s.submitVerification(
        registrationNumber: 'REG-778',
        registeringAuthority: 'SECP',
        documents: [verificationDoc('cert.pdf')],
      );
      expect(record.documents.single.hasFile, isTrue);
      expect(record.documents.single.uploaded, isFalse);
      expect(s.currentDonor!.verificationStatus, NgoVerificationStatus.pending);
    });

    test(
      'rejection with a reason, then resubmission with a new file',
      () async {
        final s = testState();
        final ngo = await newNgo(s);
        s.submitVerification(
          registrationNumber: 'REG-778',
          registeringAuthority: 'SECP',
          documents: [verificationDoc('blurry.jpg')],
        );
        loginAsSampleAdmin(s);
        expect(
          () => s.reviewNgoVerification(
            ngo.id,
            decision: NgoVerificationStatus.rejected,
          ),
          throwsArgumentError,
        );
        s.reviewNgoVerification(
          ngo.id,
          decision: NgoVerificationStatus.rejected,
          reason: 'The certificate photo is unreadable.',
        );
        await s.auth.login(
          email: 'bright@foodlink.test',
          password: 'password123',
        );
        expect(s.myVerification!.decisionReason, contains('unreadable'));
        final again = s.submitVerification(
          registrationNumber: 'REG-778',
          registeringAuthority: 'SECP',
          documents: [verificationDoc('certificate.pdf')],
        );
        expect(again.submissionCount, 2);
        expect(again.documents.single.fileName, 'certificate.pdf');
      },
    );

    testWidgets('NGO picks real files; invalid ones are refused', (
      tester,
    ) async {
      final s = testState();
      await newNgo(s);
      AttachmentPicker.instance = FakeAttachmentPicker(
        documents: [
          picked('cert.pdf', header: pdfHeader),
          picked('id.png', header: pngHeader),
          picked('virus.pdf', header: const [0x4D, 0x5A, 0x90, 0x00]),
        ],
      );
      await pumpScreen(tester, NgoVerificationScreen(state: s));
      await tester.tap(find.text(NgoStrings.addDocument));
      await tester.pumpAndSettle();
      expect(find.text('cert.pdf'), findsOneWidget);
      expect(find.text('id.png'), findsOneWidget);
      expect(find.textContaining('PDF document · 200 KB'), findsOneWidget);
      expect(find.textContaining('virus.pdf'), findsOneWidget); // refused
      // The first file is taken as the registration certificate.
      expect(find.text('Registration certificate'), findsWidgets);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Registration number'),
        'REG-901',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Registered with (authority)'),
        'SECP',
      );
      await tester.tap(find.text(NgoStrings.submitVerification).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(NgoStrings.submitVerification).last);
      await tester.pumpAndSettle();
      final record = s.myVerification!;
      expect(record.documents, hasLength(2));
      expect(record.documents.every((d) => d.hasFile), isTrue);
      expect(s.currentDonor!.verificationStatus, NgoVerificationStatus.pending);
      expect(tester.takeException(), isNull);
    });

    testWidgets('admin inspects an image document; PDFs say no viewer', (
      tester,
    ) async {
      final s = testState();
      final ngo = await newNgo(s);
      s.submitVerification(
        registrationNumber: 'REG-778',
        registeringAuthority: 'SECP',
        documents: [
          verificationDoc('cert.pdf'),
          verificationDoc(
            'id.jpg',
            type: VerificationDocumentType.representativeId,
          ),
        ],
      );
      loginAsSampleAdmin(s);
      await pumpScreen(
        tester,
        AdminVerificationReviewScreen(ngoId: ngo.id, state: s),
      );
      expect(find.text(AdminStrings.pdfNoPreview), findsOneWidget);
      await tester.tap(find.text(AdminStrings.viewDocument('id.jpg')));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(LocalPhoto),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    test('documents are private: other NGOs cannot read the record', () async {
      final s = testState();
      final ngo = await newNgo(s);
      s.submitVerification(
        registrationNumber: 'REG-778',
        registeringAuthority: 'SECP',
        documents: [verificationDoc('cert.pdf')],
      );
      // NFR-03: another NGO and a donor get nothing; admins and the NGO
      // itself see the record with its files.
      await asNgo(s, 'community');
      expect(s.verificationFor(ngo.id), isNull);
      asDonor(s);
      expect(s.verificationFor(ngo.id), isNull);
      loginAsSampleAdmin(s);
      expect(s.verificationFor(ngo.id)!.documents.single.hasFile, isTrue);
      await s.auth.login(
        email: 'bright@foodlink.test',
        password: 'password123',
      );
      expect(s.verificationFor(ngo.id), isNotNull);
      // No document data in any notification text (FR-59).
      for (final n in s.notificationsFor('admin-1')) {
        expect(n.body, isNot(contains('cert.pdf')));
      }
    });
  });

  // ------------------------------------------------------------------
  group('Task 3 — pickup handover (FR-43, FR-44, DEC-03)', () {
    test('scheduling issues one 6-digit code, kept on updates', () async {
      final s = testState();
      final d = listing(s);
      final r = await ask(s, 'community', d.id, 4);
      s.approveRequest(r.id);
      expect(req(s, r.id).status, PickupRequestStatus.approved);
      expect(req(s, r.id).pickupCode, isEmpty);
      final scheduled = await scheduleAsDonor(s, r.id);
      expect(scheduled.status, PickupRequestStatus.scheduled);
      expect(scheduled.pickupCode, matches(RegExp(r'^\d{6}$')));
      await scheduleAsDonor(s, r.id, instructions: 'Use the side gate.');
      expect(req(s, r.id).pickupCode, scheduled.pickupCode);
      // FR-59 / BR-15: never in notifications or the public map.
      for (final n in s.notificationsFor('ngo-1')) {
        expect(n.body, isNot(contains(scheduled.pickupCode)));
      }
      expect(
        req(s, r.id).toMap().values.map((v) => '$v'),
        isNot(contains(scheduled.pickupCode)),
      );
      for (final h in s.history) {
        expect(h.description, isNot(contains(scheduled.pickupCode)));
      }
    });

    test('collection needs the code; wrong codes count and lock', () async {
      final s = testState();
      await loginCity(s);
      final code = req(s, 'req-3').pickupCode;
      expect(() => s.markRequestCollected('req-3'), throwsArgumentError);
      final wrong = code == '000000' ? '111111' : '000000';
      for (var i = 1; i <= PickupRequestModel.maxCodeAttempts; i++) {
        expect(
          () => s.markRequestCollected('req-3', pickupCode: wrong),
          throwsArgumentError,
        );
        expect(req(s, 'req-3').failedCodeAttempts, i);
      }
      expect(req(s, 'req-3').isCodeLocked, isTrue);
      expect(
        s.history.where(
          (h) => h.requestId == 'req-3' && h.eventType == 'pickupCodeFailed',
        ),
        hasLength(PickupRequestModel.maxCodeAttempts),
      );
      // Locked: even the right code is refused until the donor confirms.
      expect(
        () => s.markRequestCollected('req-3', pickupCode: code),
        throwsStateError,
      );
      expect(req(s, 'req-3').status, PickupRequestStatus.scheduled);

      asDonor(s);
      expect(
        () => s.confirmHandoverWithoutCode('req-3', reason: ''),
        throwsArgumentError,
      );
      s.confirmHandoverWithoutCode('req-3', reason: 'Volunteer phone died');
      expect(
        () => s.confirmHandoverWithoutCode('req-3', reason: 'Again please'),
        throwsStateError,
      );
      expect(s.notificationsFor('ngo-3').first.type, 'handoverConfirmed');

      await loginCity(s);
      s.markRequestCollected('req-3', actualQuantity: 9);
      final done = req(s, 'req-3');
      expect(done.status, PickupRequestStatus.collected);
      expect(done.collectedQuantity, 9);
      expect(done.handover!.method, HandoverMethod.donorConfirmed);
      expect(done.handover!.reason, 'Volunteer phone died');
      expect(done.collectedAt, isNotNull);
      // No duplicate collection.
      expect(() => s.markRequestCollected('req-3'), throwsStateError);
      // The donor sees the outcome and is notified.
      asDonor(s);
      expect(s.myNotifications.first.type, 'donationCollected');
      expect(s.quantitiesFor(don(s, 'don-3')).collected, 9);
      final h = s.history.lastWhere((h) => h.eventType == 'donationCollected');
      expect(h.requestFromStatus, 'Scheduled');
      expect(h.requestToStatus, 'Collected');
      expect(h.description, contains('without code'));
    });

    test('only the scheduled NGO collects; only its donor confirms', () async {
      final s = testState();
      final code = req(s, 'req-3').pickupCode;
      await asNgo(s, 'community');
      expect(
        () => s.markRequestCollected('req-3', pickupCode: code),
        throwsStateError,
      );
      await asNgo(s, 'cityfood');
      expect(
        () => s.confirmHandoverWithoutCode('req-3', reason: 'No signal'),
        throwsStateError,
      );
      loginAsSampleAdmin(s);
      expect(
        () => s.markRequestCollected('req-3', pickupCode: code),
        throwsStateError,
      );
      // An approved-but-unscheduled pickup cannot be collected or
      // handed over yet.
      final d = listing(s);
      final r = await ask(s, 'community', d.id, 3);
      s.approveRequest(r.id);
      expect(
        () => s.confirmHandoverWithoutCode(r.id, reason: 'No signal'),
        throwsStateError,
      );
    });

    test(
      'refusal at collection needs a scheduled pickup and a reason',
      () async {
        final s = testState();
        final d = listing(s, divisible: false, quantity: 6);
        final r = await ask(s, 'community', d.id, 6);
        s.approveRequest(r.id);
        await asNgo(s, 'community');
        expect(
          () => s.refuseAtCollection(
            r.id,
            reason: CollectionRejectionReason.values.first,
          ),
          throwsStateError,
        );
        await scheduleAsDonor(s, r.id);
        s.refuseAtCollection(
          r.id,
          reason: CollectionRejectionReason.values.first,
          note: 'Containers open',
        );
        final after = req(s, r.id);
        expect(after.status, PickupRequestStatus.cancelled);
        expect(after.isRefusedAtCollection, isTrue);
        // The only allocation was refused: the listing closes as Cancelled
        // with the reason, and nothing is offered again.
        expect(don(s, d.id).status, DonationStatus.cancelled);
        expect(don(s, d.id).cancellationReason, contains('Not accepted'));
      },
    );

    testWidgets('donor sees the code; NGO enters it on the collection '
        'screen', (tester) async {
      final s = testState();
      loginAsSampleDonor(s);
      final code = req(s, 'req-3').pickupCode;
      await pumpScreen(
        tester,
        DonationDetailsScreen(donationId: 'don-3', state: s),
      );
      expect(find.text(code), findsOneWidget);
      expect(find.text(DonorStrings.handoverFallbackAction), findsOneWidget);

      await loginCity(s);
      await pumpScreen(
        tester,
        NgoCollectionScreen(requestId: 'req-3', state: s),
      );
      final field = find.byKey(const ValueKey('pickup-code-field'));
      await tester.enterText(field, code == '123456' ? '654321' : '123456');
      await tester.tap(find.text('Mark Collected'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not correct'), findsOneWidget);
      expect(req(s, 'req-3').status, PickupRequestStatus.scheduled);
      // The input is kept; correct it and submit.
      await tester.enterText(field, code);
      await tester.tap(find.text('Mark Collected'));
      await tester.pumpAndSettle();
      expect(req(s, 'req-3').status, PickupRequestStatus.collected);
      expect(tester.takeException(), isNull);
    });

    testWidgets('donor fallback dialog requires a reason', (tester) async {
      final s = testState();
      loginAsSampleDonor(s);
      await pumpScreen(
        tester,
        DonationDetailsScreen(donationId: 'don-3', state: s),
      );
      await tester.tap(find.text(DonorStrings.handoverFallbackAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(DonorStrings.handoverFallbackConfirm));
      await tester.pumpAndSettle();
      expect(req(s, 'req-3').handover, isNull);
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        'NGO phone has no signal',
      );
      await tester.tap(find.text(DonorStrings.handoverFallbackConfirm));
      await tester.pumpAndSettle();
      expect(req(s, 'req-3').handover!.method, HandoverMethod.donorConfirmed);
      expect(find.text(DonorStrings.handoverConfirmed), findsOneWidget);
      // The fallback button is gone; the handover is shown instead.
      expect(find.text(DonorStrings.handoverFallbackAction), findsNothing);
      expect(find.text(DonorStrings.handoverRow), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------
  group('Task 4 — expiry and cancellation cut-off (FR-48, DEC-04)', () {
    test('approved pickups cancel until the scheduled time, not after', () {
      final s = testState();
      loginAsSampleDonor(s);
      expect(s.canCancelApprovedPickup(req(s, 'req-3')), isTrue);
      s.requestRepository.update(
        req(s, 'req-3').copyWith(
          confirmedPickupTime: DateTime.now().subtract(
            const Duration(minutes: 5),
          ),
        ),
      );
      expect(s.canCancelApprovedPickup(req(s, 'req-3')), isFalse);
      expect(
        () => s.cancelApprovedPickup('req-3', reason: 'Too late now'),
        throwsStateError,
      );
      // After a no-show it can be cancelled with a reason.
      s.reportNoShow('req-3', notes: 'Nobody came');
      expect(
        () => s.cancelApprovedPickup('req-3', reason: ''),
        throwsArgumentError,
      );
      s.cancelApprovedPickup('req-3', reason: 'NGO did not arrive');
      expect(req(s, 'req-3').status, PickupRequestStatus.cancelled);
      expect(don(s, 'don-3').status, DonationStatus.available);
    });

    test('deadline closes scheduled pickups, keeps collected ones and '
        'disputes, records everything', () async {
      final s = testState();
      final d = listing(s);
      final pending = await ask(s, 'hope', d.id, 2);
      final scheduled = await ask(s, 'community', d.id, 3);
      final collected = await ask(s, 'cityfood', d.id, 4);
      s.approveRequest(scheduled.id);
      s.approveRequest(collected.id);
      await collectWithCode(s, collected.id, actualQuantity: 4);
      await scheduleAsDonor(s, scheduled.id);
      final historyBefore = s.history.length;
      pastDeadline(s, d.id);
      expect(s.processExpiry(), 1);

      expect(req(s, pending.id).status, PickupRequestStatus.expired);
      final closed = req(s, scheduled.id);
      expect(closed.status, PickupRequestStatus.expired);
      expect(closed.decisionReason, contains('released'));
      expect(closed.expiredAt, isNotNull);
      expect(req(s, collected.id).status, PickupRequestStatus.collected);
      // Part was collected, the rest released: collection is closed.
      final after = don(s, d.id);
      expect(after.status, DonationStatus.collected);
      expect(s.quantitiesFor(after).reserved, 0);
      expect(s.notificationsFor('ngo-1').first.type, 'pickupExpired');
      expect(s.notificationsFor('ngo-2').first.type, 'requestExpired');
      expect(s.notificationsFor('admin-1').first.type, 'pickupExpired');
      expect(s.notificationsFor('donor-1').first.type, 'donationExpired');
      // History only grows; each change has a reason and the system actor.
      expect(s.history.length, historyBefore + 3);
      final expiredPickup = s.history.firstWhere(
        (h) => h.requestId == scheduled.id && h.eventType == 'pickupExpired',
      );
      expect(expiredPickup.requestFromStatus, 'Scheduled');
      expect(expiredPickup.requestToStatus, 'Expired');
      expect(expiredPickup.actorName, 'FoodLink');
      expect(expiredPickup.reason, isNotEmpty);
      // No new requests; distribution of collected food continues.
      await asNgo(s, 'hope');
      expect(() => s.requestPickup(d.id, quantity: 1), throwsStateError);
      await asNgo(s, 'cityfood');
      s.markRequestDelivered(collected.id, distributedQuantity: 4);
      expect(don(s, d.id).status, DonationStatus.completed);
      expect(s.processExpiry(), 0);
    });

    test('a disputed pickup is left for the administrator', () {
      final s = testState();
      loginAsSampleDonor(s);
      s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The NGO asked for more than agreed.',
        requestId: 'req-3',
      );
      pastDeadline(s, 'don-3');
      s.processExpiry();
      expect(req(s, 'req-3').status, PickupRequestStatus.disputed);
      expect(don(s, 'don-3').expiredAt, isNotNull);
    });

    testWidgets('expiry runs when the app starts and when it resumes', (
      tester,
    ) async {
      final s = testState();
      pastDeadline(s, 'don-1');
      await tester.pumpWidget(FoodLinkApp(state: s));
      await tester.pumpAndSettle();
      expect(don(s, 'don-1').status, DonationStatus.expired);
      expect(req(s, 'req-1').status, PickupRequestStatus.expired);

      pastDeadline(s, 'don-2');
      expect(don(s, 'don-2').status, DonationStatus.available);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(don(s, 'don-2').status, DonationStatus.expired);
    });
  });

  // ------------------------------------------------------------------
  group('Task 5 — stored SRS statuses (FR-38, FR-39, DEC-12)', () {
    test('prototype records migrate onto §6.2 / §6.3 statuses', () {
      expect(DonationStatusX.parse('requested'), DonationStatus.available);
      expect(DonationStatusX.parse('delivered'), DonationStatus.completed);
      expect(DonationStatusX.parse('removed'), DonationStatus.cancelled);
      expect(
        DonationStatusX.parse('partiallyReserved'),
        DonationStatus.partiallyReserved,
      );
      final s = testState();
      final oldDonation = don(s, 'don-2').toMap()
        ..['status'] = 'available'
        ..['underReview'] = true;
      final hidden = DonationModel.fromMap(oldDonation);
      expect(hidden.status, DonationStatus.underReview);
      expect(hidden.statusBeforeReview, DonationStatus.available);

      final base = req(s, 'req-3').toMap();
      PickupRequestStatus migrate(Map<String, dynamic> extra) =>
          PickupRequestModel.fromMap({...base, ...extra}).status;
      expect(
        migrate({'status': 'approved', 'pickupInstructions': 'Gate 2'}),
        PickupRequestStatus.scheduled,
      );
      expect(
        migrate({
          'status': 'approved',
          'collectedAt': DateTime(2026).millisecondsSinceEpoch,
        }),
        PickupRequestStatus.collected,
      );
      expect(
        migrate({
          'status': 'approved',
          'deliveredAt': DateTime(2026).millisecondsSinceEpoch,
        }),
        PickupRequestStatus.delivered,
      );
      expect(
        migrate({
          'status': 'cancelled',
          'expiredAt': DateTime(2026).millisecondsSinceEpoch,
        }),
        PickupRequestStatus.expired,
      );
    });

    test('transition tables: terminal states are final, Delivered needs '
        'Collected', () {
      for (final terminal in [
        PickupRequestStatus.delivered,
        PickupRequestStatus.rejected,
        PickupRequestStatus.cancelled,
        PickupRequestStatus.expired,
      ]) {
        expect(requestTransitions[terminal], isEmpty);
      }
      expect(
        requestTransitions[PickupRequestStatus.scheduled],
        isNot(contains(PickupRequestStatus.delivered)),
      );
      expect(
        requestTransitions[PickupRequestStatus.pending],
        isNot(contains(PickupRequestStatus.collected)),
      );
      expect(donationTransitions[DonationStatus.completed], isEmpty);
      expect(
        donationTransitions[DonationStatus.draft],
        isNot(contains(DonationStatus.reserved)),
      );
      // Through the workflow: a rejected request cannot be approved.
      final s = testState();
      loginAsSampleDonor(s);
      s.rejectRequest('req-1', reason: 'Too far');
      expect(() => s.approveRequest('req-1'), throwsStateError);
      expect(req(s, 'req-1').status, PickupRequestStatus.rejected);
    });

    test('divisible donation: partially reserved → partially collected '
        '→ completed, each request separate', () async {
      final s = testState();
      final d = listing(s, quantity: 10);
      final a = await ask(s, 'community', d.id, 4);
      final b = await ask(s, 'hope', d.id, 6);
      expect(don(s, d.id).status, DonationStatus.available);
      s.approveRequest(a.id);
      expect(don(s, d.id).status, DonationStatus.partiallyReserved);
      s.approveRequest(b.id);
      expect(don(s, d.id).status, DonationStatus.reserved);
      await collectWithCode(s, a.id);
      expect(don(s, d.id).status, DonationStatus.partiallyCollected);
      expect(req(s, b.id).status, PickupRequestStatus.approved);
      await collectWithCode(s, b.id);
      expect(don(s, d.id).status, DonationStatus.collected);
      s.markRequestDelivered(b.id, distributedQuantity: 6);
      expect(don(s, d.id).status, DonationStatus.collected);
      await asNgo(s, 'community');
      s.markRequestDelivered(a.id, distributedQuantity: 4);
      expect(don(s, d.id).status, DonationStatus.completed);
      expect(req(s, a.id).status, PickupRequestStatus.delivered);
      // Every stored change is in the history with both status pairs.
      final trail = s.history.where((h) => h.donationId == d.id).toList();
      expect(
        trail.map((h) => h.toStatus),
        containsAllInOrder([
          'Available',
          'Partially reserved',
          'Reserved',
          'Partially collected',
          'Collected',
          'Completed',
        ]),
      );
      for (final h in trail.where((h) => h.requestId.isNotEmpty)) {
        expect(h.requestToStatus, isNotEmpty, reason: h.eventType);
      }
    });

    test(
      'drafts are invisible to NGOs until published (and re-checked)',
      () async {
        final s = testState();
        final d = listing(s, publish: false);
        expect(don(s, d.id).status, DonationStatus.draft);
        expect(s.history.last.eventType, 'draftSaved');
        await asNgo(s, 'community');
        expect(s.ngoAvailableDonations.any((x) => x.id == d.id), isFalse);
        expect(() => s.requestPickup(d.id, quantity: 1), throwsStateError);
        await asNgo(s, 'hope');
        expect(() => s.publishDonation(d.id), throwsStateError);
        asDonor(s);
        // The pickup window passed while it was a draft: publishing fails.
        s.donationRepository.update(
          don(s, d.id).copyWith(
            pickupEnd: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        );
        expect(() => s.publishDonation(d.id), throwsArgumentError);
        s.donationRepository.update(
          don(
            s,
            d.id,
          ).copyWith(pickupEnd: DateTime.now().add(const Duration(hours: 4))),
        );
        s.publishDonation(d.id);
        expect(don(s, d.id).status, DonationStatus.available);
        expect(s.history.last.fromStatus, 'Draft');
        expect(() => s.publishDonation(d.id), throwsStateError);
        await asNgo(s, 'community');
        expect(s.ngoAvailableDonations.any((x) => x.id == d.id), isTrue);
      },
    );

    test('dispute: participants report, request is Disputed, admin '
        'resolves or cancels with a reason; history is preserved', () async {
      final s = testState();
      await loginCity(s);
      final before = s.history.length;
      final issue = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The donor changed the address at the last minute.',
        requestId: 'req-3',
      );
      final disputed = req(s, 'req-3');
      expect(disputed.status, PickupRequestStatus.disputed);
      expect(disputed.statusBeforeDispute, PickupRequestStatus.scheduled);
      expect(s.notificationsFor('donor-1').first.type, 'disputeOpened');
      // Paused: no collection, cancellation or no-show while disputed.
      expect(
        () => s.markRequestCollected('req-3', pickupCode: disputed.pickupCode),
        throwsStateError,
      );
      asDonor(s);
      expect(
        () => s.cancelApprovedPickup('req-3', reason: 'Enough of this'),
        throwsStateError,
      );
      // Admin cancels the pickup as the resolution.
      loginAsSampleAdmin(s);
      expect(
        () => s.resolveIssue(issue.id, resolution: ''),
        throwsArgumentError,
      );
      s.resolveIssue(
        issue.id,
        resolution: 'Both agreed the pickup should not go ahead.',
        cancelPickup: true,
      );
      final after = req(s, 'req-3');
      expect(after.status, PickupRequestStatus.cancelled);
      expect(
        after.decisionReason,
        'Both agreed the pickup should not go ahead.',
      );
      expect(don(s, 'don-3').status, DonationStatus.available);
      final resolved = s.history.last;
      expect(resolved.eventType, 'disputeResolved');
      expect(resolved.requestFromStatus, 'Disputed');
      expect(resolved.requestToStatus, 'Cancelled');
      expect(resolved.reason, contains('Both agreed'));
      // Original events kept; nothing removed.
      expect(s.history.length, before + 2);
      expect(
        s.history.any(
          (h) => h.requestId == 'req-3' && h.eventType == 'disputeOpened',
        ),
        isTrue,
      );
      expect(s.notificationsFor('ngo-3').first.type, 'issueUpdated');
    });

    test('dismissing a dispute lets the pickup continue', () {
      final s = testState();
      loginAsSampleDonor(s);
      final issue = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'Not sure the NGO will come on time.',
        requestId: 'req-3',
      );
      loginAsSampleAdmin(s);
      s.dismissIssue(issue.id, reason: 'No problem found with the pickup.');
      expect(req(s, 'req-3').status, PickupRequestStatus.scheduled);
      expect(req(s, 'req-3').statusBeforeDispute, isNull);
      // cancelPickup is refused for a report that is not a dispute.
      final other = () {
        loginAsSampleDonor(s);
        return s.submitIssueReport(
          category: IssueCategory.donation,
          description: 'Question about my own listing.',
          donationId: 'don-2',
        );
      }();
      loginAsSampleAdmin(s);
      expect(
        () => s.resolveIssue(
          other.id,
          resolution: 'Answered by phone.',
          cancelPickup: true,
        ),
        throwsStateError,
      );
    });

    test('hide / restore uses Under Review and returns to the real status', () {
      final s = testState();
      loginAsSampleAdmin(s);
      s.hideDonation('don-1', reason: 'Reported as duplicate');
      expect(don(s, 'don-1').status, DonationStatus.underReview);
      asDonor(s);
      expect(() => s.approveRequest('req-1'), throwsStateError);
      loginAsSampleAdmin(s);
      s.restoreDonation('don-1', reason: 'Checked, not a duplicate');
      expect(don(s, 'don-1').status, DonationStatus.available);
      final h = s.history.last;
      expect(h.fromStatus, 'Under review');
      expect(h.toStatus, 'Available');
    });

    testWidgets('draft: details show the notice and Publish works', (
      tester,
    ) async {
      final s = testState();
      final d = listing(s, publish: false);
      await pumpScreen(
        tester,
        DonationDetailsScreen(donationId: d.id, state: s),
      );
      expect(find.text(DonorStrings.draftNoticeTitle), findsOneWidget);
      expect(find.text('Draft'), findsWidgets);
      await tester.tap(find.text(DonorStrings.publishDraft));
      await tester.pumpAndSettle();
      expect(don(s, d.id).status, DonationStatus.available);
      expect(find.text(DonorStrings.draftPublished), findsOneWidget);
      expect(find.text(DonorStrings.draftNoticeTitle), findsNothing);
    });

    testWidgets('add form offers "Save as draft" next to Create', (
      tester,
    ) async {
      final s = testState();
      loginAsSampleDonor(s);
      await pumpScreen(tester, AddDonationScreen(state: s));
      expect(find.text(DonorStrings.saveDraft), findsOneWidget);
      expect(find.text('Create Donation'), findsOneWidget);
      // Drafts are validated too: an empty form is refused.
      await tester.tap(find.text(DonorStrings.saveDraft));
      await tester.pumpAndSettle();
      expect(find.text('Please check the highlighted fields.'), findsOneWidget);
      expect(
        s.myDonations.where((x) => x.status == DonationStatus.draft),
        isEmpty,
      );
    });

    testWidgets('donor card disables Cancel after the scheduled time '
        '(DEC-04)', (tester) async {
      final s = testState();
      loginAsSampleDonor(s);
      s.requestRepository.update(
        req(s, 'req-3').copyWith(
          confirmedPickupTime: DateTime.now().subtract(
            const Duration(minutes: 5),
          ),
        ),
      );
      await pumpScreen(
        tester,
        DonationDetailsScreen(donationId: 'don-3', state: s),
      );
      expect(find.text(DonorStrings.cancelCutoffPassed), findsOneWidget);
      final cancel = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, DonorStrings.pickupCancelAction),
      );
      expect(cancel.onPressed, isNull);
    });

    testWidgets('NGO collection waits for the donor to schedule', (
      tester,
    ) async {
      final s = testState();
      final d = listing(s);
      final r = await ask(s, 'community', d.id, 3);
      s.approveRequest(r.id);
      await asNgo(s, 'community');
      await pumpScreen(tester, NgoCollectionScreen(requestId: r.id, state: s));
      expect(find.text(NgoStrings.notScheduledTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('pickup-code-field')), findsNothing);
    });

    testWidgets('admin issue screen offers "Resolve and cancel pickup"', (
      tester,
    ) async {
      final s = testState();
      loginAsSampleDonor(s);
      final issue = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'Quantity collected did not match.',
        requestId: 'req-3',
      );
      loginAsSampleAdmin(s);
      await pumpScreen(
        tester,
        AdminIssueDetailsScreen(issueId: issue.id, state: s),
      );
      expect(find.text(AdminStrings.disputeTitle), findsOneWidget);
      await tester.tap(find.text(AdminStrings.resolveCancelPickup));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        'Pickup cancelled after speaking to both parties.',
      );
      await tester.tap(find.text(AdminStrings.resolveCancelConfirm));
      await tester.pumpAndSettle();
      expect(req(s, 'req-3').status, PickupRequestStatus.cancelled);
      expect(find.text(AdminStrings.resolveCancelDone), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

Future<void> loginCity(DonorState s) => asNgo(s, 'cityfood');
