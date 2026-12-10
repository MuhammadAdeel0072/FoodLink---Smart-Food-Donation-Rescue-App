import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/strings/guest_strings.dart';
import '../core/theme/donor_theme.dart';
import 'auth_screen.dart';
import 'demo_preview_screen.dart';
import 'guest/guest_home_screen.dart';
import 'role_selection_screen.dart';

/// Shared entry screen for every role. Styled with the FoodLink brand
/// theme ([DonorTheme]): Get Started opens role selection, Log In opens
/// the shared login form, and "Explore as guest" opens the Guest area
/// (SRS FR-70 – FR-72). The sample accounts are reached only through the
/// separate, labelled "Demo preview (sample data)" entry (Phase C).
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DonorTheme(
      child: Scaffold(
        // The two entry actions stay visible on every screen size while
        // the introduction above them scrolls.
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              DonorSpace.page,
              DonorSpace.md,
              DonorSpace.page,
              DonorSpace.lg,
            ),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RoleSelectionScreen(),
                        ),
                      ),
                      child: const Text('Get Started'),
                    ),
                    const SizedBox(height: DonorSpace.md),
                    OutlinedButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AuthScreen()),
                      ),
                      child: const Text('Log In'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const GuestHomeScreen(),
                        ),
                      ),
                      child: const Text(GuestStrings.exploreAsGuest),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.science_outlined, size: 18),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const DemoPreviewScreen(),
                        ),
                      ),
                      label: const Text(AccountStrings.demoPreviewButton),
                    ),
                    const Text(
                      'Academic prototype · sample data only',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: DonorColors.muted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(DonorSpace.page),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Hero(),
                    const SizedBox(height: DonorSpace.xxl),
                    const _ValueRow(
                      icon: Icons.timer_outlined,
                      title: 'List surplus food in about a minute',
                      body:
                          'Add what you have, how much, and when it can be '
                          'collected.',
                    ),
                    const _ValueRow(
                      icon: Icons.verified_user_outlined,
                      title: 'You choose who collects',
                      body: 'NGOs request your donation. You approve one.',
                    ),
                    const _ValueRow(
                      icon: Icons.sort_rounded,
                      title: 'Earliest deadlines come first',
                      body:
                          'Food that must be eaten soon is shown to NGOs '
                          'first.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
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
            right: -50,
            top: -60,
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(DonorSpace.xxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.volunteer_activism_rounded,
                        color: DonorColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Flexible(
                      child: Text(
                        'FoodLink',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                const Text(
                  'Surplus food, rescued before its deadline.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    height: 1.18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'FoodLink connects restaurants, bakeries, shops and '
                  'households with NGOs, so edible food reaches people '
                  'instead of the bin.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: DonorColors.accent,
                    borderRadius: BorderRadius.circular(DonorRadius.pill),
                  ),
                  child: const Text(
                    'Share food. Spread kindness.',
                    style: TextStyle(
                      color: DonorColors.deep,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: DonorColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: DonorColors.primary, size: 21),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: DonorColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: DonorColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
