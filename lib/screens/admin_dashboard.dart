import 'package:flutter/material.dart';

import '../models/donation_model.dart';
import '../models/pickup_request_model.dart';
import '../models/user_model.dart';
import '../state/donor_state.dart';
import '../widgets/admin_stat_card.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/donation_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/status_chip.dart';
import 'admin/admin_donation_details_screen.dart';
import 'admin/admin_donations_screen.dart';
import 'admin/admin_profile_screen.dart';
import 'admin/admin_request_details_screen.dart';
import 'admin/admin_requests_screen.dart';
import 'admin/admin_users_screen.dart';

/// Administrator dashboard.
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

  static const Color green = Color(0xFF16845B);

  @override
  Widget build(BuildContext context) {
    final state = _adminState;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final admin = state.currentDonor;
        final recentDonations = state.allDonations.take(3).toList();
        final recentRequests = state.allRequests.take(3).toList();
        return Scaffold(
          backgroundColor: const Color(0xFFF7FAF8),
          appBar: AppBar(
            title: const Text('FoodLink - Admin'),
            actions: [
              IconButton(
                tooltip: 'Profile',
                icon: const Icon(Icons.person_outline),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AdminProfileScreen(state: state),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Log out',
                icon: const Icon(Icons.logout),
                onPressed: () async {
                  final confirmed = await showConfirmDialog(
                    context,
                    title: 'Log out?',
                    message:
                        'You will be signed out of the administrator account.',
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
          body: SafeArea(
            child: Center(
              child: SizedBox(
                width: 600,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    const Text(
                      'Administrator Dashboard',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                        color: green,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 26,
                                  backgroundColor: const Color(0xFFE7F4ED),
                                  foregroundColor: green,
                                  child: Text(
                                    (admin?.name.isNotEmpty ?? false)
                                        ? admin!.name[0].toUpperCase()
                                        : 'A',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        admin?.name ?? 'Administrator',
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      const StatusChip(
                                        label: 'Administrator',
                                        color: green,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Monitor users, donations and pickup requests across FoodLink.',
                              style: TextStyle(color: Colors.black54),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 12,
                              children: [
                                OutlinedButton(
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          AdminProfileScreen(state: state),
                                    ),
                                  ),
                                  child: const Text('View Profile'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),
                    const Text(
                      'Users',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.people_outline,
                        value: '${state.totalUsers}',
                        label: 'Total users',
                        onTap: () => _openUsers(context, state),
                      ),
                      AdminStatCard(
                        icon: Icons.volunteer_activism,
                        value: '${state.totalDonors}',
                        label: 'Donors',
                        onTap: () => _openUsers(
                          context,
                          state,
                          roleFilter: 'Donor',
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.business_outlined,
                        value: '${state.totalNgos}',
                        label: 'NGOs',
                        onTap: () => _openUsers(
                          context,
                          state,
                          roleFilter: 'NGO',
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.check_circle_outline,
                        value: '${state.activeUserCount}',
                        label: 'Active accounts',
                        onTap: () => _openUsers(
                          context,
                          state,
                          statusFilter: AccountStatus.active,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.block_outlined,
                        value: '${state.suspendedUserCount}',
                        label: 'Suspended accounts',
                        onTap: () => _openUsers(
                          context,
                          state,
                          statusFilter: AccountStatus.suspended,
                        ),
                      ),
                    ]),

                    const SizedBox(height: 24),
                    const Text(
                      'Donations',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _statRow([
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
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.available,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.pending_actions,
                        value:
                            '${state.donationCountByStatus(DonationStatus.requested)}',
                        label: 'Requested',
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.requested,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.bookmark_outline,
                        value:
                            '${state.donationCountByStatus(DonationStatus.reserved)}',
                        label: 'Reserved',
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.reserved,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.check_circle_outline,
                        value:
                            '${state.donationCountByStatus(DonationStatus.collected)}',
                        label: 'Collected',
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.collected,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.local_shipping_outlined,
                        value:
                            '${state.donationCountByStatus(DonationStatus.delivered)}',
                        label: 'Delivered',
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.delivered,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.cancel_outlined,
                        value:
                            '${state.donationCountByStatus(DonationStatus.cancelled)}',
                        label: 'Cancelled',
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.cancelled,
                        ),
                      ),
                      AdminStatCard(
                        icon: Icons.delete_outline,
                        value:
                            '${state.donationCountByStatus(DonationStatus.removed)}',
                        label: 'Removed',
                        onTap: () => _openDonations(
                          context,
                          state,
                          statusFilter: DonationStatus.removed,
                        ),
                      ),
                    ]),

                    const SizedBox(height: 24),
                    const Text(
                      'Pickup Requests',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _statRow([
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
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.pending,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.check_circle_outline,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.approved)}',
                        label: 'Approved',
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
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.rejected,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    _statRow([
                      AdminStatCard(
                        icon: Icons.block_outlined,
                        value:
                            '${state.requestCountByStatus(PickupRequestStatus.cancelled)}',
                        label: 'Cancelled',
                        onTap: () => _openRequests(
                          context,
                          state,
                          statusFilter: PickupRequestStatus.cancelled,
                        ),
                      ),
                    ]),

                    const SizedBox(height: 24),
                    const Text(
                      'Recent donations',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (recentDonations.isEmpty)
                      const EmptyState(
                        icon: Icons.restaurant_outlined,
                        title: 'No donations yet',
                        message:
                            'Donations will appear here when donors publish them.',
                      )
                    else
                      for (final donation in recentDonations)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: DonationCard(
                            donation: donation,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => AdminDonationDetailsScreen(
                                  donationId: donation.id,
                                ),
                              ),
                            ),
                          ),
                        ),

                    const SizedBox(height: 24),
                    const Text(
                      'Recent pickup requests',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (recentRequests.isEmpty)
                      const EmptyState(
                        icon: Icons.pending_actions,
                        title: 'No pickup requests yet',
                        message:
                            'Pickup requests will appear here when NGOs request donations.',
                      )
                    else
                      for (final request in recentRequests)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Card(
                            child: ListTile(
                              title: Text(request.donationName),
                              subtitle: Text(
                                '${request.ngoName} • ${formatQuantity(request.requestedQuantity, request.unit)}',
                              ),
                              trailing: StatusChip.request(request.status),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AdminRequestDetailsScreen(
                                    requestId: request.id,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                    const SizedBox(height: 24),
                    const Text(
                      'Management',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(
                              Icons.people_outline,
                              color: green,
                            ),
                            title: const Text('Manage Users'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openUsers(context, state),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(
                              Icons.inventory_2_outlined,
                              color: green,
                            ),
                            title: const Text('Manage Donations'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openDonations(context, state),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(
                              Icons.pending_actions,
                              color: green,
                            ),
                            title: const Text('Manage Pickup Requests'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _openRequests(context, state),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(
                              Icons.person_outline,
                              color: green,
                            ),
                            title: const Text('Admin Profile'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    AdminProfileScreen(state: state),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _AdminOption(
                      icon: Icons.person_add_alt_1_outlined,
                      title: 'Create Admin Account',
                      subtitle: 'Add an administrator for this app session',
                      onTap: () => _showCreateAdminDialog(context, state),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// A row of up to two stat cards. A single card is padded with an
  /// empty [Expanded] so it keeps the same width as a paired card.
  Widget _statRow(List<Widget> cards) {
    final children = <Widget>[];
    for (var i = 0; i < cards.length; i++) {
      if (i > 0) children.add(const SizedBox(width: 12));
      children.add(Expanded(child: cards[i]));
    }
    if (cards.length == 1) {
      children.add(const SizedBox(width: 12));
      children.add(const Expanded(child: SizedBox.shrink()));
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  void _openUsers(
    BuildContext context,
    DonorState state, {
    String? roleFilter,
    AccountStatus? statusFilter,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminUsersScreen(
          state: state,
          initialRoleFilter: roleFilter,
          initialStatusFilter: statusFilter,
        ),
      ),
    );
  }

  void _openDonations(
    BuildContext context,
    DonorState state, {
    DonationStatus? statusFilter,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminDonationsScreen(
          state: state,
          initialStatusFilter: statusFilter,
        ),
      ),
    );
  }

  void _openRequests(
    BuildContext context,
    DonorState state, {
    PickupRequestStatus? statusFilter,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminRequestsScreen(
          state: state,
          initialStatusFilter: statusFilter,
        ),
      ),
    );
  }

  Future<void> _showCreateAdminDialog(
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

    final account = await showDialog<_AdminAccountDetails>(
      context: context,
      builder: (_) => const _CreateAdminDialog(),
    );
    if (account == null || !context.mounted) return;

    try {
      state.createAdminAccount(
        fullName: account.fullName,
        email: account.email,
        phone: account.phone,
        password: account.password,
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Admin account created.')));
    } on StateError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on ArgumentError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _AdminAccountDetails {
  const _AdminAccountDetails({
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

class _CreateAdminDialog extends StatefulWidget {
  const _CreateAdminDialog();

  @override
  State<_CreateAdminDialog> createState() => _CreateAdminDialogState();
}

class _CreateAdminDialogState extends State<_CreateAdminDialog> {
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
              _AdminAccountDetails(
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

class _AdminOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AdminOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF16845B), size: 28),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: onTap,
      ),
    );
  }
}
