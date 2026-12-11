import 'dart:async';

import 'package:flutter/material.dart';

import 'repositories/push_notification_service.dart';
import 'screens/admin_dashboard.dart';
import 'screens/auth_gate_screen.dart';
import 'screens/donor/donor_notifications_screen.dart';
import 'screens/ngo/ngo_notifications_screen.dart';
import 'state/donor_state.dart';

/// Root widget. Expiry (SRS FR-48, BR-14, decision DEC-04) is evaluated
/// when the app starts and every time it returns to the foreground, in
/// addition to the checks inside each workflow. In the Firebase phase
/// this is the scheduled `expireDonations` function.
class FoodLinkApp extends StatefulWidget {
  const FoodLinkApp({super.key, this.state});

  /// State to evaluate; defaults to [DonorState.instance].
  final DonorState? state;

  @override
  State<FoodLinkApp> createState() => _FoodLinkAppState();
}

class _FoodLinkAppState extends State<FoodLinkApp> with WidgetsBindingObserver {
  DonorState get _state => widget.state ?? DonorState.instance;

  /// Push tap routing (Phase 9) navigates from outside the widget
  /// tree (background/terminated notification taps).
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final List<StreamSubscription<dynamic>> _pushSubscriptions = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.processExpiry();
    _wirePushNotifications();
  }

  /// Foreground pushes surface in-app (the system does not display
  /// them); tapped pushes route to the signed-in role's
  /// notification surface. No push service (tests) is a no-op, and
  /// nothing routes while signed out — the service resolves routes
  /// against the signed-in role only.
  void _wirePushNotifications() {
    final push = _state.pushService;
    if (push == null) return;
    _pushSubscriptions.add(
      push.foregroundMessages.listen((message) {
        final context = _navigatorKey.currentContext;
        if (context == null || !context.mounted) return;
        if (_state.currentDonor == null) return;
        final route = PushRoute.fromMessage(message, _state.currentDonor?.role);
        _showForegroundBanner(context, message, route);
      }),
    );
    _pushSubscriptions.add(push.openedRoutes.listen(_openPushRoute));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final route = await push.initialRoute();
      if (route != null) _openPushRoute(route);
    });
  }

  /// Foreground banner via the navigator overlay. A SnackBar is
  /// unreliable here: the role shell's IndexedStack registers
  /// several Scaffolds (one per tab, most offstage), and the
  /// messenger can attach to an offstage one. The overlay is
  /// always the visible layer.
  OverlayEntry? _foregroundBanner;
  Timer? _foregroundBannerTimer;

  void _showForegroundBanner(
    BuildContext context,
    PushMessage message,
    PushRoute? route,
  ) {
    _dismissForegroundBanner();
    final overlay = _navigatorKey.currentState?.overlay;
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        left: 16,
        right: 16,
        bottom: 96,
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          color: const Color(0xFF123B2A),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              children: [
                const Icon(
                  Icons.notifications_active_outlined,
                  color: Colors.white,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message.title.isEmpty
                        ? 'You have a new notification.'
                        : message.title,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                if (route != null)
                  TextButton(
                    onPressed: () {
                      _dismissForegroundBanner();
                      _openPushRoute(route);
                    },
                    child: const Text(
                      'View',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: _dismissForegroundBanner,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    _foregroundBanner = entry;
    overlay.insert(entry);
    _foregroundBannerTimer = Timer(
      const Duration(seconds: 5),
      _dismissForegroundBanner,
    );
  }

  void _dismissForegroundBanner() {
    _foregroundBannerTimer?.cancel();
    _foregroundBannerTimer = null;
    _foregroundBanner?.remove();
    _foregroundBanner = null;
  }

  void _openPushRoute(PushRoute route) {
    if (_state.currentDonor == null) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    final screen = switch (route.target) {
      PushRouteTarget.donorNotifications => DonorNotificationsScreen(
        state: _state,
      ),
      PushRouteTarget.ngoNotifications => NgoNotificationsScreen(state: _state),
      PushRouteTarget.adminDashboard => AdminDashboard(state: _state),
    };
    navigator.push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  void dispose() {
    _dismissForegroundBanner();
    for (final subscription in _pushSubscriptions) {
      unawaited(subscription.cancel());
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) _state.processExpiry();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'FoodLink',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF16845B)),
        scaffoldBackgroundColor: const Color(0xFFF7FAF8),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7FAF8),
          centerTitle: true,
          elevation: 0,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: Color(0xFFE3EBE6)),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            backgroundColor: const Color(0xFF16845B),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      // The auth gate (Phase 2) owns the top level: it shows a loading
      // state until the session resolves, Welcome when signed out, and
      // the role dashboard when signed in. Nothing else decides which
      // top-level screen shows.
      home: AuthGateScreen(state: _state),
    );
  }
}
