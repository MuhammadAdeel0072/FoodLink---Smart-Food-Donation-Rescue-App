import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';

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

  (Color, Color) _roleTint(String role) {
    switch (role) {
      case 'NGO':
        return (DonorColors.info, DonorColors.infoSoft);
      case 'Admin':
        return (DonorColors.violet, DonorColors.violetSoft);
      case 'Donor':
      default:
        return (DonorColors.primary, DonorColors.primarySoft);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _adminState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final user = state.auth.getUserById(userId);
          return Scaffold(
            appBar: AppBar(title: const Text('User Details')),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  if (user == null)
                    const DonorCard(
                      child: DonorEmptyState(
                        icon: Icons.person_off_outlined,
                        title: 'User not found',
                        message: 'This account no longer exists.',
                      ),
                    )
                  else ...[
                    _IdentityCard(user: user, roleTint: _roleTint(user.role)),
                    const SizedBox(height: DonorSpace.lg),
                    DonorCard(
                      child: Column(
                        children: [
                          DonorInfoRow(
                            icon: Icons.badge_outlined,
                            label: 'Account ID',
                            value: user.id,
                          ),
                          if (user.role == 'Donor' && user.donorType.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.volunteer_activism_outlined,
                              label: 'Donor type',
                              value: user.donorType,
                            ),
                          if (user.role == 'NGO' &&
                              user.ngoDescription.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.description_outlined,
                              label: 'Description',
                              value: user.ngoDescription,
                            ),
                          if (user.role == 'NGO' && user.workingArea.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.place_outlined,
                              label: 'Working area',
                              value: user.workingArea,
                            ),
                          if (user.role == 'NGO' &&
                              user.communitiesServed.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.groups_outlined,
                              label: 'Communities served',
                              value: user.communitiesServed,
                            ),
                          if (user.role == 'Donor')
                            DonorInfoRow(
                              icon: Icons.restaurant_outlined,
                              label: 'Donations created',
                              value:
                                  '${state.donationRepository.getByDonor(userId).length}',
                            ),
                          if (user.role == 'NGO')
                            DonorInfoRow(
                              icon: Icons.local_shipping_outlined,
                              label: 'Pickup requests submitted',
                              value:
                                  '${state.requestRepository.getByNgo(userId).length}',
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DonorSpace.xl),
                    if (userId == state.currentDonor?.id)
                      const DonorNotice(
                        tone: DonorTone.neutral,
                        message:
                            'This is your own account. You cannot suspend it.',
                      )
                    else if (user.status == AccountStatus.active)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: DonorColors.danger,
                          ),
                          onPressed: () => _suspend(context, state, user),
                          child: const Text('Suspend Account'),
                        ),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => _activate(context, state, user),
                          child: const Text('Activate Account'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _suspend(
    BuildContext context,
    DonorState state,
    UserModel user,
  ) async {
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
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Account suspended.')));
    } on StateError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on ArgumentError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _activate(
    BuildContext context,
    DonorState state,
    UserModel user,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Activate account?',
      message: '${user.name} will be able to sign in again.',
      confirmLabel: 'Activate',
    );
    if (!confirmed) return;
    if (!context.mounted) return;
    try {
      state.activateUser(userId);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Account activated.')));
    } on StateError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } on ArgumentError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

/// Avatar, name, contact details and role / status pills.
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.user, required this.roleTint});

  final UserModel user;
  final (Color, Color) roleTint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final suspended = user.status == AccountStatus.suspended;
    return DonorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(name: user.name, size: 52),
              const SizedBox(width: DonorSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name, style: theme.titleLarge),
                    const SizedBox(height: 4),
                    Text(user.email, style: theme.bodySmall),
                    if (user.phone.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(user.phone, style: theme.bodySmall),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DonorSpace.lg),
          Wrap(
            spacing: DonorSpace.sm,
            runSpacing: DonorSpace.sm,
            children: [
              DonorStatusChip(
                style: DonorStatusStyle(
                  label: user.role,
                  foreground: roleTint.$1,
                  background: roleTint.$2,
                  icon: user.role == 'NGO'
                      ? Icons.business_outlined
                      : user.role == 'Admin'
                      ? Icons.admin_panel_settings_outlined
                      : Icons.volunteer_activism_outlined,
                  description: '',
                ),
                dense: true,
              ),
              DonorStatusChip(
                style: DonorStatusStyle(
                  label: user.status.label,
                  foreground: suspended
                      ? DonorColors.neutral
                      : DonorColors.primary,
                  background: suspended
                      ? DonorColors.neutralSoft
                      : DonorColors.primarySoft,
                  icon: suspended
                      ? Icons.block_outlined
                      : Icons.check_circle_outline,
                  description: '',
                ),
                dense: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
