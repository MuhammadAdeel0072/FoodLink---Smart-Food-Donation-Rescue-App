import 'dart:async';

/// Push notifications (Phase 9, SRS FR-56).
///
/// Architecture: the in-app `notifications/{id}` document written by
/// the workflow (Phase 6) is the ONE event source. A trusted Cloud
/// Function (`sendPushForNotification`, source only — not deployed,
/// DEC-05/DEC-09) triggers on that document, resolves the recipient's
/// device tokens from `deviceTokens/{id}`, and sends via FCM. The
/// client NEVER sends a push and never names a recipient: it only
/// registers its own device token, displays foreground messages, and
/// routes taps. Until the Functions deploy, no push is delivered —
/// the in-app record remains the durable history (FR-58).
///
/// This file is pure Dart (no Firebase imports) so the whole client
/// behaviour is unit-testable against fakes, the same seam pattern
/// as auth/donations/requests/images. The real FCM client lives in
/// `firebase_push_messaging_client.dart`; the Firestore token store
/// in `firestore_device_token_store.dart`.

/// Notification permission as the app cares about it. Denied is a
/// normal state: the app works fully without push (in-app
/// notifications are unaffected).
enum PushPermissionStatus { authorized, provisional, denied, notDetermined }

extension PushPermissionStatusX on PushPermissionStatus {
  /// Whether a device token may be stored for delivery. Provisional
  /// (iOS quiet delivery) counts; denied/notDetermined do not — a
  /// denied permission is respected, not worked around.
  bool get allowsTokenStorage =>
      this == PushPermissionStatus.authorized ||
      this == PushPermissionStatus.provisional;
}

/// A push message as the app consumes it, whatever the platform
/// payload shape was. [data] carries only routing fields written by
/// trusted logic (`type`, `relatedDonationId`, `relatedRequestId`,
/// `notificationId`) — never an address, phone or pickup code
/// (FR-59).
class PushMessage {
  const PushMessage({
    this.title = '',
    this.body = '',
    this.data = const {},
    this.messageId,
  });

  final String title;
  final String body;
  final Map<String, String> data;
  final String? messageId;

  String get type => data['type'] ?? '';
  String get relatedDonationId => data['relatedDonationId'] ?? '';
  String get relatedRequestId => data['relatedRequestId'] ?? '';
  String get notificationId => data['notificationId'] ?? '';

  /// Identity for client-side duplicate suppression: the trusted
  /// notification document ID when present, else the FCM message
  /// ID, else the routing triple. The same transition delivered
  /// twice (foreground + opened-app, or an FCM retry) is handled
  /// once.
  String get dedupeKey {
    if (notificationId.isNotEmpty) return 'n:$notificationId';
    if (messageId != null && messageId!.isNotEmpty) return 'm:$messageId';
    return 't:$type:$relatedDonationId:$relatedRequestId';
  }
}

/// Every in-app notification type the workflow writes (Phase 6/8),
/// mapped to whether it is push-worthy. This catalogue is mirrored
/// in `functions/src/validation.ts` (`pushNotificationTypes`); the
/// two must stay in step — an unknown type is never pushed.
const Set<String> pushNotificationTypes = {
  // Pickup requests (donor/NGO).
  'requestReceived',
  'requestApproved',
  'requestRejected',
  'requestCancelled',
  'rescheduleProposed',
  'pickupCancelled',
  'pickupExpired',
  'handoverConfirmed',
  'collectionRefused',
  'noShowReported',
  // Donation status.
  'donationUpdated',
  'donationCancelled',
  'donationCollected',
  'donationDelivered',
  'donationExpired',
  'donationHidden',
  'donationRemoved',
  'donationRestored',
  // Account / verification.
  'verificationSubmitted',
  'verificationDecision',
  'accountStatusChanged',
  // Disputes / issues (Admin + participants).
  'disputeOpened',
  'disputeResolved',
  'issueReported',
  'issueUpdated',
};

/// Where a tapped push lands. Routing is by the signed-in role: the
/// role's notification list is the durable record for every event,
/// and its existing per-item targets (donation/request/account
/// screens) take the user the rest of the way. A push never routes
/// a signed-out user anywhere (see [PushRoute.fromMessage]).
enum PushRouteTarget { donorNotifications, ngoNotifications, adminDashboard }

class PushRoute {
  const PushRoute({
    required this.target,
    required this.type,
    this.relatedDonationId = '',
    this.relatedRequestId = '',
  });

  final PushRouteTarget target;
  final String type;
  final String relatedDonationId;
  final String relatedRequestId;

  /// Resolves a tap to a route, or null when there is nothing safe
  /// to open: signed out, unknown role, or a type outside the
  /// catalogue (a forged/foreign payload opens nothing).
  static PushRoute? fromMessage(PushMessage message, String? role) {
    if (!pushNotificationTypes.contains(message.type)) return null;
    final target = switch (role) {
      'Donor' => PushRouteTarget.donorNotifications,
      'NGO' => PushRouteTarget.ngoNotifications,
      'Admin' => PushRouteTarget.adminDashboard,
      _ => null,
    };
    if (target == null) return null;
    return PushRoute(
      target: target,
      type: message.type,
      relatedDonationId: message.relatedDonationId,
      relatedRequestId: message.relatedRequestId,
    );
  }
}

/// The platform messaging surface, behind a seam. Production is
/// `FirebasePushMessagingClient`; tests use a fake.
abstract class PushMessagingClient {
  /// Asks for notification permission (system prompt where the
  /// platform has one). Never throws for a denial.
  Future<PushPermissionStatus> requestPermission();

  /// The current FCM registration token, or null when the platform
  /// cannot issue one yet (e.g. iOS before APNs registration).
  Future<String?> getToken();

  /// Token rotations. The service re-stores under the signed-in
  /// user; a refresh while signed out is ignored (the next sign-in
  /// stores the then-current token).
  Stream<String> get onTokenRefresh;

  /// Messages arriving while the app is in the foreground. The
  /// system does not display these; the app surfaces them in-app.
  Stream<PushMessage> get onForegroundMessage;

  /// Taps on system-displayed notifications (background state).
  Stream<PushMessage> get onMessageOpenedApp;

  /// The notification that launched the app from terminated state,
  /// if any. Consumed once.
  Future<PushMessage?> getInitialMessage();
}

/// Device-token persistence (`deviceTokens/{id}`: uid, token,
/// platform, createdAt, updatedAt — implementation plan §3/§6).
/// Every operation names its [actorUid]; a user manages only their
/// own tokens, enforced here and in `firestore.rules`. There is no
/// API to read another user's tokens, and no send API at all.
abstract class DeviceTokenStore {
  /// Stores (or refreshes) [token] for [uid]. Idempotent per
  /// (uid, token): re-registering the same device updates
  /// `updatedAt` instead of duplicating the document.
  Future<void> saveToken({
    required String actorUid,
    required String uid,
    required String token,
    required String platform,
  });

  /// Removes [token] from [uid]'s tokens (logout cleanup).
  /// Removing an absent token succeeds (idempotent).
  Future<void> removeToken({
    required String actorUid,
    required String uid,
    required String token,
  });

  /// The caller's own stored tokens. Throws [StateError] when
  /// [actorUid] is not [uid] — another user's tokens are
  /// unreachable through this repository, by construction.
  Future<List<String>> tokensForOwnUser({
    required String actorUid,
    required String uid,
  });
}

/// In-memory [DeviceTokenStore]: the test fake, enforcing the same
/// ownership rule as the Firestore store and the rules.
class InMemoryDeviceTokenStore implements DeviceTokenStore {
  final Map<String, Set<String>> _tokensByUid = {};

  void _requireOwn(String actorUid, String uid) {
    if (actorUid != uid) {
      throw StateError('A user can only manage their own device tokens.');
    }
  }

  @override
  Future<void> saveToken({
    required String actorUid,
    required String uid,
    required String token,
    required String platform,
  }) async {
    _requireOwn(actorUid, uid);
    if (token.isEmpty) throw ArgumentError('Token must not be empty.');
    (_tokensByUid[uid] ??= <String>{}).add(token);
  }

  @override
  Future<void> removeToken({
    required String actorUid,
    required String uid,
    required String token,
  }) async {
    _requireOwn(actorUid, uid);
    _tokensByUid[uid]?.remove(token);
  }

  @override
  Future<List<String>> tokensForOwnUser({
    required String actorUid,
    required String uid,
  }) async {
    _requireOwn(actorUid, uid);
    return (_tokensByUid[uid] ?? const <String>{}).toList();
  }
}

/// Orchestrates permission, token registration/refresh/cleanup,
/// foreground display and tap routing for the signed-in user.
///
/// Every platform/store failure is caught and recorded in
/// [lastError]: push is an enhancement (FR-58) and must never break
/// sign-in, logout, or any workflow.
class PushNotificationService {
  PushNotificationService({
    required this.client,
    required this.tokenStore,
    required String platform,
  }) : platform = platform.toLowerCase();

  final PushMessagingClient client;
  final DeviceTokenStore tokenStore;

  /// Platform label stored with the token, always lowercase
  /// ('android', 'ios', 'macos', …): `firestore.rules` allows only
  /// the lowercase enum, while `TargetPlatform.name` yields
  /// 'iOS'/'macOS' — which the rules denied, silently breaking
  /// device-token registration on Apple platforms. Normalised
  /// here so no caller can reintroduce the casing.
  final String platform;

  PushPermissionStatus _permission = PushPermissionStatus.notDetermined;
  String? _uid;
  String? _role;
  String? _token;
  Object? _lastError;
  bool _started = false;
  final Set<String> _handledMessageKeys = {};
  final StreamController<PushMessage> _foreground =
      StreamController<PushMessage>.broadcast();
  final StreamController<PushRoute> _openedRoutes =
      StreamController<PushRoute>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  PushPermissionStatus get permission => _permission;
  String? get registeredUid => _uid;
  String? get registeredToken => _token;
  Object? get lastError => _lastError;

  /// Foreground pushes for the UI to surface in-app (deduplicated).
  Stream<PushMessage> get foregroundMessages => _foreground.stream;

  /// Routes from tapped pushes (background/terminated), resolved
  /// against the signed-in role at tap time.
  Stream<PushRoute> get openedRoutes => _openedRoutes.stream;

  /// Subscribes to token refresh / foreground / opened-app once.
  /// Called on first sign-in; safe to call again.
  void _start() {
    if (_started) return;
    _started = true;
    _subscriptions.add(
      client.onTokenRefresh.listen((token) {
        final uid = _uid;
        if (uid == null) return; // next sign-in stores current token
        unawaited(_storeToken(uid, token));
      }, onError: _recordError),
    );
    _subscriptions.add(
      client.onForegroundMessage.listen((message) {
        if (_uid == null) return; // signed out: display nothing
        if (!_handledMessageKeys.add(message.dedupeKey)) return;
        _foreground.add(message);
      }, onError: _recordError),
    );
    _subscriptions.add(
      client.onMessageOpenedApp.listen((message) {
        final route = _routeFor(message);
        if (route != null) _openedRoutes.add(route);
      }, onError: _recordError),
    );
  }

  PushRoute? _routeFor(PushMessage message) {
    if (!_handledMessageKeys.add(message.dedupeKey)) return null;
    return PushRoute.fromMessage(message, _role);
  }

  void _recordError(Object error) => _lastError = error;

  Future<void> _storeToken(String uid, String token) async {
    try {
      await tokenStore.saveToken(
        actorUid: uid,
        uid: uid,
        token: token,
        platform: platform,
      );
      final previous = _token;
      if (_uid == uid) _token = token;
      // Token rotation: the superseded token for this device is
      // removed so it cannot keep receiving (or be pruned later
      // as a surprise). Best-effort; trusted cleanup backstops.
      if (previous != null && previous != token) {
        await tokenStore.removeToken(actorUid: uid, uid: uid, token: previous);
      }
    } catch (error) {
      _recordError(error);
    }
  }

  /// Sign-in hook: request permission, then store the device token
  /// under [uid]. A different user signing in on the same device
  /// replaces the registration; the previous user's stale token
  /// document for this device is removed by trusted logic when the
  /// new registration lands (and by [prepareForLogout] on the
  /// normal logout path).
  Future<void> onSignedIn({required String uid, required String role}) async {
    _start();
    _uid = uid;
    _role = role;
    try {
      _permission = await client.requestPermission();
      if (!_permission.allowsTokenStorage) return;
      final token = await client.getToken();
      if (token == null || token.isEmpty) return;
      await _storeToken(uid, token);
    } catch (error) {
      _recordError(error);
    }
  }

  /// Logout hook, called BEFORE the Auth session ends so the
  /// token document can still be deleted under the owner's rules.
  /// Best-effort: a failure never blocks logout (trusted stale-
  /// token cleanup is the backstop).
  Future<void> prepareForLogout() async {
    final uid = _uid;
    final token = _token;
    _uid = null;
    _role = null;
    _token = null;
    if (uid == null || token == null) return;
    try {
      await tokenStore.removeToken(actorUid: uid, uid: uid, token: token);
    } catch (error) {
      _recordError(error);
    }
  }

  /// Session-ended hook (gate fail-closed sign-out, expiry): the
  /// registration is forgotten locally; deletion is attempted but
  /// will normally be refused post-sign-out, leaving the document
  /// for trusted cleanup. Nothing is displayed or routed while
  /// signed out.
  Future<void> onSignedOut() async {
    if (_uid == null) return;
    await prepareForLogout();
  }

  /// The route for the notification that launched the app, if any.
  /// Null when signed out or the payload is not in the catalogue.
  Future<PushRoute?> initialRoute() async {
    try {
      final message = await client.getInitialMessage();
      if (message == null) return null;
      return _routeFor(message);
    } catch (error) {
      _recordError(error);
      return null;
    }
  }
}
