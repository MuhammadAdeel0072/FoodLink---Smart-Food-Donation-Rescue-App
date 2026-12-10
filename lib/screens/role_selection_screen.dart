import 'package:flutter/material.dart';

import '../core/theme/donor_theme.dart';
import '../widgets/donor/donor_components.dart';
import 'auth_screen.dart';

/// Shared role chooser. Donor and NGO go to sign-up; Admin goes to log
/// in (admin accounts are preconfigured / created by an admin).
class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = DonorTheme.data.textTheme;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text('Choose Your Role')),
        body: SafeArea(
          child: DonorBody(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                DonorSpace.page,
                DonorSpace.sm,
                DonorSpace.page,
                DonorSpace.xxxl,
              ),
              children: [
                Text('How would you like to help?', style: theme.headlineSmall),
                const SizedBox(height: 6),
                Text(
                  'Choose the option that best describes you.',
                  style: theme.bodyMedium?.copyWith(color: DonorColors.muted),
                ),
                const SizedBox(height: DonorSpace.xl),
                for (final role in ['Donor', 'NGO', 'Admin'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: DonorSpace.md),
                    child: _RoleCard(
                      role: role,
                      icon: _roleIcon(role),
                      description: _roleDescription(role),
                      highlighted: role == 'Donor',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              AuthScreen(role: role, isSignup: role != 'Admin'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _roleIcon(String role) {
    if (role == 'Donor') return Icons.restaurant_rounded;
    if (role == 'NGO') return Icons.favorite_outline_rounded;
    return Icons.admin_panel_settings_outlined;
  }

  String _roleDescription(String role) {
    if (role == 'Donor') return 'Share your surplus food';
    if (role == 'NGO') return 'Find food for your community';
    return 'Sign in with an administrator account (no public sign-up)';
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.role,
    required this.icon,
    required this.description,
    required this.onTap,
    this.highlighted = false,
  });

  final String role;
  final IconData icon;
  final String description;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      onTap: onTap,
      borderColor: highlighted ? DonorColors.primary : DonorColors.line,
      padding: const EdgeInsets.all(DonorSpace.lg),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: highlighted
                  ? DonorColors.primary
                  : DonorColors.primarySoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              icon,
              color: highlighted ? Colors.white : DonorColors.primary,
            ),
          ),
          const SizedBox(width: DonorSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  role,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: DonorColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: DonorColors.muted,
                  ),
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
