import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/common/dashboard_data_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import '../donor/donor_notifications_screen.dart';
import 'ngo_about_screen.dart';
import 'ngo_actions.dart';
import 'ngo_browse_donations_screen.dart';
import 'ngo_donation_details_screen.dart';
import 'ngo_history_screen.dart';
import 'ngo_issue_report_screen.dart';
import 'ngo_my_requests_screen.dart';
import 'ngo_notifications_screen.dart';
import 'ngo_profile_screen.dart';
import 'ngo_request_details_screen.dart';
import 'ngo_verification_screen.dart';

/// NGO dashboard (SRS FR-22, FR-26 – FR-53, FR-55).
///
/// Reads the shared [DonorState] on every build (via [AnimatedBuilder])
/// so its live statistics follow donor approvals / rejections and the
/// NGO's own requests, collections and deliveries immediately. The NGO
/// browses the same donation list donors write and requests pickups
/// into the same request repository donors and admins read.
///
/// Restyled to the Donor "Warm Rescue" language: warm ivory canvas,
/// deep-green hero, [DonorStatCard]-style tiles and [DonorCard] rows.
class NgoDashboardScreen extends StatelessWidget {
  const NgoDashboardScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _ngoState => _state ?? DonorState.instance;

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, DonorPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = _ngoState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final user = state.currentDonor;
          final donations = state.ngoAvailableDonations;
          final preview = donations.take(3).toList();
          // Phase 4: one pass over the NGO's requests computes
          // every stage count/list this dashboard shows, instead
          // of each getter re-scanning myNgoRequests (and
          // re-deriving each request's stage) per tile.
          final myRequests = state.myNgoRequests;
          final stageCounts = <NgoRequestStage, int>{};
          final needsAction = <PickupRequestModel>[];
          final upcoming = <PickupRequestModel>[];
          final toDistribute = <PickupRequestModel>[];
          final replies = <PickupRequestModel>[];
          var activeCount = 0;
          var pastCount = 0;
          for (final r in myRequests) {
            final stage = state.requestStage(r);
            stageCounts[stage] = (stageCounts[stage] ?? 0) + 1;
            if (stage.isActive) {
              activeCount++;
            } else {
              pastCount++;
            }
            if (stage == NgoRequestStage.approved ||
                stage == NgoRequestStage.scheduled ||
                stage == NgoRequestStage.noShow ||
                stage == NgoRequestStage.collected) {
              needsAction.add(r);
            }
            if (stage == NgoRequestStage.approved ||
                stage == NgoRequestStage.scheduled ||
                stage == NgoRequestStage.noShow) {
              upcoming.add(r);
            }
            if (stage == NgoRequestStage.collected) toDistribute.add(r);
            if (state.canCoordinatePickup(r) &&
                r.rescheduleProposal?.proposedByRole == 'Donor') {
              replies.add(r);
            }
          }
          upcoming.sort(
            (a, b) => (a.confirmedPickupTime ?? a.proposedPickupTime).compareTo(
              b.confirmedPickupTime ?? b.proposedPickupTime,
            ),
          );
          int stageCount(NgoRequestStage stage) => stageCounts[stage] ?? 0;
          final pendingCount = stageCount(NgoRequestStage.pending);
          final approvedCount =
              stageCount(NgoRequestStage.approved) +
              stageCount(NgoRequestStage.scheduled) +
              stageCount(NgoRequestStage.noShow);
          final collectedCount = stageCount(NgoRequestStage.collected);
          final deliveredCount = stageCount(NgoRequestStage.delivered);
          final unreadCount = state.unreadNotificationCount;
          final profileIncomplete =
              user != null && !state.isNgoProfileComplete(user);
          final verification = user?.verificationStatus;
          final blocked = state.myNgoRequestBlockedReason;
          final impact = state.ngoImpact;
          final activity = state.ngoRecentActivity();
          final latest = state.myNotifications.take(3).toList();
          final dataState = dashboardDataState(state);

          void openRequests([NgoRequestStage? stage]) => _open(
            context,
            NgoMyRequestsScreen(state: state, initialStage: stage),
          );

          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              titleSpacing: DonorSpace.page,
              title: const Row(
                children: [
                  _BrandMark(),
                  SizedBox(width: 10),
                  Flexible(child: Text('FoodLink NGO')),
                ],
              ),
              actions: [
                DonorNotificationBell(
                  unread: unreadCount,
                  onPressed: () =>
                      _open(context, NgoNotificationsScreen(state: state)),
                ),
                IconButton(
                  tooltip: 'Log out',
                  icon: const Icon(Icons.logout_rounded),
                  onPressed: () => confirmNgoLogout(context, state),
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
                            name: user?.name ?? 'NGO',
                            email: user?.email ?? '',
                            area: user?.workingArea ?? '',
                            verification: user == null
                                ? null
                                : (user.verificationIsDemo
                                      ? '${user.verificationStatus.label} (demo)'
                                      : user.verificationStatus.label),
                            onVerification: () => _open(
                              context,
                              NgoVerificationScreen(state: state),
                            ),
                            onBrowse: () => _open(
                              context,
                              NgoBrowseDonationsScreen(state: state),
                            ),
                          ),
                          if (blocked != null &&
                              verification !=
                                  NgoVerificationStatus.verified) ...[
                            const SizedBox(height: DonorSpace.lg),
                            DonorNotice(
                              tone:
                                  verification ==
                                          NgoVerificationStatus.rejected ||
                                      verification ==
                                          NgoVerificationStatus.suspended
                                  ? DonorTone.danger
                                  : DonorTone.warning,
                              icon: Icons.verified_user_outlined,
                              title:
                                  'Verification ${verification?.label.toLowerCase() ?? ''}',
                              message: blocked,
                              actionLabel: NgoStrings.verificationTitle,
                              onAction: () => _open(
                                context,
                                NgoVerificationScreen(state: state),
                              ),
                            ),
                          ],
                          if (profileIncomplete) ...[
                            const SizedBox(height: DonorSpace.lg),
                            DonorNotice(
                              tone: DonorTone.warning,
                              title: 'Complete your NGO profile',
                              message:
                                  'Add your contact person, address, areas and '
                                  'description. Verification needs a complete '
                                  'profile.',
                              actionLabel: 'Complete profile',
                              onAction: () => _open(
                                context,
                                NgoEditProfileScreen(state: state),
                              ),
                            ),
                          ],
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: 'Overview',
                            subtitle:
                                'Live — updates with every donor decision',
                          ),
                          NgoStatGrid(
                            tiles: [
                              NgoStatTile(
                                label: 'Available food',
                                value: donations.length,
                                icon: Icons.restaurant,
                                onTap: () => _open(
                                  context,
                                  NgoBrowseDonationsScreen(state: state),
                                ),
                              ),
                              NgoStatTile(
                                label: 'Pending',
                                value: pendingCount,
                                icon: NgoRequestStage.pending.icon,
                                color: DonorColors.accentInk,
                                onTap: () =>
                                    openRequests(NgoRequestStage.pending),
                              ),
                              NgoStatTile(
                                label: 'Approved',
                                value: approvedCount,
                                icon: NgoRequestStage.approved.icon,
                                color: DonorColors.primary,
                                onTap: () =>
                                    openRequests(NgoRequestStage.approved),
                              ),
                              NgoStatTile(
                                label: 'Collected',
                                value: collectedCount,
                                icon: NgoRequestStage.collected.icon,
                                color: DonorColors.violet,
                                onTap: () =>
                                    openRequests(NgoRequestStage.collected),
                              ),
                              NgoStatTile(
                                label: 'Delivered',
                                value: deliveredCount,
                                icon: NgoRequestStage.delivered.icon,
                                color: DonorColors.teal,
                                onTap: () =>
                                    openRequests(NgoRequestStage.delivered),
                              ),
                              NgoStatTile(
                                label: 'Total requests',
                                value: myRequests.length,
                                icon: Icons.assignment_outlined,
                                color: DonorColors.info,
                                onTap: openRequests,
                              ),
                            ],
                          ),
                          if (replies.isNotEmpty) ...[
                            const SizedBox(height: DonorSpace.lg),
                            DonorNotice(
                              tone: DonorTone.info,
                              icon: Icons.update_rounded,
                              title: replies.length == 1
                                  ? 'The donor proposed a new pickup time'
                                  : '${replies.length} new pickup times to answer',
                              message: 'Accept or decline so both sides agree.',
                              actionLabel: 'Reply',
                              onAction: () => _open(
                                context,
                                NgoRequestDetailsScreen(
                                  requestId: replies.first.id,
                                  state: state,
                                ),
                              ),
                            ),
                          ],
                          if (needsAction.isNotEmpty) ...[
                            const SizedBox(height: DonorSpace.xxl),
                            DonorSectionHeader(
                              title: 'Needs your action',
                              subtitle:
                                  'Approved pickups and deliveries waiting',
                              actionLabel: 'Requests',
                              onAction: openRequests,
                            ),
                            for (final request in needsAction.take(3))
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: NgoRequestCard(
                                  request: request,
                                  stage: state.requestStage(request),
                                  donation: state.donationRepository.getById(
                                    request.donationId,
                                  ),
                                  actions: ngoRequestActionButtons(
                                    context,
                                    state,
                                    request,
                                    state.requestStage(request),
                                  ),
                                  onTap: () => _open(
                                    context,
                                    NgoRequestDetailsScreen(
                                      requestId: request.id,
                                      state: state,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: 'Available donations',
                            subtitle: 'Earliest safe-use deadline first',
                            actionLabel: donations.isEmpty ? null : 'See all',
                            onAction: () => _open(
                              context,
                              NgoBrowseDonationsScreen(state: state),
                            ),
                          ),
                          if (preview.isEmpty)
                            DonorCard(
                              child: DonorEmptyState(
                                icon: Icons.no_food_outlined,
                                title: 'No available donations at the moment.',
                                message: 'New donations appear here as soon as donors post them.',
                              ),
                            )
                          else
                            for (final donation in preview)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: NgoDonationCard(
                                  donation: donation,
                                  available: state.remainingQuantity(donation),
                                  alreadyRequested:
                                      state.myOpenRequestFor(donation.id) !=
                                      null,
                                  onTap: () => _open(
                                    context,
                                    NgoDonationDetailsScreen(
                                      donationId: donation.id,
                                      state: state,
                                    ),
                                  ),
                                  onRequest: blocked != null
                                      ? null
                                      : () => startPickupRequest(
                                          context,
                                          state,
                                          donation,
                                        ),
                                ),
                              ),
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: NgoStrings.upcomingPickups,
                            subtitle: 'Approved pickups, soonest first',
                            badge: upcoming.isEmpty ? null : upcoming.length,
                          ),
                          if (upcoming.isEmpty)
                            const DonorCard(
                              shadow: false,
                              child: DonorMetaLine(
                                icon: Icons.event_available_outlined,
                                text:
                                    'No upcoming pickups. Approved requests appear '
                                    'here.',
                              ),
                            )
                          else
                            DonorCard(
                              padding: EdgeInsets.zero,
                              shadow: false,
                              child: Column(
                                children: [
                                  for (final (i, r)
                                      in upcoming.take(4).indexed) ...[
                                    if (i > 0) const Divider(height: 1),
                                    _ActionTile(
                                      icon: r.isPickupConfirmed
                                          ? Icons.event_available_rounded
                                          : Icons.pending_actions_rounded,
                                      title: r.donationName,
                                      subtitle: r.isPickupConfirmed
                                          ? 'Scheduled ${DonorFormat.dateTime(r.confirmedPickupTime!)}'
                                          : 'Waiting for the donor to confirm',
                                      onTap: () => _open(
                                        context,
                                        NgoRequestDetailsScreen(
                                          requestId: r.id,
                                          state: state,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: NgoStrings.impactTitle,
                            subtitle:
                                'Aggregate counts only — no personal data',
                          ),
                          _ImpactCard(impact: impact),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(
                            title: NgoStrings.recentActivity,
                          ),
                          DonorCard(
                            shadow: false,
                            child: activity.isEmpty
                                ? const DonorMetaLine(
                                    icon: Icons.history_rounded,
                                    text:
                                        'No activity yet. Request a donation to '
                                        'get started.',
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final h in activity)
                                        DonorMetaLine(
                                          icon: Icons.circle,
                                          text:
                                              '${h.eventLabel} · ${h.donationName} · '
                                              '${DonorFormat.relative(h.timestamp)}',
                                        ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          DonorSectionHeader(
                            title: NgoStrings.latestNotifications,
                            actionLabel: latest.isEmpty ? null : 'See all',
                            onAction: () => _open(
                              context,
                              NgoNotificationsScreen(state: state),
                            ),
                          ),
                          DonorCard(
                            shadow: false,
                            child: latest.isEmpty
                                ? const DonorMetaLine(
                                    icon: Icons.notifications_none_rounded,
                                    text: 'No notifications yet.',
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final n in latest)
                                        DonorMetaLine(
                                          icon: n.isRead
                                              ? Icons.notifications_none_rounded
                                              : Icons
                                                    .notifications_active_rounded,
                                          text:
                                              '${n.title} · ${DonorFormat.relative(n.createdAt)}',
                                          bold: !n.isRead,
                                        ),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: DonorSpace.xxl),
                          const DonorSectionHeader(title: 'Quick actions'),
                          DonorCard(
                            padding: EdgeInsets.zero,
                            shadow: false,
                            child: Column(
                              children: [
                                _ActionTile(
                                  icon: Icons.search,
                                  title: 'Explore Donations',
                                  trailing: '${donations.length}',
                                  onTap: () => _open(
                                    context,
                                    NgoBrowseDonationsScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.local_shipping_outlined,
                                  title: 'Requests',
                                  trailing: '$activeCount active',
                                  onTap: openRequests,
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.event_available_outlined,
                                  title: 'Upcoming Pickups',
                                  trailing: '${upcoming.length}',
                                  onTap: () =>
                                      openRequests(NgoRequestStage.scheduled),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.inventory_outlined,
                                  title: 'Record Collection',
                                  trailing: '${upcoming.length}',
                                  onTap: () => upcoming.length == 1
                                      ? confirmMarkCollected(
                                          context,
                                          state,
                                          upcoming.first,
                                        )
                                      : openRequests(NgoRequestStage.scheduled),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.volunteer_activism_outlined,
                                  title: 'Record Distribution',
                                  trailing: '${toDistribute.length}',
                                  onTap: () => toDistribute.length == 1
                                      ? confirmMarkDelivered(
                                          context,
                                          state,
                                          toDistribute.first,
                                        )
                                      : openRequests(NgoRequestStage.collected),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.verified_user_outlined,
                                  title: NgoStrings.verificationTitle,
                                  onTap: () => _open(
                                    context,
                                    NgoVerificationScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.flag_outlined,
                                  title: NgoStrings.reportIssue,
                                  onTap: () => openReportIssue(context, state),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.history_rounded,
                                  title: 'Collection History',
                                  trailing: '$pastCount',
                                  onTap: () => _open(
                                    context,
                                    NgoHistoryScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.person_outline,
                                  title: 'NGO Profile',
                                  onTap: () => _open(
                                    context,
                                    NgoProfileScreen(state: state),
                                  ),
                                ),
                                const Divider(height: 1),
                                _ActionTile(
                                  icon: Icons.health_and_safety_outlined,
                                  title: 'About & Food Safety',
                                  onTap: () =>
                                      _open(context, const NgoAboutScreen()),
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
    required this.email,
    required this.area,
    required this.onBrowse,
    this.verification,
    this.onVerification,
  });

  final String name;
  final String email;
  final String area;
  final VoidCallback onBrowse;

  /// Verification label (SRS FR-22), "(demo)" for seeded sample NGOs.
  final String? verification;
  final VoidCallback? onVerification;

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
                  'Welcome, $name!',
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
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  area.isEmpty
                      ? 'Find available food and help your community.'
                      : 'Find available food and help your community in $area.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                if (verification != null) ...[
                  const SizedBox(height: DonorSpace.md),
                  Semantics(
                    button: true,
                    label: 'Verification: $verification',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: onVerification,
                      borderRadius: BorderRadius.circular(DonorRadius.pill),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(DonorRadius.pill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Verification: $verification',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: DonorSpace.xl),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: DonorColors.primaryDark,
                    minimumSize: const Size(0, 50),
                  ),
                  icon: const Icon(Icons.search),
                  label: const Text('Explore Donations'),
                  onPressed: onBrowse,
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

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: DonorColors.primarySoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: DonorColors.primary, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing == null
          ? const Icon(Icons.chevron_right_rounded, color: DonorColors.subtle)
          : Text(
              trailing!,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: DonorColors.muted,
              ),
            ),
      onTap: onTap,
    );
  }
}

/// Aggregate impact tiles (SRS FR-52, BR-18).
class _ImpactCard extends StatelessWidget {
  const _ImpactCard({required this.impact});

  final NgoImpact impact;

  @override
  Widget build(BuildContext context) {
    final distributed = impact.distributedByUnit.entries
        .map((e) => DonorFormat.quantity(e.value, e.key))
        .join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NgoStatGrid(
          tiles: [
            NgoStatTile(
              label: 'Collections',
              value: impact.collections,
              icon: Icons.local_shipping_outlined,
              color: DonorColors.violet,
            ),
            NgoStatTile(
              label: 'Distributions',
              value: impact.distributions,
              icon: Icons.volunteer_activism_outlined,
              color: DonorColors.teal,
            ),
            NgoStatTile(
              label: 'People served (approx.)',
              value: impact.peopleServed,
              icon: Icons.groups_outlined,
              color: DonorColors.primary,
            ),
          ],
        ),
        const SizedBox(height: DonorSpace.sm),
        DonorMetaLine(
          icon: Icons.scale_outlined,
          text: distributed.isEmpty
              ? 'No food distributed yet.'
              : 'Distributed so far: $distributed',
        ),
      ],
    );
  }
}
