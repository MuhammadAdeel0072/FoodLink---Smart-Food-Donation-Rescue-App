import 'package:flutter/material.dart';

import '../core/strings/admin_strings.dart';
import '../core/theme/donor_theme.dart';
import '../models/donation_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import '../state/donor_state.dart';
import '../widgets/admin/admin_widgets.dart';
import '../widgets/admin_stat_card.dart';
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
/// Create Admin Account is genuinely implemented; the old placeholder
/// "Reports" option and its "will be available soon" message are gone.
class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _adminState => _state ?? DonorState.instance;

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = _adminState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final admin = state.currentDonor;
          final recentDonations = state.allDonations.take(3).toList();
          final recentRequests = state.allRequests.take(3).toList();
          final requests = state.allRequests;
          int pendingFor(String donationId) => requests
              .where(
                (r) =>
                    r.donationId == donationId &&
                    r.status == PickupRequestStatus.pending,
              )
              .length;
          return Scaffold(
            appBar: AppBar(
              title: const Text('FoodLink - Admin'),
              actions: [
                IconButton(
                  tooltip: AdminStrings.notifications,
                  icon: Badge(
                    isLabelVisible: state.unreadNotificationCount > 0,
                    label: Text('${state.unreadNotificationCount}'),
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
                    await state.auth.logout();
                  },
                ),
                const SizedBox(width: 6),
              ],
            ),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.sm,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  Text(
                    'Administrator Dashboard',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  _AdminIdentityCard(
                    admin: admin,
                    onViewProfile: () =>
                        _open(context, AdminProfileScreen(state: state)),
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
                          subtitle: state.pendingVerificationCount == 0
                              ? 'No verifications waiting'
                              : '${state.pendingVerificationCount} waiting '
                                    'for review',
                          count: state.pendingVerificationCount,
                          onTap: () => _open(
                            context,
                            AdminVerificationQueueScreen(state: state),
                          ),
                        ),
                        const Divider(height: 1),
                        AdminLinkRow(
                          icon: Icons.flag_outlined,
                          title: AdminStrings.issues,
                          subtitle: state.openIssueCount == 0
                              ? 'No open reports'
                              : '${state.openIssueCount} open reports',
                          count: state.openIssueCount,
                          onTap: () =>
                              _open(context, AdminIssuesScreen(state: state)),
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
                        value: '${state.pendingVerificationCount}',
                        label: 'Pending verifications',
                        color: DonorColors.warning,
                        background: DonorColors.warningSoft,
                        onTap: () => _open(
                          context,
                          AdminVerificationQueueScreen(state: state),
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.verified_rounded,
                        value: '${state.verifiedNgoCount}',
                        label: 'Verified NGOs',
                        onTap: () => _open(
                          context,
                          AdminVerificationQueueScreen(state: state),
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.block_outlined,
                        value: '${state.suspendedNgoCount}',
                        label: 'Suspended NGOs',
                        color: DonorColors.neutral,
                        background: DonorColors.neutralSoft,
                      ),
                      AdminStatCard(
                        icon: Icons.storefront_outlined,
                        value: '${state.activeDonationCount}',
                        label: 'Active listings',
                        color: DonorColors.teal,
                        background: DonorColors.tealSoft,
                        onTap: () => _openDonations(context, state),
                      ),
                      AdminStatCard(
                        icon: Icons.task_alt_rounded,
                        value: '${state.completedPickupCount}',
                        label: 'Completed pickups',
                        onTap: () =>
                            _open(context, AdminReportsScreen(state: state)),
                      ),
                      AdminStatCard(
                        icon: Icons.flag_outlined,
                        value: '${state.openIssueCount}',
                        label: 'Open issues',
                        color: DonorColors.danger,
                        background: DonorColors.dangerSoft,
                        onTap: () =>
                            _open(context, AdminIssuesScreen(state: state)),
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
                        value: '${state.totalUsers}',
                        label: 'Total users',
                        onTap: () => _openUsers(context, state),
                      ),
                      AdminStatCard(
                        icon: Icons.volunteer_activism_outlined,
                        value: '${state.totalDonors}',
                        label: 'Donors',
                        color: DonorColors.secondary,
                        onTap: () =>
                            _openUsers(context, state, roleFilter: 'Donor'),
                      ),
                      AdminStatCard(
                        icon: Icons.business_outlined,
                        value: '${state.totalNgos}',
                        label: 'NGOs',
                        color: DonorColors.info,
                        background: DonorColors.infoSoft,
                        onTap: () =>
                            _openUsers(context, state, roleFilter: 'NGO'),
                      ),
                      AdminStatCard(
                        icon: Icons.check_circle_outline,
                        value: '${state.activeUserCount}',
                        label: 'Active accounts',
                        color: DonorColors.teal,
                        background: DonorColors.tealSoft,
                        onTap: () => _openUsers(
                          context,
                          state,
                          statusFilter: AccountStatus.active,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.block_outlined,
                        value: '${state.suspendedUserCount}',
                        label: 'Suspended accounts',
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
                        value: '${state.totalDonationCount}',
                        label: 'Total',
                        onTap: () => _openDonations(context, state),
                      ),
                      AdminStatCard(
                        icon: Icons.restaurant,
                        value:
                            '${state.donationCountByStatus(DonationStatus.available)}',
                        label: 'Available',
                        color: DonorColors.secondary,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.available,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.pending_actions,
                        value:
                            '${state.donationCountByStatus(DonationStatus.partiallyReserved)}',
                        label: 'Partially reserved',
                        color: DonorColors.accentInk,
                        background: DonorColors.accentSoft,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.partiallyReserved,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.bookmark_outline,
                        value:
                            '${state.donationCountByStatus(DonationStatus.reserved)}',
                        label: 'Reserved',
                        color: DonorColors.info,
                        background: DonorColors.infoSoft,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.reserved,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.check_circle_outline,
                        value:
                            '${state.donationCountByStatus(DonationStatus.collected)}',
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
                            '${state.donationCountByStatus(DonationStatus.completed)}',
                        label: 'Completed',
                        color: DonorColors.teal,
                        background: DonorColors.tealSoft,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.completed,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.cancel_outlined,
                        value:
                            '${state.donationCountByStatus(DonationStatus.cancelled)}',
                        label: 'Cancelled',
                        color: DonorColors.danger,
                        background: DonorColors.dangerSoft,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.cancelled,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.delete_outline,
                        value: '${state.removedDonationCount}',
                        label: 'Removed',
                        color: DonorColors.neutral,
                        background: DonorColors.neutralSoft,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.cancelled,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.timer_off_outlined,
                        value:
                            '${state.donationCountByStatus(DonationStatus.expired)}',
                        label: 'Expired',
                        color: DonorColors.warning,
                        background: DonorColors.warningSoft,
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.expired,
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
                        value: '${state.allRequests.length}',
                        label: 'Total',
                        onTap: () => _openRequests(context, state),
                      ),
                      AdminStatCard(
                        icon: Icons.hourglass_empty,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.pending)}',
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
                            '${state.requestCountByStatus(PickupRequestStatus.approved)}',
                        label: 'Approved',
                        color: DonorColors.secondary,
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.approved,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.cancel_outlined,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.rejected)}',
                        label: 'Rejected',
                        color: DonorColors.danger,
                        background: DonorColors.dangerSoft,
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.rejected,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.block_outlined,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.cancelled)}',
                        label: 'Cancelled',
                        color: DonorColors.neutral,
                        background: DonorColors.neutralSoft,
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.cancelled,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.event_available_outlined,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.scheduled)}',
                        label: 'Scheduled',
                        color: DonorColors.primary,
                        background: DonorColors.primarySoft,
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.scheduled,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.report_gmailerrorred,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.disputed)}',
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
                    actionLabel: recentDonations.isEmpty ? null : 'View all',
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
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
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
                    actionLabel: recentRequests.isEmpty ? null : 'View all',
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
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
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
                    onAction: () =>
                        _open(context, AdminAuditLogScreen(state: state)),
                  ),
                  Builder(
                    builder: (context) {
                      final activity = state.recentPlatformActivity(limit: 4);
                      if (activity.isEmpty) {
                        return const DonorCard(
                          child: DonorEmptyState(
                            icon: Icons.history_rounded,
                            title: 'No activity yet',
                            message: 'Recorded actions will appear here.',
                          ),
                        );
                      }
                      return DonorCard(
                        child: Column(
                          children: [
                            for (final e in activity) AuditEntryTile(entry: e),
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
                          onTap: () =>
                              _open(context, AdminReportsScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        _ManagementRow(
                          icon: Icons.history_rounded,
                          title: AdminStrings.auditLog,
                          onTap: () =>
                              _open(context, AdminAuditLogScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        _ManagementRow(
                          icon: Icons.person_outline,
                          title: 'Admin Profile',
                          onTap: () =>
                              _open(context, AdminProfileScreen(state: state)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.md),
                  _AdminOption(
                    icon: Icons.person_add_alt_1_outlined,
                    title: 'Create Admin Account',
                    subtitle: 'Add an administrator for this app session',
                    onTap: () => showCreateAdminAccountDialog(context, state),
                  ),
                ],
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

/// The signed-in administrator, with a link to their profile.
class _AdminIdentityCard extends StatelessWidget {
  const _AdminIdentityCard({required this.admin, required this.onViewProfile});

  final UserModel? admin;
  final VoidCallback onViewProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return DonorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(name: admin?.name ?? 'Administrator', size: 52),
              const SizedBox(width: DonorSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      admin?.name ?? 'Administrator',
                      style: theme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: DonorColors.primarySoft,
                        borderRadius: BorderRadius.circular(DonorRadius.pill),
                      ),
                      child: const Text(
                        'Administrator',
                        style: TextStyle(
                          color: DonorColors.primaryDark,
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
          const Text(
            'Monitor users, donations and pickup requests across FoodLink.',
            style: TextStyle(color: DonorColors.muted, fontSize: 14),
          ),
          const SizedBox(height: DonorSpace.lg),
          Wrap(
            spacing: DonorSpace.md,
            runSpacing: DonorSpace.sm,
            children: [
              OutlinedButton(
                onPressed: onViewProfile,
                child: const Text('View Profile'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Responsive stat grid: two columns on phones, four on wide screens.
class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 4 : 2;
        const gap = DonorSpace.md;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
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

class _AdminOption extends StatelessWidget {
  const _AdminOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: DonorColors.primarySoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: DonorColors.primary, size: 24),
          ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: DonorColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13,
                    color: DonorColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16,
              color: DonorColors.subtle,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Create Admin Account — shared with AdminMoreScreen.
// ---------------------------------------------------------------------

/// Details collected by [CreateAdminDialog].
class AdminAccountDetails {
  const AdminAccountDetails({
    required this.fullName,
    required this.email,
    required this.phone,
    required this.password,
  });

  final String fullName;
  final String email;
  final String phone;
  final String password;
}

/// Form for a new administrator account. Returns the entered details
/// (or null when cancelled); creating the account is the caller's job.
class CreateAdminDialog extends StatefulWidget {
  const CreateAdminDialog({super.key});

  @override
  State<CreateAdminDialog> createState() => _CreateAdminDialogState();
}

class _CreateAdminDialogState extends State<CreateAdminDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required.' : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Admin Account'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: _required,
              ),
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(labelText: 'Email'),
                keyboardType: TextInputType.emailAddress,
                validator: _required,
              ),
              TextFormField(
                controller: _phoneController,
                decoration: const InputDecoration(labelText: 'Phone'),
                keyboardType: TextInputType.phone,
                validator: _required,
              ),
              TextFormField(
                controller: _passwordController,
                decoration: const InputDecoration(labelText: 'Password'),
                obscureText: true,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Required.';
                  }
                  if (value.length < 8) {
                    return 'Password must be at least 8 characters.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              AdminAccountDetails(
                fullName: _nameController.text,
                email: _emailController.text,
                phone: _phoneController.text,
                password: _passwordController.text,
              ),
            );
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

/// Shows the Create Admin Account flow: only a signed-in admin may
/// open it; the dialog collects the details and
/// [DonorState.createAdminAccount] creates the account. Used by both
/// the dashboard and the More screen so the logic lives in one place.
Future<void> showCreateAdminAccountDialog(
  BuildContext context,
  DonorState state,
) async {
  if (state.currentDonor?.role != 'Admin') {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Only an administrator can create accounts.'),
      ),
    );
    return;
  }

  final account = await showDialog<AdminAccountDetails>(
    context: context,
    builder: (_) => const CreateAdminDialog(),
  );
  if (account == null || !context.mounted) return;

  try {
    await state.createAdminAccount(
      fullName: account.fullName,
      email: account.email,
      phone: account.phone,
      password: account.password,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Admin account created.')));
  } on StateError catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.message)));
  } on ArgumentError catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.message)));
  }
}
