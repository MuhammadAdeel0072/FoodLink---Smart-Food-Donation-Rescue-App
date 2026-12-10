import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/donation_model.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../ngo/ngo_issue_report_screen.dart';
import 'donation_history_screen.dart';
import 'donor_actions.dart';
import 'edit_profile_screen.dart';

/// Donor profile (SRS FR-06): view profile details and a short impact
/// summary, edit the profile, open history, report an issue and see
/// the outcome of earlier reports (FR-60, FR-61), or log out.
class DonorProfileScreen extends StatelessWidget {
  const DonorProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  Future<void> _edit(BuildContext context, DonorState state) async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EditProfileScreen(state: state)),
    );
    if (updated == true && context.mounted) {
      showDonorSnack(context, 'Profile updated.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final donor = state.currentDonor;
          if (donor == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('Profile')),
              body: const Center(
                child: DonorEmptyState(
                  icon: Icons.person_off_outlined,
                  title: 'No donor is signed in',
                  message: 'Log in to view your profile.',
                ),
              ),
            );
          }
          final theme = Theme.of(context).textTheme;
          final active = state.myDonations
              .where(
                (d) =>
                    d.status == DonationStatus.available ||
                    d.status == DonationStatus.requested ||
                    d.status == DonationStatus.reserved,
              )
              .length;
          final suspended = donor.status == AccountStatus.suspended;

          return Scaffold(
            appBar: AppBar(title: const Text('Profile')),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.sm,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  DonorCard(
                    padding: const EdgeInsets.all(DonorSpace.xl),
                    child: Column(
                      children: [
                        InitialsAvatar(
                          name: donor.name,
                          size: 76,
                          background: DonorColors.primary,
                          foreground: Colors.white,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        Text(
                          donor.name,
                          textAlign: TextAlign.center,
                          style: theme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Donor · ${donor.donorType}',
                          style: theme.bodyMedium?.copyWith(
                            color: DonorColors.muted,
                          ),
                        ),
                        const SizedBox(height: DonorSpace.md),
                        DonorStatusChip(
                          style: DonorStatusStyle(
                            label: suspended
                                ? 'Account suspended'
                                : 'Account active',
                            foreground: suspended
                                ? DonorColors.danger
                                : DonorColors.primary,
                            background: suspended
                                ? DonorColors.dangerSoft
                                : DonorColors.primarySoft,
                            icon: suspended
                                ? Icons.block_outlined
                                : Icons.verified_outlined,
                            description: '',
                          ),
                        ),
                        const SizedBox(height: DonorSpace.xl),
                        const Divider(),
                        const SizedBox(height: DonorSpace.lg),
                        Row(
                          children: [
                            _Metric(
                              value: state.totalDonations,
                              label: 'Donations',
                            ),
                            _Metric(value: active, label: 'Active'),
                            _Metric(
                              value: state.completedCount,
                              label: 'Completed',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (suspended) ...[
                    const SizedBox(height: DonorSpace.md),
                    const DonorNotice(
                      tone: DonorTone.danger,
                      message:
                          'Your account is suspended by a FoodLink admin. '
                          'You can view your donations but cannot make changes.',
                    ),
                  ],
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Contact details'),
                  DonorCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DonorSpace.lg,
                      vertical: DonorSpace.sm,
                    ),
                    child: Column(
                      children: [
                        DonorInfoRow(
                          icon: Icons.email_outlined,
                          label: 'Email',
                          value: donor.email,
                        ),
                        DonorInfoRow(
                          icon: Icons.phone_outlined,
                          label: 'Phone',
                          value: donor.phone.isEmpty
                              ? 'Not provided'
                              : donor.phone,
                        ),
                        DonorInfoRow(
                          icon: Icons.storefront_outlined,
                          label: 'Donor type',
                          value: donor.donorType,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit Profile'),
                      onPressed: () => _edit(context, state),
                    ),
                  ),
                  const SizedBox(height: DonorSpace.xxl),
                  DonorCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        ListTile(
                          minTileHeight: 56,
                          leading: const Icon(Icons.history_rounded),
                          title: const Text('Donation history'),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: DonorColors.subtle,
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  DonationHistoryScreen(state: state),
                            ),
                          ),
                        ),
                        const Divider(indent: 56),
                        ListTile(
                          minTileHeight: 56,
                          leading: const Icon(Icons.flag_outlined),
                          title: const Text('Issue reports'),
                          subtitle: const Text(
                            'Report a problem and follow its review',
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: DonorColors.subtle,
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  NgoIssueReportsScreen(state: state),
                            ),
                          ),
                        ),
                        const Divider(indent: 56),
                        ListTile(
                          minTileHeight: 56,
                          iconColor: DonorColors.danger,
                          textColor: DonorColors.danger,
                          leading: const Icon(Icons.logout_rounded),
                          title: const Text('Log out'),
                          onTap: () => confirmDonorLogout(context, state),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.lg),
                  const Text(
                    'Sample donor account — prototype only.',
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

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: DonorColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: DonorColors.muted),
          ),
        ],
      ),
    );
  }
}
