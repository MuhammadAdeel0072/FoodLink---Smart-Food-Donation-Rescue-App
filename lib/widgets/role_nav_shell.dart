import 'package:flutter/material.dart';

import '../core/theme/donor_theme.dart';
import '../screens/admin/admin_donations_screen.dart';
import '../screens/admin/admin_more_screen.dart';
import '../screens/admin/admin_requests_screen.dart';
import '../screens/admin/admin_users_screen.dart';
import '../screens/admin_dashboard.dart';
import '../screens/donor/donation_history_screen.dart';
import '../screens/donor/donor_dashboard_screen.dart';
import '../screens/donor/donor_profile_screen.dart';
import '../screens/donor/my_donations_screen.dart';
import '../screens/donor/pickup_requests_screen.dart';
import '../screens/ngo/ngo_browse_donations_screen.dart';
import '../screens/ngo/ngo_dashboard_screen.dart';
import '../screens/ngo/ngo_history_screen.dart';
import '../screens/ngo/ngo_my_requests_screen.dart';
import '../screens/ngo/ngo_profile_screen.dart';
import '../state/donor_state.dart';

/// Shared 5-item bottom navigation shell for the signed-in roles.
///
/// [role] is 'Donor', 'NGO' or 'Admin'; any other value falls back to the
/// Donor tabs, matching [DashboardScreen]'s unknown-role fallback.
///
/// The shell is only reached via [DashboardScreen], so it never appears
/// on the auth, welcome or role-selection screens. Each tab keeps its
/// own [Scaffold] (with its own AppBar) and the [IndexedStack] preserves
/// each tab's state while it is offstage. Screens pushed from a tab via
/// [MaterialPageRoute] get their own [Scaffold] above the shell, so the
/// bottom bar is not shown on them, and popping returns to the same tab.
class RoleNavShell extends StatefulWidget {
  const RoleNavShell({super.key, required this.role, this.state});

  /// 'Donor' | 'NGO' | 'Admin' (anything else behaves as 'Donor').
  final String role;

  /// Shared state passed through to every tab screen.
  final DonorState? state;

  @override
  State<RoleNavShell> createState() => _RoleNavShellState();
}

class _NavTab {
  const _NavTab({
    required this.screen,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final Widget screen;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _RoleNavShellState extends State<RoleNavShell> {
  int _index = 0;

  List<_NavTab> get _tabs {
    final state = widget.state;
    switch (widget.role) {
      case 'NGO':
        return [
          _NavTab(
            screen: NgoDashboardScreen(state: state),
            label: 'Home',
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
          ),
          _NavTab(
            screen: NgoBrowseDonationsScreen(state: state),
            label: 'Browse',
            icon: Icons.search_outlined,
            selectedIcon: Icons.search,
          ),
          _NavTab(
            screen: NgoMyRequestsScreen(state: state),
            label: 'My Requests',
            icon: Icons.inbox_outlined,
            selectedIcon: Icons.inbox,
          ),
          _NavTab(
            screen: NgoHistoryScreen(state: state),
            label: 'History',
            icon: Icons.history_outlined,
            selectedIcon: Icons.history,
          ),
          _NavTab(
            screen: NgoProfileScreen(state: state),
            label: 'Profile',
            icon: Icons.person_outlined,
            selectedIcon: Icons.person,
          ),
        ];
      case 'Admin':
        return [
          _NavTab(
            screen: AdminDashboard(state: state),
            label: 'Dashboard',
            icon: Icons.dashboard_outlined,
            selectedIcon: Icons.dashboard,
          ),
          _NavTab(
            screen: AdminUsersScreen(state: state),
            label: 'Users',
            icon: Icons.people_outlined,
            selectedIcon: Icons.people,
          ),
          _NavTab(
            screen: AdminDonationsScreen(state: state),
            label: 'Donations',
            icon: Icons.inventory_2_outlined,
            selectedIcon: Icons.inventory_2,
          ),
          _NavTab(
            screen: AdminRequestsScreen(state: state),
            label: 'Requests',
            icon: Icons.inbox_outlined,
            selectedIcon: Icons.inbox,
          ),
          _NavTab(
            screen: AdminMoreScreen(state: state),
            label: 'More',
            icon: Icons.more_horiz,
            selectedIcon: Icons.more_horiz,
          ),
        ];
      case 'Donor':
      default:
        return [
          _NavTab(
            screen: DonorDashboardScreen(state: state),
            label: 'Home',
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
          ),
          _NavTab(
            screen: MyDonationsScreen(state: state),
            label: 'My Donations',
            icon: Icons.inventory_2_outlined,
            selectedIcon: Icons.inventory_2,
          ),
          _NavTab(
            screen: PickupRequestsScreen(state: state),
            label: 'Pickup Requests',
            icon: Icons.inbox_outlined,
            selectedIcon: Icons.inbox,
          ),
          _NavTab(
            screen: DonationHistoryScreen(state: state),
            label: 'History',
            icon: Icons.history_outlined,
            selectedIcon: Icons.history,
          ),
          _NavTab(
            screen: DonorProfileScreen(state: state),
            label: 'Profile',
            icon: Icons.person_outlined,
            selectedIcon: Icons.person,
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    return DonorTheme(
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [for (final tab in tabs) tab.screen],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (index) {
            setState(() => _index = index);
          },
          backgroundColor: DonorColors.surface,
          indicatorColor: DonorColors.primarySoft,
          // Full labels are kept: the framework lays the label out as a
          // wrapping Text with loose constraints inside the destination
          // (see Flutter's navigation_bar.dart), so the longest label
          // ('Pickup Requests') wraps to two lines at 320px instead of
          // overflowing, and icon (32) + two-line label still fits the
          // 80px bar height. No labelBehavior override is needed.
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            return TextStyle(
              color: states.contains(WidgetState.selected)
                  ? DonorColors.primaryDark
                  : DonorColors.muted,
            );
          }),
          destinations: [
            for (final tab in tabs)
              NavigationDestination(
                icon: Icon(tab.icon, color: DonorColors.muted),
                selectedIcon: Icon(
                  tab.selectedIcon,
                  color: DonorColors.primaryDark,
                ),
                label: tab.label,
              ),
          ],
        ),
      ),
    );
  }
}
