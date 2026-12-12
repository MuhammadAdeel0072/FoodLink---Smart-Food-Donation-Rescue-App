import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'donation_details_screen.dart';
import 'donor_actions.dart';

/// My Donations (SRS FR-14, FR-15, FR-28, BR-02).
///
/// Own donations only, earliest safe-use deadline first. Filter chips
/// show all donations, only eligible ones (expired / cancelled excluded,
/// BR-02), or a single status; each chip shows its count.
class MyDonationsScreen extends StatefulWidget {
  const MyDonationsScreen({
    super.key,
    DonorState? state,
    this.initialFilter = 'All',
  }) : _state = state;

  final DonorState? _state;

  /// 'All', 'Eligible' or a [DonationStatus] label.
  final String initialFilter;

  @override
  State<MyDonationsScreen> createState() => _MyDonationsScreenState();
}

class _MyDonationsScreenState extends State<MyDonationsScreen> {
  static const _all = 'All';
  static const _eligible = 'Eligible';

  final _searchController = TextEditingController();
  String _query = '';
  late String _filter = widget.initialFilter;

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesFilter(DonationModel d, String filter) {
    if (filter == _all) return true;
    if (filter == _eligible) return d.isEligible && !d.isExpired;
    return d.status.label == filter;
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _filter = _all;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final all = state.myDonationsByDeadline;
          final requests = state.myRequests;

          // Chips: All, Eligible, then statuses that have donations (the
          // selected one is always kept so the user can see "0").
          final options = <(String, int)>[
            (_all, all.length),
            (_eligible, all.where((d) => _matchesFilter(d, _eligible)).length),
            for (final s in DonationStatus.values)
              if (all.any((d) => d.status == s) || _filter == s.label)
                (s.label, all.where((d) => d.status == s).length),
          ];

          var donations = all.where((d) => _matchesFilter(d, _filter));
          final q = _query.trim().toLowerCase();
          if (q.isNotEmpty) {
            donations = donations.where(
              (d) =>
                  d.foodName.toLowerCase().contains(q) ||
                  d.category.toLowerCase().contains(q),
            );
          }
          final list = donations.toList();
          final filtered = _filter != _all || q.isNotEmpty;

          return Scaffold(
            appBar: AppBar(title: const Text('My Donations')),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => openAddDonation(context, state),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Donation'),
            ),
            body: DonorBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DonorSpace.page,
                      DonorSpace.xs,
                      DonorSpace.page,
                      DonorSpace.md,
                    ),
                    child: TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Search donations',
                        hintText: 'Search by food or category',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                              ),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  DonorFilterBar(
                    options: options,
                    selected: _filter,
                    onSelected: (value) => setState(() => _filter = value),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DonorSpace.page,
                      DonorSpace.md,
                      DonorSpace.page,
                      0,
                    ),
                    child: Text(
                      list.length == 1
                          ? '1 donation · earliest safe-use deadline first'
                          : '${list.length} donations · earliest safe-use deadline first',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? SingleChildScrollView(
                            child: filtered
                                ? DonorEmptyState(
                                    icon: Icons.search_off_rounded,
                                    title: 'No donations match',
                                    message:
                                        'Try a different search or filter.',
                                    actionLabel: 'Clear filters',
                                    onAction: _clearFilters,
                                  )
                                : DonorEmptyState(
                                    icon: Icons.eco_outlined,
                                    title: 'No donations yet',
                                    message:
                                        'Share surplus food and nearby NGOs '
                                        'can request a pickup.',
                                    actionLabel: 'Create a donation',
                                    onAction: () =>
                                        openAddDonation(context, state),
                                  ),
                          )
                        : ListView.builder(
                            // Bottom padding keeps the last card clear of
                            // the floating "Add Donation" button.
                            padding: const EdgeInsets.fromLTRB(
                              DonorSpace.page,
                              DonorSpace.md,
                              DonorSpace.page,
                              96,
                            ),
                            itemCount: list.length,
                            itemBuilder: (context, index) {
                              final donation = list[index];
                              final editable = state.canEditOrCancel(donation);
                              final pending = requests
                                  .where(
                                    (r) =>
                                        r.donationId == donation.id &&
                                        r.status == PickupRequestStatus.pending,
                                  )
                                  .length;
                              return Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: DonorDonationCard(
                                  donation: donation,
                                  pendingRequests: pending,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => DonationDetailsScreen(
                                        donationId: donation.id,
                                        state: state,
                                      ),
                                    ),
                                  ),
                                  onEdit: editable
                                      ? () => openEditDonation(
                                          context,
                                          state,
                                          donation.id,
                                        )
                                      : null,
                                  onCancel: editable
                                      ? () => confirmCancelDonation(
                                          context,
                                          state,
                                          donation,
                                        )
                                      : null,
                                ),
                              );
                            },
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
