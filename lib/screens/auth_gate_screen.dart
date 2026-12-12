import 'dart:async';

import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../state/donor_state.dart';
import 'dashboard_screen.dart';
import 'verify_email_screen.dart';
import 'welcome_screen.dart';

/// The authentication gate (Phase 2): the only place that decides which
/// top-level screen shows. It owns three states:
///
/// * **loading** — shown until the first auth-state event arrives, so a
///   restored session never flashes the welcome screen first;
/// * **signed-out** — [WelcomeScreen] (role selection, login, guest,
///   demo preview);
/// * **signed-in, email unverified** — [VerifyEmailScreen] instead
///   of any dashboard (every role alike), until the email is
///   verified or the user signs out;
/// * **signed-in, email verified** — [DashboardScreen] for the
///   signed-in user's role.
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
/// session (fail closed, same as the repository's login behaviour)
/// and shows a visible error state instead of silently bouncing to
/// Welcome: the user sees why the account could not be opened, and
/// the error screen stays until they tap through to Welcome. A fresh
/// sign-in clears the error state.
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

  /// True when an authenticated account arrived with no establishable
  /// role. The gate shows the error state (not Welcome) until the user
  /// taps through or signs in again — it must survive the null
  /// auth-state event the sign-out emits, or the error would flash
  /// away into Welcome before the user could read it.
  bool _unresolvableRole = false;

  /// True when the auth stream itself errored (Phase 8): show a
  /// retryable error instead of hanging on loading forever.
  bool _streamError = false;

  @override
  void initState() {
    super.initState();
    _subscription = _state.auth.authStateChanges.listen(
      _onAuthEvent,
      onError: (Object _) {
        if (!mounted) return;
        setState(() {
          _resolved = true;
          _streamError = true;
        });
      },
    );
  }

  void _onAuthEvent(UserModel? user) {
    if (!mounted) return;
    final wasSignedIn = _user != null;
    // A provisioning-pending account may not have an established
    // role yet (registration shell only): it is not unresolvable —
    // build() shows the pending-setup screen with its retry, never
    // a dashboard. A suspended account is always ended here.
    if (user != null &&
        (user.status == AccountStatus.suspended ||
            (!_isKnownRole(user.role) && !user.provisioningPending))) {
      // The Firebase session is real but the app has no profile — and
      // therefore no role — for it (Phase 1 profiles are session-only;
      // Phase 4 persists them). Never route an account without an
      // established role to a dashboard: end the session and show the
      // error state instead of silently bouncing to Welcome. The
      // error screen must actually be visible, so pushed routes (the
      // AuthScreen the sign-in came from) are dismissed here too —
      // the same post-frame pop the gate uses for other transitions.
      if (!_signingOutUnresolved) {
        _signingOutUnresolved = true;
        _state.signOut().catchError((_) {});
      }
      setState(() {
        _user = null;
        _resolved = true;
        _unresolvableRole = true;
      });
      _popToHome();
      return;
    }
    if (user == null && _unresolvableRole) {
      // The sign-out triggered by the unresolvable role has landed.
      // Keep the error screen: the session is ended, but the user
      // must still see why instead of silently landing on Welcome.
      // Only an explicit tap on the error screen's action or a fresh
      // sign-in clears the flag (see below).
      setState(() {
        _user = null;
        _resolved = true;
        _signingOutUnresolved = false;
      });
      return;
    }
    setState(() {
      _user = user;
      _resolved = true;
      _streamError = false;
      _signingOutUnresolved = false;
      // A fresh sign-in with an established role clears the error
      // state; a plain sign-out never reaches here while it is set.
      _unresolvableRole = false;
    });
    // The gate owns top-level routing, and swapping `home` alone does
    // not dismiss screens pushed over the old home: after a login
    // the AuthScreen stayed on top of the new dashboard. When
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

  /// Clears the unresolvable-role error state and returns to Welcome.
  /// The session was already ended when the error was raised; ending
  /// it again is a harmless no-op that covers the tap landing before
  /// that sign-out finished.
  void _clearRoleError() {
    _state.signOut().catchError((_) {});
    if (!mounted) return;
    setState(() {
      _unresolvableRole = false;
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_streamError && _user == null) {
      return _UnresolvableRoleScreen(
        onBackToWelcome: _clearRoleError,
        message:
            'We could not check your session. Check your connection '
            'and try again.',
      );
    }
    if (!_resolved) {
      return const _AuthLoadingScreen();
    }
    if (_unresolvableRole) {
      return _UnresolvableRoleScreen(onBackToWelcome: _clearRoleError);
    }
    final user = _user;
    if (user == null) {
      return const WelcomeScreen();
    }
    if (user.provisioningPending) {
      // Phase 8: a just-registered account has no trusted role
      // yet; no dashboard until provisioning lands.
      return _ProvisioningPendingScreen(state: _state);
    }
    // FR-03 verification gate: an unverified account — Donor, NGO
    // or Admin — gets the full verification screen INSTEAD of a
    // dashboard. There is no dismiss and no dashboard underneath
    // to reveal with Back; reopening the app re-resolves the same
    // session here. Once "check again" reloads a verified flag,
    // the stream emits the verified user and this routes to the
    // dashboard. Registration's send failure (if any) is surfaced
    // as the screen's initial notice, never claimed as sent.
    if (!user.emailVerified) {
      return VerifyEmailScreen(
        key: ValueKey(user.id),
        state: _state,
        email: user.email,
        initialNotice: _state.auth.verificationSendFailure,
      );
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

/// Visible fail-closed state for an authenticated account whose role
/// could not be established (no role document, Phase 1 profiles are
/// session-only; trusted roles land in Phase 4). No dashboard is
/// shown and the session has been ended — the user only gets back to
/// Welcome by tapping the action, which clears this state in the gate.
class _UnresolvableRoleScreen extends StatelessWidget {
  const _UnresolvableRoleScreen({
    required this.onBackToWelcome,
    this.message =
        "We couldn't establish a role for your account, so no "
        'dashboard can be shown. Your session has been ended.',
  });

  final VoidCallback onBackToWelcome;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.account_circle_outlined, size: 48),
              const SizedBox(height: 16),
              const Text(
                "We couldn't open your account.",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onBackToWelcome,
                child: const Text('Back to Welcome'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pending-provisioning state (Phase 8): registration succeeded but
/// trusted logic has not written the role document yet, so no
/// dashboard is shown. Refresh re-reads the document; once the
/// role lands the gate routes normally.
class _ProvisioningPendingScreen extends StatelessWidget {
  const _ProvisioningPendingScreen({required this.state});

  final DonorState state;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.hourglass_top_outlined, size: 48),
              const SizedBox(height: 16),
              const Text(
                'Your account is being set up.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'We are finishing your account setup. Please check '
                'again in a little while.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () =>
                    state.auth.refreshCurrentUser().catchError((_) => null),
                child: const Text('Check again'),
              ),
              TextButton(
                onPressed: () => state.signOut().catchError((_) {}),
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
