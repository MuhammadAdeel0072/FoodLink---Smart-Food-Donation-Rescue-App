import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../state/donor_state.dart';
import '../widgets/donor/donor_components.dart';
import 'dashboard_screen.dart';

/// The separate, clearly labelled Demo preview (Phase C, DEC-18
/// interim). It opens one of the seeded sample accounts so each role can
/// be explored with fictional data. It is not part of the login form,
/// never signs in to a registered account, and the sample session keeps
/// every role, suspension and verification check
/// ([AccountWorkflow.startDemoPreview]).
class DemoPreviewScreen extends StatelessWidget {
  const DemoPreviewScreen({super.key, this.state});

  /// Injected in tests; the app uses [DonorState.instance].
  final DonorState? state;

  Future<void> _open(BuildContext context, String role) async {
    final s = state ?? DonorState.instance;
    try {
      final user = await s.startDemoPreview(role);
      if (!context.mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => DashboardScreen(role: user.role)),
        (route) => route.isFirst,
      );
    } on StateError catch (e) {
      showDonorSnack(context, e.message, error: true);
    } on ArgumentError catch (e) {
      showDonorSnack(context, '${e.message}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(AccountStrings.demoPreview)),
        body: DonorBody(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              DonorSpace.page,
              DonorSpace.sm,
              DonorSpace.page,
              DonorSpace.xxxl,
            ),
            children: [
              Text(AccountStrings.demoPreviewTitle, style: theme.headlineSmall),
              const SizedBox(height: DonorSpace.sm),
              Text(
                AccountStrings.demoPreviewIntro,
                style: theme.bodyMedium?.copyWith(color: DonorColors.muted),
              ),
              const SizedBox(height: DonorSpace.lg),
              DonorNotice(
                tone: DonorTone.warning,
                icon: Icons.science_outlined,
                title: 'Sample data only',
                message: AccountStrings.demoPreviewFacts
                    .map((f) => '• $f')
                    .join('\n'),
              ),
              const SizedBox(height: DonorSpace.xl),
              _RoleTile(
                icon: Icons.restaurant_rounded,
                title: AccountStrings.demoAsDonor,
                subtitle: AccountStrings.demoDonorSubtitle,
                onTap: () => _open(context, 'Donor'),
              ),
              const SizedBox(height: DonorSpace.md),
              _RoleTile(
                icon: Icons.favorite_outline_rounded,
                title: AccountStrings.demoAsNgo,
                subtitle: AccountStrings.demoNgoSubtitle,
                onTap: () => _open(context, 'NGO'),
              ),
              const SizedBox(height: DonorSpace.md),
              _RoleTile(
                icon: Icons.admin_panel_settings_outlined,
                title: AccountStrings.demoAsAdmin,
                subtitle: AccountStrings.demoAdminSubtitle,
                onTap: () => _open(context, 'Admin'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: DonorColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: DonorColors.primary),
          ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: DonorColors.muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: DonorColors.subtle),
        ],
      ),
    );
  }
}
