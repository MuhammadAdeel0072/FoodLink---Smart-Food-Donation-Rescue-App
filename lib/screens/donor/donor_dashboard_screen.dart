import 'package:flutter/material.dart';

import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donation_card.dart';
import '../add_donation_screen.dart';
import 'donation_details_screen.dart';
import 'donation_history_screen.dart';
import 'donor_profile_screen.dart';
import 'my_donations_screen.dart';
import 'pickup_requests_screen.dart';

/// Donor dashboard (SRS FR-03). Counts are read from [DonorState] on
/// every build, so they update after create / edit / cancel / approve
/// / reject actions. The screen listens to the state via
/// [AnimatedBuilder], so a change made on another screen is reflected
/// when the user returns here.
class DonorDashboardScreen extends StatelessWidget {
  const DonorDashboardScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final donor = state.currentDonor;
        final recent = state.myDonationsByDeadline.take(3).toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Donor Dashboard'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                // Tooltip kept as 'Back to welcome' so the existing
                // navigation test and the shared logout behaviour match.
                tooltip: 'Back to welcome',
                icon: const Icon(Icons.logout),
                onPressed: () async {
                  final confirmed = await showConfirmDialog(
                    context,
                    title: 'Log out?',
                    message:
                        'You will be signed out of the sample donor account.',
                    confirmLabel: 'Log Out',
                  );
                  if (!confirmed) return;
                  if (!context.mounted) return;
                  state.auth.logout();
                  Navigator.popUntil(context, (route) => route.isFirst);
                },
              ),
            ],
          ),
          body: Center(
            child: SizedBox(
              width: 600,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            radius: 26,
                            backgroundColor: Color(0xFFE7F4ED),
                            foregroundColor: Color(0xFF16845B),
                            child: Icon(Icons.volunteer_activism),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Hello, ${donor?.name ?? 'Donor'}',
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  donor?.email ?? '',
                                  style: const TextStyle(color: Colors.black54),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Small acts. Big impact.',
                                  style: TextStyle(color: Colors.black54),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _CountCard(
                          label: 'Total donations',
                          value: state.totalDonations,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _CountCard(
                          label: 'Available',
                          value: state.availableCount,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _CountCard(
                          label: 'Pending requests',
                          value: state.pendingRequestCount,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _CountCard(
                          label: 'Completed',
                          value: state.completedCount,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add Donation'),
                    onPressed: () async {
                      final created = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AddDonationScreen(state: state),
                        ),
                      );
                      if (created == true && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Donation created.')),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Quick actions',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(
                            Icons.restaurant,
                            color: Color(0xFF16845B),
                          ),
                          title: const Text('My Donations'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MyDonationsScreen(state: state),
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(
                            Icons.local_shipping_outlined,
                            color: Color(0xFF16845B),
                          ),
                          title: const Text('Pickup Requests'),
                          trailing: Text(
                            state.pendingRequestCount.toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  PickupRequestsScreen(state: state),
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(
                            Icons.history,
                            color: Color(0xFF16845B),
                          ),
                          title: const Text('History'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  DonationHistoryScreen(state: state),
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(
                            Icons.person_outline,
                            color: Color(0xFF16845B),
                          ),
                          title: const Text('Profile'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DonorProfileScreen(state: state),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Recent donations',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  if (recent.isEmpty)
                    const Card(
                      child: ListTile(
                        title: Text('No donations yet'),
                        subtitle: Text(
                          'Tap Add Donation to share surplus food.',
                        ),
                      ),
                    )
                  else
                    for (final donation in recent)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DonationCard(
                          donation: donation,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DonationDetailsScreen(
                                donationId: donation.id,
                                state: state,
                              ),
                            ),
                          ),
                        ),
                      ),
                  const SizedBox(height: 8),
                  const Text(
                    'Sample data only — in-memory prototype, not saved after restart.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value.toString(),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}
