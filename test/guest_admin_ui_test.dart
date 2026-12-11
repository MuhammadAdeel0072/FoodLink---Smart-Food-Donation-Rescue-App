import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/core/strings/admin_strings.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/issue_report_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/admin/admin_donation_details_screen.dart';
import 'package:foodlink/screens/admin/admin_insight_screens.dart';
import 'package:foodlink/screens/admin/admin_issue_screens.dart';
import 'package:foodlink/screens/admin/admin_more_screen.dart';
import 'package:foodlink/screens/admin/admin_request_details_screen.dart';
import 'package:foodlink/screens/admin/admin_verification_screens.dart';
import 'package:foodlink/screens/donor/request_details_screen.dart';
import 'package:foodlink/screens/guest/guest_home_screen.dart';
import 'package:foodlink/screens/ngo/ngo_issue_report_screen.dart';
import 'package:foodlink/screens/ngo/ngo_request_details_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Guest experience (SRS FR-70 – FR-72, TC-06), Admin screens (FR-23,
/// FR-61, FR-62, FR-64 – FR-69) and one end-to-end cross-role workflow.

Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
  // Reset first so a previous Navigator stack is not reused.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

/// New NGO with a complete profile and a pending verification.
Future<UserModel> pendingNgo(DonorState s) async {
  await s.auth.register(
    name: 'Bright Futures Trust',
    email: 'bright@foodlink.test',
    phone: '03001234567',
    password: 'password123',
    role: UserRole.ngo,
  );
  final ngo = s.updateNgoOrganizationProfile(
    name: 'Bright Futures Trust',
    contactPerson: 'Hina Shah',
    officialEmail: 'info@bright.test',
    phone: '03001234567',
    address: '7 Park Road',
    generalArea: 'F-8, Islamabad',
    serviceArea: 'Islamabad',
    description: 'Feeding programme for schools.',
  );
  s.submitVerification(
    registrationNumber: 'REG-778',
    registeringAuthority: 'SECP',
    documents: [verificationDoc('cert.pdf')],
  );
  return ngo;
}

Future<void> enterReasonAndConfirm(
  WidgetTester tester,
  String reason,
  String confirm,
) async {
  await tester.enterText(
    find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
    reason,
  );
  await tester.tap(
    find.descendant(of: find.byType(Dialog), matching: find.text(confirm)),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Guest (FR-70 – FR-72)', () {
    testWidgets('welcome → explore as guest → sign-in gate → login', (
      tester,
    ) async {
      await tester.pumpWidget(const FoodLinkApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Explore as guest'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to FoodLink'), findsOneWidget);
      expect(find.text('Browsing as guest'), findsOneWidget);
      await tester.tap(find.text('Donations near you'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to continue'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('guest never sees donation, address or contact data (TC-06)', (
      tester,
    ) async {
      // The shared seeded state exists, but the guest area never reads it.
      await DonorState.instance.auth.logout();
      await pumpScreen(tester, const GuestHomeScreen());
      for (final tab in ['Home', 'How it works', 'Food safety', 'Join']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        for (final secret in [
          'Cooked Rice',
          'Fresh Bread',
          'F-7 Markaz',
          'G-9 Markaz',
          'adeel@foodlink.demo',
          '+923001112223',
        ]) {
          expect(find.textContaining(secret), findsNothing, reason: tab);
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('food-safety tab states FoodLink does not certify food', (
      tester,
    ) async {
      await pumpScreen(tester, const GuestHomeScreen());
      await tester.tap(find.text('Food safety').last);
      await tester.pumpAndSettle();
      expect(find.text('FoodLink does not certify food'), findsOneWidget);
      expect(find.text('Food-safety guidance'), findsOneWidget);
    });

    testWidgets('join tab opens donor and NGO registration, never admin', (
      tester,
    ) async {
      await pumpScreen(tester, const GuestHomeScreen());
      await tester.tap(find.text('Join').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Administrator accounts cannot be created'),
        findsOneWidget,
      );
      await tester.tap(find.text('Register as an NGO'));
      await tester.pumpAndSettle();
      expect(find.text('Sign Up'), findsOneWidget);
    });

    test('a signed-out user cannot act or read private records', () async {
      final s = testState();
      await s.auth.logout();
      final now = DateTime.now();
      expect(
        () => s.createDonation(
          foodName: 'Rice',
          category: 'Cooked Food',
          quantity: 1,
          unit: 'portions',
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now.add(const Duration(hours: 1)),
          pickupEnd: now.add(const Duration(hours: 2)),
          pickupArea: 'Area',
          divisible: false,
          foodInfo: const FoodInfo(
            foodTypeState: 'Cooked',
            storageMethod: 'Room temperature',
            packagingCondition: 'Sealed',
          ),
          declarationAccepted: true,
        ),
        throwsStateError,
      );
      expect(() => s.requestPickup('don-2', quantity: 1), throwsStateError);
      expect(() => s.approveRequest('req-1'), throwsStateError);
      expect(() => s.markRequestCollected('req-3'), throwsStateError);
      expect(
        () => s.submitIssueReport(
          category: IssueCategory.account,
          description: 'Guest trying to report.',
        ),
        throwsStateError,
      );
      expect(s.verificationFor('ngo-1'), isNull);
      expect(s.myNotifications, isEmpty);
      expect(s.myIssueReports, isEmpty);
    });
  });

  group('Admin screens', () {
    testWidgets('verification queue → review → approve (FR-23, TC-19)', (
      tester,
    ) async {
      final s = testState();
      final ngo = await pendingNgo(s);
      s.auth.loginAsSampleAdmin();
      await pumpScreen(tester, AdminVerificationQueueScreen(state: s));
      expect(find.text('Bright Futures Trust'), findsOneWidget);
      await tester.tap(find.text('Bright Futures Trust'));
      await tester.pumpAndSettle();
      expect(find.text('REG-778'), findsOneWidget);
      expect(find.text('Hina Shah'), findsOneWidget);
      // DEC-19: the reviewer sees the real file's name, type and size;
      // a PDF has no in-app viewer, and the screen says so.
      expect(
        find.textContaining('cert.pdf · PDF document · 200 KB'),
        findsOneWidget,
      );
      expect(find.text(AdminStrings.pdfNoPreview), findsOneWidget);
      await tester.ensureVisible(find.text('Approve verification'));
      await tester.tap(find.text('Approve verification'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(
        s.userById(ngo.id)!.verificationStatus,
        NgoVerificationStatus.verified,
      );
      expect(find.text('Verification approved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reject requires a reason in the dialog', (tester) async {
      final s = testState();
      final ngo = await pendingNgo(s);
      s.auth.loginAsSampleAdmin();
      await pumpScreen(
        tester,
        AdminVerificationReviewScreen(ngoId: ngo.id, state: s),
      );
      await tester.ensureVisible(find.text('Reject with reason'));
      await tester.tap(find.text('Reject with reason'));
      await tester.pumpAndSettle();
      // Confirm without a reason: the dialog stays and nothing changes.
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('Reject')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Please give a reason.'), findsOneWidget);
      expect(
        s.userById(ngo.id)!.verificationStatus,
        NgoVerificationStatus.pending,
      );
      await enterReasonAndConfirm(tester, 'Certificate unreadable', 'Reject');
      expect(
        s.userById(ngo.id)!.verificationStatus,
        NgoVerificationStatus.rejected,
      );
      expect(
        s.verificationFor(ngo.id)!.decisionReason,
        'Certificate unreadable',
      );
    });

    testWidgets('issue queue → details → resolve; reporter sees outcome', (
      tester,
    ) async {
      final s = testState()..auth.loginAsSampleDonor();
      s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The NGO arrived two hours late.',
        requestId: 'req-3',
      );
      s.auth.loginAsSampleAdmin();
      await pumpScreen(tester, AdminIssuesScreen(state: s));
      expect(find.text('The NGO arrived two hours late.'), findsOneWidget);
      await tester.tap(find.text('The NGO arrived two hours late.'));
      await tester.pumpAndSettle();
      expect(find.textContaining('disputed until resolved'), findsOneWidget);
      await tester.ensureVisible(find.text('Resolve'));
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();
      await enterReasonAndConfirm(
        tester,
        'Spoke to both parties; agreed new time.',
        'Resolve',
      );
      expect(find.text('Report resolved.'), findsOneWidget);
      s.auth.loginAsSampleDonor();
      await pumpScreen(tester, NgoIssueReportsScreen(state: s));
      expect(find.text('Administrator resolution'), findsOneWidget);
      expect(
        find.text('Spoke to both parties; agreed new time.'),
        findsOneWidget,
      );
    });

    testWidgets('hide a listing for review from donation details (FR-62)', (
      tester,
    ) async {
      final s = testState()..auth.loginAsSampleAdmin();
      await pumpScreen(
        tester,
        AdminDonationDetailsScreen(donationId: 'don-2', state: s),
      );
      await tester.ensureVisible(find.text('Hide for review'));
      await tester.tap(find.text('Hide for review'));
      await tester.pumpAndSettle();
      await enterReasonAndConfirm(
        tester,
        'Food description is unclear',
        'Hide listing',
      );
      expect(s.donationRepository.getById('don-2')!.underReview, isTrue);
      expect(find.text('Under review'), findsOneWidget);
      expect(find.text('Restore listing'), findsOneWidget);
    });

    testWidgets('request details show outcome but never pickup instructions', (
      tester,
    ) async {
      final s = testState()..auth.loginAsSampleAdmin();
      final req = s.requestRepository.getById('req-3')!;
      expect(req.status, PickupRequestStatus.scheduled);
      await pumpScreen(
        tester,
        AdminRequestDetailsScreen(requestId: 'req-3', state: s),
      );
      expect(find.text('Pickup and outcome'), findsOneWidget);
      if (req.pickupInstructions.isNotEmpty) {
        expect(find.textContaining(req.pickupInstructions), findsNothing);
      }
    });

    testWidgets('reports, audit log and notifications render real data', (
      tester,
    ) async {
      final s = testState()..auth.loginAsSampleAdmin();
      s.suspendUser('ngo-2', reason: 'Abusive behaviour reported');
      await pumpScreen(tester, AdminReportsScreen(state: s));
      expect(find.text('Impact'), findsOneWidget);
      await tester.tap(find.text('Last 7 days'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await pumpScreen(tester, AdminAuditLogScreen(state: s));
      expect(find.text('Account suspended'), findsWidgets);
      await tester.enterText(find.byType(TextField), 'abusive');
      await tester.pumpAndSettle();
      expect(find.text('Reason: Abusive behaviour reported'), findsOneWidget);

      await pumpScreen(tester, AdminNotificationsScreen(state: s));
      expect(tester.takeException(), isNull);
    });

    testWidgets('More tab links to every oversight screen', (tester) async {
      final s = testState()..auth.loginAsSampleAdmin();
      await pumpScreen(tester, AdminMoreScreen(state: s));
      for (final label in [
        'NGO Verification',
        'Issues & Complaints',
        'Notifications',
        'Reports & Impact',
        'Audit Log',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('Audit Log'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not tamper-proof'), findsOneWidget);
    });

    for (final size in const [Size(320, 640), Size(360, 740)]) {
      testWidgets('new screens have no layout errors at $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final s = testState();
        final ngo = await pendingNgo(s);
        s.auth.loginAsSampleDonor();
        s.submitIssueReport(
          category: IssueCategory.account,
          description: 'Please check my account details.',
        );
        s.auth.loginAsSampleAdmin();
        final issueId = s.adminIssues().first.id;
        for (final screen in <Widget>[
          const GuestHomeScreen(),
          AdminVerificationQueueScreen(state: s),
          AdminVerificationReviewScreen(ngoId: ngo.id, state: s),
          AdminIssuesScreen(state: s),
          AdminIssueDetailsScreen(issueId: issueId, state: s),
          AdminReportsScreen(state: s),
          AdminAuditLogScreen(state: s),
          AdminMoreScreen(state: s),
          AdminDonationDetailsScreen(donationId: 'don-1', state: s),
          AdminRequestDetailsScreen(requestId: 'req-3', state: s),
        ]) {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: MaterialApp(home: screen),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$screen');
        }
      });
    }
  });

  group('Disputes stay visible to participants (§6.4)', () {
    testWidgets('donor and NGO see the Disputed notice until resolved', (
      tester,
    ) async {
      final s = testState()..auth.loginAsSampleDonor();
      final report = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'Quantity collected did not match.',
        requestId: 'req-3',
      );
      await pumpScreen(
        tester,
        RequestDetailsScreen(requestId: 'req-3', state: s),
      );
      // DEC-12: stored Disputed status chip plus the explanatory notice.
      expect(find.text('Disputed'), findsOneWidget);
      expect(find.text('Pickup disputed'), findsOneWidget);
      await s.auth.login(email: 'cityfood@foodlink.demo', password: 'demo1234');
      await pumpScreen(
        tester,
        NgoRequestDetailsScreen(requestId: 'req-3', state: s),
      );
      expect(find.text('Disputed'), findsOneWidget);
      expect(find.text('Pickup disputed'), findsOneWidget);
      s.auth.loginAsSampleAdmin();
      s.resolveIssue(report.id, resolution: 'Quantities confirmed by both.');
      await s.auth.login(email: 'cityfood@foodlink.demo', password: 'demo1234');
      await pumpScreen(
        tester,
        NgoRequestDetailsScreen(requestId: 'req-3', state: s),
      );
      expect(find.text('Disputed'), findsNothing);
      expect(find.text('Pickup disputed'), findsNothing);
      // The pickup continues where the dispute interrupted it.
      expect(
        s.requestRepository.getById('req-3')!.status,
        PickupRequestStatus.scheduled,
      );
    });
  });

  group('Cross-role workflow (§6.1, workflows 1 – 7)', () {
    test('register NGO → verify → request → approve → schedule → '
        'reschedule → collect → distribute → admin sees it', () async {
      final s = testState();
      final ngo = await pendingNgo(s);

      // Workflow 6: admin verifies.
      s.auth.loginAsSampleAdmin();
      s.reviewNgoVerification(ngo.id, decision: NgoVerificationStatus.verified);

      // Phase 3 (FR-03): pickup requests need a verified email, so
      // the NGO completes the verification round trip before
      // requesting — separate from the admin's approval above.
      await verifyTestEmail(s, 'bright@foodlink.test');

      // Workflow 1: NGO requests part of a divisible listing (don-2 is
      // seeded single-lot, so the donor lists a divisible one).
      s.auth.loginAsSampleDonor();
      final now = DateTime.now();
      final donation = s.createDonation(
        foodName: 'Lentil Soup',
        category: 'Cooked Food',
        quantity: 20,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(minutes: 10)),
        pickupEnd: now.add(const Duration(hours: 5)),
        pickupArea: 'F-8 Markaz, Islamabad',
        divisible: true,
        foodInfo: const FoodInfo(
          foodTypeState: 'Cooked, hot',
          storageMethod: 'Insulated containers',
          packagingCondition: 'Sealed',
        ),
        declarationAccepted: true,
      );
      await s.auth.login(email: 'bright@foodlink.test', password: 'password123');
      expect(s.ngoAvailableDonations.map((d) => d.id), contains(donation.id));
      final request = s.requestPickup(
        donation.id,
        quantity: 12,
        proposedPickupTime: now.add(const Duration(hours: 1)),
      );
      // Workflow 2: a second NGO requests the rest.
      s.auth.loginAsSampleNgo();
      final second = s.requestPickup(donation.id, quantity: 8);

      // Donor approves both (12 + 8 = 20), schedules the first.
      s.auth.loginAsSampleDonor();
      expect(
        s.notificationsFor('donor-1').where((n) => n.type == 'requestReceived'),
        hasLength(greaterThanOrEqualTo(2)),
      );
      s.approveRequest(request.id);
      s.approveRequest(second.id);
      expect(
        s.remainingQuantity(s.donationRepository.getById(donation.id)!),
        0,
      );
      s.confirmPickup(
        request.id,
        pickupTime: now.add(const Duration(hours: 1)),
        instructions: 'Gate 2, ask for the manager.',
      );

      // Workflow 3: NGO sees private details, proposes a reschedule,
      // donor accepts.
      await s.auth.login(email: 'bright@foodlink.test', password: 'password123');
      final scheduled = s.requestRepository.getById(request.id)!;
      expect(scheduled.pickupInstructions, 'Gate 2, ask for the manager.');
      s.proposeReschedule(
        request.id,
        newTime: now.add(const Duration(hours: 2)),
        reason: 'Van delayed',
      );
      s.auth.loginAsSampleDonor();
      s.respondToReschedule(request.id, accept: true);
      expect(
        s.requestRepository.getById(request.id)!.confirmedPickupTime,
        isNotNull,
      );

      // Workflows 4 – 5: collection and distribution.
      await s.auth.login(email: 'bright@foodlink.test', password: 'password123');
      final atHandover = s.requestRepository.getById(request.id)!;
      expect(atHandover.status, PickupRequestStatus.scheduled);
      // DEC-03: the NGO enters the donor's one-time pickup code.
      s.markRequestCollected(
        request.id,
        actualQuantity: 12,
        pickupCode: atHandover.pickupCode,
      );
      s.markRequestDelivered(
        request.id,
        distributedQuantity: 10,
        remainingQuantity: 2,
        exception: DistributionException.retained,
        beneficiaryCount: 30,
      );

      // Donor sees collected and distributed quantities.
      s.auth.loginAsSampleDonor();
      final done = s.requestRepository.getById(request.id)!;
      expect(done.collectedQuantity, 12);
      expect(done.distributedQuantity, 10);
      expect(
        s.notificationsFor('donor-1').map((n) => n.type),
        containsAll(['donationCollected', 'donationDelivered']),
      );

      // Workflow 7: the NGO reports an issue, admin resolves it.
      await s.auth.login(email: 'bright@foodlink.test', password: 'password123');
      final issue = s.submitIssueReport(
        category: IssueCategory.donation,
        description: 'Two portions were spilled in transit.',
        donationId: donation.id,
      );
      s.auth.loginAsSampleAdmin();
      s.resolveIssue(issue.id, resolution: 'Recorded; no further action.');
      final report = s.platformReport();
      expect(report.peopleServed, greaterThanOrEqualTo(30));
      expect(report.issuesResolved, greaterThanOrEqualTo(1));
      expect(
        s.auditFor(request.id).map((e) => e.action),
        containsAllInOrder([
          'requestApproved',
          'donationCollected',
          'donationDelivered',
        ]),
      );
      // Privacy: pickup instructions never appear in any notification.
      for (final userId in ['donor-1', ngo.id, 'admin-1', 'ngo-iqtedar']) {
        for (final n in s.notificationsFor(userId)) {
          expect(n.body.contains('Gate 2'), isFalse);
        }
      }
    });
  });
}
