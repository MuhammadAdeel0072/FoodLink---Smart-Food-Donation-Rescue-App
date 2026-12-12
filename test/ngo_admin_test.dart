import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/models/user_role.dart';
import 'package:foodlink/screens/admin_dashboard.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

import 'package:foodlink/widgets/admin_stat_card.dart';

DonorState freshState() => testState();

void main() {
  group('NGO and Admin auth', () {
    test('NGO can log in with the restored demo account', () async {
      final state = freshState();
      final user = await state.auth.login(
        email: 'iqtedarNGO@gmail.com',
        password: 'Pass1234',
      );
      expect(user.role, 'NGO');
      expect(user.name, 'Iqtedar NGO');
      expect(state.currentDonor?.email, 'iqtedarNGO@gmail.com');
    });

    test('Admin can log in with the restored demo account', () async {
      final state = freshState();
      final user = await state.auth.login(
        email: 'admin@gmail.com',
        password: 'Admin@12345',
      );
      expect(user.role, 'Admin');
      expect(state.currentDonor?.email, 'admin@gmail.com');
    });

    test('Donor login still works after the auth change', () async {
      final state = freshState();
      final user = await state.auth.login(
        email: 'adeel@foodlink.demo',
        password: 'demo1234',
      );
      expect(user.role, 'Donor');
      expect(state.currentDonor?.email, 'adeel@foodlink.demo');
    });

    test('NGO login with a wrong password fails', () async {
      final state = freshState();
      await expectLater(
        state.auth.login(email: 'iqtedarNGO@gmail.com', password: 'wrongpass'),
        throwsArgumentError,
      );
    });

    test('NGO registration creates an NGO account and signs it in', () async {
      final state = freshState();
      final user = await state.auth.register(
        name: 'New NGO',
        email: 'newngo@foodlink.demo',
        phone: '0300-8888888',
        password: 'password1',
        role: UserRole.ngo,
      );
      expect(user.role, 'NGO');
      expect(state.currentDonor?.email, 'newngo@foodlink.demo');
    });

    // Approved rule (Admin brief D5): Donor registration needs at
    // least 6 characters, NGO at least 8. The old "min-8 for
    // everyone" premise was outdated: a 6-character donor password
    // is valid, so the rejection case uses 5 characters, and the
    // NGO minimum is locked in by its own case below.
    test(
      'registration rejects a too-short password (Donor min 6, NGO min 8)',
      () async {
        final state = freshState();
        await expectLater(
          state.auth.register(
            name: 'Short',
            email: 'short@foodlink.demo',
            phone: '',
            password: 'short',
          ),
          throwsArgumentError,
        );
        // A 6-character password is valid for a Donor but too short
        // for an NGO.
        final six = await state.auth.register(
          name: 'Six Chars',
          email: 'six@foodlink.demo',
          phone: '',
          password: 'short1',
        );
        expect(six.email, 'six@foodlink.demo');
        await expectLater(
          state.auth.register(
            name: 'Short NGO',
            email: 'shortngo@foodlink.demo',
            phone: '',
            password: 'short1',
            role: UserRole.ngo,
          ),
          throwsArgumentError,
        );
        final user = await state.auth.register(
          name: 'Long Enough',
          email: 'long@foodlink.demo',
          phone: '',
          password: 'password1',
        );
        expect(user.email, 'long@foodlink.demo');
      },
    );

    test('registration rejects duplicate email and Admin role', () async {
      final state = freshState();
      await expectLater(
        state.auth.register(
          name: 'Dup',
          email: 'adeel@foodlink.demo',
          phone: '',
          password: 'password1',
        ),
        throwsArgumentError,
      );
      await expectLater(
        state.auth.register(
          name: 'Sneaky Admin',
          email: 'sneaky@foodlink.demo',
          phone: '',
          password: 'password1',
          role: UserRole.admin,
        ),
        throwsArgumentError,
      );
    });
  });

  group('NGO pickup requests on the shared data', () {
    test(
      'requestPickup creates a full-quantity request in the shared repository',
      () {
        final state = freshState();
        loginAsSampleNgo(state);
        final donation = state.donationRepository.getById('don-2')!;
        final request = state.requestPickup('don-2');
        expect(request.ngoId, 'ngo-iqtedar');
        expect(request.ngoName, 'Iqtedar NGO');
        expect(request.donationId, 'don-2');
        expect(request.requestedQuantity, 25);
        expect(request.unit, 'pieces');
        // Phase 8: default proposal is now-or-window-start, never past.
        expect(
          request.proposedPickupTime.isBefore(donation.pickupStart),
          isFalse,
        );
        expect(request.proposedPickupTime.isAfter(donation.pickupEnd), isFalse);
        expect(request.status, PickupRequestStatus.pending);
        // The same request is in the shared repository and in the
        // NGO's own list.
        expect(
          state.requestRepository.getById(request.id)?.ngoId,
          'ngo-iqtedar',
        );
        expect(state.myNgoRequests.any((r) => r.id == request.id), isTrue);
      },
    );

    test("NGO-created request appears in the donor's Pickup Requests data", () {
      final state = freshState();
      loginAsSampleNgo(state);
      final request = state.requestPickup('don-2');
      // Switch to the donor who owns the donation: the request must
      // be visible to them with no extra work.
      loginAsSampleDonor(state);
      expect(state.myRequests.any((r) => r.id == request.id), isTrue);
      final seen = state.myRequests.firstWhere((r) => r.id == request.id);
      expect(seen.ngoName, 'Iqtedar NGO');
      expect(seen.requestedQuantity, 25);
    });

    test(
      'duplicate pickup request is blocked, another NGO may still request',
      () async {
        final state = freshState();
        loginAsSampleNgo(state);
        state.requestPickup('don-2');
        expect(() => state.requestPickup('don-2'), throwsStateError);
        // A different NGO has no request for this donation yet.
        await state.auth.login(
          email: 'community@foodlink.demo',
          password: 'demo1234',
        );
        final second = state.requestPickup('don-2');
        expect(second.ngoId, 'ngo-1');
      },
    );

    test('requestPickup rejects expired and non-available donations', () {
      final state = freshState();
      loginAsSampleNgo(state);
      final now = DateTime.now();
      final expired = DonationModel(
        id: 'don-expired',
        donorId: 'donor-1',
        donorName: 'Adeel Khan',
        foodName: 'Old Soup',
        category: 'Cooked Food',
        quantity: 2,
        unit: 'portions',
        safeUseDeadline: now.subtract(const Duration(hours: 1)),
        pickupStart: now.subtract(const Duration(hours: 3)),
        pickupEnd: now.subtract(const Duration(hours: 2)),
        pickupArea: 'F-7',
        status: DonationStatus.available,
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      );
      state.donationRepository.create(expired);
      expect(() => state.requestPickup('don-expired'), throwsStateError);
      // don-3 is Reserved.
      expect(() => state.requestPickup('don-3'), throwsStateError);
      // A donor cannot request a pickup.
      loginAsSampleDonor(state);
      expect(() => state.requestPickup('don-2'), throwsStateError);
    });

    test('ngoAvailableDonations excludes expired, cancelled and reserved, earliest deadline first', () {
      final state = freshState();
      final ids = state.ngoAvailableDonations.map((d) => d.id).toList();
      expect(ids, <String>['don-1', 'don-2']);
      expect(
        state.ngoAvailableDonations.any(
          (d) => d.status == DonationStatus.cancelled,
        ),
        isFalse,
      );
      expect(
        state.ngoAvailableDonations.any(
          (d) => d.status == DonationStatus.reserved,
        ),
        isFalse,
      );
    });
  });

  group('Donor decisions update what the NGO sees', () {
    test('donor approval reserves the donation and shows Approved to NGO', () {
      final state = freshState();
      loginAsSampleNgo(state);
      final request = state.requestPickup('don-2');
      loginAsSampleDonor(state);
      state.approveRequest(request.id);
      final donation = state.donationRepository.getById('don-2')!;
      expect(donation.status, DonationStatus.reserved);
      loginAsSampleNgo(state);
      final seen = state.myNgoRequests.firstWhere((r) => r.id == request.id);
      expect(seen.status, PickupRequestStatus.approved);
      expect(state.ngoAvailableDonations.any((d) => d.id == 'don-2'), isFalse);
    });

    test('donor rejection returns the donation and shows Rejected to NGO', () {
      final state = freshState();
      loginAsSampleNgo(state);
      final request = state.requestPickup('don-2');
      loginAsSampleDonor(state);
      state.rejectRequest(request.id);
      final donation = state.donationRepository.getById('don-2')!;
      expect(donation.status, DonationStatus.available);
      loginAsSampleNgo(state);
      final seen = state.myNgoRequests.firstWhere((r) => r.id == request.id);
      expect(seen.status, PickupRequestStatus.rejected);
    });
  });

  group('NGO profile and Admin accounts', () {
    test('NGO profile update saves and validates', () {
      final state = freshState();
      loginAsSampleNgo(state);
      state.updateNgoProfile(
        fullName: 'Iqtedar NGO Updated',
        description: 'Updated description.',
        workingArea: 'Rawalpindi',
        communitiesServed: 'Students',
      );
      expect(state.currentDonor?.name, 'Iqtedar NGO Updated');
      expect(state.currentDonor?.workingArea, 'Rawalpindi');
      expect(
        state.sortedHistory.any((h) => h.eventType == 'profileUpdated'),
        isTrue,
      );
      expect(
        () => state.updateNgoProfile(
          fullName: '',
          description: '',
          workingArea: 'Islamabad',
          communitiesServed: '',
        ),
        throwsStateError,
      );
      expect(
        () => state.updateNgoProfile(
          fullName: 'Name',
          description: '',
          workingArea: '',
          communitiesServed: '',
        ),
        throwsStateError,
      );
      expect(
        () => state.updateNgoProfile(
          fullName: 'Name',
          description: 'x' * 301,
          workingArea: 'Islamabad',
          communitiesServed: '',
        ),
        throwsStateError,
      );
      // A donor cannot update an NGO profile.
      loginAsSampleDonor(state);
      expect(
        () => state.updateNgoProfile(
          fullName: 'Name',
          description: '',
          workingArea: 'Islamabad',
          communitiesServed: '',
        ),
        throwsStateError,
      );
    });

    test(
      'no in-app Admin creation; an owner-provisioned admin logs in',
      () async {
        final state = freshState();
        // DEC-06 (Phase 5): public registration cannot create an
        // Admin, whoever is signed in.
        await expectLater(
          state.auth.register(
            name: 'Second Admin',
            email: 'admin2@foodlink.demo',
            phone: '0300-7777777',
            password: 'AdminPass1',
            role: UserRole.admin,
          ),
          throwsArgumentError,
        );
        // The owner provisions the second admin through the trusted
        // process (the fake's addUser stands in for it here); a
        // duplicate provision is refused.
        await state.auth.addUser(
          const UserModel(
            id: 'admin-2',
            name: 'Second Admin',
            email: 'admin2@foodlink.demo',
            phone: '0300-7777777',
            role: 'Admin',
          ),
          password: 'AdminPass1',
        );
        await expectLater(
          state.auth.addUser(
            const UserModel(
              id: 'admin-3',
              name: 'Again',
              email: 'admin2@foodlink.demo',
              phone: '',
              role: 'Admin',
            ),
            password: 'AdminPass1',
          ),
          throwsStateError,
        );
        await state.auth.logout();
        final user = await state.auth.login(
          email: 'admin2@foodlink.demo',
          password: 'AdminPass1',
        );
        expect(user.role, 'Admin');
      },
    );

    testWidgets('admin dashboard shows computed counts, not hardcoded values', (
      tester,
    ) async {
      // Tall viewport: the dashboard is a long ListView and at the
      // default 800x600 test size the 'Donations' section is never
      // built, so its heading is not in the tree. Assertions below
      // are unchanged.
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = freshState();
      loginAsSampleAdmin(state);
      await tester.pumpWidget(MaterialApp(home: AdminDashboard(state: state)));
      await tester.pumpAndSettle();
      expect(find.text('FoodLink Admin'), findsOneWidget);
      // The capped 16-stat dashboard (four tiles per section; the
      // rest live behind the management filters): '6' is total users,
      // '1' is shared by several counts, and
      // 'Pending' is both a stat label and a request chip, so these
      // are findsWidgets now; the old 4-card assertions no longer apply.
      expect(find.text('Users'), findsOneWidget);
      expect(find.text('Total users'), findsOneWidget);
      expect(find.text('6'), findsWidgets);
      expect(find.text('Donations'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('Pending'), findsWidgets);
      // '2' is the pending-request count, the computed active-listing
      // count (don-1 and don-2) and, since DEC-12 (pending requests hold
      // no quantity, BR-09), the Available count. All are pinned exactly.
      expect(find.text('2'), findsNWidgets(3));
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Available'),
            matching: find.byType(AdminStatCard),
          ),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Active listings'),
            matching: find.byType(AdminStatCard),
          ),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(find.text('Collected'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
      // The old hardcoded values must not appear as summary values.
      expect(find.text('12'), findsNothing);
      expect(find.text('8'), findsNothing);
      expect(find.text('3'), findsNothing);
    });
  });
}
