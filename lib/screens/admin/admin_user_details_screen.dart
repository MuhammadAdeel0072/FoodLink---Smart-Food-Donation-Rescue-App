import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';

/// Admin view of one user account, with suspend / activate actions.
///
/// The suspend button is hidden for the signed-in admin's own
/// account; [DonorState.suspendUser] also enforces that guard (and
/// the only-admin guard) and any error is shown in a SnackBar.
class AdminUserDetailsScreen extends StatelessWidget {
  const AdminUserDetailsScreen({
    super.key,
    required this.userId,
    DonorState? state,
  }) : _state = state;

  final String userId;
  final DonorState? _state;

  DonorState get _adminState => _state ?? DonorState.instance;

  static const Color green = Color(0xFF16845B);

  Color _roleColor(String role) {
    switch (role) {
      case 'NGO':
        return const Color(0xFF1D4ED8);
      case 'Admin':
        return const Color(0xFF6D28D9);
      case 'Donor':
      default:
        return green;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _adminState;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final user = state.auth.getUserById(userId);
        return Scaffold(
          appBar: AppBar(title: const Text('User Details')),
          body: Center(
            child: SizedBox(
              width: 600,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (user == null)
                    const EmptyState(
                      icon: Icons.person_off_outlined,
                      title: 'User not found',
                      message:
                          'This account no longer exists.',
                    )
                  else ...[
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
                                    user.name.isNotEmpty
                                        ? user.name[0].toUpperCase()
                                        : '?',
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
                                        user.name,
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        user.email,
                                        style: const TextStyle(
                                          color: Colors.black54,
                                        ),
                                      ),
                                      if (user.phone.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          user.phone,
                                          style: const TextStyle(
                                            color: Colors.black54,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                StatusChip(
                                  label: user.role,
                                  color: _roleColor(user.role),
                                ),
                                StatusChip(
                                  label: user.status.label,
                                  color:
                                      user.status == AccountStatus.active
                                          ? green
                                          : const Color(0xFF6B7280),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _detailRow('Account ID', user.id, small: true),
                            if (user.role == 'Donor' &&
                                user.donorType.isNotEmpty)
                              _detailRow('Donor type', user.donorType),
                            if (user.role == 'NGO' &&
                                user.ngoDescription.isNotEmpty)
                              _detailRow(
                                'Description',
                                user.ngoDescription,
                              ),
                            if (user.role == 'NGO' &&
                                user.workingArea.isNotEmpty)
                              _detailRow('Working area', user.workingArea),
                            if (user.role == 'NGO' &&
                                user.communitiesServed.isNotEmpty)
                              _detailRow(
                                'Communities served',
                                user.communitiesServed,
                              ),
                            if (user.role == 'Donor')
                              _detailRow(
                                'Donations created',
                                '${state.donationRepository.getByDonor(userId).length}',
                              ),
                            if (user.role == 'NGO')
                              _detailRow(
                                'Pickup requests submitted',
                                '${state.requestRepository.getByNgo(userId).length}',
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (userId == state.currentDonor?.id)
                      const Text(
                        'This is your own account. You cannot suspend it.',
                        style: TextStyle(color: Colors.black54),
                      )
                    else if (user.status == AccountStatus.active)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFB91C1C),
                          ),
                          onPressed: () async {
                            final confirmed = await showConfirmDialog(
                              context,
                              title: 'Suspend account?',
                              message:
                                  '${user.name} will not be able to sign in or make changes. Their donations and pickup requests are kept.',
                              confirmLabel: 'Suspend',
                              destructive: true,
                            );
                            if (!confirmed) return;
                            if (!context.mounted) return;
                            try {
                              state.suspendUser(userId);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Account suspended.'),
                                ),
                              );
                            } on StateError catch (error) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.message)),
                              );
                            } on ArgumentError catch (error) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.message)),
                              );
                            }
                          },
                          child: const Text('Suspend Account'),
                        ),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () async {
                            final confirmed = await showConfirmDialog(
                              context,
                              title: 'Activate account?',
                              message:
                                  '${user.name} will be able to sign in again.',
                              confirmLabel: 'Activate',
                            );
                            if (!confirmed) return;
                            if (!context.mounted) return;
                            try {
                              state.activateUser(userId);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Account activated.'),
                                ),
                              );
                            } on StateError catch (error) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.message)),
                              );
                            } on ArgumentError catch (error) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.message)),
                              );
                            }
                          },
                          child: const Text('Activate Account'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value, {bool small = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 4),
          Text(
            value,
            style: small
                ? const TextStyle(color: Colors.black54)
                : const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
