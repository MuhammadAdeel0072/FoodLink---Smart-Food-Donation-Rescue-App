import 'package:flutter/material.dart';

import 'screens/auth_gate_screen.dart';
import 'state/donor_state.dart';

/// Root widget. Expiry (SRS FR-48, BR-14, decision DEC-04) is evaluated
/// when the app starts and every time it returns to the foreground, in
/// addition to the checks inside each workflow. Notifications are
/// in-app only (Spark plan, no FCM): the notification screens read
/// the realtime `notifications` records, so there is no push
/// foreground banner or tap routing to wire here.
class FoodLinkApp extends StatefulWidget {
  const FoodLinkApp({super.key, this.state});

  /// State to evaluate; defaults to [DonorState.instance].
  final DonorState? state;

  @override
  State<FoodLinkApp> createState() => _FoodLinkAppState();
}

class _FoodLinkAppState extends State<FoodLinkApp> with WidgetsBindingObserver {
  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.processExpiry();
  }

  @override
  void dispose() {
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
