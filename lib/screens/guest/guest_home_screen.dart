import 'package:flutter/material.dart';

import '../../core/strings/guest_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import '../auth_screen.dart';

/// Guest experience (SRS §3 Guest, FR-70 – FR-72).
///
/// A guest is not signed in and never reads shared donation, request,
/// user or verification data: this screen takes no state object at all.
/// Guests can read what FoodLink is, how donors and NGOs use it, and the
/// general food-safety guidance with the "does not certify" notice. Any
/// action or private information leads to registration or sign-in
/// (FR-72). The state layer independently refuses every action when no
/// one is signed in.
class GuestHomeScreen extends StatefulWidget {
  const GuestHomeScreen({super.key});

  @override
  State<GuestHomeScreen> createState() => _GuestHomeScreenState();
}

class _GuestHomeScreenState extends State<GuestHomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _GuestHome(onJoin: () => setState(() => _index = 3)),
      const _HowItWorks(),
      const _Safety(),
      const _Join(),
    ];
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('FoodLink'),
          actions: [
            TextButton(
              onPressed: () => openGuestAuth(context),
              child: const Text(GuestStrings.signIn),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: IndexedStack(index: _index, children: pages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: GuestStrings.navHome,
            ),
            NavigationDestination(
              icon: Icon(Icons.route_outlined),
              selectedIcon: Icon(Icons.route),
              label: GuestStrings.navHowItWorks,
            ),
            NavigationDestination(
              icon: Icon(Icons.health_and_safety_outlined),
              selectedIcon: Icon(Icons.health_and_safety),
              label: GuestStrings.navSafety,
            ),
            NavigationDestination(
              icon: Icon(Icons.person_add_alt_outlined),
              selectedIcon: Icon(Icons.person_add_alt_1),
              label: GuestStrings.navJoin,
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens sign-in (or registration for [role]).
void openGuestAuth(BuildContext context, {String? role}) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => role == null
          ? const AuthScreen()
          : AuthScreen(role: role, isSignup: true),
    ),
  );
}

/// Explains that [feature] needs an account and offers sign-in (FR-72).
Future<void> showGuestSignInRequired(BuildContext context, String feature) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          DonorSpace.page,
          0,
          DonorSpace.page,
          DonorSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              GuestStrings.signInRequiredTitle,
              style: Theme.of(sheet).textTheme.titleLarge,
            ),
            const SizedBox(height: DonorSpace.sm),
            Text(GuestStrings.signInRequiredBody(feature)),
            const SizedBox(height: DonorSpace.xl),
            FilledButton(
              onPressed: () {
                Navigator.pop(sheet);
                openGuestAuth(context);
              },
              child: const Text(GuestStrings.signIn),
            ),
            const SizedBox(height: DonorSpace.sm),
            OutlinedButton(
              onPressed: () {
                Navigator.pop(sheet);
                openGuestAuth(context, role: 'Donor');
              },
              child: const Text(GuestStrings.joinDonor),
            ),
            const SizedBox(height: DonorSpace.sm),
            OutlinedButton(
              onPressed: () {
                Navigator.pop(sheet);
                openGuestAuth(context, role: 'NGO');
              },
              child: const Text(GuestStrings.joinNgo),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DonorBody(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          DonorSpace.page,
          DonorSpace.lg,
          DonorSpace.page,
          DonorSpace.xxxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _GuestHome extends StatelessWidget {
  const _GuestHome({required this.onJoin});

  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      children: [
        Container(
          padding: const EdgeInsets.all(DonorSpace.xxl),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [DonorColors.deep, DonorColors.primary],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: DonorShadows.raised,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: DonorColors.accent,
                  borderRadius: BorderRadius.circular(DonorRadius.pill),
                ),
                child: const Text(
                  GuestStrings.guestBadge,
                  style: TextStyle(
                    color: DonorColors.deep,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: DonorSpace.lg),
              const Text(
                GuestStrings.homeTitle,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: DonorSpace.sm),
              Text(
                GuestStrings.purpose,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.88),
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: DonorSpace.xl),
        DonorCard(
          onTap: () => showGuestSignInRequired(context, 'Browsing donations'),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: DonorColors.neutralSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  color: DonorColors.neutral,
                ),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(GuestStrings.lockedTitle, style: theme.titleMedium),
                    const SizedBox(height: 2),
                    Text(GuestStrings.lockedBody, style: theme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: DonorSpace.md),
        DonorCard(
          onTap: () => showGuestSignInRequired(context, 'Listing food'),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: DonorColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.add_circle_outline,
                  color: DonorColors.primary,
                ),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Have surplus food?', style: theme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      'Create a donor account to list it for verified NGOs.',
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: DonorSpace.xl),
        const FoodSafetyNote(),
        const SizedBox(height: DonorSpace.xl),
        FilledButton(
          onPressed: onJoin,
          child: const Text(GuestStrings.joinTitle),
        ),
      ],
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      children: [
        DonorSectionHeader(
          title: 'For donors',
          subtitle: 'Restaurants, bakeries, shops and households',
        ),
        _Steps(steps: GuestStrings.donorSteps),
        SizedBox(height: DonorSpace.xl),
        DonorSectionHeader(
          title: 'For NGOs',
          subtitle: 'Verified charitable organisations',
        ),
        _Steps(steps: GuestStrings.ngoSteps),
        SizedBox(height: DonorSpace.xl),
        DonorNotice(
          tone: DonorTone.info,
          icon: Icons.lock_outline_rounded,
          message:
              'Exact pickup addresses and phone numbers are shared only '
              'between a donor and the NGO they approved.',
        ),
      ],
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.steps});

  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return DonorCard(
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: DonorColors.primarySoft,
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        color: DonorColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: DonorSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(steps[i].$1, style: theme.titleSmall),
                        const SizedBox(height: 2),
                        Text(steps[i].$2, style: theme.bodySmall),
                      ],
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

class _Safety extends StatelessWidget {
  const _Safety();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return _Page(
      children: [
        const DonorNotice(
          tone: DonorTone.warning,
          icon: Icons.health_and_safety_outlined,
          title: GuestStrings.disclaimerTitle,
          message: GuestStrings.disclaimer,
        ),
        const SizedBox(height: DonorSpace.xl),
        const DonorSectionHeader(title: 'If you donate food'),
        DonorCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in GuestStrings.donorSafety)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: DonorColors.primary,
                      ),
                      const SizedBox(width: DonorSpace.sm),
                      Expanded(child: Text(line, style: theme.bodyMedium)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: DonorSpace.xl),
        const DonorSectionHeader(title: 'If you collect food'),
        const FoodSafetyCard(),
        const SizedBox(height: DonorSpace.lg),
        const DonorMetaLine(
          icon: Icons.info_outline,
          text: GuestStrings.interimGuidanceNote,
        ),
      ],
    );
  }
}

class _Join extends StatelessWidget {
  const _Join();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    Widget option(
      IconData icon,
      String title,
      String sub,
      VoidCallback onTap, {
      bool primary = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: DonorSpace.md),
        child: DonorCard(
          onTap: onTap,
          borderColor: primary ? DonorColors.primary : DonorColors.line,
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: primary
                      ? DonorColors.primary
                      : DonorColors.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: primary ? Colors.white : DonorColors.primary,
                ),
              ),
              const SizedBox(width: DonorSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.titleMedium),
                    const SizedBox(height: 2),
                    Text(sub, style: theme.bodySmall),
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
      );
    }

    return _Page(
      children: [
        Text(GuestStrings.joinTitle, style: theme.headlineSmall),
        const SizedBox(height: DonorSpace.lg),
        option(
          Icons.restaurant_rounded,
          GuestStrings.joinDonor,
          GuestStrings.joinDonorSub,
          () => openGuestAuth(context, role: 'Donor'),
          primary: true,
        ),
        option(
          Icons.favorite_outline_rounded,
          GuestStrings.joinNgo,
          GuestStrings.joinNgoSub,
          () => openGuestAuth(context, role: 'NGO'),
        ),
        option(
          Icons.login_rounded,
          GuestStrings.signIn,
          GuestStrings.signInSub,
          () => openGuestAuth(context),
        ),
        const SizedBox(height: DonorSpace.sm),
        const DonorMetaLine(
          icon: Icons.admin_panel_settings_outlined,
          text: GuestStrings.adminNote,
        ),
      ],
    );
  }
}
