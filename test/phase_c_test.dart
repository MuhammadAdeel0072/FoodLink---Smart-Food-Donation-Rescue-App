import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/core/strings/account_strings.dart';
import 'package:foodlink/core/strings/issue_strings.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/issue_report_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/repositories/auth_repository.dart';
import 'package:foodlink/screens/admin/admin_issue_screens.dart';
import 'package:foodlink/screens/admin/admin_user_details_screen.dart';
import 'package:foodlink/screens/auth_screen.dart';
import 'package:foodlink/screens/demo_preview_screen.dart';
import 'package:foodlink/screens/donor/donation_details_screen.dart';
import 'package:foodlink/screens/donor/donor_profile_screen.dart';
import 'package:foodlink/screens/donor/edit_profile_screen.dart';
import 'package:foodlink/screens/donor/request_details_screen.dart';
import 'package:foodlink/screens/issues/issue_report_screens.dart';
import 'package:foodlink/screens/ngo/ngo_profile_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Phase C: donor issue reporting (FR-60, FR-61), profile editing (FR-06,
/// FR-20, FR-04), registration errors (FR-01, FR-09), the separate demo
/// preview (DEC-18 interim) and the smaller workflow fixes found in the
/// audit.

const _food = FoodInfo(
  foodTypeState: 'Cooked, warm',
  storageMethod: 'Insulated containers',
  packagingCondition: 'Sealed',
);

DonationModel don(DonorState s, String id) => s.donationRepository.getById(id)!;
PickupRequestModel req(DonorState s, String id) =>
    s.requestRepository.getById(id)!;

void asDonor(DonorState s) => s.auth.loginAsSampleDonor();
Future<void> asNgo(DonorState s, String who) async {
  await s.auth.login(email: '$who@foodlink.demo', password: 'demo1234');
}

DonationModel listing(DonorState s, {bool publish = true}) {
  final now = DateTime.now();
  return s.createDonation(
    foodName: 'Vegetable Rice',
    category: 'Cooked Food',
    quantity: 10,
    unit: 'portions',
    safeUseDeadline: now.add(const Duration(days: 1)),
    pickupStart: now.add(const Duration(minutes: 10)),
    pickupEnd: now.add(const Duration(hours: 5)),
    pickupArea: 'F-8 Markaz, Islamabad',
    divisible: true,
    foodInfo: _food,
    declarationAccepted: true,
    publish: publish,
  );
}

/// A second, registered donor with one listing of their own.
Future<DonationModel> otherDonorListing(DonorState s) async {
  await s.auth.register(
    name: 'Other Donor',
    email: 'other.donor@foodlink.test',
    phone: '03001112233',
    password: 'secret12',
  );
  return listing(s);
}

Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

Finder fieldText(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(EditableText),
);

void main() {
  // ------------------------------------------------------------------
  group('Task 1 — donor issue reporting (FR-60, FR-61)', () {
    test('a donor reports their own donation; everything is recorded', () {
      final s = testState()..auth.loginAsSampleDonor();
      final before = DateTime.now();
      final r = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'The listing shows the wrong pickup area.',
        donationId: 'don-2',
      );
      expect(r.id, isNotEmpty);
      expect(r.reference, matches(RegExp(r'^RPT-\d{4,}$')));
      expect(r.reporterId, 'donor-1');
      expect(r.reporterRole, 'Donor');
      expect(r.category, IssueCategory.donation);
      expect(r.relatedDonationId, 'don-2');
      expect(r.relatedRequestId, isEmpty);
      expect(r.description, 'The listing shows the wrong pickup area.');
      expect(r.createdAt.isBefore(before), isFalse);
      expect(r.status, IssueStatus.open);
      expect(r.opensDispute, isFalse);
      // A second report gets a different ID and reference.
      final r2 = s.submitIssueReport(
        category: IssueCategory.account,
        description: 'Please check my account details.',
      );
      expect(r2.id, isNot(r.id));
      expect(r2.reference, isNot(r.reference));
      expect(s.myIssueReports.map((x) => x.id), [r2.id, r.id]);
      expect(
        s.notificationsFor('admin-1').where((n) => n.type == 'issueReported'),
        hasLength(2),
      );
      // FR-59: report text is not copied into notifications.
      for (final n in s.notificationsFor('admin-1')) {
        expect(n.body, isNot(contains('wrong pickup area')));
      }
    });

    test('required fields are validated and nothing is stored', () async {
      final s = testState()..auth.loginAsSampleDonor();
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.account,
          description: '  short  ',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.donation,
          description: 'Something is wrong with a donation.',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.transaction,
          description: 'Something is wrong with a pickup.',
        ),
        throwsArgumentError,
      );
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.account,
          description: 'x' * 1001,
        ),
        throwsArgumentError,
      );
      expect(s.myIssueReports, isEmpty);
      // Signed out: no report at all.
      await s.auth.logout();
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.account,
          description: 'Please check my account details.',
        ),
        throwsStateError,
      );
    });

    test('ownership: only own donations and own pickups can be reported', () async {
      final s = testState();
      final foreign = await otherDonorListing(s);
      asDonor(s);
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.donation,
          description: 'This listing looks suspicious to me.',
          donationId: foreign.id,
        ),
        throwsStateError,
      );
      // An NGO cannot report a draft it can never see.
      final draft = listing(s, publish: false);
      await asNgo(s, 'community');
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.donation,
          description: 'This listing looks suspicious to me.',
          donationId: draft.id,
        ),
        throwsStateError,
      );
      // …but can report a listing it can browse.
      final ok = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'The photos do not match the description.',
        donationId: foreign.id,
      );
      expect(ok.relatedDonationId, foreign.id);
      // A pickup the NGO did not take part in.
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.transaction,
          description: 'The donor was not at the address.',
          requestId: 'req-3',
        ),
        throwsStateError,
      );
      expect(s.myIssueReports, hasLength(1));
    });

    test('an account report drops any related records passed by mistake', () {
      final s = testState()..auth.loginAsSampleDonor();
      final r = s.submitIssueReport(
        category: IssueCategory.account,
        description: 'I cannot change my phone number.',
        donationId: 'don-2',
        requestId: 'req-3',
      );
      expect(r.relatedDonationId, isEmpty);
      expect(r.relatedRequestId, isEmpty);
      // Not a transaction report: the pickup is not disputed.
      expect(req(s, 'req-3').status, PickupRequestStatus.scheduled);
    });

    test('a resent identical report is refused (TC-21)', () {
      final s = testState()..auth.loginAsSampleDonor();
      s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'The listing shows the wrong pickup area.',
        donationId: 'don-2',
      );
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.donation,
          description: 'The listing shows the wrong pickup area.',
          donationId: 'don-2',
        ),
        throwsStateError,
      );
      expect(s.myIssueReports, hasLength(1));
    });

    test('reports are private to the reporter and administrators', () async {
      final s = testState()..auth.loginAsSampleDonor();
      final r = s.submitIssueReport(
        category: IssueCategory.account,
        description: 'Please check my account details.',
      );
      expect(s.issueById(r.id), isNotNull);
      await asNgo(s, 'cityfood');
      expect(s.issueById(r.id), isNull);
      expect(s.myIssueReports, isEmpty);
      expect(() => s.allIssueReports, throwsStateError);
      expect(
        () => s.resolveIssue(r.id, resolution: 'Done by me'),
        throwsStateError,
      );
      await s.auth.register(
        name: 'Another Donor',
        email: 'another@foodlink.test',
        phone: '',
        password: 'secret12',
      );
      expect(s.issueById(r.id), isNull);
      expect(() => s.startIssueReview(r.id), throwsStateError);
      s.auth.loginAsSampleAdmin();
      expect(s.issueById(r.id)!.reporterId, 'donor-1');
    });

    test('status updates reach the reporter; notes stay internal', () {
      final s = testState()..auth.loginAsSampleDonor();
      final r = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'The listing shows the wrong pickup area.',
        donationId: 'don-2',
      );
      s.auth.loginAsSampleAdmin();
      s.startIssueReview(r.id);
      s.addIssueNote(r.id, 'Internal: phoned the donor.');
      s.resolveIssue(r.id, resolution: 'Area corrected with the donor.');
      asDonor(s);
      final seen = s.issueById(r.id)!;
      expect(seen.status, IssueStatus.resolved);
      expect(seen.resolution, 'Area corrected with the donor.');
      expect(seen.statusTimeline.map((e) => e.toStatus), [
        IssueStatus.inReview,
        IssueStatus.resolved,
      ]);
      expect(
        seen.statusTimeline.any((e) => e.text.contains('Internal')),
        isFalse,
      );
      expect(s.myNotifications.first.type, 'issueUpdated');
    });

    test('a complaint is not a dispute: only a transaction report '
        'disputes a pickup, and only it can cancel the pickup', () {
      final s = testState()..auth.loginAsSampleDonor();
      final complaint = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'The NGO volunteer was rude at the door.',
        requestId: 'req-3',
      );
      expect(complaint.opensDispute, isFalse);
      expect(req(s, 'req-3').status, PickupRequestStatus.scheduled);
      final dispute = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The NGO asked for more than agreed.',
        requestId: 'req-3',
      );
      expect(dispute.opensDispute, isTrue);
      expect(req(s, 'req-3').status, PickupRequestStatus.disputed);
      s.auth.loginAsSampleAdmin();
      // Bug fixed in Phase C: this used to close the complaint and
      // silently leave the pickup disputed.
      expect(
        () => s.resolveIssue(
          complaint.id,
          resolution: 'Spoke to the NGO.',
          cancelPickup: true,
        ),
        throwsStateError,
      );
      expect(s.issueById(complaint.id)!.status, IssueStatus.open);
      s.resolveIssue(complaint.id, resolution: 'Spoke to the NGO.');
      // Closing the complaint does not end the dispute.
      expect(req(s, 'req-3').status, PickupRequestStatus.disputed);
      s.resolveIssue(
        dispute.id,
        resolution: 'Both agreed to cancel.',
        cancelPickup: true,
      );
      expect(req(s, 'req-3').status, PickupRequestStatus.cancelled);
    });

    testWidgets('donor reports from donation details: confirmation, '
        'My reports and details', (tester) async {
      final s = testState()..auth.loginAsSampleDonor();
      await pumpScreen(
        tester,
        DonationDetailsScreen(donationId: 'don-2', state: s),
      );
      await tester.tap(find.byTooltip(IssueStrings.reportIssue));
      await tester.pumpAndSettle();
      // The donation is preselected under "Donation issue".
      expect(find.text(IssueStrings.relatedDonation), findsOneWidget);
      expect(find.textContaining(don(s, 'don-2').foodName), findsWidgets);
      // Validation beside the field; nothing sent.
      await tester.tap(find.text(IssueStrings.submit));
      await tester.pumpAndSettle();
      expect(find.text(IssueStrings.describeTooShort), findsOneWidget);
      expect(s.myIssueReports, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('issue-description-field')),
        'The pickup area on this listing is wrong.',
      );
      await tester.tap(find.text(IssueStrings.submit));
      await tester.pumpAndSettle();
      final report = s.myIssueReports.single;
      expect(find.text(IssueStrings.submittedTitle), findsOneWidget);
      expect(find.textContaining(report.reference), findsOneWidget);
      await tester.tap(find.text(IssueStrings.viewMyReports));
      await tester.pumpAndSettle();
      expect(find.text(IssueStrings.myReports), findsOneWidget);
      expect(
        find.textContaining('pickup area on this listing'),
        findsOneWidget,
      );
      expect(find.textContaining(report.reference), findsOneWidget);
      await tester.tap(find.textContaining('pickup area on this listing'));
      await tester.pumpAndSettle();
      expect(find.text(IssueStrings.reportDetails), findsOneWidget);
      expect(find.text('Reference ${report.reference}'), findsOneWidget);
      expect(find.text(IssueStrings.awaitingOutcome), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('choosing a category asks for the related record; a '
        'pickup report warns that it disputes the pickup', (tester) async {
      final s = testState()..auth.loginAsSampleDonor();
      await pumpScreen(tester, ReportIssueScreen(state: s));
      await tester.tap(find.text('Donation issue'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('issue-description-field')),
        'Something is wrong with one of my listings.',
      );
      await tester.tap(find.text(IssueStrings.submit));
      await tester.pumpAndSettle();
      expect(find.text(IssueStrings.chooseDonation), findsOneWidget);
      expect(s.myIssueReports, isEmpty);
      // The description is kept after the failed attempt.
      expect(
        find.text('Something is wrong with one of my listings.'),
        findsOneWidget,
      );
      await pumpScreen(
        tester,
        ReportIssueScreen(state: s, initialRequestId: 'req-3'),
      );
      expect(find.text(IssueStrings.disputeWarningTitle), findsOneWidget);
      // A pending request cannot be disputed: no warning.
      await pumpScreen(
        tester,
        ReportIssueScreen(state: s, initialRequestId: 'req-1'),
      );
      expect(find.text(IssueStrings.disputeWarningTitle), findsNothing);
    });

    testWidgets('request details has the report action; another user\'s '
        'report is not shown', (tester) async {
      final s = testState()..auth.loginAsSampleDonor();
      await pumpScreen(
        tester,
        RequestDetailsScreen(requestId: 'req-3', state: s),
      );
      expect(find.byTooltip(IssueStrings.reportIssue), findsOneWidget);
      final r = s.submitIssueReport(
        category: IssueCategory.account,
        description: 'Please check my account details.',
      );
      await asNgo(s, 'community');
      await pumpScreen(
        tester,
        IssueReportDetailsScreen(reportId: r.id, state: s),
      );
      expect(find.text(IssueStrings.notFoundTitle), findsOneWidget);
      expect(find.textContaining('account details'), findsNothing);
    });

    testWidgets('admin: the cancel-pickup action appears only on the '
        'report behind the dispute', (tester) async {
      final s = testState()..auth.loginAsSampleDonor();
      final complaint = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'The NGO volunteer was rude at the door.',
        requestId: 'req-3',
      );
      final dispute = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The NGO asked for more than agreed.',
        requestId: 'req-3',
      );
      s.auth.loginAsSampleAdmin();
      await pumpScreen(
        tester,
        AdminIssueDetailsScreen(issueId: complaint.id, state: s),
      );
      expect(find.text('Resolve and cancel pickup'), findsNothing);
      expect(find.textContaining(complaint.reference), findsOneWidget);
      await pumpScreen(
        tester,
        AdminIssueDetailsScreen(issueId: dispute.id, state: s),
      );
      expect(find.text('Resolve and cancel pickup'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------
  group('Task 2 — profile editing (FR-06, FR-20, FR-04)', () {
    test('donor updates name, phone and type; history without the number', () {
      final s = testState()..auth.loginAsSampleDonor();
      final updated = s.updateDonorProfile(
        name: '  Adeel K.  ',
        phone: '0345-7654321',
        donorType: 'Bakery',
      );
      expect(updated.name, 'Adeel K.');
      expect(updated.phone, '0345-7654321');
      expect(updated.donorType, 'Bakery');
      expect(s.currentDonor!.donorType, 'Bakery');
      // Protected fields are unchanged.
      expect(updated.id, 'donor-1');
      expect(updated.email, 'adeel@foodlink.demo');
      expect(updated.role, 'Donor');
      expect(updated.status, AccountStatus.active);
      expect(updated.isSampleAccount, isTrue);
      final h = s.history.last;
      expect(h.eventType, 'profileUpdated');
      expect(h.description, contains('phone number changed'));
      expect(h.description, isNot(contains('7654321')));
      s.auth.loginAsSampleAdmin();
      expect(
        s.auditFor('donor-1').map((e) => e.action),
        contains('profileUpdated'),
      );
    });

    test('invalid input is refused with the field and nothing changes', () {
      final s = testState()..auth.loginAsSampleDonor();
      final before = s.currentDonor!;
      expect(
        () => s.updateDonorProfile(name: ' ', phone: ''),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.name,
          ),
        ),
      );
      expect(
        () => s.updateDonorProfile(name: 'Adeel', phone: '12'),
        throwsA(
          isA<AccountFieldError>().having(
            (e) => e.field,
            'field',
            AccountField.phone,
          ),
        ),
      );
      expect(
        () => s.updateDonorProfile(name: 'A' * 81, phone: ''),
        throwsArgumentError,
      );
      expect(
        () => s.updateDonorProfile(
          name: 'Adeel',
          phone: '',
          donorType: 'Administrator',
        ),
        throwsArgumentError,
      );
      final after = s.currentDonor!;
      expect(after.name, before.name);
      expect(after.phone, before.phone);
      expect(after.donorType, before.donorType);
    });

    test('only the signed-in donor edits a donor profile, and only their '
        'own', () async {
      final s = testState();
      await s.auth.logout();
      expect(
        () => s.updateDonorProfile(name: 'Nobody', phone: ''),
        throwsStateError,
      );
      await asNgo(s, 'community');
      expect(
        () => s.updateDonorProfile(name: 'Not a donor', phone: ''),
        throwsStateError,
      );
      s.auth.loginAsSampleAdmin();
      expect(
        () => s.updateDonorProfile(name: 'Admin as donor', phone: ''),
        throwsStateError,
      );
      // A donor's update never touches any other account.
      final others = {
        for (final u in s.auth.users)
          if (u.id != 'donor-1') u.id: u.toMap(),
      };
      asDonor(s);
      s.updateDonorProfile(name: 'Adeel Changed', phone: '');
      for (final u in s.auth.users.where((u) => u.id != 'donor-1')) {
        expect(u.toMap(), others[u.id]);
      }
    });

    test('NGO edits keep verification; identity changes alert admins', () async {
      final s = testState();
      await asNgo(s, 'community');
      UserModel save({String name = 'Community Kitchen', String about = ''}) =>
          s.updateNgoOrganizationProfile(
            name: name,
            contactPerson: 'Sana Iqbal',
            officialEmail: 'community@foodlink.demo',
            phone: '0301-1111111',
            address: 'Demo address, G-9 Markaz, Islamabad',
            generalArea: 'G-9, Islamabad',
            serviceArea: 'Families in G-9 and G-10',
            description: about.isEmpty ? 'Hot meals for families.' : about,
          );
      int adminAlerts() => s
          .notificationsFor('admin-1')
          .where((n) => n.type == 'ngoProfileChanged')
          .length;
      save(about: 'Hot meals for families, every evening.');
      expect(adminAlerts(), 0);
      final renamed = save(name: 'Community Kitchen Trust');
      expect(renamed.verificationStatus, NgoVerificationStatus.verified);
      expect(renamed.verificationIsDemo, isTrue);
      expect(renamed.role, 'NGO');
      expect(renamed.email, 'community@foodlink.demo');
      expect(adminAlerts(), 1);
      expect(s.history.last.description, contains('organisation name'));
      expect(s.history.last.description, isNot(contains('0301')));
      // An unverified NGO cannot become verified by editing.
      final s2 = testState();
      await s2.auth.register(
        name: 'New Trust',
        email: 'newtrust@foodlink.test',
        phone: '03001234567',
        password: 'password123',
        role: UserRole.ngo,
      );
      final edited = s2.updateNgoOrganizationProfile(
        name: 'Verified Trust (official)',
        contactPerson: 'Hina Shah',
        officialEmail: 'info@newtrust.test',
        phone: '03001234567',
        address: '7 Park Road',
        generalArea: 'F-8, Islamabad',
        serviceArea: 'Islamabad',
        description: 'Feeding programme for schools.',
      );
      expect(edited.verificationStatus, NgoVerificationStatus.notSubmitted);
      expect(s2.myNgoRequestBlockedReason, isNotNull);
      // No admin alert for an NGO that has not submitted yet.
      s2.auth.loginAsSampleAdmin();
      expect(
        s2.myNotifications.where((n) => n.type == 'ngoProfileChanged'),
        isEmpty,
      );
    });

    test('copyWith cannot turn a registered account into a sample one', () async {
      final s = testState();
      final user = await s.auth.register(
        name: 'Real Person',
        email: 'real@foodlink.test',
        phone: '',
        password: 'secret12',
      );
      expect(user.isSampleAccount, isFalse);
      expect(user.copyWith(name: 'Renamed').isSampleAccount, isFalse);
      expect(UserModel.fromMap(user.toMap()).isSampleAccount, isFalse);
    });

    testWidgets('donor edit: errors beside the field, input kept, saved '
        'values shown', (tester) async {
      final s = testState()..auth.loginAsSampleDonor();
      await pumpScreen(tester, DonorProfileScreen(state: s));
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      // Protected fields are visible but not editable.
      expect(find.text(AccountStrings.emailLocked), findsOneWidget);
      expect(find.text(AccountStrings.roleLocked), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('profile-phone-field')),
        '12',
      );
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(s.currentDonor!.phone, '0300-1234567');
      await tester.enterText(
        find.byKey(const ValueKey('profile-phone-field')),
        '0345-1112223',
      );
      await tester.tap(find.text('Restaurant'));
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Profile updated.'), findsOneWidget);
      expect(s.currentDonor!.phone, '0345-1112223');
      expect(s.currentDonor!.donorType, 'Restaurant');
      expect(find.text('0345-1112223'), findsWidgets);
    });

    testWidgets('donor edit: cancelling with changes asks; discarding '
        'saves nothing', (tester) async {
      final s = testState()..auth.loginAsSampleDonor();
      await pumpScreen(tester, DonorProfileScreen(state: s));
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('profile-name-field')),
        'Someone Else',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text(AccountStrings.discardTitle), findsOneWidget);
      await tester.tap(find.text(AccountStrings.keepEditing));
      await tester.pumpAndSettle();
      expect(find.text('Someone Else'), findsOneWidget);
      // The system back gesture asks too.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(AccountStrings.discardTitle), findsOneWidget);
      await tester.tap(find.text(AccountStrings.discard));
      await tester.pumpAndSettle();
      expect(find.byType(EditProfileScreen), findsNothing);
      expect(s.currentDonor!.name, 'Adeel Khan');
      expect(find.text('Profile updated.'), findsNothing);
      // Without changes, Cancel simply leaves.
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text(AccountStrings.discardTitle), findsNothing);
      expect(find.byType(EditProfileScreen), findsNothing);
    });

    testWidgets('NGO edit shows the protected verification status', (
      tester,
    ) async {
      final s = testState();
      await asNgo(s, 'community');
      await pumpScreen(tester, NgoEditProfileScreen(state: s));
      expect(find.text('Verified (demo)'), findsOneWidget);
      expect(find.text('community@foodlink.demo'), findsWidgets);
      expect(
        find.textContaining(AccountStrings.ngoVerificationKept),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'NGO name'),
        'Renamed Kitchen',
      );
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AccountStrings.discard));
      await tester.pumpAndSettle();
      expect(s.currentDonor!.name, 'Community Kitchen');
    });
  });

  // ------------------------------------------------------------------
  group('Task 3 — registration errors (FR-01, FR-09)', () {
    Future<AccountField?> fieldOf(Future<UserModel> Function() f) async {
      try {
        await f();
      } on AccountFieldError catch (e) {
        return e.field;
      }
      return null;
    }

    test('valid donor and NGO registrations', () async {
      final s = testState(seed: false);
      final d = await s.auth.register(
        name: 'Sara Ahmed',
        email: '  Sara@Example.COM ',
        phone: '',
        password: 'secret12',
      );
      expect(d.role, 'Donor');
      expect(d.email, 'sara@example.com');
      expect(d.isSampleAccount, isFalse);
      final n = await s.auth.register(
        name: 'Helping Hands',
        email: 'hands@example.org',
        phone: '0300-1234567',
        password: 'longpass1',
        role: UserRole.ngo,
      );
      expect(n.role, 'NGO');
      expect(n.verificationStatus, NgoVerificationStatus.notSubmitted);
      expect(n.id, isNot(d.id));
    });

    test('each invalid field is named; nothing is created', () async {
      final s = testState(seed: false);
      final users = s.auth.users.length;
      Future<UserModel> reg({
        String name = 'Sara Ahmed',
        String email = 'sara@example.com',
        String phone = '',
        String password = 'secret12',
        UserRole role = UserRole.donor,
      }) => s.auth.register(
        name: name,
        email: email,
        phone: phone,
        password: password,
        role: role,
      );
      expect(await fieldOf(() => reg(name: '')), AccountField.name);
      expect(await fieldOf(() => reg(name: 'A')), AccountField.name);
      expect(await fieldOf(() => reg(name: 'A' * 81)), AccountField.name);
      expect(await fieldOf(() => reg(email: '')), AccountField.email);
      expect(await fieldOf(() => reg(email: 'sara@')), AccountField.email);
      expect(await fieldOf(() => reg(phone: '12345')), AccountField.phone);
      expect(await fieldOf(() => reg(password: '')), AccountField.password);
      expect(await fieldOf(() => reg(password: 'abc12')), AccountField.password);
      expect(await fieldOf(() => reg(password: 'abcdefgh')), AccountField.password);
      expect(await fieldOf(() => reg(password: '12345678')), AccountField.password);
      expect(await fieldOf(() => reg(password: ' secret12')), AccountField.password);
      // NGO-specific: the phone is required and the password longer.
      expect(
        await fieldOf(() => reg(role: UserRole.ngo, password: 'longpass1')),
        AccountField.phone,
      );
      expect(
        await fieldOf(
          () => reg(
            role: UserRole.ngo,
            phone: '0300-1234567',
            password: 'short12',
          ),
        ),
        AccountField.password,
      );
      expect(s.auth.users.length, users);
      expect(s.currentDonor, isNull);
    });

    test('a duplicate email is refused without revealing the account', () async {
      final s = testState();
      await s.auth.logout();
      final before = s.auth.users.length;
      try {
        await s.auth.register(
          name: 'Copy Cat',
          email: 'ADEEL@foodlink.demo',
          phone: '',
          password: 'secret12',
        );
        fail('Duplicate email was accepted.');
      } on AccountFieldError catch (e) {
        expect(e.field, AccountField.email);
        expect(e.message, AuthRepository.duplicateEmailMessage);
        expect(e.message, isNot(contains('Adeel')));
        expect(e.message, isNot(contains('Donor')));
      }
      expect(s.auth.users.length, before);
      expect(s.currentDonor, isNull);
    });

    test('two registrations in the same instant get different IDs', () async {
      final s = testState(seed: false);
      final ids = <String>{};
      for (var i = 0; i < 5; i++) {
        ids.add(
          (await s.auth.register(
            name: 'Donor $i',
            email: 'd$i@example.com',
            phone: '',
            password: 'secret12',
          ))
              .id,
        );
      }
      expect(ids, hasLength(5));
    });

    testWidgets('sign-up shows errors beside fields and keeps the input', (
      tester,
    ) async {
      final s = testState();
      await s.auth.logout();
      await pumpScreen(
        tester,
        AuthScreen(role: 'Donor', isSignup: true, state: s),
      );
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your full name.'), findsOneWidget);
      expect(find.text('Email is required.'), findsOneWidget);
      expect(find.text('Please enter your password.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('signup-name-field')),
        'Copy Cat',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup-phone-field')),
        '123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-email-field')),
        'adeel@foodlink.demo',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password-field')),
        'password',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup-confirm-field')),
        'different',
      );
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      expect(
        find.text('Password must include at least one letter and one number.'),
        findsOneWidget,
      );
      expect(
        find.text('Passwords do not match. Please re-enter them.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup-phone-field')),
        '',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password-field')),
        'secret12',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup-confirm-field')),
        'secret12',
      );
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      // The repository's duplicate check is shown beside the email.
      expect(
        find.text(AuthRepository.duplicateEmailMessage),
        findsOneWidget,
      );
      expect(find.text('Copy Cat'), findsOneWidget);
      expect(s.currentDonor, isNull);
      expect(s.auth.users.where((u) => u.name == 'Copy Cat'), isEmpty);
      // Editing the email clears the server error.
      await tester.enterText(
        find.byKey(const ValueKey('auth-email-field')),
        'copycat@example.com',
      );
      await tester.pump();
      expect(
        find.text(AuthRepository.duplicateEmailMessage),
        findsNothing,
      );
    });

    testWidgets('NGO sign-up asks for the organisation name and phone', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        AuthScreen(role: 'NGO', isSignup: true, state: testState()),
      );
      expect(find.text('Organisation name'), findsOneWidget);
      expect(find.text('Organisation phone'), findsOneWidget);
      expect(find.textContaining('At least 8 characters'), findsOneWidget);
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your organisation name.'), findsOneWidget);
      expect(find.text('Phone number is required.'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------
  group('Task 4 — demo preview separate from login (DEC-18 interim)', () {
    test('each role opens its sample account, marked as a demo session', () async {
      final s = testState();
      for (final role in ['Donor', 'NGO', 'Admin']) {
        final user = await s.startDemoPreview(role);
        expect(user.role, role);
        expect(user.isSampleAccount, isTrue);
        expect(s.isDemoSession, isTrue);
      }
      await expectLater(s.startDemoPreview('Guest'), throwsArgumentError);
      // A registered account is never a demo session.
      await s.auth.register(
        name: 'Real Donor',
        email: 'real@foodlink.test',
        phone: '',
        password: 'secret12',
      );
      expect(s.isDemoSession, isFalse);
    });

    test('the preview replaces a real session and changes no account', () async {
      final s = testState();
      final real = await s.auth.register(
        name: 'Real Donor',
        email: 'real@foodlink.test',
        phone: '',
        password: 'secret12',
      );
      final before = [for (final u in s.auth.users) u.toMap()];
      await s.startDemoPreview('NGO');
      expect(s.currentDonor!.id, isNot(real.id));
      expect([for (final u in s.auth.users) u.toMap()], before);
    });

    test('demo sessions keep every role and suspension check', () async {
      final s = testState();
      await s.startDemoPreview('Donor');
      expect(
        () => s.suspendUser('ngo-1', reason: 'Trying from a demo donor'),
        throwsStateError,
      );
      expect(() => s.requestPickup('don-2', quantity: 1), throwsStateError);
      await s.startDemoPreview('NGO');
      expect(() => s.approveRequest('req-1'), throwsStateError);
      // A suspended sample account cannot be previewed.
      await s.startDemoPreview('Admin');
      s.suspendUser('ngo-iqtedar', reason: 'Checking the demo rules');
      await expectLater(s.startDemoPreview('NGO'), throwsStateError);
      expect(s.currentDonor, isNull);
    });

    test('sample NGOs are never shown as genuinely verified', () {
      final s = testState();
      final sampleNgos = s.auth.users.where(
        (u) => u.role == 'NGO' && u.isSampleAccount,
      );
      expect(sampleNgos, isNotEmpty);
      for (final ngo in sampleNgos) {
        if (ngo.verificationStatus == NgoVerificationStatus.verified) {
          expect(ngo.verificationIsDemo, isTrue, reason: ngo.name);
          expect(s.ngoVerificationLabel(ngo.id), endsWith('(demo)'));
        }
      }
      // Every seeded account is flagged as sample data.
      expect(s.auth.users.every((u) => u.isSampleAccount), isTrue);
    });

    testWidgets('the Demo preview screen is labelled and opens a banner '
        'dashboard', (tester) async {
      final s = testState();
      await pumpScreen(tester, DemoPreviewScreen(state: s));
      expect(find.text(AccountStrings.demoPreviewTitle), findsOneWidget);
      expect(find.textContaining('fictional sample data'), findsOneWidget);
      expect(find.textContaining('Verified (demo)'), findsWidgets);
      await tester.tap(find.text(AccountStrings.demoAsDonor));
      await tester.pumpAndSettle();
      expect(s.currentDonor!.id, 'donor-1');
      expect(s.isDemoSession, isTrue);
    });

    testWidgets('login form has no demo shortcut or credentials', (
      tester,
    ) async {
      await pumpScreen(tester, AuthScreen(state: testState()));
      expect(find.text('View Demo'), findsNothing);
      expect(find.text('Demo accounts'), findsNothing);
      expect(find.textContaining('demo1234'), findsNothing);
      expect(find.textContaining('Admin@12345'), findsNothing);
      expect(find.text(AccountStrings.prototypeAuthNote), findsOneWidget);
    });

    testWidgets('admins see sample accounts labelled as such', (tester) async {
      final s = testState()..auth.loginAsSampleAdmin();
      await pumpScreen(
        tester,
        AdminUserDetailsScreen(userId: 'ngo-1', state: s),
      );
      expect(find.text(AccountStrings.sampleAccountLabel), findsOneWidget);
      final real = testState();
      await real.auth.register(
        name: 'Real Donor',
        email: 'real@foodlink.test',
        phone: '',
        password: 'secret12',
      );
      final id = real.currentDonor!.id;
      real.auth.loginAsSampleAdmin();
      await pumpScreen(tester, AdminUserDetailsScreen(userId: id, state: real));
      expect(find.text(AccountStrings.sampleAccountLabel), findsNothing);
    });

    testWidgets('NGO profile shows the sample-account chip', (tester) async {
      final s = testState();
      await asNgo(s, 'community');
      await pumpScreen(tester, NgoProfileScreen(state: s));
      expect(find.text(AccountStrings.sampleAccountLabel), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------
  group('Task 5 — smaller workflow gaps', () {
    test('admin account creation validates like registration', () async {
      final s = testState()..auth.loginAsSampleAdmin();
      final before = s.auth.users.length;
      for (final bad in [
        () => s.createAdminAccount(
          fullName: 'New Admin',
          email: 'not-an-email',
          phone: '0300-1234567',
          password: 'AdminPass1',
        ),
        () => s.createAdminAccount(
          fullName: 'New Admin',
          email: 'new.admin@foodlink.test',
          phone: '12',
          password: 'AdminPass1',
        ),
        () => s.createAdminAccount(
          fullName: 'New Admin',
          email: 'new.admin@foodlink.test',
          phone: '0300-1234567',
          password: 'onlyletters',
        ),
      ]) {
        await expectLater(bad(), throwsArgumentError);
      }
      expect(s.auth.users.length, before);
      await s.createAdminAccount(
        fullName: 'New Admin',
        email: 'new.admin@foodlink.test',
        phone: '0300-1234567',
        password: 'AdminPass1',
      );
      await s.createAdminAccount(
        fullName: 'Second Admin',
        email: 'second.admin@foodlink.test',
        phone: '0300-1234568',
        password: 'AdminPass1',
      );
      final ids = s.auth.users.where((u) => u.role == 'Admin').map((u) => u.id);
      expect(ids.toSet(), hasLength(3));
    });

    test(
      'the admin issue subtitle says "disputed" only for a real dispute',
      () {
        final s = testState()..auth.loginAsSampleDonor();
        // req-1 is Pending: a transaction report cannot dispute it.
        final r = s.submitIssueReport(
          category: IssueCategory.transaction,
          description: 'The NGO keeps messaging me about this request.',
          requestId: 'req-1',
        );
        expect(r.opensDispute, isFalse);
        expect(req(s, 'req-1').status, PickupRequestStatus.pending);
        expect(s.wouldOpenDispute('req-1'), isFalse);
        expect(s.wouldOpenDispute('req-3'), isTrue);
      },
    );
  });
}
