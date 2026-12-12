import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/common/dashboard_data_state.dart';
import '../../widgets/donor/donor_components.dart';
import 'donation_details_screen.dart';
import 'donation_history_screen.dart';
import 'donor_actions.dart';
import 'donor_notifications_screen.dart';
import 'donor_profile_screen.dart';
import 'my_donations_screen.dart';
import 'pickup_requests_screen.dart';

/// Donor dashboard (SRS FR-05). Counts are read from [DonorState] on
/// every build, so they update after create / edit / cancel / approve
/// / reject actions. The screen listens to the state via
/// [AnimatedBuilder], so a change made on another screen is reflected
/// when the user returns here.
///
/// Layout, top to bottom: greeting + the primary "Add Donation" action,
/// a prompt when pickup requests are waiting, impact statistics, quick
/// navigation, and the active donations with the nearest deadlines.
class DonorDashboardScreen extends StatelessWidget {
  const DonorDashboardScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  static const _activeStatuses = {
    DonationStatus.available,
    DonationStatus.partiallyReserved,
    DonationStatus.reserved,
    DonationStatus.partiallyCollected,
    DonationStatus.collected,
    DonationStatus.underReview,
  };

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, DonorPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final donor = state.currentDonor;
          // Phase 4: aggregates computed once per build from the
          // two lists below, instead of each stat getter
          // re-scanning (and re-sorting) donations/requests.
          final donations = state.myDonationsByDeadline;
          final active = donations
              .where((d) => _activeStatuses.contains(d.status))
              .toList();
          final priority = active.take(3).toList();
          final availableCount = donations
              .where((d) => d.status == DonationStatus.available)
              .length;
          final completedCount = donations
              .where(
                (d) =>
                    d.status == DonationStatus.completed ||
                    d.status == DonationStatus.collected,
              )
              .length;
          final unreadCount = state.unreadNotificationCount;
          // Approved pickups that need the donor: details still to confirm
          // (FR-18) or a new time proposed by the NGO (FR-47).
          final attention = {
            for (final r in [
              ...state.pickupsAwaitingConfirmation,
              ...state.rescheduleProposalsForDonor,
            ])
              r.id: r,
          }.values.toList();
          final requests = state.myRequests;
          final dataState = dashboardDataState(state);
          final pendingByDonation = <String, int>{};
          var pending = 0;
          for (final r in requests) {
            if (r.status == PickupRequestStatus.pending) {
              pending++;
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
                  Flexible(child: Text('Donor Dashboard')),
                ],
              ),
              actions: [
                DonorNotificationBell(
                  unread: unreadCount,
                  onPressed: () =>
                      _open(context, DonorNotificationsScreen(state: state)),
                ),
                IconButton(
                  tooltip: 'Profile',
                  icon: const Icon(Icons.account_circle_outlined),
                  onPressed: () =>
                      _open(context, DonorProfileScreen(state: state)),
                ),
                IconButton(
                  tooltip: 'Log out',
                  icon: const Icon(Icons.logout_rounded),
                  onPressed: () => confirmDonorLogout(context, state),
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
                          _HeroCard(
                            name: donor?.name ?? 'Donor',
                            activeCount: active.length,
                            onAdd: () => openAddDonation(context, state),
                          ),
                          const SizedBox(height: DonorSpace.lg),
                          _QuickActions(
                            actions: [
                              _QuickAction(
                                icon: Icons.restaurant_menu_rounded,
                                label: 'My Donations',
                                onTap: () => _open(
                                  context,
                                  MyDonationsScreen(state: state),
                                ),
                              ),
                              _QuickAction(
                                icon: Icons.local_shipping_outlined,
                                label: 'Pickup Requests',
                                badge: pending,
                                onTap: () => _open(
                                  context,
                                  PickupRequestsScreen(state: state),
                                ),
                              ),
                              _QuickAction(
                                icon: Icons.history_rounded,
                                label: 'History',
                                onTap: () => _open(
                                  context,
                                  DonationHistoryScreen(state: state),
                                ),
                              ),
                              _QuickAction(
                                icon: Icons.person_outline_rounded,
                                label: 'Profile',
                                onTap: () => _open(
                                  context,
                                  DonorProfileScreen(state: state),
                                ),
                              ),
                            ],
                          ),
                          if (pending > 0) ...[
                            const SizedBox(height: DonorSpace.lg),
                            _RequestsPrompt(
                              count: pending,
                              onReview: () => _open(
                                context,
                                PickupRequestsScreen(
                                  state: state,
                                  initialFilter: 'Pending',
                                ),
                              ),
                            ),
                          ],
                          if (attention.isNotEmpty) ...[
                            const SizedBox(height: DonorSpace.md),
                            _PickupsToConfirmPrompt(
                              count: attention.length,
                              onTap: () => attention.length == 1
                                  ? _open(
                                      context,
                                      DonationDetailsScreen(
                                        donationId: attention.first.donationId,
                                        state: state,
                                      ),
                                    )
                                  : _open(
                                      context,
                                      PickupRequestsScreen(
                                        state: state,
                                        initialFilter: 'Approved',
                                      ),
                                    ),
                            ),
                          ],
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Your impact',
                            subtitle:
                                'Updated with every donation and decision',
                          ),
                          _StatsGrid(
                            tiles: [
                              DonorStatCard(
                                icon: Icons.inventory_2_outlined,
                                value: donations.length,
                                label: 'Total donations',
                                onTap: () => _open(
                                  context,
                                  MyDonationsScreen(state: state),
                                ),
                              ),
                              DonorStatCard(
                                icon: Icons.storefront_outlined,
                                value: availableCount,
                                label: 'Available',
                                color: DonorColors.secondary,
                                background: DonorColors.primarySoft,
                                onTap: () => _open(
                                  context,
                                  MyDonationsScreen(
                                    state: state,
                                    initialFilter: 'Available',
                                  ),
                                ),
                              ),
                              DonorStatCard(
                                icon: Icons.mark_email_unread_outlined,
                                value: pending,
                                label: 'Pending requests',
                                color: DonorColors.accentInk,
                                background: DonorColors.accentSoft,
                                onTap: () => _open(
                                  context,
                                  PickupRequestsScreen(
                                    state: state,
                                    initialFilter: 'Pending',
                                  ),
                                ),
                              ),
                              DonorStatCard(
                                icon: Icons.volunteer_activism_outlined,
                                value: completedCount,
                                label: 'Completed',
                                color: DonorColors.teal,
                                background: DonorColors.tealSoft,
                                onTap: () => _open(
                                  context,
                                  DonationHistoryScreen(state: state),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: 'Pickup priority',
                            subtitle:
                                'Active donations, earliest deadline first',
                            actionLabel: active.isEmpty ? null : 'View all',
                            onAction: () =>
                                _open(context, MyDonationsScreen(state: state)),
                          ),
                          if (priority.isEmpty)
                            DonorCard(
                              child: DonorEmptyState(
                                icon: Icons.eco_outlined,
                                title: 'No active donations',
                                message:
                                    'Share surplus food and nearby NGOs can request '
                                    'it. It takes about a minute.',
                                actionLabel: 'Create a donation',
                                onAction: () => openAddDonation(context, state),
                              ),
                            )
                          else
                            for (final donation in priority)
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
                                    DonationDetailsScreen(
                                      donationId: donation.id,
                                      state: state,
                                    ),
                                  ),
                                ),
                              ),
                          const SizedBox(height: DonorSpace.md),
                          const FoodSafetyNote(),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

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

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.name,
    required this.activeCount,
    required this.onAdd,
  });

  final String name;
  final int activeCount;
  final VoidCallback onAdd;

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
          // Two soft circles add depth without distracting from content.
          Positioned(
            right: -40,
            top: -50,
            child: _Glow(size: 170, opacity: 0.08),
          ),
          Positioned(
            right: 40,
            bottom: -70,
            child: _Glow(size: 130, opacity: 0.06),
          ),
          Padding(
            padding: const EdgeInsets.all(DonorSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DonorFormat.longDate(),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${DonorFormat.greeting()}, ${DonorFormat.firstName(name)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  activeCount == 0
                      ? 'Have surplus food today? Share it before it goes to waste.'
                      : activeCount == 1
                      ? 'You have 1 active donation. Small acts, big impact.'
                      : 'You have $activeCount active donations. Small acts, big impact.',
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
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Donation'),
                  onPressed: onAdd,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: opacity),
      ),
    );
  }
}

class _RequestsPrompt extends StatelessWidget {
  const _RequestsPrompt({required this.count, required this.onReview});

  final int count;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      onTap: onReview,
      color: DonorColors.accentSoft,
      borderColor: const Color(0xFFF1DFB5),
      shadow: false,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: DonorColors.accent,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.notifications_active_outlined,
              color: DonorColors.deep,
            ),
          ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 1
                      ? '1 request needs your decision'
                      : '$count requests need your decision',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: DonorColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Review and approve one NGO per donation.',
                  style: TextStyle(fontSize: 13, color: DonorColors.accentInk),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: DonorColors.accentInk),
        ],
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Four across on wide screens, two-by-two on phones.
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

class _QuickAction {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;
}

/// Four primary destinations: one row on wide screens, 2 x 2 on phones.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.actions});

  final List<_QuickAction> actions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 520 ? 4 : 2;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final action in actions)
              SizedBox(
                width: width,
                child: _QuickActionTile(action: action),
              ),
          ],
        );
      },
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.action});

  final _QuickAction action;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      onTap: action.onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: DonorColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(action.icon, color: DonorColors.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              action.label,
              maxLines: 2,
              style: const TextStyle(
                fontSize: 14,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: DonorColors.ink,
              ),
            ),
          ),
          if (action.badge > 0) ...[
            const SizedBox(width: 4),
            DonorCountBadge(count: action.badge),
          ],
        ],
      ),
    );
  }
}

/// Prompt for approved pickups that still need the time and private
/// details confirmed (SRS FR-18).
class _PickupsToConfirmPrompt extends StatelessWidget {
  const _PickupsToConfirmPrompt({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      onTap: onTap,
      color: DonorColors.primarySoft,
      borderColor: DonorColors.primary.withValues(alpha: 0.25),
      shadow: false,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: DonorColors.primary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.pending_actions_rounded,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DonorStrings.pickupsNeedAttention(count),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: DonorColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  DonorStrings.pickupsNeedAttentionSubtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: DonorColors.primaryDark,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: DonorColors.primaryDark,
          ),
        ],
      ),
    );
  }
}
