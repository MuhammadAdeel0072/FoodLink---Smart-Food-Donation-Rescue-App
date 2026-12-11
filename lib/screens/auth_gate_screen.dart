import 'dart:async';

import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../state/donor_state.dart';
import 'dashboard_screen.dart';
import 'welcome_screen.dart';

/// The authentication gate (Phase 2): the only place that decides which
/// top-level screen shows. It owns three states:
///
/// * **loading** — shown until the first auth-state event arrives, so a
///   restored session never flashes the welcome screen first;
/// * **signed-out** — [WelcomeScreen] (role selection, login, guest,
///   demo preview);
/// * **signed-in** — [DashboardScreen] for the signed-in user's role.
///
/// The gate listens to the repository's [authStateChanges], so sign-in,
/// registration, demo preview and sign-out all route through it — no
/// screen pushes a dashboard or pops back to Welcome itself any more.
/// That fixes the old back-button leak: the dashboard is the gate's
/// `home`, so there is no Welcome route underneath it to pop back to.
///
/// Role safety (Phase 4 owns trusted roles): the role on the Phase 1
/// profile is still client-held, and a restored Firebase session may
/// have no profile at all (its [UserModel.role] is empty). An
/// authenticated account whose role cannot be established as Donor, NGO
/// or Admin never reaches a dashboard — the gate ends the unusable
/// session and shows Welcome instead (fail closed, same as the
/// repository's login behaviour).
class AuthGateScreen extends StatefulWidget {
  const AuthGateScreen({super.key, this.state});

  /// Injected in tests; the app uses [DonorState.instance].
  final DonorState? state;

  @override
  State<AuthGateScreen> createState() => _AuthGateScreenState();
}

class _AuthGateScreenState extends State<AuthGateScreen> {
  DonorState get _state => widget.state ?? DonorState.instance;

  StreamSubscription<UserModel?>? _subscription;

  /// The last session the gate resolved, or null when signed out.
  UserModel? _user;

  /// True once the first auth-state event has arrived. Until then the
  /// gate shows the loading state and nothing else.
  bool _resolved = false;

  /// True while a sign-out triggered by an unresolvable role is in
  /// flight, so a second such event cannot start another one.
  bool _signingOutUnresolved = false;

  @override
  void initState() {
    super.initState();
    _subscription = _state.auth.authStateChanges.listen(_onAuthEvent);
  }

  void _onAuthEvent(UserModel? user) {
    if (!mounted) return;
    final wasSignedIn = _user != null;
    if (user != null && !_isKnownRole(user.role)) {
      // The Firebase session is real but the app has no profile — and
      // therefore no role — for it (Phase 1 profiles are session-only;
      // Phase 4 persists them). Never route an account without an
      // established role to a dashboard: end the session and show
      // Welcome instead.
      if (!_signingOutUnresolved) {
        _signingOutUnresolved = true;
        _state.auth.logout().catchError((_) {});
      }
      setState(() {
        _user = null;
        _resolved = true;
      });
      return;
    }
    setState(() {
      _user = user;
      _resolved = true;
      _signingOutUnresolved = false;
    });
    // The gate owns top-level routing, and swapping `home` alone does
    // not dismiss screens pushed over the old home: after a demo
    // preview sign-in the DemoPreviewScreen stayed on top of the new
    // dashboard (and after a login the AuthScreen did the same). When
    // the signed-in state changes, dismiss any such pushed routes so
    // the gate's new home is actually visible. Only transitions pop:
    // a profile update emits a new user instance while the user is
    // mid-task on a pushed screen, and must never kick them out of it.
    if (wasSignedIn != (user != null)) {
      _popToHome();
    }
  }

  /// Dismisses every route pushed over the gate's home after the frame
  /// that swaps it, so the new home is the screen the user sees. The
  /// gate's home is always the first route; anything above it is a
  /// transient screen (auth flow, demo preview, or a screen pushed
  /// from a dashboard) that must not survive a session change.
  void _popToHome() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  static bool _isKnownRole(String role) {
    return role == 'Donor' || role == 'NGO' || role == 'Admin';
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_resolved) {
      return const _AuthLoadingScreen();
    }
    final user = _user;
    if (user == null) {
      return const WelcomeScreen();
    }
    return DashboardScreen(role: user.role, state: _state);
  }
}

/// Minimal loading state while the session restores: a spinner and the
/// app name, no new design system.
class _AuthLoadingScreen extends StatelessWidget {
  const _AuthLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text(
              'FoodLink',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}
