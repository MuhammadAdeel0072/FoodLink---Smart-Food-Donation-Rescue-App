import 'package:flutter/material.dart';

import '../widgets/role_nav_shell.dart';

/// Role dispatcher for dashboards (SRS FR-03).
///
/// Each role opens its 5-tab [RoleNavShell]: the Donor, NGO and Admin
/// tabs share the same shell, with the role's own screens on each tab.
/// Unknown roles fall back to the Donor shell rather than showing a
/// preview screen with no data behind it.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    if (role == 'Donor') {
      return const RoleNavShell(role: 'Donor');
    }
    if (role == 'NGO') {
      return const RoleNavShell(role: 'NGO');
    }
    if (role == 'Admin') {
      return const RoleNavShell(role: 'Admin');
    }
    // Unknown role: fall back to the donor shell rather than
    // showing a preview screen with no data behind it.
    return const RoleNavShell(role: 'Donor');
  }
}
