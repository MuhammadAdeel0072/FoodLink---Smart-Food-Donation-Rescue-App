import 'package:flutter/material.dart';

import '../state/donor_state.dart';
import '../widgets/role_nav_shell.dart';

/// Role dispatcher for dashboards (SRS FR-03).
///
/// Each role opens its 5-tab [RoleNavShell]: the Donor, NGO and Admin
/// tabs share the same shell, with the role's own screens on each tab.
/// The auth gate is the only production caller and only ever passes a
/// role it established from the signed-in account.
///
/// An unknown role never renders a role shell: that would hand a
/// dashboard to an account whose role was not established. It renders
/// an explicit safe screen instead, with a sign-out that returns to
/// Welcome through the gate.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.role, this.state});

  final String role;

  /// Injected by the auth gate (and tests) and passed to the role
  /// shell; defaults to [DonorState.instance] inside the shell.
  final DonorState? state;

  @override
  Widget build(BuildContext context) {
    if (role == 'Donor') {
      return RoleNavShell(role: 'Donor', state: state);
    }
    if (role == 'NGO') {
      return RoleNavShell(role: 'NGO', state: state);
    }
    if (role == 'Admin') {
      return RoleNavShell(role: 'Admin', state: state);
    }
    return _UnknownRoleScreen(state: state);
  }
}

/// Fail-closed screen for a role that cannot be established. No role
/// shell, no workflow data — just the explanation and a way out.
class _UnknownRoleScreen extends StatelessWidget {
  const _UnknownRoleScreen({this.state});

  final DonorState? state;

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
                'We couldn\'t open your account.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Your account has no role we recognise. Please sign out '
                'and sign in again.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () async {
                  final s = state ?? DonorState.instance;
                  await s.auth.logout();
                },
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
