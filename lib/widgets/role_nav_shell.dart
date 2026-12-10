import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/strings/donor_strings.dart';
import '../core/strings/ngo_strings.dart';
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
import '../screens/ngo/ngo_my_requests_screen.dart';
import '../screens/ngo/ngo_notifications_screen.dart';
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
    this.showsUnread = false,
  });

  final Widget screen;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Shows the unread-notification badge on the icon (SRS FR-57).
  final bool showsUnread;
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
            screen: NgoBrowseDonationsScreen(state: state, showBack: false),
            label: NgoStrings.navExplore,
            icon: Icons.search_outlined,
            selectedIcon: Icons.search,
          ),
          _NavTab(
            screen: NgoMyRequestsScreen(state: state),
            label: NgoStrings.navRequests,
            icon: Icons.inbox_outlined,
            selectedIcon: Icons.inbox,
          ),
          _NavTab(
            screen: NgoNotificationsScreen(state: state, showBack: false),
            label: NgoStrings.navNotifications,
            icon: Icons.notifications_none_rounded,
            selectedIcon: Icons.notifications_rounded,
            showsUnread: true,
          ),
          _NavTab(
            screen: NgoProfileScreen(state: state),
            label: NgoStrings.navProfile,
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
            label: DonorStrings.navHome,
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
          ),
          _NavTab(
            screen: MyDonationsScreen(state: state),
            label: DonorStrings.navMyDonations,
            icon: Icons.inventory_2_outlined,
            selectedIcon: Icons.inventory_2,
          ),
          _NavTab(
            screen: PickupRequestsScreen(state: state),
            label: DonorStrings.navPickupRequests,
            icon: Icons.inbox_outlined,
            selectedIcon: Icons.inbox,
          ),
          _NavTab(
            screen: DonorProfileScreen(state: state),
            label: DonorStrings.navProfile,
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
        bottomNavigationBar: _WithDemoBanner(
          state: widget.state ?? DonorState.instance,
          bar: isDonor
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
                        icon: _TabIcon(
                          tab: tab,
                          selected: false,
                          state: widget.state ?? DonorState.instance,
                        ),
                        selectedIcon: _TabIcon(
                          tab: tab,
                          selected: true,
                          state: widget.state ?? DonorState.instance,
                        ),
                        label: tab.label,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Adds the "Demo preview · sample data" strip above the bottom bar while
/// a sample account is signed in (Phase C, DEC-18 interim), so a demo
/// session is never mistaken for a real account.
class _WithDemoBanner extends StatelessWidget {
  const _WithDemoBanner({required this.state, required this.bar});

  final DonorState state;
  final Widget bar;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        if (!state.isDemoSession) return bar;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              label: AccountStrings.demoBanner,
              excludeSemantics: true,
              child: Container(
                key: const ValueKey('demo-preview-banner'),
                color: DonorColors.warningSoft,
                padding: const EdgeInsets.symmetric(
                  horizontal: DonorSpace.page,
                  vertical: 6,
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.science_outlined,
                      size: 16,
                      color: DonorColors.warning,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AccountStrings.demoBanner,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DonorColors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            bar,
          ],
        );
      },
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
/// unified design system NGO/Admin share is kept — raised 14px above
/// the bar, with a white ring and a green-tinted shadow. It is a button, not a tab: tapping it pushes the existing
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
            color: Color(0x1410281C),
            blurRadius: 18,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _item(0)),
                  Expanded(child: _item(1)),
                  // Reserved slot for the centre button.
                  const SizedBox(width: 72),
                  Expanded(child: _item(2)),
                  Expanded(child: _item(3)),
                ],
              ),
              // Only lifted slightly above the bar so it sits closer to
              // the destinations instead of floating over the content.
              Positioned(
                left: 0,
                right: 0,
                top: -14,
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
    return _DonorNavItem(
      label: tab.label,
      icon: tab.icon,
      selectedIcon: tab.selectedIcon,
      selected: index == selectedIndex,
      onTap: () => onDestinationSelected(index),
    );
  }
}

/// One destination of the Donor bottom bar.
///
/// Selected, hovered and pressed states all turn the icon and label
/// green. The selected state adds an animated soft-green pill behind the
/// icon, a short indicator line at the top of the slot, and a small icon
/// bounce. Pressing scales the item down briefly for tactile feedback.
class _DonorNavItem extends StatefulWidget {
  const _DonorNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_DonorNavItem> createState() => _DonorNavItemState();
}

class _DonorNavItemState extends State<_DonorNavItem> {
  static const _curve = DonorMotion.standardCurve;

  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    // Durations collapse to zero when the platform requests reduced motion.
    final duration = DonorMotion.duration(context, DonorMotion.standard);
    final selected = widget.selected;
    final active = selected || _hovered || _pressed;
    final color = active ? DonorColors.primary : DonorColors.muted;
    final pillColor = selected
        ? DonorColors.primarySoft
        : (_hovered || _pressed)
        ? DonorColors.primarySoft.withValues(alpha: 0.6)
        : DonorColors.primarySoft.withValues(alpha: 0);

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onHighlightChanged: (value) => setState(() => _pressed = value),
          mouseCursor: SystemMouseCursors.click,
          splashColor: DonorColors.primary.withValues(alpha: 0.12),
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          child: AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: DonorMotion.duration(context, DonorMotion.press),
            curve: DonorMotion.easeOut,
            child: Stack(
              children: [
                // Top indicator line for the selected destination.
                Align(
                  alignment: Alignment.topCenter,
                  child: AnimatedContainer(
                    duration: duration,
                    curve: _curve,
                    width: selected ? 26 : 0,
                    height: 3,
                    decoration: BoxDecoration(
                      color: DonorColors.primary,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: duration,
                        curve: _curve,
                        width: selected ? 52 : 40,
                        height: 28,
                        decoration: BoxDecoration(
                          color: pillColor,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        alignment: Alignment.center,
                        child: AnimatedScale(
                          scale: selected ? 1.1 : 1,
                          duration: duration,
                          curve: DonorMotion.overshoot,
                          child: AnimatedSwitcher(
                            duration: DonorMotion.duration(
                              context,
                              DonorMotion.fast,
                            ),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(
                                  scale: animation,
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                                ),
                            child: TweenAnimationBuilder<Color?>(
                              key: ValueKey(selected),
                              tween: ColorTween(end: color),
                              duration: duration,
                              builder: (context, value, _) => Icon(
                                selected ? widget.selectedIcon : widget.icon,
                                size: 22,
                                color: value,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      AnimatedDefaultTextStyle(
                        duration: duration,
                        curve: _curve,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.15,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: color,
                        ),
                        child: Text(
                          widget.label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The green centre button of the Donor bottom bar.
///
/// Hover lifts it slightly with a stronger glow; pressing shrinks it and
/// gives the + icon a quarter turn before the create flow opens.
class _CreateButton extends StatefulWidget {
  const _CreateButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_CreateButton> createState() => _CreateButtonState();
}

class _CreateButtonState extends State<_CreateButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scale = _pressed ? 0.9 : (_hovered ? 1.06 : 1.0);
    return Tooltip(
      message: DonorStrings.navNewDonationTooltip,
      child: AnimatedScale(
        scale: scale,
        duration: DonorMotion.duration(context, DonorMotion.quick),
        curve: DonorMotion.overshoot,
        child: AnimatedContainer(
          duration: DonorMotion.duration(context, DonorMotion.fast),
          curve: DonorMotion.easeOut,
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: DonorColors.primary,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: DonorColors.surface, width: 3),
            boxShadow: [
              BoxShadow(
                color: DonorColors.primary.withValues(
                  alpha: _hovered || _pressed ? 0.45 : 0.28,
                ),
                blurRadius: _hovered ? 18 : 12,
                offset: Offset(0, _pressed ? 3 : 6),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: widget.onTap,
              onHover: (value) => setState(() => _hovered = value),
              onHighlightChanged: (value) => setState(() => _pressed = value),
              mouseCursor: SystemMouseCursors.click,
              splashColor: Colors.white.withValues(alpha: 0.25),
              highlightColor: Colors.transparent,
              hoverColor: Colors.white.withValues(alpha: 0.08),
              child: AnimatedRotation(
                turns: _pressed ? 0.25 : 0,
                duration: DonorMotion.duration(context, DonorMotion.fast),
                curve: DonorMotion.easeOut,
                child: const Icon(Icons.add, size: 28, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Navigation icon; the Notifications tab carries a live unread badge.
class _TabIcon extends StatelessWidget {
  const _TabIcon({
    required this.tab,
    required this.selected,
    required this.state,
  });

  final _NavTab tab;
  final bool selected;
  final DonorState state;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      selected ? tab.selectedIcon : tab.icon,
      color: selected ? DonorColors.primaryDark : DonorColors.muted,
    );
    if (!tab.showsUnread) return icon;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final unread = state.unreadNotificationCount;
        return Badge(
          isLabelVisible: unread > 0,
          label: Text('$unread'),
          backgroundColor: DonorColors.danger,
          child: icon,
        );
      },
    );
  }
}
