import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_user_details_screen.dart';

/// Admin user management: search and filter every account, then tap
/// a card to open its details (suspend / activate).
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({
    super.key,
    DonorState? state,
    this.initialRoleFilter,
    this.initialStatusFilter,
  }) : _state = state;

  final DonorState? _state;

  /// Role to pre-filter by ('Donor', 'NGO' or 'Admin'); null means all.
  final String? initialRoleFilter;

  /// Status to pre-filter by; null means all.
  final AccountStatus? initialStatusFilter;

  DonorState get _adminState => _state ?? DonorState.instance;

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String? _roleFilter;
  AccountStatus? _statusFilter;

  @override
  void initState() {
    super.initState();
    _roleFilter = widget.initialRoleFilter;
    _statusFilter = widget.initialStatusFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _searchQuery.isNotEmpty || _roleFilter != null || _statusFilter != null;

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _roleFilter = null;
      _statusFilter = null;
    });
  }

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
    final state = widget._adminState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final query = _searchQuery.trim().toLowerCase();
          final filtered = state.allUsers.where((user) {
            if (query.isNotEmpty &&
                !user.name.toLowerCase().contains(query) &&
                !user.email.toLowerCase().contains(query)) {
              return false;
            }
            if (_roleFilter != null && user.role != _roleFilter) return false;
            if (_statusFilter != null && user.status != _statusFilter) {
              return false;
            }
            return true;
          }).toList();
          return Scaffold(
            appBar: AppBar(title: const Text('Manage Users')),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      labelText: 'Search users',
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search by name or email',
                    ),
                    onChanged: (value) => setState(() => _searchQuery = value),
                  ),
                  const SizedBox(height: DonorSpace.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _roleFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Role'),
                          items: const [
                            DropdownMenuItem<String>(
                              value: null,
                              child: Text('All roles'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Donor',
                              child: Text('Donor'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'NGO',
                              child: Text('NGO'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Admin',
                              child: Text('Admin'),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _roleFilter = value),
                        ),
                      ),
                      const SizedBox(width: DonorSpace.md),
                      Expanded(
                        child: DropdownButtonFormField<AccountStatus>(
                          value: _statusFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Status',
                          ),
                          items: const [
                            DropdownMenuItem<AccountStatus>(
                              value: null,
                              child: Text('All statuses'),
                            ),
                            DropdownMenuItem<AccountStatus>(
                              value: AccountStatus.active,
                              child: Text('Active'),
                            ),
                            DropdownMenuItem<AccountStatus>(
                              value: AccountStatus.suspended,
                              child: Text('Suspended'),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _statusFilter = value),
                        ),
                      ),
                    ],
                  ),
                  if (_hasActiveFilters)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _clearFilters,
                        child: const Text('Clear filters'),
                      ),
                    ),
                  const SizedBox(height: DonorSpace.sm),
                  if (state.allUsers.isEmpty)
                    const DonorCard(
                      child: DonorEmptyState(
                        icon: Icons.people_outline,
                        title: 'No users yet',
                        message: 'User accounts will appear here once people register.',
                      ),
                    )
                  else if (filtered.isEmpty)
                    const DonorCard(
                      child: DonorEmptyState(
                        icon: Icons.search_off_outlined,
                        title: 'No matching users',
                        message: 'Try a different search or clear the filters to see all users.',
                      ),
                    )
                  else
                    for (final user in filtered)
                      Padding(
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
                        child: _UserCard(
                          user: user,
                          roleTint: _roleTint(user.role),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AdminUserDetailsScreen(
                                userId: user.id,
                                state: state,
                              ),
                            ),
                          ),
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

/// One account row.
///
/// Custom Row layout, not a ListTile: ListTile caps its trailing slot
/// at 56px, so the two chips (role + status, 58px) overflowed by 2px.
/// The Row keeps the same look with no height cap on the chips.
class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.roleTint,
    required this.onTap,
  });

  final UserModel user;
  final (Color, Color) roleTint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final suspended = user.status == AccountStatus.suspended;
    return DonorCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InitialsAvatar(name: user.name),
          const SizedBox(width: DonorSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  style: theme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  user.isSampleAccount
                      ? '${user.email} · sample (demo)'
                      : user.email,
                  style: theme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (user.phone.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    user.phone,
                    style: theme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: DonorSpace.md),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Pill(
                label: user.role,
                foreground: roleTint.$1,
                background: roleTint.$2,
              ),
              const SizedBox(height: 6),
              _Pill(
                label: user.status.label,
                foreground: suspended
                    ? DonorColors.neutral
                    : DonorColors.primary,
                background: suspended
                    ? DonorColors.neutralSoft
                    : DonorColors.primarySoft,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Small tinted label pill (role / account status).
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(DonorRadius.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}
