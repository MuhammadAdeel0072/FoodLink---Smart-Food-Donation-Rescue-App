import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/repositories/firestore_device_token_store.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/repositories/push_notification_service.dart';
import 'package:foodlink/state/donor_state.dart';

/// Production-release regression tests (chunk A):
///
/// 1. `loadDonations` query scoping per role. Firestore rules are
///    not filters — the donations read rule allows owner / admin /
///    verified-NGO only, so a donor (or unverified NGO) running
///    the available-listings query had the whole load denied live,
///    discarding even their own donations. The client must scope
///    the query to what the role may read, and roles that may read
///    nothing get a graceful empty state, not an error.
/// 2. Device-token platform casing: rules allow lowercase only
///    ('ios', 'macos'); `TargetPlatform.name` yields 'iOS'/'macOS'.

/// A [DonationStore] that records which queries ran and can be
/// told to fail them, standing in for the live rules denial.
class _CountingDonationStore extends InMemoryDonationRepository {
  int listByDonorCalls = 0;
  int listAvailableCalls = 0;
  int listAllCalls = 0;
  bool throwOnAvailable = false;

  void resetCounts() {
    listByDonorCalls = 0;
    listAvailableCalls = 0;
    listAllCalls = 0;
  }

  @override
  Future<List<DonationModel>> listByDonor(String donorUid) {
    listByDonorCalls++;
    return super.listByDonor(donorUid);
  }

  @override
  Future<List<DonationModel>> listAvailable() {
    listAvailableCalls++;
    if (throwOnAvailable) {
      // What the live rules do to a donor/unverified-NGO query.
      throw StateError('permission-denied');
    }
    return super.listAvailable();
  }

  @override
  Future<List<DonationModel>> listAll() {
    listAllCalls++;
    return super.listAll();
  }
}

DonationModel _donation(String id, String donorId) {
  final now = DateTime.now();
  return DonationModel(
    id: id,
    donorId: donorId,
    donorName: 'Donor $donorId',
    foodName: 'Food $id',
    category: 'Cooked Food',
    quantity: 5,
    unit: 'portions',
    safeUseDeadline: now.add(const Duration(days: 1)),
    pickupStart: now.add(const Duration(hours: 1)),
    pickupEnd: now.add(const Duration(hours: 4)),
    pickupArea: 'F-7, Islamabad',
    status: DonationStatus.available,
    createdAt: now,
    updatedAt: now,
  );
}

const _password = 'Pass1234';

UserModel _user({
  required String id,
  required String role,
  NgoVerificationStatus verification = NgoVerificationStatus.notSubmitted,
  bool provisioningPending = false,
}) {
  return UserModel(
    id: id,
    name: 'User $id',
    email: '$id@foodlink.test',
    phone: '0300-1234567',
    role: role,
    emailVerified: true,
    verificationStatus: verification,
    provisioningPending: provisioningPending,
  );
}

/// A state over a counting store seeded with one donation owned by
/// `donor-1` and one open listing owned by somebody else.
({DonorState state, _CountingDonationStore store}) _stateFor(UserModel? user) {
  final store = _CountingDonationStore();
  store.create(_donation('own-1', 'donor-1'));
  store.create(_donation('other-1', 'donor-2'));
  final auth = InMemoryLocalAuthRepository(
    seedUsers: [?user],
    credentials: {if (user != null) user.email: _password},
  );
  final state = DonorState(auth: auth, donationStore: store);
  return (state: state, store: store);
}

/// Signs [user] in, lets the auth-listener load settle, then runs
/// one explicit [DonorState.loadDonations] with fresh counters so
/// assertions count exactly that load.
Future<void> _loginAndLoad(
  DonorState state,
  _CountingDonationStore store,
  UserModel user,
) async {
  await state.auth.login(email: user.email, password: _password);
  await Future<void>.delayed(const Duration(milliseconds: 20));
  store.resetCounts();
  await state.loadDonations();
}

void main() {
  group('loadDonations query scoping per role', () {
    test('donor loads only their own donations and never queries '
        'available listings', () async {
      final donor = _user(id: 'donor-1', role: 'Donor');
      final (:state, :store) = _stateFor(donor);
      // Even if the available query would be denied live, the
      // donor load must succeed with their own donations.
      store.throwOnAvailable = true;
      await _loginAndLoad(state, store, donor);

      expect(store.listByDonorCalls, 1);
      expect(store.listAvailableCalls, 0);
      expect(store.listAllCalls, 0);
      expect(state.donationsLoaded, isTrue);
      expect(state.donationSyncError, isNull);
      expect(state.myDonations.map((d) => d.id), contains('own-1'));
      expect(
        state.donationRepository.getAll().map((d) => d.id),
        isNot(contains('other-1')),
      );
    });

    test('verified NGO queries available listings', () async {
      final ngo = _user(
        id: 'ngo-1',
        role: 'NGO',
        verification: NgoVerificationStatus.verified,
      );
      final (:state, :store) = _stateFor(ngo);
      await _loginAndLoad(state, store, ngo);

      expect(store.listAvailableCalls, 1);
      expect(store.listByDonorCalls, 0);
      expect(store.listAllCalls, 0);
      expect(state.donationsLoaded, isTrue);
      expect(state.donationSyncError, isNull);
      expect(
        state.ngoAvailableDonations.map((d) => d.id),
        containsAll(<String>['own-1', 'other-1']),
      );
    });

    test('unverified NGO does not query available and gets a '
        'graceful empty state', () async {
      for (final verification in [
        NgoVerificationStatus.notSubmitted,
        NgoVerificationStatus.pending,
        NgoVerificationStatus.rejected,
        NgoVerificationStatus.suspended,
      ]) {
        final ngo = _user(id: 'ngo-1', role: 'NGO', verification: verification);
        final (:state, :store) = _stateFor(ngo);
        store.throwOnAvailable = true;
        await _loginAndLoad(state, store, ngo);

        expect(store.listAvailableCalls, 0, reason: '$verification');
        expect(store.listByDonorCalls, 0, reason: '$verification');
        expect(store.listAllCalls, 0, reason: '$verification');
        expect(state.donationsLoaded, isTrue, reason: '$verification');
        expect(state.donationSyncError, isNull, reason: '$verification');
        expect(state.ngoAvailableDonations, isEmpty, reason: '$verification');
      }
    });

    test('guest does not query anything and gets a graceful state', () async {
      final (:state, :store) = _stateFor(null);
      // Let the auth listener's initial signed-out event settle
      // (it clears the user-scoped caches) before the load.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await state.loadDonations();

      expect(store.listByDonorCalls, 0);
      expect(store.listAvailableCalls, 0);
      expect(store.listAllCalls, 0);
      expect(state.donationsLoaded, isTrue);
      expect(state.donationSyncError, isNull);
    });

    test('admin loads everything for monitoring', () async {
      final admin = _user(id: 'admin-1', role: 'Admin');
      final (:state, :store) = _stateFor(admin);
      await _loginAndLoad(state, store, admin);

      expect(store.listAllCalls, 1);
      expect(store.listByDonorCalls, 0);
      expect(store.listAvailableCalls, 0);
      expect(state.donationSyncError, isNull);
      expect(
        state.donationRepository.getAll().map((d) => d.id),
        containsAll(<String>['own-1', 'other-1']),
      );
    });

    test('provisioning-pending account does not query anything', () async {
      final pending = _user(
        id: 'donor-1',
        role: 'Donor',
        provisioningPending: true,
      );
      final (:state, :store) = _stateFor(pending);
      await _loginAndLoad(state, store, pending);

      expect(store.listByDonorCalls, 0);
      expect(store.listAvailableCalls, 0);
      expect(store.listAllCalls, 0);
      expect(state.donationsLoaded, isTrue);
      expect(state.donationSyncError, isNull);
    });

    test('a failed load keeps already-cached donations and surfaces '
        'the error', () async {
      final ngo = _user(
        id: 'ngo-1',
        role: 'NGO',
        verification: NgoVerificationStatus.verified,
      );
      final (:state, :store) = _stateFor(ngo);
      await _loginAndLoad(state, store, ngo);
      expect(state.ngoAvailableDonations, isNotEmpty);

      store.throwOnAvailable = true;
      await state.loadDonations();
      expect(state.donationSyncError, isNotNull);
      expect(state.donationsLoaded, isTrue);
      // The earlier successful load is not discarded by the failure.
      expect(
        state.ngoAvailableDonations.map((d) => d.id),
        containsAll(<String>['own-1', 'other-1']),
      );
    });
  });

  group('device-token platform casing', () {
    test('push service normalises TargetPlatform names to the '
        'lowercase rule enum', () {
      for (final (input, expected) in [
        ('iOS', 'ios'),
        ('macOS', 'macos'),
        ('android', 'android'),
        ('windows', 'windows'),
        ('linux', 'linux'),
      ]) {
        final service = PushNotificationService(
          client: _FakePushClient(),
          tokenStore: _CapturingTokenStore(),
          platform: input,
        );
        expect(service.platform, expected, reason: input);
      }
    });

    test('sign-in stores the token with a lowercase platform', () async {
      final store = _CapturingTokenStore();
      final service = PushNotificationService(
        client: _FakePushClient(),
        tokenStore: store,
        platform: 'iOS',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      expect(store.savedPlatforms, ['ios']);
    });

    test('Firestore token store lowercases at the write boundary', () async {
      final firestore = FakeFirebaseFirestore();
      final store = FirestoreDeviceTokenStore(firestore: firestore);
      await store.saveToken(
        actorUid: 'donor-1',
        uid: 'donor-1',
        token: 'token-1',
        platform: 'macOS',
      );
      final docs = await firestore.collection('deviceTokens').get();
      expect(docs.docs.single.data()['platform'], 'macos');
    });
  });
}

class _FakePushClient implements PushMessagingClient {
  @override
  Future<PushPermissionStatus> requestPermission() async =>
      PushPermissionStatus.authorized;

  @override
  Future<String?> getToken() async => 'token-1';

  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();

  @override
  Stream<PushMessage> get onForegroundMessage =>
      const Stream<PushMessage>.empty();

  @override
  Stream<PushMessage> get onMessageOpenedApp =>
      const Stream<PushMessage>.empty();

  @override
  Future<PushMessage?> getInitialMessage() async => null;
}

class _CapturingTokenStore implements DeviceTokenStore {
  final List<String> savedPlatforms = [];

  @override
  Future<void> saveToken({
    required String actorUid,
    required String uid,
    required String token,
    required String platform,
  }) async {
    savedPlatforms.add(platform);
  }

  @override
  Future<void> removeToken({
    required String actorUid,
    required String uid,
    required String token,
  }) async {}

  @override
  Future<List<String>> tokensForOwnUser({
    required String actorUid,
    required String uid,
  }) async => const [];
}
