import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';
import 'admin_donation_details_screen.dart';

/// Admin donations (monitoring + removal): all donations with search
/// and category / status / deadline filters. Read-only list — tapping
/// a donation opens its details screen.
class AdminDonationsScreen extends StatefulWidget {
  const AdminDonationsScreen({
    super.key,
    DonorState? state,
    DonationStatus? initialStatusFilter,
  }) : _state = state,
       _initialStatusFilter = initialStatusFilter;

  final DonorState? _state;
  final DonationStatus? _initialStatusFilter;

  @override
  State<AdminDonationsScreen> createState() => _AdminDonationsScreenState();
}

class _AdminDonationsScreenState extends State<AdminDonationsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _category;
  DonationStatus? _statusFilter;
  String _deadlineFilter = 'All';

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    _statusFilter = widget._initialStatusFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _filtersActive =>
      _query.trim().isNotEmpty ||
      _category != null ||
      _statusFilter != null ||
      _deadlineFilter != 'All';

  void _clearFilters() {
    setState(() {
      _query = '';
      _searchController.clear();
      _category = null;
      _statusFilter = null;
      _deadlineFilter = 'All';
    });
  }

  bool _matchesDeadline(DonationModel donation) {
    if (_deadlineFilter == 'Expired') {
      return donation.isExpired;
    }
    if (_deadlineFilter == 'Expiring within 24h') {
      if (donation.isExpired) return false;
      final now = DateTime.now();
      return donation.safeUseDeadline.isAfter(now) &&
          donation.safeUseDeadline.isBefore(
            now.add(const Duration(hours: 24)),
          );
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        var donations = state.allDonations;
        if (_query.trim().isNotEmpty) {
          final q = _query.trim().toLowerCase();
          donations = donations
              .where(
                (d) =>
                    d.foodName.toLowerCase().contains(q) ||
                    d.donorName.toLowerCase().contains(q),
              )
              .toList();
        }
        if (_category != null) {
          donations = donations.where((d) => d.category == _category).toList();
        }
        if (_statusFilter != null) {
          donations = donations
              .where((d) => d.status == _statusFilter)
              .toList();
        }
        if (_deadlineFilter != 'All') {
          donations = donations.where(_matchesDeadline).toList();
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Manage Donations')),
          body: Center(
            child: SizedBox(
              width: 600,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        hintText: 'Search by food or donor name',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: DropdownButtonFormField<String?>(
                      isExpanded: true,
                      value: _category,
                      decoration: const InputDecoration(
                        labelText: 'Filter by category',
                      ),
                      items: <String?>[null, ...foodCategories]
                          .map(
                            (category) => DropdownMenuItem<String?>(
                              value: category,
                              child: Text(category ?? 'All'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _category = value),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: DropdownButtonFormField<DonationStatus?>(
                      isExpanded: true,
                      value: _statusFilter,
                      decoration: const InputDecoration(
                        labelText: 'Filter by status',
                      ),
                      items: <DonationStatus?>[null, ...DonationStatus.values]
                          .map(
                            (status) => DropdownMenuItem<DonationStatus?>(
                              value: status,
                              child: Text(status?.label ?? 'All'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _statusFilter = value),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _deadlineFilter,
                      decoration: const InputDecoration(
                        labelText: 'Filter by deadline',
                      ),
                      items: const <String>[
                        'All',
                        'Expiring within 24h',
                        'Expired',
                      ]
                          .map(
                            (label) => DropdownMenuItem(
                              value: label,
                              child: Text(label),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _deadlineFilter = value);
                        }
                      },
                    ),
                  ),
                  if (_filtersActive)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: TextButton(
                          onPressed: _clearFilters,
                          child: const Text('Clear filters'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: donations.isEmpty
                        ? _filtersActive || state.allDonations.isNotEmpty
                              ? Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const EmptyState(
                                      icon: Icons.restaurant,
                                      title: 'No matching donations',
                                      message:
                                          'Try a different search or filter.',
                                    ),
                                    TextButton(
                                      onPressed: _clearFilters,
                                      child: const Text('Clear filters'),
                                    ),
                                  ],
                                )
                              : const EmptyState(
                                  icon: Icons.restaurant,
                                  title: 'No donations yet',
                                  message:
                                      'Donations shared by donors will appear here.',
                                )
                        : ListView.builder(
                            padding: const EdgeInsets.all(20),
                            itemCount: donations.length,
                            itemBuilder: (context, index) {
                              final donation = donations[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: DonationCard(
                                  donation: donation,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          AdminDonationDetailsScreen(
                                            donationId: donation.id,
                                            state: state,
                                          ),
                                    ),
                                  ),
                                ),
                              );
                            },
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
