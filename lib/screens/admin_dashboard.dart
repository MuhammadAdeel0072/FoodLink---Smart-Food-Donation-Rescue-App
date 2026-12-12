import 'package:flutter/material.dart';

import '../core/strings/admin_strings.dart';
import '../core/theme/donor_theme.dart';
import '../models/audit_log_model.dart';
import '../models/donation_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import '../state/donor_state.dart';
import '../widgets/admin/admin_widgets.dart';
import '../widgets/admin_stat_card.dart';
import '../widgets/common/dashboard_data_state.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/donor/donor_cards.dart';
import '../widgets/donor/donor_components.dart';
import 'admin/admin_donation_details_screen.dart';
import 'admin/admin_donations_screen.dart';
import 'admin/admin_insight_screens.dart';
import 'admin/admin_issue_screens.dart';
import 'admin/admin_profile_screen.dart';
import 'admin/admin_request_details_screen.dart';
import 'admin/admin_requests_screen.dart';
import 'admin/admin_users_screen.dart';
import 'admin/admin_verification_screens.dart';

/// Administrator dashboard in the Donor "Warm Rescue" language.
///
/// Summary counts are computed live from the shared [DonorState] —
/// nothing is hardcoded. Every stat card navigates to the matching
/// management screen with the corresponding filter applied, and the
/// recent donations / pickup requests link to their details screens.
/// There is no in-app Admin creation (DEC-06, Phase 5): Admin
/// accounts are provisioned by the project owner only.
class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _adminState => _state ?? DonorState.instance;

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, DonorPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = _adminState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final admin = state.currentDonor;
          // Phase 4: every aggregate below is computed once per
          // build from these three lists in single passes,
          // instead of each stat getter re-copying/re-scanning
          // users, donations and requests.
          final users = state.allUsers;
          final donations = state.allDonations;
          final requests = state.allRequests;
          final recentDonations = donations.take(3).toList();
          final recentRequests = requests.take(3).toList();
          final dataState = dashboardDataState(state);
          final unreadCount = state.unreadNotificationCount;
          final openIssues = state.openIssueCount;
          // auditLog() requires an active admin; a signed-out /
          // non-admin preview of this screen must not throw here
          // (the activity card was previously built lazily below
          // the fold, which hid this).
          final activity =
              admin != null &&
                  admin.role == 'Admin' &&
                  admin.status != AccountStatus.suspended &&
                  !admin.provisioningPending
              ? state.recentPlatformActivity(limit: 4)
              : const <AuditLogEntry>[];
          var pendingVerifications = 0;
          var verifiedNgos = 0;
          var totalDonors = 0;
          var totalNgos = 0;
          var suspendedUsers = 0;
          for (final u in users) {
            if (u.role == 'Donor') totalDonors++;
            if (u.role == 'NGO') {
              totalNgos++;
              if (u.verificationStatus == NgoVerificationStatus.pending) {
                pendingVerifications++;
              }
              if (u.verificationStatus == NgoVerificationStatus.verified) {
                verifiedNgos++;
              }
            }
            if (u.status == AccountStatus.suspended) suspendedUsers++;
          }
          var activeListings = 0;
          final donationCounts = <DonationStatus, int>{};
          for (final d in donations) {
            donationCounts[d.status] = (donationCounts[d.status] ?? 0) + 1;
            if (d.isEligible && !d.isExpired) activeListings++;
          }
          final requestCounts = <PickupRequestStatus, int>{};
          final pendingByDonation = <String, int>{};
          for (final r in requests) {
            requestCounts[r.status] = (requestCounts[r.status] ?? 0) + 1;
            if (r.status == PickupRequestStatus.pending) {
              pendingByDonation[r.donationId] =
                  (pendingByDonation[r.donationId] ?? 0) + 1;
            }
          }
          int pendingFor(String donationId) =>
              pendingByDonation[donationId] ?? 0;
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              titleSpacing: DonorSpace.page,
              title: const Row(
                children: [
                  _BrandMark(),
                  SizedBox(width: 10),
                  Flexible(child: Text('FoodLink Admin')),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: AdminStrings.notifications,
                  icon: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text('$unreadCount'),
                    child: const Icon(Icons.notifications_none_rounded),
                  ),
                  onPressed: () =>
                      _open(context, AdminNotificationsScreen(state: state)),
                ),
                IconButton(
                  tooltip: 'Profile',
                  icon: const Icon(Icons.person_outline),
                  onPressed: () =>
                      _open(context, AdminProfileScreen(state: state)),
                ),
                IconButton(
                  tooltip: 'Log out',
                  icon: const Icon(Icons.logout_rounded),
                  onPressed: () async {
                    final confirmed = await showConfirmDialog(
                      context,
                      title: 'Log out?',
                      message: 'You will be signed out of the administrator account.',
                      confirmLabel: 'Log Out',
                    );
                    if (!confirmed) return;
                    if (!context.mounted) return;
                    // The auth gate listens to auth-state changes and
                    // returns to the welcome screen — no navigation
                    // happens here.
                    await state.signOut();
                  },
                ),
                const SizedBox(width: 6),
              ],
            ),
            body: DonorBody(
              child: dataState.blocking
                  ? RefreshIndicator(
                      onRefresh: () => refreshDashboardData(state),
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          DonorSpace.page,
                          DonorSpace.lg,
                          DonorSpace.page,
                          DonorSpace.xxxl,
                        ),
                        children: [
                          if (dataState.hasError)
                            DashboardSyncErrorNotice(state: state)
                          else
                            const DashboardLoadingState(),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => refreshDashboardData(state),
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          DonorSpace.page,
                          DonorSpace.sm,
                          DonorSpace.page,
                          DonorSpace.xxxl,
                        ),
                        children: [
                          if (dataState.hasError) ...[
                            DashboardSyncErrorNotice(state: state),
                            const SizedBox(height: DonorSpace.lg),
                          ],
                          _AdminIdentityCard(
                            admin: admin,
                            onViewProfile: () => _open(
                              context,
                              AdminProfileScreen(state: state),
                            ),
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Needs attention',
                            subtitle: 'Decisions waiting for an administrator',
                          ),
                          DonorCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                AdminLinkRow(
                                  icon: Icons.verified_user_outlined,
                                  title: AdminStrings.verificationQueue,
                                  subtitle: pendingVerifications == 0
                                      ? 'No verifications waiting'
                                      : '$pendingVerifications waiting '
                                            'for review',
                                  count: pendingVerifications,
                                  onTap: () => _open(
                                    context,
                                    AdminVerificationQueueScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                AdminLinkRow(
                                  icon: Icons.flag_outlined,
                                  title: AdminStrings.issues,
                                  subtitle: openIssues == 0
                                      ? 'No open reports'
                                      : '$openIssues open reports',
                                  count: openIssues,
                                  onTap: () => _open(
                                    context,
                                    AdminIssuesScreen(state: state),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Platform',
                            subtitle: 'NGO verification, listings and outcomes',
                          ),
                          _StatsGrid(
                            tiles: [
                              AdminStatCard(
                                icon: Icons.hourglass_top_rounded,
                                value: '$pendingVerifications',
                                label: 'Pending reviews',
                                color: DonorColors.warning,
                                background: DonorColors.warningSoft,
                                onTap: () => _open(
                                  context,
                                  AdminVerificationQueueScreen(state: state),
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.verified_rounded,
                                value: '$verifiedNgos',
                                label: 'Verified NGOs',
                                onTap: () => _open(
                                  context,
                                  AdminVerificationQueueScreen(state: state),
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.storefront_outlined,
                                value: '$activeListings',
                                label: 'Active listings',
                                color: DonorColors.teal,
                                background: DonorColors.tealSoft,
                                onTap: () => _openDonations(context, state),
                              ),
                              AdminStatCard(
                                icon: Icons.flag_outlined,
                                value: '$openIssues',
                                label: 'Open issues',
                                color: DonorColors.danger,
                                background: DonorColors.dangerSoft,
                                onTap: () => _open(
                                  context,
                                  AdminIssuesScreen(state: state),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Users',
                            subtitle: 'Every account on FoodLink',
                          ),
                          _StatsGrid(
                            tiles: [
                              AdminStatCard(
                                icon: Icons.people_outline,
                                value: '${users.length}',
                                label: 'Total users',
                                onTap: () => _openUsers(context, state),
                              ),
                              AdminStatCard(
                                icon: Icons.volunteer_activism_outlined,
                                value: '$totalDonors',
                                label: 'Donors',
                                color: DonorColors.secondary,
                                onTap: () => _openUsers(
                                  context,
                                  state,
                                  roleFilter: 'Donor',
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.business_outlined,
                                value: '$totalNgos',
                                label: 'NGOs',
                                color: DonorColors.info,
                                background: DonorColors.infoSoft,
                                onTap: () => _openUsers(
                                  context,
                                  state,
                                  roleFilter: 'NGO',
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.block_outlined,
                                value: '$suspendedUsers',
                                label: 'Suspended',
                                color: DonorColors.neutral,
                                background: DonorColors.neutralSoft,
                                onTap: () => _openUsers(
                                  context,
                                  state,
                                  statusFilter: AccountStatus.suspended,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Donations',
                            subtitle: 'Every listing, by status',
                          ),
                          _StatsGrid(
                            tiles: [
                              AdminStatCard(
                                icon: Icons.restaurant_outlined,
                                value: '${donations.length}',
                                label: 'Total',
                                onTap: () => _openDonations(context, state),
                              ),
                              AdminStatCard(
                                icon: Icons.restaurant,
                                value:
                                    '${donationCounts[DonationStatus.available] ?? 0}',
                                label: 'Available',
                                color: DonorColors.secondary,
                                onTap: () => _openDonations(
                                  context,
                                  state,
                                  statusFilter: DonationStatus.available,
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.check_circle_outline,
                                value:
                                    '${donationCounts[DonationStatus.collected] ?? 0}',
                                label: 'Collected',
                                color: DonorColors.violet,
                                background: DonorColors.violetSoft,
                                onTap: () => _openDonations(
                                  context,
                                  state,
                                  statusFilter: DonationStatus.collected,
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.local_shipping_outlined,
                                value:
                                    '${donationCounts[DonationStatus.completed] ?? 0}',
                                label: 'Completed',
                                color: DonorColors.teal,
                                background: DonorColors.tealSoft,
                                onTap: () => _openDonations(
                                  context,
                                  state,
                                  statusFilter: DonationStatus.completed,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Pickup Requests',
                            subtitle: 'Every request, by status',
                          ),
                          _StatsGrid(
                            tiles: [
                              AdminStatCard(
                                icon: Icons.pending_actions,
                                value: '${requests.length}',
                                label: 'Total',
                                onTap: () => _openRequests(context, state),
                              ),
                              AdminStatCard(
                                icon: Icons.hourglass_empty,
                                value:
                                    '${requestCounts[PickupRequestStatus.pending] ?? 0}',
                                label: 'Pending',
                                color: DonorColors.accentInk,
                                background: DonorColors.accentSoft,
                                onTap: () => _openRequests(
                                  context,
                                  state,
                                  statusFilter: PickupRequestStatus.pending,
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.check_circle_outline,
                                value:
                                    '${requestCounts[PickupRequestStatus.approved] ?? 0}',
                                label: 'Approved',
                                color: DonorColors.secondary,
                                onTap: () => _openRequests(
                                  context,
                                  state,
                                  statusFilter: PickupRequestStatus.approved,
                                ),
                              ),
                              AdminStatCard(
                                icon: Icons.report_gmailerrorred,
                                value:
                                    '${requestCounts[PickupRequestStatus.disputed] ?? 0}',
                                label: 'Disputed',
                                color: DonorColors.warning,
                                background: DonorColors.warningSoft,
                                onTap: () => _openRequests(
                                  context,
                                  state,
                                  statusFilter: PickupRequestStatus.disputed,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: 'Recent donations',
                            subtitle: 'Newest first',
                            actionLabel: recentDonations.isEmpty
                                ? null
                                : 'View all',
                            onAction: () => _openDonations(context, state),
                          ),
                          if (recentDonations.isEmpty)
                            const DonorCard(
                              child: DonorEmptyState(
                                icon: Icons.restaurant_outlined,
                                title: 'No donations yet',
                                message: 'Donations will appear here when donors publish them.',
                              ),
                            )
                          else
                            for (final donation in recentDonations)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: DonorDonationCard(
                                  donation: donation,
                                  compact: true,
                                  pendingRequests: pendingFor(donation.id),
                                  onTap: () => _open(
                                    context,
                                    AdminDonationDetailsScreen(
                                      donationId: donation.id,
                                      state: state,
                                    ),
                                  ),
                                ),
                              ),
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: 'Recent pickup requests',
                            subtitle: 'Newest first',
                            actionLabel: recentRequests.isEmpty
                                ? null
                                : 'View all',
                            onAction: () => _openRequests(context, state),
                          ),
                          if (recentRequests.isEmpty)
                            const DonorCard(
                              child: DonorEmptyState(
                                icon: Icons.pending_actions,
                                title: 'No pickup requests yet',
                                message: 'Pickup requests will appear here when NGOs request donations.',
                              ),
                            )
                          else
                            for (final request in recentRequests)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: DonorRequestCard(
                                  request: request,
                                  onTap: () => _open(
                                    context,
                                    AdminRequestDetailsScreen(
                                      requestId: request.id,
                                      state: state,
                                    ),
                                  ),
                                ),
                              ),
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: 'Recent activity',
                            subtitle: 'From the audit log',
                            actionLabel: 'View all',
                            onAction: () => _open(
                              context,
                              AdminAuditLogScreen(state: state),
                            ),
                          ),
                          Builder(
                            builder: (context) {
                              if (activity.isEmpty) {
                                return const DonorCard(
                                  child: DonorEmptyState(
                                    icon: Icons.history_rounded,
                                    title: 'No activity yet',
                                    message:
                                        'Recorded actions will appear here.',
                                  ),
                                );
                              }
                              return DonorCard(
                                child: Column(
                                  children: [
                                    for (final e in activity)
                                      AuditEntryTile(entry: e),
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(title: 'Management'),
                          DonorCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                _ManagementRow(
                                  icon: Icons.people_outline,
                                  title: 'Manage Users',
                                  onTap: () => _openUsers(context, state),
                                ),
                                const Divider(height: 1),
                                _ManagementRow(
                                  icon: Icons.inventory_2_outlined,
                                  title: 'Manage Donations',
                                  onTap: () => _openDonations(context, state),
                                ),
                                const Divider(height: 1),
                                _ManagementRow(
                                  icon: Icons.pending_actions,
                                  title: 'Manage Pickup Requests',
                                  onTap: () => _openRequests(context, state),
                                ),
                                const Divider(height: 1),
                                _ManagementRow(
                                  icon: Icons.insights_outlined,
                                  title: AdminStrings.reports,
                                  onTap: () => _open(
                                    context,
                                    AdminReportsScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                _ManagementRow(
                                  icon: Icons.history_rounded,
                                  title: AdminStrings.auditLog,
                                  onTap: () => _open(
                                    context,
                                    AdminAuditLogScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                _ManagementRow(
                                  icon: Icons.person_outline,
                                  title: 'Admin Profile',
                                  onTap: () => _open(
                                    context,
                                    AdminProfileScreen(state: state),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }

  void _openUsers(
    BuildContext context,
    DonorState state, {
    String? roleFilter,
    AccountStatus? statusFilter,
  }) {
    _open(
      context,
      AdminUsersScreen(
        state: state,
        initialRoleFilter: roleFilter,
        initialStatusFilter: statusFilter,
      ),
    );
  }

  void _openDonations(
    BuildContext context,
    DonorState state, {
    DonationStatus? statusFilter,
  }) {
    _open(
      context,
      AdminDonationsScreen(state: state, initialStatusFilter: statusFilter),
    );
  }

  void _openRequests(
    BuildContext context,
    DonorState state, {
    PickupRequestStatus? statusFilter,
  }) {
    _open(
      context,
      AdminRequestsScreen(state: state, initialStatusFilter: statusFilter),
    );
  }
}

/// Brand mark for the app bar, matching the Donor/NGO dashboards.
class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [DonorColors.primary, DonorColors.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(11),
      ),
      child: const Icon(
        Icons.volunteer_activism_rounded,
        color: Colors.white,
        size: 19,
      ),
    );
  }
}

/// The signed-in administrator as a hero header, matching the
/// Donor/NGO dashboard heroes: deep-green gradient, name, role pill
/// and a profile action. (This replaces the old plain card plus the
/// duplicate "Administrator Dashboard" headline above it.)
class _AdminIdentityCard extends StatelessWidget {
  const _AdminIdentityCard({required this.admin, required this.onViewProfile});

  final UserModel? admin;
  final VoidCallback onViewProfile;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [DonorColors.deep, DonorColors.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: DonorShadows.raised,
      ),
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -50,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(DonorSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InitialsAvatar(
                      name: admin?.name ?? 'Administrator',
                      size: 52,
                      background: Colors.white,
                      foreground: DonorColors.primaryDark,
                    ),
                    const SizedBox(width: DonorSpace.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            admin?.name ?? 'Administrator',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(
                                DonorRadius.pill,
                              ),
                            ),
                            child: const Text(
                              'Administrator',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DonorSpace.lg),
                Text(
                  'Monitor users, donations and pickup requests across '
                  'FoodLink.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: DonorSpace.xl),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: DonorColors.primaryDark,
                    minimumSize: const Size(0, 50),
                  ),
                  icon: const Icon(Icons.person_outline_rounded),
                  label: const Text('View Profile'),
                  onPressed: onViewProfile,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Responsive stat grid: two columns on phones, four on wide screens.
/// Every tile gets the same fixed height, so rows line up regardless
/// of label length (labels are single-line in [AdminStatCard]).
class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 4 : 2;
        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: DonorSpace.md,
          crossAxisSpacing: DonorSpace.md,
          mainAxisExtent: 132,
          children: tiles,
        );
      },
    );
  }
}

/// One navigation row inside the Management card.
class _ManagementRow extends StatelessWidget {
  const _ManagementRow({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DonorSpace.lg,
            vertical: 14,
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: DonorColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: DonorColors.primary, size: 20),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: DonorColors.ink,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: DonorColors.subtle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
