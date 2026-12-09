import 'package:flutter/material.dart';

import '../../models/ngo_request_stage.dart';
import '../../state/donor_state.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_about_screen.dart';
import 'ngo_actions.dart';
import 'ngo_browse_donations_screen.dart';
import 'ngo_donation_details_screen.dart';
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
class NgoDashboardScreen extends StatelessWidget {
  const NgoDashboardScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _ngoState => _state ?? DonorState.instance;

  static const green = NgoColors.green;
  static const background = NgoColors.background;

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = _ngoState;
    return AnimatedBuilder(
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
          backgroundColor: background,
          appBar: AppBar(
            backgroundColor: green,
            foregroundColor: Colors.white,
            automaticallyImplyLeading: false,
            title: const Text(
              'FoodLink NGO',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            actions: [
              IconButton(
                tooltip: 'Profile',
                icon: const Icon(Icons.account_circle_outlined),
                onPressed: () => _open(context, NgoProfileScreen(state: state)),
              ),
              IconButton(
                tooltip: 'Log out',
                icon: const Icon(Icons.logout),
                onPressed: () => confirmNgoLogout(context, state),
              ),
            ],
          ),
          body: NgoPage(
            maxWidth: 720,
            children: [
              _HeroCard(
                name: user?.name ?? 'NGO',
                email: user?.email ?? '',
                area: user?.workingArea ?? '',
                onBrowse: () =>
                    _open(context, NgoBrowseDonationsScreen(state: state)),
              ),
              if (profileIncomplete) ...[
                const SizedBox(height: 12),
                Card(
                  color: NgoColors.softAmber,
                  child: ListTile(
                    leading: const Icon(
                      Icons.info_outline,
                      color: NgoColors.amber,
                    ),
                    title: const Text('Complete your NGO profile'),
                    subtitle: const Text(
                      'Add your working area and phone so donors know who is collecting.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _open(context, NgoEditProfileScreen(state: state)),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              const NgoSectionTitle('Overview'),
              NgoStatGrid(
                tiles: [
                  NgoStatTile(
                    label: 'Available food',
                    value: donations.length,
                    icon: Icons.restaurant,
                    onTap: () =>
                        _open(context, NgoBrowseDonationsScreen(state: state)),
                  ),
                  NgoStatTile(
                    label: 'Pending',
                    value: state.ngoPendingCount,
                    icon: NgoRequestStage.pending.icon,
                    color: NgoRequestStage.pending.color,
                    onTap: () => openRequests(NgoRequestStage.pending),
                  ),
                  NgoStatTile(
                    label: 'Approved',
                    value: state.ngoApprovedCount,
                    icon: NgoRequestStage.approved.icon,
                    color: NgoRequestStage.approved.color,
                    onTap: () => openRequests(NgoRequestStage.approved),
                  ),
                  NgoStatTile(
                    label: 'Collected',
                    value: state.ngoCollectedCount,
                    icon: NgoRequestStage.collected.icon,
                    color: NgoRequestStage.collected.color,
                    onTap: () => openRequests(NgoRequestStage.collected),
                  ),
                  NgoStatTile(
                    label: 'Delivered',
                    value: state.ngoDeliveredCount,
                    icon: NgoRequestStage.delivered.icon,
                    color: NgoRequestStage.delivered.color,
                    onTap: () => openRequests(NgoRequestStage.delivered),
                  ),
                  NgoStatTile(
                    label: 'Total requests',
                    value: state.myNgoRequests.length,
                    icon: Icons.assignment_outlined,
                    color: const Color(0xFF1D4ED8),
                    onTap: openRequests,
                  ),
                ],
              ),
              if (needsAction.isNotEmpty) ...[
                const SizedBox(height: 24),
                NgoSectionTitle(
                  'Needs your action',
                  actionLabel: 'My Requests',
                  onAction: openRequests,
                ),
                for (final request in needsAction.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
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
              const SizedBox(height: 24),
              NgoSectionTitle(
                'Available donations',
                actionLabel: donations.isEmpty ? null : 'See all',
                onAction: () =>
                    _open(context, NgoBrowseDonationsScreen(state: state)),
              ),
              if (preview.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.no_food_outlined),
                    title: Text('No available donations at the moment.'),
                    subtitle: Text(
                      'New donations appear here as soon as donors post them.',
                    ),
                  ),
                )
              else
                for (final donation in preview)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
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
              const SizedBox(height: 12),
              const NgoSectionTitle('Quick actions'),
              Card(
                child: Column(
                  children: [
                    _ActionTile(
                      icon: Icons.search,
                      title: 'Browse Donations',
                      trailing: '${donations.length}',
                      onTap: () =>
                          _open(context, NgoBrowseDonationsScreen(state: state)),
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
              const SizedBox(height: 16),
              const Text(
                'Sample data only — in-memory prototype, not saved after restart.',
                textAlign: TextAlign.center,
                style: TextStyle(color: NgoColors.muted),
              ),
            ],
          ),
        );
      },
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [NgoColors.green, NgoColors.darkGreen],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white24,
                foregroundColor: Colors.white,
                child: Icon(Icons.diversity_3),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome, $name!',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            area.isEmpty
                ? 'Find available food and help your community.'
                : 'Find available food and help your community in $area.',
            style: const TextStyle(color: Colors.white, height: 1.4),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: NgoColors.green,
            ),
            onPressed: onBrowse,
            icon: const Icon(Icons.search),
            label: const Text('Browse Donations'),
          ),
        ],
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
      leading: Icon(icon, color: NgoColors.green),
      title: Text(title),
      trailing: trailing == null
          ? const Icon(Icons.chevron_right)
          : Text(
              trailing!,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
      onTap: onTap,
    );
  }
}
