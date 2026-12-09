import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
import 'admin_user_details_screen.dart';

/// Admin user management: search and filter every account, then tap
/// a row to open its details (suspend / activate).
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

  Color _roleColor(String role) {
    switch (role) {
      case 'NGO':
        return const Color(0xFF1D4ED8);
      case 'Admin':
        return const Color(0xFF6D28D9);
      case 'Donor':
      default:
        return const Color(0xFF16845B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget._adminState;
    return AnimatedBuilder(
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
          body: Center(
            child: SizedBox(
              width: 600,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search by name or email',
                    ),
                    onChanged: (value) =>
                        setState(() => _searchQuery = value),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _roleFilter,
                    decoration: const InputDecoration(labelText: 'Role'),
                    items: const [
                      DropdownMenuItem<String>(
                        value: null,
                        child: Text('All'),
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
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AccountStatus>(
                    value: _statusFilter,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem<AccountStatus>(
                        value: null,
                        child: Text('All'),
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
                  if (_hasActiveFilters)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _clearFilters,
                        child: const Text('Clear filters'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (state.allUsers.isEmpty)
                    const EmptyState(
                      icon: Icons.people_outline,
                      title: 'No users yet',
                      message:
                          'User accounts will appear here once people register.',
                    )
                  else if (filtered.isEmpty)
                    Column(
                      children: [
                        const EmptyState(
                          icon: Icons.search_off_outlined,
                          title: 'No matching users',
                          message:
                              'Try a different search or clear the filters to see all users.',
                        ),
                        TextButton(
                          onPressed: _clearFilters,
                          child: const Text('Clear filters'),
                        ),
                      ],
                    )
                  else
                    for (final user in filtered)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          // Custom row instead of ListTile: ListTile
                          // caps its trailing slot at 56px, so the two
                          // chips (role + status, 58px) overflowed by
                          // 2px. The Row keeps the same look with no
                          // height cap on the chips.
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => AdminUserDetailsScreen(
                                  userId: user.id,
                                  state: state,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    backgroundColor: const Color(0xFFE7F4ED),
                                    foregroundColor: const Color(0xFF16845B),
                                    child: Text(
                                      user.name.isNotEmpty
                                          ? user.name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          user.name,
                                          style: const TextStyle(
                                            fontSize: 16,
                                          ),
                                        ),
                                        Text(user.email),
                                        if (user.phone.isNotEmpty)
                                          Text(user.phone),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      StatusChip(
                                        label: user.role,
                                        color: _roleColor(user.role),
                                      ),
                                      const SizedBox(height: 4),
                                      StatusChip(
                                        label: user.status.label,
                                        color: user.status ==
                                                AccountStatus.active
                                            ? const Color(0xFF16845B)
                                            : const Color(0xFF6B7280),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
