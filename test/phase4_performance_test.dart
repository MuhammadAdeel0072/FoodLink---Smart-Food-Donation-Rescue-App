import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/models/donation_history_model.dart';
import 'package:foodlink/models/donation_model.dart';
import 'package:foodlink/models/local_attachment.dart';
import 'package:foodlink/models/notification_model.dart';
import 'package:foodlink/models/user_model.dart';
import 'package:foodlink/repositories/donation_image_store.dart';
import 'package:foodlink/repositories/donation_repository.dart';
import 'package:foodlink/repositories/firestore_donation_image_store.dart';
import 'package:foodlink/repositories/firestore_pickup_request_repository.dart';
import 'package:foodlink/repositories/pickup_request_repository.dart';
import 'package:foodlink/screens/ngo/ngo_browse_donations_screen.dart';
import 'package:foodlink/state/donor_state.dart';
import 'package:foodlink/widgets/donor/attachment_widgets.dart';

import 'support/attachments.dart';
import 'support/test_auth.dart';

/// Phase 4 (performance): counting-fake tests for the reload
/// guard, the image cache, the notification/event caps and the
/// real NGO browse refresh. The shared-auth-stream single
/// resolution test lives in firebase_auth_repository_test.dart,
/// where the fake Firebase platform harness is.
void main() {
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  group('P1 auth-emission reload guard', () {
    test('profile edits do not reload; verification change does', () async {
      final donations = _CountingDonationStore();
      final pickups = _CountingPickupStore();
      final state = DonorState(
        auth: testAuthRepository(),
        donationStore: donations,
        requestStore: pickups,
      );
      addTearDown(state.dispose);

      loginAsSampleDonor(state);
      await settle();
      expect(donations.listByDonorCalls, 1);
      expect(pickups.loadForUserCalls, 1);

      // One profile save (name + phone + donor type): a single
      // session emission, and no Firestore reload behind it.
      // Before the guard this was two emissions and two full
      // reloads (donations + pickups each).
      state.updateDonorProfile(
        name: 'Adeel K.',
        phone: '0300-7654321',
        donorType: 'Restaurant',
      );
      await settle();
      expect(state.currentDonor?.name, 'Adeel K.');
      expect(state.currentDonor?.donorType, 'Restaurant');
      expect(donations.listByDonorCalls, 1);
      expect(pickups.loadForUserCalls, 1);

      // A bare repeat emission for the same session scope is
      // also skipped.
      state.auth.updateProfile(name: 'Adeel Khan', phone: '0300-1234567');
      await settle();
      expect(donations.listByDonorCalls, 1);
      expect(pickups.loadForUserCalls, 1);
    });

    test('NGO verification change reloads pickup data', () async {
      final donations = _CountingDonationStore();
      final pickups = _CountingPickupStore();
      final state = DonorState(
        auth: testAuthRepository(),
        donationStore: donations,
        requestStore: pickups,
      );
      addTearDown(state.dispose);

      final ngo = loginAsSampleNgo(state);
      await settle();
      expect(donations.listAvailableCalls, 1);
      expect(pickups.loadForUserCalls, 1);

      // Profile-only edit: no reload.
      state.updateNgoProfile(
        fullName: 'Community Kitchen',
        description: 'Updated description',
        workingArea: 'G-9, Islamabad',
        communitiesServed: 'Families in G-9',
        phone: '0301-9999999',
      );
      await settle();
      expect(pickups.loadForUserCalls, 1);

      // Verification scope changes: reload (donations become
      // unreadable while pending, so no listAvailable query;
      // pickup data still reloads).
      state.auth.updateTrustedFields(
        ngo.copyWith(verificationStatus: NgoVerificationStatus.pending),
      );
      await settle();
      expect(pickups.loadForUserCalls, 2);
      expect(donations.listAvailableCalls, 1);
    });

    test('a failed load is retried on the next emission', () async {
      final donations = _CountingDonationStore();
      final pickups = _CountingPickupStore()..failNextLoad = true;
      final state = DonorState(
        auth: testAuthRepository(),
        donationStore: donations,
        requestStore: pickups,
      );
      addTearDown(state.dispose);

      loginAsSampleDonor(state);
      await settle();
      expect(pickups.loadForUserCalls, 1);
      expect(state.pickupSyncError, isNotNull);

      // The guard only records successful loads, so even a
      // profile emission retries after a failure.
      state.auth.updateProfile(name: 'Adeel K.', phone: '0300-1234567');
      await settle();
      expect(pickups.loadForUserCalls, 2);
      expect(state.pickupSyncError, isNull);
    });
  });

  group('P5 image cache', () {
    final jpegBytes = Uint8List.fromList([...jpegHeader, 1, 2, 3]);
    final pngBytes = Uint8List.fromList([...pngHeader, 4, 5, 6]);

    test('Firestore store fetches once per ref until a mutation', () async {
      final firestore = FakeFirebaseFirestore();
      final store = FirestoreDonationImageStore(firestore: firestore);
      final first = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: jpegBytes,
        type: AttachmentType.jpeg,
        existingCount: 0,
      );
      final second = await store.uploadImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        bytes: pngBytes,
        type: AttachmentType.png,
        existingCount: 1,
      );

      expect(await store.downloadBytes(first), jpegBytes);
      // Change the document behind the store's back: a cached
      // ref must not re-read it.
      await firestore.collection('donationImages').doc('don-1').update({
        'data1': base64Encode(pngBytes),
        'type1': 'image/png',
      });
      expect(await store.downloadBytes(first), jpegBytes);
      // Concurrent displays of one ref share the fetch.
      final both = await Future.wait([
        store.downloadBytes(second),
        store.downloadBytes(second),
      ]);
      expect(both, [pngBytes, pngBytes]);

      // A mutation through the store invalidates the donation:
      // the replaced slot reads fresh.
      final replacement = Uint8List.fromList([...jpegHeader, 9, 9]);
      await store.replaceImage(
        actorUid: 'donor-a',
        donorUid: 'donor-a',
        donationId: 'don-1',
        oldRef: first,
        bytes: replacement,
        type: AttachmentType.jpeg,
      );
      expect(await store.downloadBytes(first), replacement);
    });

    test('download decodes only the requested slot', () async {
      final firestore = FakeFirebaseFirestore();
      final store = FirestoreDonationImageStore(firestore: firestore);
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
      // Corrupt slot 1's base64: slot 2 must still display,
      // because only its own slot is decoded.
      await firestore.collection('donationImages').doc('don-1').update({
        'data1': '!!!not-base64!!!',
      });
      expect(
        await store.downloadBytes('donationImages/don-1/image2'),
        pngBytes,
      );
      await expectLater(
        store.downloadBytes('donationImages/don-1/image1'),
        throwsStateError,
      );
    });

    testWidgets('StoredPhoto does not refetch on rebuild', (tester) async {
      final store = _CountingImageStore(pngBytes);
      Widget app() => MaterialApp(
        home: Scaffold(
          body: StoredPhoto(
            imageRef: 'donationImages/don-1/image1',
            store: store,
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pump();
      expect(store.downloadCalls, 1);
      // Rebuilds (parent setState, AnimatedBuilder ticks) reuse
      // the future held in state.
      await tester.pumpWidget(app());
      await tester.pump();
      await tester.pumpWidget(app());
      await tester.pump();
      expect(store.downloadCalls, 1);
    });
  });

  group('P4 notification/event caps', () {
    final base = DateTime(2026, 1, 1);

    test('in-memory snapshot returns newest 100 of each', () async {
      final donation = DonationModel(
        id: 'don-1',
        donorId: 'donor-1',
        donorName: 'Adeel Khan',
        foodName: 'Rice',
        category: 'Cooked Food',
        quantity: 10,
        unit: 'portions',
        safeUseDeadline: base.add(const Duration(days: 30)),
        pickupStart: base,
        pickupEnd: base.add(const Duration(days: 1)),
        pickupArea: 'F-7',
        createdAt: base,
        updatedAt: base,
      );
      final repo = InMemoryPickupRequestRepository(
        seedDonations: [donation],
        seedEvents: [
          for (var i = 0; i < 150; i++)
            DonationHistoryModel(
              id: 'evt-$i',
              donationId: 'don-1',
              donationName: 'Rice',
              eventType: 'requestReceived',
              description: 'event $i',
              timestamp: base.add(Duration(minutes: i)),
            ),
        ],
        seedNotifications: [
          for (var i = 0; i < 150; i++)
            NotificationModel(
              id: 'ntf-$i',
              recipientId: 'donor-1',
              type: 'requestReceived',
              title: 't$i',
              body: 'b',
              createdAt: base.add(Duration(minutes: i)),
            ),
        ],
      );
      final donor = UserModel(
        id: 'donor-1',
        name: 'Adeel Khan',
        email: 'adeel@foodlink.demo',
        phone: '',
        role: 'Donor',
        emailVerified: true,
      );
      final snapshot = await repo.loadForUser(donor);
      expect(snapshot.events, hasLength(maxLoadedPickupEvents));
      expect(snapshot.events.first.id, 'evt-149');
      expect(snapshot.events.last.id, 'evt-50');
      expect(snapshot.notifications, hasLength(maxLoadedNotifications));
      expect(snapshot.notifications.first.id, 'ntf-149');
      expect(snapshot.notifications.last.id, 'ntf-50');
    });

    test('Firestore queries cap events/notifications newest first', () async {
      final firestore = FakeFirebaseFirestore();
      for (var i = 0; i < 150; i++) {
        await firestore.collection('notifications').doc('ntf-$i').set({
          'recipientUid': 'donor-1',
          'recipientRole': null,
          'actorUid': 'ngo-1',
          'type': 'requestReceived',
          'title': 't$i',
          'body': 'b',
          'relatedDonationId': null,
          'relatedRequestId': null,
          'createdAt': Timestamp.fromDate(base.add(Duration(minutes: i))),
          'readAt': null,
        });
        await firestore.collection('pickupEvents').doc('evt-$i').set({
          'donationId': 'don-missing',
          'requestId': null,
          'donorUid': 'donor-1',
          'ngoUid': null,
          'actorUid': 'donor-1',
          'actorRole': 'Donor',
          'actorName': 'Adeel',
          'eventType': 'donationCreated',
          'description': 'event $i',
          'fromStatus': '',
          'toStatus': '',
          'requestFromStatus': '',
          'requestToStatus': '',
          'reason': '',
          'quantity': null,
          'eventAt': Timestamp.fromDate(base.add(Duration(minutes: i))),
        });
      }
      final repo = FirestorePickupRequestRepository(firestore: firestore);
      final donor = UserModel(
        id: 'donor-1',
        name: 'Adeel Khan',
        email: 'adeel@foodlink.demo',
        phone: '',
        role: 'Donor',
        emailVerified: true,
      );
      final snapshot = await repo.loadForUser(donor);
      expect(snapshot.notifications, hasLength(maxLoadedNotifications));
      expect(snapshot.notifications.first.id, 'ntf-149');
      expect(snapshot.notifications.last.id, 'ntf-50');
      expect(snapshot.events, hasLength(maxLoadedPickupEvents));
      expect(snapshot.events.first.id, 'evt-149');
      expect(snapshot.events.last.id, 'evt-50');
    });
  });

  group('P6 real refresh', () {
    testWidgets('NGO browse refresh re-reads Firestore stores', (tester) async {
      final donations = _CountingDonationStore();
      final pickups = _CountingPickupStore();
      final state = DonorState(
        auth: testAuthRepository(),
        donationStore: donations,
        requestStore: pickups,
      );
      addTearDown(state.dispose);
      loginAsSampleNgo(state);
      // testWidgets runs in fake-async: pump microtasks instead
      // of awaiting real timers.
      for (var i = 0; i < 10; i++) {
        await tester.pump(Duration.zero);
      }
      expect(donations.listAvailableCalls, 1);
      expect(pickups.loadForUserCalls, 1);

      await tester.pumpWidget(
        MaterialApp(home: NgoBrowseDonationsScreen(state: state)),
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      for (var i = 0; i < 10; i++) {
        await tester.pump(Duration.zero);
      }
      await tester.pump();
      // Before: refresh only repainted the stale cache (0 reads).
      expect(donations.listAvailableCalls, 2);
      expect(pickups.loadForUserCalls, 2);
    });
  });
}

/// DonationStore fake counting list queries.
class _CountingDonationStore implements DonationStore {
  final InMemoryDonationRepository _inner = InMemoryDonationRepository();
  int listByDonorCalls = 0;
  int listAvailableCalls = 0;
  int listAllCalls = 0;

  @override
  Future<List<DonationModel>> listByDonor(String donorUid) {
    listByDonorCalls++;
    return _inner.listByDonor(donorUid);
  }

  @override
  Future<List<DonationModel>> listAvailable() {
    listAvailableCalls++;
    return _inner.listAvailable();
  }

  @override
  Future<List<DonationModel>> listAll() {
    listAllCalls++;
    return _inner.listAll();
  }

  @override
  Future<DonationModel> createDonation(
    DonationModel donation, {
    required String actorUid,
  }) => _inner.createDonation(donation, actorUid: actorUid);

  @override
  Future<DonationModel> updateDonation(
    DonationModel donation, {
    required String actorUid,
  }) => _inner.updateDonation(donation, actorUid: actorUid);

  @override
  Future<DonationModel> cancelDonation(
    String donationId, {
    required String actorUid,
    required String reason,
  }) => _inner.cancelDonation(donationId, actorUid: actorUid, reason: reason);

  @override
  Future<DonationModel?> getDonationById(String id) =>
      _inner.getDonationById(id);

  @override
  Stream<List<DonationModel>> watchByDonor(String donorUid) =>
      _inner.watchByDonor(donorUid);

  @override
  Stream<List<DonationModel>> watchAvailable() => _inner.watchAvailable();
}

/// PickupRequestStore fake counting loads.
class _CountingPickupStore implements PickupRequestStore {
  final InMemoryPickupRequestRepository _inner =
      InMemoryPickupRequestRepository();
  int loadForUserCalls = 0;
  bool failNextLoad = false;

  @override
  Future<PickupDataSnapshot> loadForUser(UserModel actor) async {
    loadForUserCalls++;
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError('simulated load failure');
    }
    return _inner.loadForUser(actor);
  }

  @override
  Future<void> applyChanges(PickupSyncBatch batch) =>
      _inner.applyChanges(batch);

  @override
  Future<void> markNotificationRead({
    required UserModel actor,
    required String notificationId,
    required DateTime readAt,
  }) => _inner.markNotificationRead(
    actor: actor,
    notificationId: notificationId,
    readAt: readAt,
  );

  @override
  Future<void> markAllNotificationsRead({
    required UserModel actor,
    required DateTime readAt,
  }) => _inner.markAllNotificationsRead(actor: actor, readAt: readAt);
}

/// Image store fake counting downloads.
class _CountingImageStore implements DonationImageStore {
  _CountingImageStore(this.bytes);

  final Uint8List bytes;
  int downloadCalls = 0;

  @override
  Future<Uint8List> downloadBytes(String ref) async {
    downloadCalls++;
    return bytes;
  }

  @override
  Future<String> uploadImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required Uint8List bytes,
    required AttachmentType type,
    required int existingCount,
    void Function(double progress)? onProgress,
  }) => throw UnimplementedError();

  @override
  Future<String> replaceImage({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required String oldRef,
    required Uint8List bytes,
    required AttachmentType type,
    void Function(double progress)? onProgress,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteImage({
    required String actorUid,
    required String donorUid,
    required String ref,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteDonationImages({
    required String actorUid,
    required String donorUid,
    required String donationId,
    required List<String> refs,
  }) => throw UnimplementedError();
}
