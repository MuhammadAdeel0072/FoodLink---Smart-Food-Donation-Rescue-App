import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_request_stage.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_about_screen.dart';
import 'ngo_actions.dart';
import 'ngo_browse_donations_screen.dart';
import 'ngo_donation_details_screen.dart';
import 'ngo_history_screen.dart';
import 'ngo_my_requests_screen.dart';
import 'ngo_profile_screen.dart';
import 'ngo_request_details_screen.dart';

/// NGO dashboard (SRS FR-03, FR-12 – FR-18).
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
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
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
          final needsAction = state.ngoActiveRequests
              .where(
                (r) =>
                    state.requestStage(r) == NgoRequestStage.approved ||
                    state.requestStage(r) == NgoRequestStage.collected,
              )
              .toList();
          final profileIncomplete =
              user != null &&
              (user.workingArea.trim().isEmpty || user.phone.trim().isEmpty);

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
                IconButton(
                  tooltip: 'Profile',
                  icon: const Icon(Icons.account_circle_outlined),
                  onPressed: () =>
                      _open(context, NgoProfileScreen(state: state)),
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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.sm,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  _HeroCard(
                    name: user?.name ?? 'NGO',
                    email: user?.email ?? '',
                    area: user?.workingArea ?? '',
                    onBrowse: () =>
                        _open(context, NgoBrowseDonationsScreen(state: state)),
                  ),
                  if (profileIncomplete) ...[
                    const SizedBox(height: DonorSpace.lg),
                    DonorNotice(
                      tone: DonorTone.warning,
                      title: 'Complete your NGO profile',
                      message: 'Add your working area and phone so donors know who is collecting.',
                      actionLabel: 'Complete profile',
                      onAction: () =>
                          _open(context, NgoEditProfileScreen(state: state)),
                    ),
                  ],
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(
                    title: 'Overview',
                    subtitle: 'Live — updates with every donor decision',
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
                        value: state.ngoPendingCount,
                        icon: NgoRequestStage.pending.icon,
                        color: DonorColors.accentInk,
                        onTap: () => openRequests(NgoRequestStage.pending),
                      ),
                      NgoStatTile(
                        label: 'Approved',
                        value: state.ngoApprovedCount,
                        icon: NgoRequestStage.approved.icon,
                        color: DonorColors.primary,
                        onTap: () => openRequests(NgoRequestStage.approved),
                      ),
                      NgoStatTile(
                        label: 'Collected',
                        value: state.ngoCollectedCount,
                        icon: NgoRequestStage.collected.icon,
                        color: DonorColors.violet,
                        onTap: () => openRequests(NgoRequestStage.collected),
                      ),
                      NgoStatTile(
                        label: 'Delivered',
                        value: state.ngoDeliveredCount,
                        icon: NgoRequestStage.delivered.icon,
                        color: DonorColors.teal,
                        onTap: () => openRequests(NgoRequestStage.delivered),
                      ),
                      NgoStatTile(
                        label: 'Total requests',
                        value: state.myNgoRequests.length,
                        icon: Icons.assignment_outlined,
                        color: DonorColors.info,
                        onTap: openRequests,
                      ),
                    ],
                  ),
                  if (needsAction.isNotEmpty) ...[
                    const SizedBox(height: DonorSpace.xxl),
                    DonorSectionHeader(
                      title: 'Needs your action',
                      subtitle: 'Approved pickups and deliveries waiting',
                      actionLabel: 'My Requests',
                      onAction: openRequests,
                    ),
                    for (final request in needsAction.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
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
                    onAction: () =>
                        _open(context, NgoBrowseDonationsScreen(state: state)),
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
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
                        child: NgoDonationCard(
                          donation: donation,
                          alreadyRequested:
                              state.myOpenRequestFor(donation.id) != null,
                          onTap: () => _open(
                            context,
                            NgoDonationDetailsScreen(
                              donationId: donation.id,
                              state: state,
                            ),
                          ),
                          onRequest: () =>
                              startPickupRequest(context, state, donation),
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
                          title: 'Browse Donations',
                          trailing: '${donations.length}',
                          onTap: () => _open(
                            context,
                            NgoBrowseDonationsScreen(state: state),
                          ),
                        ),
                        const Divider(height: 1),
                        _ActionTile(
                          icon: Icons.local_shipping_outlined,
                          title: 'My Requests',
                          trailing: '${state.ngoActiveRequests.length} active',
                          onTap: openRequests,
                        ),
                        const Divider(height: 1),
                        _ActionTile(
                          icon: Icons.history_rounded,
                          title: 'Collection History',
                          trailing: '${state.ngoPastRequests.length}',
                          onTap: () =>
                              _open(context, NgoHistoryScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        _ActionTile(
                          icon: Icons.person_outline,
                          title: 'NGO Profile',
                          onTap: () =>
                              _open(context, NgoProfileScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        _ActionTile(
                          icon: Icons.health_and_safety_outlined,
                          title: 'About & Food Safety',
                          onTap: () => _open(context, const NgoAboutScreen()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  const Text(
                    'Sample data only — in-memory prototype, not saved after restart.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: DonorColors.muted, fontSize: 12.5),
                  ),
                ],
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
  });

  final String name;
  final String email;
  final String area;
  final VoidCallback onBrowse;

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
                const SizedBox(height: DonorSpace.xl),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: DonorColors.primaryDark,
                    minimumSize: const Size(0, 50),
                  ),
                  icon: const Icon(Icons.search),
                  label: const Text('Browse Donations'),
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
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String? trailing;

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
