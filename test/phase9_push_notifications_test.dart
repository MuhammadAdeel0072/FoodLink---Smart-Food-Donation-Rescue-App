import 'dart:async';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodlink/app.dart';
import 'package:foodlink/repositories/firestore_device_token_store.dart';
import 'package:foodlink/repositories/push_notification_service.dart';
import 'package:foodlink/screens/donor/donor_notifications_screen.dart';
import 'package:foodlink/state/donor_state.dart';

import 'support/test_auth.dart';

/// Phase 9 — push notifications (FR-56), client side.
///
/// Everything runs against fakes: no live FCM, no method channel,
/// no real token. Delivery itself is trusted Functions logic
/// (source only, not deployed); these tests prove permission
/// handling, token lifecycle, foreground display, tap routing and
/// duplicate suppression, plus the rules shape for the token store.
class FakePushMessagingClient implements PushMessagingClient {
  FakePushMessagingClient({
    this.permission = PushPermissionStatus.authorized,
    this.token = 'token-1',
    this.initialMessage,
  });

  PushPermissionStatus permission;
  String? token;
  PushMessage? initialMessage;
  int permissionRequests = 0;

  final StreamController<String> refreshController =
      StreamController<String>.broadcast();
  final StreamController<PushMessage> foregroundController =
      StreamController<PushMessage>.broadcast();
  final StreamController<PushMessage> openedController =
      StreamController<PushMessage>.broadcast();

  @override
  Future<PushPermissionStatus> requestPermission() async {
    permissionRequests++;
    return permission;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  Stream<String> get onTokenRefresh => refreshController.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => foregroundController.stream;

  @override
  Stream<PushMessage> get onMessageOpenedApp => openedController.stream;

  @override
  Future<PushMessage?> getInitialMessage() async => initialMessage;
}

PushMessage msg(String type, {String notificationId = 'ntf-1'}) {
  return PushMessage(
    title: 'Title',
    body: 'Body',
    data: {
      'type': type,
      'relatedDonationId': 'don-1',
      'relatedRequestId': 'req-1',
      'notificationId': notificationId,
    },
  );
}

void main() {
  group('permission and token registration', () {
    test('authorized: token stored under the signed-in user', () async {
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: FakePushMessagingClient(),
        tokenStore: store,
        platform: 'android',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      expect(service.permission, PushPermissionStatus.authorized);
      expect(service.registeredToken, 'token-1');
      expect(
        await store.tokensForOwnUser(actorUid: 'donor-1', uid: 'donor-1'),
        ['token-1'],
      );
    });

    test('provisional permission also stores the token', () async {
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: FakePushMessagingClient(
          permission: PushPermissionStatus.provisional,
        ),
        tokenStore: store,
        platform: 'ios',
      );
      await service.onSignedIn(uid: 'ngo-1', role: 'NGO');
      expect(await store.tokensForOwnUser(actorUid: 'ngo-1', uid: 'ngo-1'), [
        'token-1',
      ]);
    });

    test('denied permission stores nothing and never throws', () async {
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: FakePushMessagingClient(
          permission: PushPermissionStatus.denied,
        ),
        tokenStore: store,
        platform: 'android',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      expect(service.permission, PushPermissionStatus.denied);
      expect(service.registeredToken, isNull);
      expect(
        await store.tokensForOwnUser(actorUid: 'donor-1', uid: 'donor-1'),
        isEmpty,
      );
      expect(service.lastError, isNull);
    });

    test('no token yet (APNs pending) is a quiet no-op', () async {
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: FakePushMessagingClient(token: null),
        tokenStore: store,
        platform: 'ios',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      expect(service.registeredToken, isNull);
      expect(service.lastError, isNull);
    });

    test('token refresh replaces the stored token', () async {
      final client = FakePushMessagingClient();
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: client,
        tokenStore: store,
        platform: 'android',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      client.refreshController.add('token-2');
      await Future<void>.delayed(Duration.zero);
      expect(service.registeredToken, 'token-2');
      expect(
        await store.tokensForOwnUser(actorUid: 'donor-1', uid: 'donor-1'),
        ['token-2'],
      );
    });

    test('logout removes the token; signed-out refresh is ignored', () async {
      final client = FakePushMessagingClient();
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: client,
        tokenStore: store,
        platform: 'android',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      await service.prepareForLogout();
      expect(service.registeredUid, isNull);
      expect(
        await store.tokensForOwnUser(actorUid: 'donor-1', uid: 'donor-1'),
        isEmpty,
      );
      client.refreshController.add('token-3');
      await Future<void>.delayed(Duration.zero);
      expect(
        await store.tokensForOwnUser(actorUid: 'donor-1', uid: 'donor-1'),
        isEmpty,
      );
    });
  });

  group('token store ownership', () {
    test("another user's tokens are unreachable (in-memory fake)", () async {
      final store = InMemoryDeviceTokenStore();
      await store.saveToken(
        actorUid: 'donor-1',
        uid: 'donor-1',
        token: 'token-1',
        platform: 'android',
      );
      expect(
        () => store.tokensForOwnUser(actorUid: 'ngo-1', uid: 'donor-1'),
        throwsStateError,
      );
      expect(
        () => store.saveToken(
          actorUid: 'ngo-1',
          uid: 'donor-1',
          token: 'forged',
          platform: 'android',
        ),
        throwsStateError,
      );
      expect(
        () => store.removeToken(
          actorUid: 'ngo-1',
          uid: 'donor-1',
          token: 'token-1',
        ),
        throwsStateError,
      );
    });

    test('Firestore store: save is idempotent, remove deletes, '
        'cross-user refused', () async {
      final firestore = FakeFirebaseFirestore();
      final store = FirestoreDeviceTokenStore(firestore: firestore);
      await store.saveToken(
        actorUid: 'donor-1',
        uid: 'donor-1',
        token: 'token-1',
        platform: 'android',
      );
      await store.saveToken(
        actorUid: 'donor-1',
        uid: 'donor-1',
        token: 'token-1',
        platform: 'android',
      );
      final docs = await firestore.collection('deviceTokens').get();
      expect(docs.docs, hasLength(1));
      expect(docs.docs.single.data()['uid'], 'donor-1');
      expect(docs.docs.single.data()['platform'], 'android');
      expect(
        () => store.tokensForOwnUser(actorUid: 'ngo-1', uid: 'donor-1'),
        throwsStateError,
      );
      await store.removeToken(
        actorUid: 'donor-1',
        uid: 'donor-1',
        token: 'token-1',
      );
      expect(
        await store.tokensForOwnUser(actorUid: 'donor-1', uid: 'donor-1'),
        isEmpty,
      );
      // Removing again succeeds (idempotent cleanup).
      await store.removeToken(
        actorUid: 'donor-1',
        uid: 'donor-1',
        token: 'token-1',
      );
    });
  });

  group('foreground, routing and duplicates', () {
    Future<(FakePushMessagingClient, PushNotificationService)> signedIn(
      String role,
    ) async {
      final client = FakePushMessagingClient();
      final service = PushNotificationService(
        client: client,
        tokenStore: InMemoryDeviceTokenStore(),
        platform: 'android',
      );
      await service.onSignedIn(uid: 'user-1', role: role);
      return (client, service);
    }

    test('foreground message surfaces once; duplicate suppressed', () async {
      final (client, service) = await signedIn('Donor');
      final seen = <PushMessage>[];
      final sub = service.foregroundMessages.listen(seen.add);
      client.foregroundController.add(msg('requestReceived'));
      client.foregroundController.add(msg('requestReceived'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, hasLength(1));
      await sub.cancel();
    });

    test('foreground message while signed out is not displayed', () async {
      final (client, service) = await signedIn('Donor');
      await service.prepareForLogout();
      final seen = <PushMessage>[];
      final sub = service.foregroundMessages.listen(seen.add);
      client.foregroundController.add(msg('requestReceived'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      await sub.cancel();
    });

    test('tap routing per role and event type', () async {
      for (final (role, target) in [
        ('Donor', PushRouteTarget.donorNotifications),
        ('NGO', PushRouteTarget.ngoNotifications),
        ('Admin', PushRouteTarget.adminDashboard),
      ]) {
        final route = PushRoute.fromMessage(msg('requestApproved'), role);
        expect(route?.target, target, reason: role);
        expect(route?.relatedRequestId, 'req-1');
      }
      // Account/verification events route too.
      expect(
        PushRoute.fromMessage(msg('verificationDecision'), 'NGO')?.target,
        PushRouteTarget.ngoNotifications,
      );
      expect(
        PushRoute.fromMessage(msg('accountStatusChanged'), 'Donor')?.target,
        PushRouteTarget.donorNotifications,
      );
    });

    test('unknown type or signed-out role routes nowhere', () {
      expect(PushRoute.fromMessage(msg('madeUpType'), 'Donor'), isNull);
      expect(PushRoute.fromMessage(msg('requestReceived'), null), isNull);
      expect(PushRoute.fromMessage(msg('requestReceived'), ''), isNull);
    });

    test('opened-app tap emits one route; duplicate tap suppressed', () async {
      final (client, service) = await signedIn('NGO');
      final routes = <PushRoute>[];
      final sub = service.openedRoutes.listen(routes.add);
      client.openedController.add(msg('requestApproved'));
      client.openedController.add(msg('requestApproved'));
      await Future<void>.delayed(Duration.zero);
      expect(routes, hasLength(1));
      expect(routes.single.target, PushRouteTarget.ngoNotifications);
      await sub.cancel();
    });

    test('initial (terminated-launch) message routes once', () async {
      final client = FakePushMessagingClient(
        initialMessage: msg('donationExpired'),
      );
      final service = PushNotificationService(
        client: client,
        tokenStore: InMemoryDeviceTokenStore(),
        platform: 'android',
      );
      await service.onSignedIn(uid: 'donor-1', role: 'Donor');
      final route = await service.initialRoute();
      expect(route?.target, PushRouteTarget.donorNotifications);
      expect(route?.type, 'donationExpired');
      expect(await service.initialRoute(), isNull);
    });

    test('catalogue covers the brief events', () {
      for (final type in [
        'requestReceived', // new pickup request to donor
        'requestApproved',
        'requestRejected',
        'donationExpired', // donation status updated
        'donationCollected',
        'verificationDecision', // account/verification status
        'accountStatusChanged',
      ]) {
        expect(pushNotificationTypes, contains(type), reason: type);
      }
    });
  });

  group('DonorState wiring', () {
    test('sign-in registers the token; signOut removes it first', () async {
      final store = InMemoryDeviceTokenStore();
      final service = PushNotificationService(
        client: FakePushMessagingClient(),
        tokenStore: store,
        platform: 'android',
      );
      final state = DonorState(
        auth: testAuthRepository(),
        seed: true,
        pushService: service,
      );
      final donor = loginAsSampleDonor(state);
      await Future<void>.delayed(Duration.zero);
      expect(await store.tokensForOwnUser(actorUid: donor.id, uid: donor.id), [
        'token-1',
      ]);
      await state.signOut();
      expect(state.currentDonor, isNull);
      expect(
        await store.tokensForOwnUser(actorUid: donor.id, uid: donor.id),
        isEmpty,
      );
      state.dispose();
    });

    testWidgets('foreground push shows in-app and View routes to '
        'donor notifications', (tester) async {
      final client = FakePushMessagingClient();
      final service = PushNotificationService(
        client: client,
        tokenStore: InMemoryDeviceTokenStore(),
        platform: 'android',
      );
      final state = DonorState(
        auth: testAuthRepository(),
        seed: true,
        pushService: service,
      );
      await tester.pumpWidget(FoodLinkApp(state: state));
      await tester.pumpAndSettle();
      // Sign in after the app (and its auth subscription) is up,
      // as in production.
      loginAsSampleDonor(state);
      await tester.pumpAndSettle();
      client.foregroundController.add(
        const PushMessage(
          title: 'New pickup request',
          body: 'An NGO requested your donation.',
          data: {
            'type': 'requestReceived',
            'relatedDonationId': 'don-1',
            'relatedRequestId': 'req-1',
            'notificationId': 'ntf-1',
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('New pickup request'), findsOneWidget);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.byType(DonorNotificationsScreen), findsOneWidget);
      state.dispose();
    });
  });

  group('rules shape (static; emulator run is owner-side)', () {
    final rules = File('firestore.rules')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');

    test('deviceTokens: own-token only, closed fields, deny default', () {
      expect(rules, contains('match /deviceTokens/{id}'));
      final section = rules.substring(
        rules.indexOf('match /deviceTokens/{id}'),
        rules.indexOf('match /pushDeliveries/{id}'),
      );
      // Every verb is bound to the caller's own uid.
      expect(
        'request.auth.uid'.allMatches(section).length,
        greaterThanOrEqualTo(4),
      );
      expect(section, contains("'uid', 'token', 'platform'"));
      expect(section, contains('boundedString'));
      // No admin read of other users' tokens, no client send path.
      expect(section, isNot(contains('isAdmin()')));
    });

    test('pushDeliveries is server-only', () {
      expect(rules, contains('match /pushDeliveries/{id}'));
      final section = rules.substring(
        rules.indexOf('match /pushDeliveries/{id}'),
      );
      expect(
        section,
        contains('allow read, create, update, delete: if false;'),
      );
    });
  });
}
