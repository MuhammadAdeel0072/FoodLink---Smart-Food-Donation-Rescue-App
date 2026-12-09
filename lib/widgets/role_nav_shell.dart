import 'package:flutter/material.dart';

import '../core/theme/donor_theme.dart';
import '../screens/admin/admin_donations_screen.dart';
import '../screens/admin/admin_more_screen.dart';
import '../screens/admin/admin_requests_screen.dart';
import '../screens/admin/admin_users_screen.dart';
import '../screens/admin_dashboard.dart';
import '../screens/donor/donor_actions.dart';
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

/// Shared bottom navigation shell for the signed-in roles.
///
/// [role] is 'Donor', 'NGO' or 'Admin'; any other value falls back to the
/// Donor tabs, matching [DashboardScreen]'s unknown-role fallback.
///
/// NGO and Admin use the standard five-destination [NavigationBar].
/// Donor uses [_DonorBottomBar] instead: four destinations plus a raised
/// green centre button that opens the existing create-donation flow.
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
        // Four destinations: History is not a tab. DonationHistoryScreen
        // stays reachable from the Donor dashboard (the History quick
        // action and the Completed stat tile both open it).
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
    final isDonor = widget.role != 'NGO' && widget.role != 'Admin';
    return DonorTheme(
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [for (final tab in tabs) tab.screen],
        ),
        bottomNavigationBar: isDonor
            ? _DonorBottomBar(
                key: const ValueKey('donor_bottom_bar'),
                tabs: tabs,
                selectedIndex: _index,
                onDestinationSelected: (index) {
                  setState(() => _index = index);
                },
                onCreate: () {
                  final state = widget.state ?? DonorState.instance;
                  openAddDonation(context, state);
                },
              )
            : NavigationBar(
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

/// Donor-only bottom bar: four destinations plus a raised green centre
/// button that opens the existing create-donation flow.
///
/// Follows the mobile donor prototype (fl-bot): white surface, top
/// border, soft upward shadow, 22px icons with ~11.5px semibold labels,
/// selected state by colour only (no indicator pill). The longest label
/// ('Pickup Requests') wraps to two lines inside its slot instead of
/// overflowing, so the bar fits at 320px.
///
/// The centre button is 56x56 with radius 18, [DonorColors.primary] —
/// the committed Donor green, not the prototype's #0E5A3A, so the
/// unified design system NGO/Admin share is kept — raised 26px above
/// the bar like the prototype's -26px margin, with a green-tinted
/// shadow. It is a button, not a tab: tapping it pushes the existing
/// [openAddDonation] flow above the shell, so the bar is hidden on the
/// form and popping returns to the same tab.
class _DonorBottomBar extends StatelessWidget {
  const _DonorBottomBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onCreate,
  });

  final List<_NavTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: DonorColors.surface,
        border: Border(top: BorderSide(color: DonorColors.line)),
        boxShadow: [
          BoxShadow(
            color: Color(0x0F10281C),
            blurRadius: 12,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _item(0)),
                  Expanded(child: _item(1)),
                  // Reserved slot for the raised centre button.
                  const SizedBox(width: 72),
                  Expanded(child: _item(2)),
                  Expanded(child: _item(3)),
                ],
              ),
              Positioned(
                left: 0,
                right: 0,
                top: -26,
                child: Center(child: _CreateButton(onTap: onCreate)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(int index) {
    final tab = tabs[index];
    final selected = index == selectedIndex;
    final color = selected ? DonorColors.primaryDark : DonorColors.muted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onDestinationSelected(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? tab.selectedIcon : tab.icon,
              size: 22,
              color: color,
            ),
            const SizedBox(height: 2),
            Text(
              tab.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The raised green centre button of the Donor bottom bar.
class _CreateButton extends StatelessWidget {
  const _CreateButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'New donation',
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: DonorColors.primary,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40176B45),
              blurRadius: 12,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: const Icon(Icons.add, size: 26, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
