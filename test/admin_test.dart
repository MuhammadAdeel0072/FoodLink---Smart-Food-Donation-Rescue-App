import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/food_info.dart';
import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/screens/admin/admin_donation_details_screen.dart';
import 'package:foodlink/screens/admin/admin_donations_screen.dart';
import 'package:foodlink/screens/admin/admin_profile_screen.dart';
import 'package:foodlink/screens/admin/admin_request_details_screen.dart';
import 'package:foodlink/screens/admin/admin_requests_screen.dart';
import 'package:foodlink/screens/admin/admin_user_details_screen.dart';
import 'package:foodlink/screens/admin/admin_users_screen.dart';
import 'package:foodlink/screens/admin_dashboard.dart';
import 'package:foodlink/state/donor_state.dart';
import 'support/test_auth.dart';

/// Required food information for test listings (SRS FR-12).
const testFoodInfo = FoodInfo(
  foodTypeState: 'Cooked, still warm',
  storageMethod: 'Room temperature',
  packagingCondition: 'Sealed containers',
);

/// Fresh seeded state per test, following donor_test.dart.
/// Seeded data: 5 donations (don-1 requested, don-2 available,
/// don-3 reserved, don-4 delivered, don-5 cancelled), 4 requests
/// (req-1 pending, req-2 pending, req-3 approved, req-4 rejected),
/// 6 users (donor-1, ngo-1/2/3, ngo-iqtedar, admin-1).
DonorState freshState() => testState();

/// Fresh state with the sample admin signed in.
DonorState adminState() {
  final state = freshState();
  state.auth.loginAsSampleAdmin();
  return state;
}

/// Mirrors the name/email filter in AdminUsersScreen.
List<UserModel> searchUsers(DonorState state, String query) {
  final q = query.trim().toLowerCase();
  return state.allUsers
      .where(
        (u) =>
            u.name.toLowerCase().contains(q) ||
            u.email.toLowerCase().contains(q),
      )
      .toList();
}

/// Mirrors the food/donor-name search in AdminDonationsScreen.
List<DonationModel> searchDonations(DonorState state, String query) {
  final q = query.trim().toLowerCase();
  return state.allDonations
      .where(
        (d) =>
            d.foodName.toLowerCase().contains(q) ||
            d.donorName.toLowerCase().contains(q),
      )
      .toList();
}

/// Mirrors the NGO/food-name search in AdminRequestsScreen.
List<PickupRequestModel> searchRequests(DonorState state, String query) {
  final q = query.trim().toLowerCase();
  return state.allRequests
      .where(
        (r) =>
            r.ngoName.toLowerCase().contains(q) ||
            r.donationName.toLowerCase().contains(q),
      )
      .toList();
}

void main() {
  group('Admin auth & authorization', () {
    test('valid Admin login signs in as Admin', () async {
      final state = freshState();
      final user = await state.auth.login(
        email: 'admin@gmail.com',
        password: 'Admin@12345',
      );
      expect(user.role, 'Admin');
      expect(user.id, 'admin-1');
      expect(user.name, 'FoodLink Administrator');
      expect(state.currentDonor?.email, 'admin@gmail.com');
    });

    test('invalid Admin credentials fail', () async {
      final state = freshState();
      await expectLater(
        state.auth.login(
          email: 'admin@gmail.com',
          password: 'wrong-password',
        ),
        throwsArgumentError,
      );
      await expectLater(
        state.auth.login(
          email: 'nobody@foodlink.demo',
          password: 'Admin@12345',
        ),
        throwsArgumentError,
      );
    });

    test('Donor cannot perform Admin mutations', () async {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      expect(
        () => state.suspendUser('ngo-1', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        () => state.activateUser('ngo-1', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        () => state.removeDonation('don-2', reason: 'Policy check'),
        throwsStateError,
      );
      await expectLater(
        state.createAdminAccount(
          fullName: 'Sneaky Admin',
          email: 'sneaky@foodlink.demo',
          phone: '0300-0000000',
          password: 'AdminPass1',
        ),
        throwsStateError,
      );
      // Nothing changed: the NGO is still active, the donation still
      // available, and no admin account was created.
      expect(state.auth.getUserById('ngo-1')?.status, AccountStatus.active);
      expect(
        state.donationRepository.getById('don-2')?.status,
        DonationStatus.available,
      );
      expect(state.totalUsers, 6);
    });

    test('NGO cannot perform Admin mutations', () async {
      final state = freshState();
      state.auth.loginAsSampleNgo();
      expect(state.currentDonor?.role, 'NGO');
      expect(
        () => state.suspendUser('donor-1', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        () => state.activateUser('donor-1', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        () => state.removeDonation('don-2', reason: 'Policy check'),
        throwsStateError,
      );
      await expectLater(
        state.createAdminAccount(
          fullName: 'Sneaky Admin',
          email: 'sneaky@foodlink.demo',
          phone: '0300-0000000',
          password: 'AdminPass1',
        ),
        throwsStateError,
      );
      expect(state.auth.getUserById('donor-1')?.status, AccountStatus.active);
      expect(
        state.donationRepository.getById('don-2')?.status,
        DonationStatus.available,
      );
      expect(state.totalUsers, 6);
    });

    test('suspended account cannot authenticate', () async {
      final state = freshState();
      final user = await state.auth.register(
        name: 'Suspended Donor',
        email: 'suspended@foodlink.demo',
        phone: '0300-1111111',
        password: 'secret1',
      );
      expect(state.currentDonor?.email, 'suspended@foodlink.demo');
      await state.auth.logout();
      state.auth.loginAsSampleAdmin();
      state.suspendUser(user.id, reason: 'Policy check');
      expect(state.auth.getUserById(user.id)?.status, AccountStatus.suspended);
      await expectLater(
        state.auth.login(
          email: 'suspended@foodlink.demo',
          password: 'secret1',
        ),
        throwsArgumentError,
      );
      // The failed login leaves the admin session untouched.
      expect(state.currentDonor?.id, 'admin-1');
    });

    test('logout clears the session', () async {
      final state = freshState();
      state.auth.loginAsSampleAdmin();
      expect(state.currentDonor, isNotNull);
      await state.auth.logout();
      expect(state.currentDonor, isNull);
      expect(state.auth.currentUser, isNull);
    });
  });

  group('Admin dashboard stats', () {
    test('seeded stats match the sample data exactly', () {
      final state = adminState();
      expect(state.totalUsers, 6);
      expect(state.totalDonors, 1);
      expect(state.totalNgos, 4);
      expect(state.activeUserCount, 6);
      expect(state.suspendedUserCount, 0);
      expect(state.totalDonationCount, 5);
      // DEC-12: pending requests hold no quantity, so don-1 is Available.
      expect(state.donationCountByStatus(DonationStatus.available), 2);
      expect(state.donationCountByStatus(DonationStatus.partiallyReserved), 0);
      expect(state.donationCountByStatus(DonationStatus.reserved), 1);
      expect(state.donationCountByStatus(DonationStatus.collected), 0);
      expect(state.donationCountByStatus(DonationStatus.completed), 1);
      expect(state.donationCountByStatus(DonationStatus.cancelled), 1);
      expect(state.allDonations.where((d) => d.cancelledByAdmin), isEmpty);
      expect(state.allRequests.length, 4);
      expect(state.requestCountByStatus(PickupRequestStatus.pending), 2);
      // DEC-12: req-3 has a donor-confirmed pickup, so it is Scheduled.
      expect(state.requestCountByStatus(PickupRequestStatus.approved), 0);
      expect(state.requestCountByStatus(PickupRequestStatus.scheduled), 1);
      expect(state.requestCountByStatus(PickupRequestStatus.rejected), 1);
      expect(state.requestCountByStatus(PickupRequestStatus.cancelled), 0);
      expect(state.totalPendingRequestCount, 2);
      expect(state.totalCollectedCount, 1);
    });

    test('stats update after data changes', () {
      final state = freshState();
      state.auth.loginAsSampleDonor();
      final now = DateTime.now();
      state.createDonation(
        foodName: 'Test Soup',
        category: 'Cooked Food',
        quantity: 4,
        unit: 'portions',
        safeUseDeadline: now.add(const Duration(days: 1)),
        pickupStart: now.add(const Duration(hours: 1)),
        pickupEnd: now.add(const Duration(hours: 2)),
        pickupArea: 'F-7, Islamabad',
        divisible: false,
        foodInfo: testFoodInfo,
        declarationAccepted: true,
      );
      expect(state.totalDonationCount, 6);
      expect(state.donationCountByStatus(DonationStatus.available), 3);
      state.approveRequest('req-1');
      expect(state.requestCountByStatus(PickupRequestStatus.pending), 1);
      expect(state.requestCountByStatus(PickupRequestStatus.approved), 1);
      expect(state.requestCountByStatus(PickupRequestStatus.scheduled), 1);
      expect(state.totalPendingRequestCount, 1);
      expect(
        state.donationRepository.getById('don-1')?.status,
        DonationStatus.reserved,
      );
    });

    test('empty data: only the admin account exists, all counts are 0', () {
      // NOTE: the brief said "all counts are 0", but the admin user
      // itself is an account, so totalUsers is 1 and activeUserCount
      // is 1; every other count is 0.
      const admin = UserModel(
        id: 'admin-1',
        name: 'FoodLink Administrator',
        email: 'admin@gmail.com',
        phone: '',
        role: 'Admin',
      );
      final state = DonorState(
        auth: InMemoryLocalAuthRepository(seedUsers: [admin]),
        seed: false,
      );
      state.auth.loginAsSampleAdmin();
      expect(state.totalUsers, 1);
      expect(state.totalDonors, 0);
      expect(state.totalNgos, 0);
      expect(state.activeUserCount, 1);
      expect(state.suspendedUserCount, 0);
      expect(state.totalDonationCount, 0);
      expect(state.totalPendingRequestCount, 0);
      expect(state.totalCollectedCount, 0);
      expect(state.allDonations, isEmpty);
      expect(state.allRequests, isEmpty);
      for (final status in DonationStatus.values) {
        expect(state.donationCountByStatus(status), 0);
      }
      for (final status in PickupRequestStatus.values) {
        expect(state.requestCountByStatus(status), 0);
      }
    });
  });

  group('Admin user management', () {
    test('list users returns all six seeded accounts', () {
      final state = adminState();
      expect(state.allUsers.length, 6);
      expect(state.allUsers.map((u) => u.id).toSet(), {
        'donor-1',
        'ngo-1',
        'ngo-2',
        'ngo-3',
        'ngo-iqtedar',
        'admin-1',
      });
    });

    test('search filters users by name and by email', () {
      final state = adminState();
      final byName = searchUsers(state, 'Community');
      expect(byName.length, 1);
      expect(byName.first.id, 'ngo-1');
      expect(byName.first.name, 'Community Kitchen');
      final byEmail = searchUsers(state, 'hope@');
      expect(byEmail.length, 1);
      expect(byEmail.first.id, 'ngo-2');
      expect(byEmail.first.name, 'Hope Foundation');
      expect(searchUsers(state, 'zzz-no-match'), isEmpty);
    });

    test('filter users by role and by status', () {
      final state = adminState();
      expect(state.allUsers.where((u) => u.role == 'Donor').length, 1);
      expect(state.allUsers.where((u) => u.role == 'NGO').length, 4);
      expect(state.allUsers.where((u) => u.role == 'Admin').length, 1);
      expect(
        state.allUsers.where((u) => u.status == AccountStatus.active).length,
        6,
      );
      expect(
        state.allUsers.where((u) => u.status == AccountStatus.suspended).length,
        0,
      );
    });

    test('suspend an active user', () {
      final state = adminState();
      state.suspendUser('ngo-1', reason: 'Policy check');
      expect(state.auth.getUserById('ngo-1')?.status, AccountStatus.suspended);
      expect(state.suspendedUserCount, 1);
      expect(state.activeUserCount, 5);
      expect(state.totalUsers, 6);
    });

    test('activate a suspended user', () {
      final state = adminState();
      state.suspendUser('ngo-1', reason: 'Policy check');
      expect(state.auth.getUserById('ngo-1')?.status, AccountStatus.suspended);
      state.activateUser('ngo-1', reason: 'Policy check');
      expect(state.auth.getUserById('ngo-1')?.status, AccountStatus.active);
      expect(state.suspendedUserCount, 0);
      expect(state.activeUserCount, 6);
    });

    test('cannot suspend own account', () {
      final state = adminState();
      expect(
        () => state.suspendUser('admin-1', reason: 'Policy check'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('own account'),
          ),
        ),
      );
      expect(state.auth.getUserById('admin-1')?.status, AccountStatus.active);
    });

    test('suspending an admin succeeds when a second admin exists', () async {
      final state = adminState();
      await state.createAdminAccount(
        fullName: 'Second Admin',
        email: 'admin2@foodlink.demo',
        phone: '0300-7777777',
        password: 'AdminPass1',
      );
      expect(state.totalUsers, 7);
      await state.auth.login(email: 'admin2@foodlink.demo', password: 'AdminPass1');
      state.suspendUser('admin-1', reason: 'Policy check');
      expect(
        state.auth.getUserById('admin-1')?.status,
        AccountStatus.suspended,
      );
      expect(state.suspendedUserCount, 1);
    });

    test(
      'cannot suspend an already-suspended user or activate an active one',
      () {
        final state = adminState();
        state.suspendUser('ngo-1', reason: 'Policy check');
        expect(
          () => state.suspendUser('ngo-1', reason: 'Policy check'),
          throwsStateError,
        );
        expect(
          () => state.activateUser('donor-1', reason: 'Policy check'),
          throwsStateError,
        );
        expect(
          () => state.activateUser('admin-1', reason: 'Policy check'),
          throwsStateError,
        );
      },
    );

    test('suspended donor cannot create a donation (in-flight gate)', () {
      final state = adminState();
      state.suspendUser('donor-1', reason: 'Policy check');
      // A second state sharing the same auth repo, unseeded: the
      // suspended donor is signed in without going through login
      // (loginAsSampleDonor does not check suspension), so the
      // createDonation guard itself must reject them.
      final shared = DonorState(auth: state.auth, seed: false);
      shared.auth.loginAsSampleDonor();
      expect(shared.currentDonor?.status, AccountStatus.suspended);
      final now = DateTime.now();
      expect(
        () => shared.createDonation(
          foodName: 'Soup',
          category: 'Cooked Food',
          quantity: 2,
          unit: 'portions',
          safeUseDeadline: now.add(const Duration(days: 1)),
          pickupStart: now.add(const Duration(hours: 1)),
          pickupEnd: now.add(const Duration(hours: 2)),
          pickupArea: 'F-7',
          divisible: false,
          foodInfo: testFoodInfo,
          declarationAccepted: true,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('suspended'),
          ),
        ),
      );
    });
  });

  group('Admin donation moderation', () {
    test('list and search donations', () {
      final state = adminState();
      expect(state.allDonations.length, 5);
      final byFood = searchDonations(state, 'Bread');
      expect(byFood.length, 1);
      expect(byFood.first.id, 'don-2');
      final byDonor = searchDonations(state, 'Adeel');
      expect(byDonor.length, 5);
      expect(searchDonations(state, 'zzz-no-match'), isEmpty);
    });

    test('filter donations by category and by status', () {
      final state = adminState();
      expect(state.allDonations.where((d) => d.category == 'Bakery').length, 1);
      expect(
        state.allDonations.where((d) => d.category == 'Cooked Food').length,
        3,
      );
      expect(
        state.allDonations
            .where((d) => d.status == DonationStatus.available)
            .length,
        2,
      );
      expect(
        state.allDonations
            .where((d) => d.status == DonationStatus.cancelled)
            .length,
        1,
      );
      expect(state.allDonations.where((d) => d.cancelledByAdmin).length, 0);
    });

    test('remove an eligible Available donation', () {
      final state = adminState();
      state.removeDonation('don-2', reason: 'Policy check');
      final removed = state.donationRepository.getById('don-2');
      expect(removed, isNotNull);
      // DEC-12: removal is §6.3 Cancelled, marked as by an administrator.
      expect(removed!.status, DonationStatus.cancelled);
      expect(removed.cancelledByAdmin, isTrue);
      expect(state.allDonations.where((d) => d.cancelledByAdmin).length, 1);
      // The record is kept (total count unchanged) and the removal
      // is in the history log.
      expect(state.totalDonationCount, 5);
      expect(
        state.sortedHistory.any(
          (h) => h.donationId == 'don-2' && h.eventType == 'donationRemoved',
        ),
        isTrue,
      );
      // The removed listing no longer shows up as eligible for the
      // donor who owns it.
      state.auth.loginAsSampleDonor();
      expect(state.eligibleDonations.any((d) => d.id == 'don-2'), isFalse);
    });

    test('remove a donation with pending requests cancels them', () {
      final state = adminState();
      state.removeDonation('don-1', reason: 'Policy check');
      expect(
        state.donationRepository.getById('don-1')?.status,
        DonationStatus.cancelled,
      );
      expect(
        state.donationRepository.getById('don-1')!.cancelledByAdmin,
        isTrue,
      );
      expect(
        state.requestRepository.getById('req-1')?.status,
        PickupRequestStatus.cancelled,
      );
      expect(
        state.requestRepository.getById('req-2')?.status,
        PickupRequestStatus.cancelled,
      );
      expect(state.requestCountByStatus(PickupRequestStatus.cancelled), 2);
      expect(state.requestCountByStatus(PickupRequestStatus.pending), 0);
    });

    test('cannot remove Reserved, Delivered or Cancelled donations', () {
      final state = adminState();
      expect(
        () => state.removeDonation('don-3', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        state.donationRepository.getById('don-3')?.status,
        DonationStatus.reserved,
      );
      expect(
        () => state.removeDonation('don-4', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        state.donationRepository.getById('don-4')?.status,
        DonationStatus.completed,
      );
      expect(
        () => state.removeDonation('don-5', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        state.donationRepository.getById('don-5')?.status,
        DonationStatus.cancelled,
      );
      expect(state.allDonations.where((d) => d.cancelledByAdmin), isEmpty);
    });

    test('cannot remove a donation twice', () {
      final state = adminState();
      state.removeDonation('don-2', reason: 'Policy check');
      expect(
        () => state.removeDonation('don-2', reason: 'Policy check'),
        throwsStateError,
      );
      expect(
        state.donationRepository.getById('don-2')?.status,
        DonationStatus.cancelled,
      );
    });
  });

  group('Admin pickup request monitoring', () {
    test('list and search requests', () {
      final state = adminState();
      expect(state.allRequests.length, 4);
      final byNgo = searchRequests(state, 'Hope');
      expect(byNgo.length, 2);
      expect(byNgo.map((r) => r.id).toSet(), {'req-2', 'req-4'});
      final byFood = searchRequests(state, 'Rice');
      expect(byFood.length, 2);
      expect(byFood.map((r) => r.id).toSet(), {'req-1', 'req-2'});
      expect(searchRequests(state, 'zzz-no-match'), isEmpty);
    });

    test('filter requests by status', () {
      final state = adminState();
      expect(
        state.allRequests
            .where((r) => r.status == PickupRequestStatus.pending)
            .length,
        2,
      );
      expect(
        state.allRequests
            .where((r) => r.status == PickupRequestStatus.scheduled)
            .length,
        1,
      );
      expect(
        state.allRequests
            .where((r) => r.status == PickupRequestStatus.rejected)
            .length,
        1,
      );
      expect(
        state.allRequests
            .where((r) => r.status == PickupRequestStatus.cancelled)
            .length,
        0,
      );
    });

    test('request details are correct', () {
      final state = adminState();
      final request = state.requestRepository.getById('req-1');
      expect(request, isNotNull);
      expect(request!.ngoName, 'Community Kitchen');
      expect(request.donationName, 'Cooked Rice');
      expect(request.requestedQuantity, 6);
      expect(request.unit, 'portions');
      expect(request.donationId, 'don-1');
      expect(request.ngoId, 'ngo-1');
      expect(request.status, PickupRequestStatus.pending);
    });

    test('admin cannot approve or reject requests through the workflow', () {
      final state = adminState();
      expect(() => state.approveRequest('req-1'), throwsStateError);
      expect(() => state.rejectRequest('req-1'), throwsStateError);
      // The request is untouched by the failed attempts.
      expect(
        state.requestRepository.getById('req-1')?.status,
        PickupRequestStatus.pending,
      );
      expect(
        state.donationRepository.getById('don-1')?.status,
        DonationStatus.available,
      );
    });
  });

  group('Admin profile', () {
    test('view profile and update name and phone', () {
      final state = adminState();
      final admin = state.currentDonor;
      expect(admin?.name, 'FoodLink Administrator');
      expect(admin?.email, 'admin@gmail.com');
      expect(admin?.role, 'Admin');
      expect(admin?.status, AccountStatus.active);
      final updated = state.updateAdminProfile(
        name: 'New Admin',
        phone: '0300-0000000',
      );
      expect(updated.name, 'New Admin');
      expect(updated.phone, '0300-0000000');
      expect(state.currentDonor?.name, 'New Admin');
      expect(state.currentDonor?.phone, '0300-0000000');
      expect(state.auth.getUserById('admin-1')?.name, 'New Admin');
    });

    test('profile update rejects an empty name', () {
      final state = adminState();
      expect(
        () => state.updateAdminProfile(name: '', phone: '0300-0000000'),
        throwsArgumentError,
      );
      expect(
        () => state.updateAdminProfile(name: '   ', phone: ''),
        throwsArgumentError,
      );
      expect(state.currentDonor?.name, 'FoodLink Administrator');
    });
  });

  group('Admin screens (widget)', () {
    testWidgets('dashboard renders live stats and its card opens users', (
      tester,
    ) async {
      // The dashboard is a long ListView: at the default 800x600
      // test size its lower sections are never built, so the 'NGOs'
      // card and the 'Donations' / 'Pickup Requests' headings are
      // not in the tree. Pump it in a tall viewport instead — the
      // assertions below are unchanged.
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = adminState();
      await tester.pumpWidget(MaterialApp(home: AdminDashboard(state: state)));
      await tester.pumpAndSettle();
      // True AppBar title (lib/screens/admin_dashboard.dart).
      expect(find.text('FoodLink - Admin'), findsOneWidget);
      expect(find.text('FoodLink Administrator'), findsOneWidget);
      expect(find.text('Total users'), findsOneWidget);
      expect(find.text('Donors'), findsOneWidget);
      expect(find.text('NGOs'), findsOneWidget);
      expect(find.text('Donations'), findsOneWidget);
      expect(find.text('Pickup Requests'), findsOneWidget);
      // '6' is the value of TWO stat cards (Total users and Active
      // accounts), so it must be findsWidgets, not findsOneWidget.
      expect(find.text('6'), findsWidgets);
      expect(find.text('Sample users'), findsNothing);
      await tester.tap(find.text('Total users'));
      await tester.pumpAndSettle();
      expect(find.text('Manage Users'), findsWidgets);
      expect(find.text('Search by name or email'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every admin screen renders without error', (tester) async {
      final state = adminState();
      final screens = <({Widget screen, String title})>[
        (screen: AdminDashboard(state: state), title: 'FoodLink - Admin'),
        (screen: AdminUsersScreen(state: state), title: 'Manage Users'),
        (
          screen: AdminUserDetailsScreen(userId: 'donor-1', state: state),
          title: 'User Details',
        ),
        (screen: AdminDonationsScreen(state: state), title: 'Manage Donations'),
        (
          screen: AdminDonationDetailsScreen(donationId: 'don-2', state: state),
          title: 'Donation Details',
        ),
        (
          screen: AdminRequestsScreen(state: state),
          title: 'Manage Pickup Requests',
        ),
        (
          screen: AdminRequestDetailsScreen(requestId: 'req-1', state: state),
          title: 'Request Details',
        ),
        (screen: AdminProfileScreen(state: state), title: 'Admin Profile'),
      ];
      for (final entry in screens) {
        await tester.pumpWidget(MaterialApp(home: entry.screen));
        await tester.pumpAndSettle();
        expect(find.text(entry.title), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('request details screen has no Approve or Reject buttons', (
      tester,
    ) async {
      final state = adminState();
      await tester.pumpWidget(
        MaterialApp(
          home: AdminRequestDetailsScreen(requestId: 'req-1', state: state),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Request Details'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Reject'), findsNothing);
      expect(find.text('Community Kitchen'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dashboard renders at 360x640 without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = adminState();
      await tester.pumpWidget(MaterialApp(home: AdminDashboard(state: state)));
      await tester.pumpAndSettle();
      expect(find.text('FoodLink - Admin'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('users screen search with no results shows the empty state', (
      tester,
    ) async {
      final state = adminState();
      await tester.pumpWidget(
        MaterialApp(home: AdminUsersScreen(state: state)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'zzz-no-match');
      await tester.pumpAndSettle();
      expect(find.text('No matching users'), findsOneWidget);
      expect(find.text('Adeel Khan'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('suspend dialog Cancel leaves the account active', (
      tester,
    ) async {
      final state = adminState();
      await tester.pumpWidget(
        MaterialApp(
          home: AdminUserDetailsScreen(userId: 'ngo-1', state: state),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Community Kitchen'), findsWidgets);
      await tester.ensureVisible(find.text('Suspend Account'));
      await tester.tap(find.text('Suspend Account'));
      await tester.pumpAndSettle();
      expect(find.text('Suspend account?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Suspend account?'), findsNothing);
      expect(state.auth.getUserById('ngo-1')?.status, AccountStatus.active);
      expect(state.suspendedUserCount, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('profile screen Save updates the name and shows confirmation', (
      tester,
    ) async {
      final state = adminState();
      await tester.pumpWidget(
        MaterialApp(home: AdminProfileScreen(state: state)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Admin Profile'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).first,
        'New Admin Name',
      );
      await tester.enterText(find.byType(TextFormField).at(1), '0300-0000000');
      await tester.ensureVisible(find.text('Save Changes'));
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(find.text('Profile updated.'), findsOneWidget);
      expect(state.currentDonor?.name, 'New Admin Name');
      expect(state.currentDonor?.phone, '0300-0000000');
      expect(tester.takeException(), isNull);
    });
  });
}
