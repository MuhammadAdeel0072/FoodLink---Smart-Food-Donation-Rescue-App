import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/issue_report_model.dart';
import 'package:foodlink/models/ngo_request_stage.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/handover.dart';
import 'support/test_auth.dart';

import 'support/attachments.dart';

/// NGO workflows added in the SRS v2.0 NGO module: organisation profile
/// (FR-20), verification (FR-21 – FR-25, BR-04, TC-02, TC-03, TC-19),
/// collection refusal (FR-49), collection and distribution outcomes
/// (FR-43, FR-50 – FR-52, BR-11, BR-12, TC-13 – TC-15), issue reports
/// (FR-60), impact and history (FR-52, FR-53).

const _food = FoodInfo(
  foodTypeState: 'Cooked, still warm',
  storageMethod: 'Room temperature',
  packagingCondition: 'Sealed containers',
);

// DEC-19: a document is a validated local file, never just a name.
final _registrationCertificate = verificationDoc('registration.pdf');

/// Registers and signs in a new NGO with a complete organisation profile.
Future<UserModel> registerNgo(
  DonorState s, {
  String email = 'new.ngo@foodlink.test',
}) async {
  await s.auth.register(
    name: 'New Hope Kitchen',
    email: email,
    phone: '03001234567',
    password: 'password123',
    role: UserRole.ngo,
  );
  return s.updateNgoOrganizationProfile(
    name: 'New Hope Kitchen',
    contactPerson: 'Sara Ali',
    officialEmail: 'office@newhope.test',
    phone: '03001234567',
    address: '12 Street, Sector G-9',
    generalArea: 'G-9, Islamabad',
    serviceArea: 'Islamabad',
    description: 'Community kitchen serving families.',
  );
}

void submit(DonorState s) => s.submitVerification(
  registrationNumber: 'REG-2026-11',
  registeringAuthority: 'SECP',
  documents: [_registrationCertificate],
);

/// Donor creates a listing; returns its id. Leaves the donor signed in.
String createListing(
  DonorState s, {
  double quantity = 10,
  bool divisible = true,
  String name = 'Veg Biryani',
}) {
  s.auth.loginAsSampleDonor();
  final now = DateTime.now();
  return s
      .createDonation(
        foodName: name,
        category: 'Cooked Food',
        quantity: quantity,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(minutes: 30)),
        pickupEnd: now.add(const Duration(hours: 4)),
        pickupArea: 'G-9 Markaz, Islamabad',
        divisible: divisible,
        foodInfo: _food,
        declarationAccepted: true,
      )
      .id;
}

/// Sample NGO (demo-verified) requests, donor approves; returns request.
PickupRequestModel approvedRequest(
  DonorState s,
  String donationId, {
  double quantity = 4,
}) {
  s.auth.loginAsSampleNgo();
  final r = s.requestPickup(donationId, quantity: quantity);
  s.auth.loginAsSampleDonor();
  s.approveRequest(r.id);
  s.auth.loginAsSampleNgo();
  return s.requestRepository.getById(r.id)!;
}

/// Approved, then scheduled by the donor (DEC-03): code issued.
Future<PickupRequestModel> scheduledRequest(
  DonorState s,
  String donationId, {
  double quantity = 4,
}) async {
  final r = approvedRequest(s, donationId, quantity: quantity);
  return scheduleAsDonor(s, r.id);
}

void main() {
  group('Organisation profile (FR-20)', () {
    test('saves every field and marks the profile complete', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      expect(ngo.contactPerson, 'Sara Ali');
      expect(ngo.officialEmail, 'office@newhope.test');
      expect(ngo.serviceArea, 'Islamabad');
      expect(s.isNgoProfileComplete(ngo), isTrue);
      expect(s.ngoProfileCompletion(ngo), 1.0);
    });

    test('rejects a missing field and an invalid official email', () async {
      final s = testState();
      await registerNgo(s);
      expect(
        () => s.updateNgoOrganizationProfile(
          name: 'X',
          contactPerson: '',
          officialEmail: 'office@newhope.test',
          phone: '03001234567',
          address: 'a',
          generalArea: 'b',
          serviceArea: 'c',
          description: 'd',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.updateNgoOrganizationProfile(
          name: 'X',
          contactPerson: 'Sara',
          officialEmail: 'not-an-email',
          phone: '03001234567',
          address: 'a',
          generalArea: 'b',
          serviceArea: 'c',
          description: 'd',
        ),
        throwsArgumentError,
      );
    });

    test('a donor cannot update an NGO organisation profile', () {
      final s = testState()..auth.loginAsSampleDonor();
      expect(
        () => s.updateNgoOrganizationProfile(
          name: 'X',
          contactPerson: 'Y',
          officialEmail: 'a@b.co',
          phone: '03001234567',
          address: 'a',
          generalArea: 'b',
          serviceArea: 'c',
          description: 'd',
        ),
        throwsStateError,
      );
    });
  });

  group('Verification (FR-21 – FR-25, BR-04)', () {
    test('a new NGO starts as Draft and cannot request (TC-03)', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      expect(ngo.verificationStatus, NgoVerificationStatus.notSubmitted);
      expect(s.myNgoRequestBlockedReason, isNotNull);
      expect(() => s.requestPickup('don-2', quantity: 1), throwsStateError);
      expect(s.requestRepository.getByNgo(ngo.id), isEmpty);
    });

    test('draft keeps input without submitting', () async {
      final s = testState();
      await registerNgo(s);
      s.saveVerificationDraft(registrationNumber: 'REG-1');
      expect(s.myVerification!.registrationNumber, 'REG-1');
      expect(
        s.currentDonor!.verificationStatus,
        NgoVerificationStatus.notSubmitted,
      );
    });

    test('submission validates the required information', () async {
      final s = testState();
      await registerNgo(s);
      expect(
        () => s.submitVerification(
          registrationNumber: 'R',
          registeringAuthority: 'SECP',
          documents: [_registrationCertificate],
        ),
        throwsArgumentError,
      );
      expect(
        () => s.submitVerification(
          registrationNumber: 'REG-2026-11',
          registeringAuthority: 'SECP',
          documents: const [],
        ),
        throwsArgumentError,
      );
      expect(
        s.currentDonor!.verificationStatus,
        NgoVerificationStatus.notSubmitted,
      );
    });

    test('submit moves to Pending review, notifies admins, records audit', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      submit(s);
      expect(s.currentDonor!.verificationStatus, NgoVerificationStatus.pending);
      expect(() => submit(s), throwsStateError);
      expect(() => s.requestPickup('don-2', quantity: 1), throwsStateError);
      final adminNotes = s.notificationsFor('admin-1');
      expect(
        adminNotes.where((n) => n.type == 'verificationSubmitted'),
        hasLength(1),
      );
      // FR-59: no registration data in the notification text.
      expect(adminNotes.first.body.contains('REG-2026-11'), isFalse);
      s.auth.loginAsSampleAdmin();
      expect(s.verificationQueue.map((u) => u.id), contains(ngo.id));
      expect(s.verificationHistory(ngo.id), hasLength(1));
    });

    test('an NGO can never verify itself (TC-02)', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      submit(s);
      expect(
        () => s.reviewNgoVerification(
          ngo.id,
          decision: NgoVerificationStatus.verified,
        ),
        throwsStateError,
      );
      expect(
        s.userById(ngo.id)!.verificationStatus,
        NgoVerificationStatus.pending,
      );
    });

    test('rejection with reason; NGO sees it and resubmits (FR-25, TC-19)', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      submit(s);
      s.auth.loginAsSampleAdmin();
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
        reason: 'Certificate unreadable',
      );
      final record = s.verificationFor(ngo.id)!;
      expect(record.decisionReason, 'Certificate unreadable');
      expect(record.reviewerName, 'FoodLink Administrator');
      expect(record.reviewedAt, isNotNull);
      await s.auth.login(email: 'new.ngo@foodlink.test', password: 'password123');
      expect(
        s.currentDonor!.verificationStatus,
        NgoVerificationStatus.rejected,
      );
      expect(() => s.requestPickup('don-2', quantity: 1), throwsStateError);
      expect(
        s.myNotifications.any((n) => n.type == 'verificationDecision'),
        isTrue,
      );
      submit(s);
      expect(s.myVerification!.submissionCount, 2);
      expect(s.currentDonor!.verificationStatus, NgoVerificationStatus.pending);
    });

    test('approved NGO can request; suspended verification blocks again', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      submit(s);
      s.auth.loginAsSampleAdmin();
      s.reviewNgoVerification(ngo.id, decision: NgoVerificationStatus.verified);
      // Phase 3 (FR-03): pickup requests need a verified email, so
      // the NGO completes the verification round trip before
      // requesting — the verification itself stays separate from the
      // admin's NGO approval above.
      await verifyTestEmail(s, 'new.ngo@foodlink.test');
      await s.auth.login(email: 'new.ngo@foodlink.test', password: 'password123');
      expect(s.myNgoRequestBlockedReason, isNull);
      final r = s.requestPickup('don-2', quantity: 1);
      expect(r.status, PickupRequestStatus.pending);
      s.auth.loginAsSampleAdmin();
      s.reviewNgoVerification(
        ngo.id,
        decision: NgoVerificationStatus.suspended,
        reason: 'Verification concerns',
      );
      expect(
        s.userById(ngo.id)!.verificationStatus,
        NgoVerificationStatus.suspended,
      );
      // The donor cannot approve a request from a suspended NGO (BR-04).
      s.auth.loginAsSampleDonor();
      expect(() => s.approveRequest(r.id), throwsStateError);
    });

    test('verification record is private to the NGO and admins (NFR-03)', () async {
      final s = testState();
      final ngo = await registerNgo(s);
      submit(s);
      s.auth.loginAsSampleDonor();
      expect(s.verificationFor(ngo.id), isNull);
      s.auth.loginAsSampleNgo();
      expect(s.verificationFor(ngo.id), isNull);
      await s.auth.logout();
      expect(s.verificationFor(ngo.id), isNull);
      s.auth.loginAsSampleAdmin();
      expect(s.verificationFor(ngo.id), isNotNull);
    });
  });

  group('Collection and distribution (FR-43, FR-49 – FR-52)', () {
    test('cannot deliver before collecting (BR-11, TC-13)', () {
      final s = testState();
      final id = createListing(s);
      final r = approvedRequest(s, id);
      expect(() => s.markRequestDelivered(r.id), throwsStateError);
    });

    test('collected quantity cannot exceed the approved quantity (TC-14)', () async {
      final s = testState();
      final id = createListing(s);
      final r = await scheduledRequest(s, id, quantity: 4);
      expect(
        () => s.markRequestCollected(
          r.id,
          actualQuantity: 5,
          pickupCode: r.pickupCode,
        ),
        throwsArgumentError,
      );
      s.markRequestCollected(r.id, actualQuantity: 3, pickupCode: r.pickupCode);
      final after = s.requestRepository.getById(r.id)!;
      expect(after.collectedQuantity, 3);
      expect(s.requestStage(after), NgoRequestStage.collected);
      // The donor sees the collected quantity and is notified.
      expect(s.notificationsFor('donor-1').first.type, 'donationCollected');
    });

    test('distribution validates distributed + remaining (FR-51, TC-15)', () async {
      final s = testState();
      final id = createListing(s);
      final r = await scheduledRequest(s, id, quantity: 4);
      await collectWithCode(s, r.id, actualQuantity: 4);
      expect(
        () => s.markRequestDelivered(r.id, distributedQuantity: 5),
        throwsArgumentError,
      );
      // Not fully distributed without an exception reason.
      expect(
        () => s.markRequestDelivered(r.id, distributedQuantity: 3),
        throwsArgumentError,
      );
      expect(
        () => s.markRequestDelivered(
          r.id,
          distributedQuantity: 3,
          remainingQuantity: 2,
          exception: DistributionException.spoiled,
        ),
        throwsArgumentError,
      );
      s.markRequestDelivered(
        r.id,
        distributedQuantity: 3,
        remainingQuantity: 1,
        exception: DistributionException.spoiled,
        beneficiaryCount: 12,
      );
      final after = s.requestRepository.getById(r.id)!;
      expect(after.distributedQuantity, 3);
      expect(after.remainingAfterDistribution, 1);
      expect(after.distributionException, DistributionException.spoiled);
      expect(after.beneficiaryCount, 12);
      final impact = s.ngoImpact;
      expect(impact.distributions, 1);
      expect(impact.peopleServed, 12);
      expect(impact.distributedByUnit['portions'], 3);
    });

    test(
      'refusal at collection needs a reason and notifies donor and admin',
      () async {
        final s = testState();
        final id = createListing(s);
        final r = await scheduledRequest(s, id);
        expect(
          () => s.refuseAtCollection(
            r.id,
            reason: CollectionRejectionReason.other,
          ),
          throwsArgumentError,
        );
        s.refuseAtCollection(
          r.id,
          reason: CollectionRejectionReason.values.first,
          note: 'Containers were open',
        );
        final after = s.requestRepository.getById(r.id)!;
        expect(after.isRefusedAtCollection, isTrue);
        expect(() => s.markRequestCollected(r.id), throwsStateError);
        expect(
          s
              .notificationsFor('donor-1')
              .any((n) => n.type == 'collectionRefused'),
          isTrue,
        );
        expect(
          s
              .notificationsFor('admin-1')
              .any((n) => n.type == 'collectionRefused'),
          isTrue,
        );
      },
    );

    test('another NGO cannot record collection on my request (TC-17)', () async {
      final s = testState();
      final id = createListing(s);
      final r = approvedRequest(s, id);
      await s.auth.login(email: 'community@foodlink.demo', password: 'demo1234');
      expect(() => s.markRequestCollected(r.id), throwsStateError);
      expect(
        () => s.refuseAtCollection(
          r.id,
          reason: CollectionRejectionReason.values.first,
        ),
        throwsStateError,
      );
    });
  });

  group('Divisible allocation across NGOs (FR-34, FR-36, BR-06)', () {
    test('two NGOs share a divisible donation within its quantity', () async {
      final s = testState();
      final id = createListing(s, quantity: 10);
      s.auth.loginAsSampleNgo();
      final a = s.requestPickup(id, quantity: 6);
      await s.auth.login(email: 'community@foodlink.demo', password: 'demo1234');
      final b = s.requestPickup(id, quantity: 6);
      s.auth.loginAsSampleDonor();
      s.approveRequest(a.id);
      // 6 + 6 > 10: the second approval is refused without side effects.
      expect(() => s.approveRequest(b.id), throwsStateError);
      final d = s.donationRepository.getById(id)!;
      expect(s.remainingQuantity(d), 4);
      expect(
        s.requestRepository.getById(b.id)!.status,
        PickupRequestStatus.pending,
      );
    });
  });

  group('Issue reports (FR-60)', () {
    test('NGO reports a pickup it took part in; admins are alerted', () {
      final s = testState();
      final id = createListing(s);
      final r = approvedRequest(s, id);
      final report = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The donor was not at the address.',
        requestId: r.id,
      );
      expect(report.relatedDonationId, id);
      expect(report.status, IssueStatus.open);
      expect(s.myIssueReports, hasLength(1));
      expect(
        s.notificationsFor('admin-1').any((n) => n.type == 'issueReported'),
        isTrue,
      );
      // Open transaction report = disputed pickup (§6.2, derived).
      expect(s.isDisputed(s.requestRepository.getById(r.id)!), isTrue);
    });

    test('cannot report a pickup the user did not take part in', () async {
      final s = testState();
      final id = createListing(s);
      final r = approvedRequest(s, id);
      await s.auth.login(email: 'community@foodlink.demo', password: 'demo1234');
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.transaction,
          description: 'Something went wrong here.',
          requestId: r.id,
        ),
        throwsStateError,
      );
    });

    test('donor can report too; short descriptions are refused', () {
      final s = testState()..auth.loginAsSampleDonor();
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.account,
          description: 'short',
        ),
        throwsArgumentError,
      );
      s.submitIssueReport(
        category: IssueCategory.account,
        description: 'I cannot change my phone number.',
      );
      expect(s.myIssueReports.single.reporterRole, 'Donor');
    });

    test('non-admins cannot list every report', () {
      final s = testState()..auth.loginAsSampleNgo();
      expect(() => s.allIssueReports, throwsStateError);
    });
  });

  group('History (FR-53)', () {
    test('delivered request appears in NGO history with a timeline', () async {
      final s = testState();
      final id = createListing(s);
      final r = approvedRequest(s, id);
      await collectWithCode(s, r.id);
      s.markRequestDelivered(r.id);
      final history = s.ngoHistory(stage: NgoRequestStage.delivered);
      expect(history.map((h) => h.id), contains(r.id));
      final timeline = s.requestTimeline(r.id);
      expect(
        timeline.map((h) => h.eventType),
        containsAllInOrder([
          'requestApproved',
          'donationCollected',
          'donationDelivered',
        ]),
      );
      // Divisible listing of 10: 4 went to this NGO, 6 stay open.
      final d = s.donationRepository.getById(id)!;
      expect(s.remainingQuantity(d), 6);
      // SRS §6.3: some allocated quantity collected, the rest still open.
      expect(d.status, DonationStatus.partiallyCollected);
      expect(d.isEligible, isTrue);
    });
  });
}
