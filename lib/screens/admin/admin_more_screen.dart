import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_donor_types_screen.dart';
import 'admin_insight_screens.dart';
import 'admin_issue_screens.dart';
import 'admin_profile_screen.dart';
import 'admin_verification_screens.dart';

/// Admin "More" tab (tab 5): oversight tools (NGO verification, issues,
/// reports, audit log, notifications), the signed-in administrator's
/// profile, and log out. No in-app Admin creation (DEC-06).
class AdminMoreScreen extends StatelessWidget {
  const AdminMoreScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _adminState => _state ?? DonorState.instance;

  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _logOut(BuildContext context, DonorState state) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Log out?',
      message: 'You will be signed out of the administrator account.',
      confirmLabel: 'Log Out',
    );
    if (!confirmed) return;
    if (!context.mounted) return;
    // The auth gate listens to auth-state changes and returns to the
    // welcome screen — no navigation happens here.
    await state.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final state = _adminState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final admin = state.currentDonor;
          return Scaffold(
            appBar: AppBar(title: const Text('More')),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  if (admin != null)
                    DonorCard(
                      onTap: () =>
                          _open(context, AdminProfileScreen(state: state)),
                      child: Row(
                        children: [
                          InitialsAvatar(name: admin.name, size: 52),
                          const SizedBox(width: DonorSpace.lg),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  admin.name,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  admin.email,
                                  style: Theme.of(context).textTheme.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DonorColors.primarySoft,
                                    borderRadius: BorderRadius.circular(
                                      DonorRadius.pill,
                                    ),
                                  ),
                                  child: const Text(
                                    'Administrator',
                                    style: TextStyle(
                                      color: DonorColors.primaryDark,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: DonorSpace.sm),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: DonorColors.subtle,
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Oversight'),
                  DonorCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        AdminLinkRow(
                          icon: Icons.verified_user_outlined,
                          title: AdminStrings.verificationQueue,
                          subtitle: AdminStrings.verificationQueueSub,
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
                          subtitle: AdminStrings.issuesSub,
                          count: state.openIssueCount,
                          onTap: () =>
                              _open(context, AdminIssuesScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        AdminLinkRow(
                          icon: Icons.notifications_none_rounded,
                          title: AdminStrings.notifications,
                          subtitle: AdminStrings.notificationsSub,
                          count: state.unreadNotificationCount,
                          onTap: () => _open(
                            context,
                            AdminNotificationsScreen(state: state),
                          ),
                        ),
                        const Divider(height: 1),
                        AdminLinkRow(
                          icon: Icons.insights_outlined,
                          title: AdminStrings.reports,
                          subtitle: AdminStrings.reportsSub,
                          onTap: () =>
                              _open(context, AdminReportsScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        AdminLinkRow(
                          icon: Icons.history_rounded,
                          title: AdminStrings.auditLog,
                          subtitle: AdminStrings.auditLogSub,
                          onTap: () =>
                              _open(context, AdminAuditLogScreen(state: state)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Management'),
                  DonorCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _MoreRow(
                          icon: Icons.storefront_outlined,
                          title: AdminStrings.donorTypes,
                          subtitle: AdminStrings.donorTypesSub,
                          onTap: () => _open(
                            context,
                            AdminDonorTypesScreen(state: state),
                          ),
                        ),
                        const Divider(height: 1),
                        _MoreRow(
                          icon: Icons.person_outline,
                          title: 'Admin Profile',
                          subtitle: 'View and edit your details',
                          onTap: () =>
                              _open(context, AdminProfileScreen(state: state)),
                        ),
                        const Divider(height: 1),
                        _MoreRow(
                          icon: Icons.logout_rounded,
                          title: 'Log Out',
                          subtitle: 'Sign out of the administrator account',
                          destructive: true,
                          onTap: () => _logOut(context, state),
                        ),
                      ],
                    ),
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

/// One navigation row inside the Management card.
class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? DonorColors.danger : DonorColors.primary;
    final soft = destructive ? DonorColors.dangerSoft : DonorColors.primarySoft;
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
                  color: soft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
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
