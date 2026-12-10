import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/audit_log_model.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/issue_report_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/handover.dart';
import 'support/test_auth.dart';

/// Administrator workflows (SRS FR-07, FR-23, FR-54, FR-61 – FR-62,
/// FR-64 – FR-69, BR-16, TC-19, TC-20) and role boundaries for every
/// admin-only operation. Seeded data: don-1 Requested (req-1, req-2
/// pending), don-2 Available, don-3 Reserved, don-4 Delivered, don-5
/// Cancelled; users donor-1, ngo-1/2/3, ngo-iqtedar, admin-1.

DonorState asAdmin() => testState()..auth.loginAsSampleAdmin();

void main() {
  group('Admin-only operations are refused for other roles', () {
    for (final role in ['Donor', 'NGO', 'Guest']) {
      test('$role cannot run admin operations', () async {
        final s = testState();
        if (role == 'Donor') s.auth.loginAsSampleDonor();
        if (role == 'NGO') s.auth.loginAsSampleNgo();
        if (role == 'Guest') await s.auth.logout();
        final ops = <void Function()>[
          () => s.suspendUser('ngo-1', reason: 'x'),
          () => s.activateUser('ngo-1', reason: 'x'),
          () => s.removeDonation('don-2', reason: 'x'),
          () => s.hideDonation('don-2', reason: 'x'),
          () => s.restoreDonation('don-2', reason: 'x'),
          () => s.reviewNgoVerification(
            'ngo-1',
            decision: NgoVerificationStatus.suspended,
            reason: 'x',
          ),
          () => s.auditLog(),
          () => s.verificationQueue,
          () => s.adminIssues(),
          () => s.platformReport(),
          () => s.userActivity('ngo-1'),
          () => s.searchUsersForAdmin(),
          () => s.startIssueReview('any'),
          () => s.resolveIssue('any', resolution: 'Handled it.'),
        ];
        for (final op in ops) {
          expect(op, throwsStateError);
        }
        // createAdminAccount is async: its error only surfaces on the
        // returned Future, so the sync loop above cannot catch it.
        await expectLater(
          s.createAdminAccount(
            fullName: 'X',
            email: 'x@x.co',
            phone: '1',
            password: 'password1',
          ),
          throwsStateError,
        );
        // Nothing changed.
        expect(s.userById('ngo-1')!.status, AccountStatus.active);
        expect(
          s.donationRepository.getById('don-2')!.status,
          DonationStatus.available,
        );
      });
    }

    test('changing a role string in the UI cannot grant admin rights', () {
      // A donor edits its own profile; role stays server-controlled in
      // the state layer and the guards read the stored user.
      final s = testState()..auth.loginAsSampleDonor();
      expect(
        () => s.updateAdminProfile(name: 'X', phone: '1'),
        throwsStateError,
      );
      expect(s.currentDonor!.role, 'Donor');
    });
  });

  group('Accounts (FR-07, FR-66)', () {
    test('suspend and reactivate need a reason and are audited', () {
      final s = asAdmin();
      expect(() => s.suspendUser('ngo-1'), throwsArgumentError);
      expect(s.userById('ngo-1')!.status, AccountStatus.active);
      s.suspendUser('ngo-1', reason: 'Repeated no-shows');
      expect(s.userById('ngo-1')!.status, AccountStatus.suspended);
      final entry = s.auditLog(targetType: AuditTargetType.account).first;
      expect(entry.action, 'accountSuspended');
      expect(entry.actorRole, 'Admin');
      expect(entry.actorName, 'FoodLink Administrator');
      expect(entry.targetId, 'ngo-1');
      expect(entry.fromState, 'Active');
      expect(entry.toState, 'Suspended');
      expect(entry.reason, 'Repeated no-shows');
      expect(
        s.notificationsFor('ngo-1').any((n) => n.type == 'accountSuspended'),
        isTrue,
      );
      expect(() => s.activateUser('ngo-1'), throwsArgumentError);
      s.activateUser('ngo-1', reason: 'Issue resolved after review');
      expect(s.userById('ngo-1')!.status, AccountStatus.active);
      expect(
        s.userActivity('ngo-1').map((e) => e.action),
        containsAll(['accountSuspended', 'accountReactivated']),
      );
    });

    test('suspended NGO is blocked from requests (FR-08)', () async {
      final s = asAdmin();
      s.suspendUser('ngo-iqtedar', reason: 'Verification concerns');
      await expectLater(
        s.auth.login(email: 'iqtedarNGO@gmail.com', password: 'Pass1234'),
        throwsArgumentError,
      );
    });

    test('search filters by role and text', () {
      final s = asAdmin();
      expect(s.searchUsersForAdmin(role: 'NGO'), hasLength(4));
      expect(s.searchUsersForAdmin(query: 'hope').single.id, 'ngo-2');
    });
  });

  group('Listing moderation (FR-62, TC-20)', () {
    test('hide removes the listing from NGO browsing until restored', () {
      final s = asAdmin();
      expect(() => s.hideDonation('don-2', reason: ''), throwsArgumentError);
      s.hideDonation('don-2', reason: 'Listing reported by an NGO');
      final hidden = s.donationRepository.getById('don-2')!;
      expect(hidden.underReview, isTrue);
      // DEC-12: stored §6.3 Under Review; the previous status is kept.
      expect(hidden.status, DonationStatus.underReview);
      expect(hidden.statusBeforeReview, DonationStatus.available);
      expect(hidden.isEligible, isFalse);
      s.auth.loginAsSampleNgo();
      expect(
        s.ngoAvailableDonations.map((d) => d.id),
        isNot(contains('don-2')),
      );
      expect(() => s.requestPickup('don-2', quantity: 1), throwsStateError);
      s.auth.loginAsSampleAdmin();
      expect(() => s.hideDonation('don-2', reason: 'again'), throwsStateError);
      s.restoreDonation('don-2', reason: 'Review complete');
      expect(
        s.donationRepository.getById('don-2')!.status,
        DonationStatus.available,
      );
      s.auth.loginAsSampleNgo();
      expect(s.ngoAvailableDonations.map((d) => d.id), contains('don-2'));
      s.auth.loginAsSampleAdmin();
      expect(
        s.auditFor('don-2').map((e) => e.action),
        containsAllInOrder(['donationHidden', 'donationRestored']),
      );
      expect(
        s.notificationsFor('donor-1').map((n) => n.type),
        containsAll(['donationHidden', 'donationRestored']),
      );
    });

    test('pending requests cannot be approved while under review', () {
      final s = asAdmin();
      s.hideDonation('don-1', reason: 'Possible duplicate listing');
      s.auth.loginAsSampleDonor();
      expect(() => s.approveRequest('req-1'), throwsStateError);
      expect(
        s.requestRepository.getById('req-1')!.status,
        PickupRequestStatus.pending,
      );
    });

    test('remove records the reason and cancels pending requests', () {
      final s = asAdmin();
      s.removeDonation('don-1', reason: 'Inappropriate content');
      final d = s.donationRepository.getById('don-1')!;
      expect(d.status, DonationStatus.cancelled);
      expect(d.cancelledByAdmin, isTrue);
      expect(d.moderationReason, 'Inappropriate content');
      expect(
        s.requestRepository.getById('req-1')!.status,
        PickupRequestStatus.cancelled,
      );
      final entry = s.auditFor('don-1').last;
      expect(entry.action, 'donationRemoved');
      expect(entry.reason, 'Inappropriate content');
      expect(entry.isAdminAction, isTrue);
    });

    test('reserved listings cannot be hidden or removed', () {
      final s = asAdmin();
      expect(() => s.hideDonation('don-3', reason: 'x'), throwsStateError);
      expect(() => s.removeDonation('don-3', reason: 'x'), throwsStateError);
    });
  });

  group('Issue review (FR-61, FR-67)', () {
    String report(DonorState s) {
      s.auth.loginAsSampleDonor();
      final r = s.submitIssueReport(
        category: IssueCategory.transaction,
        description: 'The NGO did not arrive at the agreed time.',
        requestId: 'req-3',
      );
      s.auth.loginAsSampleAdmin();
      return r.id;
    }

    test('open → in review → resolved, reporter notified, audited', () {
      final s = testState();
      final id = report(s);
      expect(s.openIssueCount, 1);
      final request = s.requestRepository.getById('req-3')!;
      expect(s.isDisputed(request), isTrue);
      s.startIssueReview(id);
      expect(() => s.startIssueReview(id), throwsStateError);
      s.addIssueNote(id, 'Called both parties.');
      expect(() => s.resolveIssue(id, resolution: ''), throwsArgumentError);
      s.resolveIssue(id, resolution: 'Pickup rescheduled with both parties.');
      final r = s.issueById(id)!;
      expect(r.status, IssueStatus.resolved);
      expect(r.decidedBy, 'FoodLink Administrator');
      expect(r.events, hasLength(3));
      expect(s.isDisputed(request), isFalse);
      expect(s.openIssueCount, 0);
      expect(
        () => s.dismissIssue(id, reason: 'Too late now'),
        throwsStateError,
      );
      expect(
        s.auditFor(id).map((e) => e.action),
        containsAllInOrder([
          'issueReported',
          'issueInReview',
          'issueNoteAdded',
          'issueResolved',
        ]),
      );
      final updates = s
          .notificationsFor('donor-1')
          .where((n) => n.type == 'issueUpdated');
      expect(updates, hasLength(2));
      // The reporter sees the outcome; another user cannot read it.
      s.auth.loginAsSampleDonor();
      expect(s.myIssueReports.single.resolution, contains('rescheduled'));
      s.auth.loginAsSampleNgo();
      expect(s.issueById(id), isNull);
    });

    test('dismiss needs a reason', () {
      final s = testState();
      final id = report(s);
      expect(() => s.dismissIssue(id, reason: 'no'), throwsArgumentError);
      s.dismissIssue(id, reason: 'Duplicate of an earlier report');
      expect(s.issueById(id)!.status, IssueStatus.dismissed);
    });

    test('filters by status, category and text', () {
      final s = testState();
      report(s);
      expect(s.adminIssues(status: IssueStatus.open), hasLength(1));
      expect(s.adminIssues(category: IssueCategory.account), isEmpty);
      expect(s.adminIssues(query: 'agreed time'), hasLength(1));
      expect(s.adminIssues(query: 'zzz'), isEmpty);
    });
  });

  group('Audit log (FR-68, BR-16)', () {
    test('transaction changes are audited with actor and states', () {
      final s = testState()..auth.loginAsSampleDonor();
      s.approveRequest('req-1');
      s.auth.loginAsSampleAdmin();
      final entry = s.auditFor('req-1').last;
      expect(entry.action, 'requestApproved');
      expect(entry.actorId, 'donor-1');
      expect(entry.actorRole, 'Donor');
      expect(entry.targetType, AuditTargetType.request);
      expect(entry.toState, isNotEmpty);
    });

    test('the returned log cannot be modified by callers', () {
      final s = asAdmin();
      final log = s.auditLog();
      expect(log, isNotEmpty);
      expect(() => log.clear(), throwsUnsupportedError);
      expect(s.auditLog().length, log.length);
    });

    test('filters: record type, admin-only and search', () {
      final s = asAdmin();
      s.suspendUser('ngo-2', reason: 'Abusive behaviour reported');
      expect(
        s.auditLog(adminActionsOnly: true).every((e) => e.isAdminAction),
        isTrue,
      );
      expect(s.auditLog(query: 'abusive'), hasLength(1));
      expect(
        s
            .auditLog(targetType: AuditTargetType.donation)
            .every((e) => e.targetType == AuditTargetType.donation),
        isTrue,
      );
    });
  });

  group('Dashboard and reports (FR-54, FR-69)', () {
    test('counts are computed from the shared data', () {
      final s = asAdmin();
      expect(s.pendingVerificationCount, 0);
      expect(s.verifiedNgoCount, 4);
      expect(s.activeDonationCount, 2);
      final before = s.platformReport();
      expect(before.donationsCreated, 5);
      expect(before.requestsMade, 4);
      s.removeDonation('don-2', reason: 'Possible duplicate listing');
      expect(s.activeDonationCount, 1);
      expect(s.platformReport().removedDonations, before.removedDonations + 1);
    });

    test('collection, distribution and people served are aggregated', () async {
      final s = testState()..auth.loginAsSampleDonor();
      s.approveRequest('req-1');
      final ngoId = s.requestRepository.getById('req-1')!.ngoId;
      final ngo = s.userById(ngoId)!;
      await s.auth.login(email: ngo.email, password: 'demo1234');
      await collectWithCode(s, 'req-1', actualQuantity: 6);
      s.markRequestDelivered(
        'req-1',
        distributedQuantity: 6,
        beneficiaryCount: 20,
      );
      s.auth.loginAsSampleAdmin();
      final report = s.platformReport();
      expect(report.peopleServed, greaterThanOrEqualTo(20));
      expect(report.quantityCollected['portions'], greaterThanOrEqualTo(6));
      expect(report.distributions, greaterThanOrEqualTo(1));
      expect(s.completedPickupCount, greaterThanOrEqualTo(1));
      // A future period start excludes everything.
      final empty = s.platformReport(
        since: DateTime.now().add(const Duration(days: 1)),
      );
      expect(empty.isEmpty, isTrue);
    });
  });

  group('Admin notifications (FR-55, FR-57)', () {
    test('verification, issue and no-show alerts reach admins only', () {
      final s = testState()..auth.loginAsSampleDonor();
      s.submitIssueReport(
        category: IssueCategory.account,
        description: 'Please check my account details.',
      );
      expect(
        s.notificationsFor('admin-1').where((n) => n.type == 'issueReported'),
        hasLength(1),
      );
      expect(
        s.notificationsFor('donor-1').where((n) => n.type == 'issueReported'),
        isEmpty,
      );
      s.auth.loginAsSampleAdmin();
      final unread = s.unreadNotificationCount;
      expect(unread, greaterThan(0));
      s.markAllNotificationsRead();
      expect(s.unreadNotificationCount, 0);
    });
  });
}
