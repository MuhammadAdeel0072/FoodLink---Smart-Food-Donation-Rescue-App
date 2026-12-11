import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../firebase_options.dart';
import 'push_notification_service.dart';

/// Background/terminated message entry point. Must be a top-level
/// function; registered in `main()` via
/// `FirebaseMessaging.onBackgroundMessage`.
///
/// Notification-payload messages are displayed by the system; there
/// is deliberately no UI or workflow work here. The in-app
/// `notifications/{id}` record (written by the workflow, Phase 6)
/// is already durable before any push is attempted, so nothing is
/// lost if this handler never runs (FR-58).
@pragma('vm:entry-point')
Future<void> foodLinkBackgroundMessageHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

/// Real FCM [PushMessagingClient]. Lazy instance access, the same
/// pattern as the other Firebase repositories, so constructing the
/// production state never touches the platform channel in tests.
class FirebasePushMessagingClient implements PushMessagingClient {
  FirebasePushMessagingClient({FirebaseMessaging? messaging})
    : _messaging = messaging;

  final FirebaseMessaging? _messaging;

  FirebaseMessaging get _fcm => _messaging ?? FirebaseMessaging.instance;

  PushMessage _map(RemoteMessage message) {
    return PushMessage(
      title: message.notification?.title ?? '',
      body: message.notification?.body ?? '',
      data: {
        for (final entry in message.data.entries)
          entry.key: entry.value?.toString() ?? '',
      },
      messageId: message.messageId,
    );
  }

  @override
  Future<PushPermissionStatus> requestPermission() async {
    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    // Foreground messages are surfaced in-app by the app itself;
    // suppress the system banner to avoid showing both.
    await _fcm.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: true,
      sound: false,
    );
    return switch (settings.authorizationStatus) {
      AuthorizationStatus.authorized => PushPermissionStatus.authorized,
      AuthorizationStatus.provisional => PushPermissionStatus.provisional,
      AuthorizationStatus.denied ||
      AuthorizationStatus.deniedPermanently => PushPermissionStatus.denied,
      AuthorizationStatus.notDetermined => PushPermissionStatus.notDetermined,
    };
  }

  // firebase_messaging 17 deprecates getToken/onTokenRefresh in
  // favour of register()/onRegistered, which yield the Firebase
  // Installation ID — not an FCM registration token. Trusted
  // delivery sends with Admin SDK multicast over registration
  // tokens, so the token APIs are used deliberately until the
  // server path moves to FID targeting.
  @override
  // ignore: deprecated_member_use
  Future<String?> getToken() => _fcm.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => _fcm.onTokenRefresh;

  @override
  Stream<PushMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage.map(_map);

  @override
  Stream<PushMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map(_map);

  @override
  Future<PushMessage?> getInitialMessage() async {
    final message = await _fcm.getInitialMessage();
    return message == null ? null : _map(message);
  }
}
