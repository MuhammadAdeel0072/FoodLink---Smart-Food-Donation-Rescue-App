import 'package:flutter/material.dart';

import 'admin_dashboard.dart';
import 'donor/donor_dashboard_screen.dart';
import 'ngo/ngo_dashboard_screen.dart';

/// Role dispatcher for dashboards (SRS FR-03).
///
/// Donor role: the complete [DonorDashboardScreen].
/// NGO role: the restored [NgoDashboardScreen], rewired onto the
/// shared [DonorState] — it reads the same donation and request
/// lists the donor writes.
/// Admin role: the restored [AdminDashboard], with live computed
/// summary counts and the Create Admin Account dialog.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    if (role == 'Donor') {
      return const DonorDashboardScreen();
    }
    if (role == 'NGO') {
      return const NgoDashboardScreen();
    }
    if (role == 'Admin') {
      return const AdminDashboard();
    }
    // Unknown role: fall back to the donor dashboard rather than
    // showing a preview screen with no data behind it.
    return const DonorDashboardScreen();
  }
}
