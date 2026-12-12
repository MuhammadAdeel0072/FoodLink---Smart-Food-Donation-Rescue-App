import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../state/donor_state.dart';
import '../donor/donor_components.dart';

/// Whether a dashboard's persisted data has landed yet.
///
/// A dashboard must never flash zero counts or an empty state before
/// the first load finishes, and a failed load must surface as an
/// error with a retry instead of looking like an empty account.
/// In-memory states (tests, no durable store) are ready immediately:
/// there is nothing to wait for.
class DashboardDataState {
  const DashboardDataState({required this.loading, required this.hasError});

  /// True until donations and pickup data have each loaded once.
  final bool loading;

  /// True when the last load (or a later sync) failed.
  final bool hasError;

  /// True when the dashboard content must be replaced entirely:
  /// still loading, so counts and empty states would be invented.
  /// An error while loading is shown as the error, not the spinner.
  bool get blocking => loading;
}

DashboardDataState dashboardDataState(DonorState state) {
  // Signed out there is nothing to load (the auth gate owns that
  // state and never shows a dashboard), so never spin forever.
  if (state.currentDonor == null) {
    return const DashboardDataState(loading: false, hasError: false);
  }
  final donationsReady = state.donationStore == null || state.donationsLoaded;
  final pickupsReady = state.requestStore == null || state.pickupsLoaded;
  return DashboardDataState(
    loading: !donationsReady || !pickupsReady,
    hasError: state.donationSyncError != null || state.pickupSyncError != null,
  );
}

/// Re-runs the persisted loads behind the dashboards,
/// concurrently (Phase 4: they are independent reads; the
/// serial chain doubled refresh latency). This is the real
/// reload behind pull-to-refresh and the error retry — it
/// bypasses DonorState's auth-emission guard by calling the
/// loaders directly.
Future<void> refreshDashboardData(DonorState state) =>
    Future.wait([state.loadDonations(), state.loadPickupData()]);

/// Re-runs the persisted loads behind the dashboards.
void retryDashboardLoad(DonorState state) {
  unawaited(refreshDashboardData(state));
}

/// Full-body loading state shown until the first load lands.
class DashboardLoadingState extends StatelessWidget {
  const DashboardLoadingState({super.key});

  @override
  Widget build(BuildContext context) {
    return const DonorCard(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: DonorSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: DonorSpace.lg),
            Text(
              'Loading your dashboard…',
              style: TextStyle(color: DonorColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Error notice with a retry, shown instead of the dashboard while a
/// load has failed, and above the content when a later sync failed.
class DashboardSyncErrorNotice extends StatelessWidget {
  const DashboardSyncErrorNotice({super.key, required this.state});

  final DonorState state;

  @override
  Widget build(BuildContext context) {
    return DonorNotice(
      tone: DonorTone.danger,
      icon: Icons.cloud_off_outlined,
      title: 'Could not load the latest data',
      message: 'Check your connection and try again.',
      actionLabel: 'Retry',
      onAction: () => retryDashboardLoad(state),
    );
  }
}
