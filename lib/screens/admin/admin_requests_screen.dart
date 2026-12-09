import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_request_details_screen.dart';

/// Admin pickup requests (monitoring-only): all requests with search
/// and request-status / donation-status filters. Tapping a request
/// opens its details screen. No status-changing actions here.
class AdminRequestsScreen extends StatefulWidget {
  const AdminRequestsScreen({
    super.key,
    DonorState? state,
    PickupRequestStatus? initialStatusFilter,
  }) : _state = state,
       _initialStatusFilter = initialStatusFilter;

  final DonorState? _state;
  final PickupRequestStatus? _initialStatusFilter;

  @override
  State<AdminRequestsScreen> createState() => _AdminRequestsScreenState();
}

class _AdminRequestsScreenState extends State<AdminRequestsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  PickupRequestStatus? _requestStatusFilter;
  DonationStatus? _donationStatusFilter;

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    _requestStatusFilter = widget._initialStatusFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _filtersActive =>
      _query.trim().isNotEmpty ||
      _requestStatusFilter != null ||
      _donationStatusFilter != null;

  void _clearFilters() {
    setState(() {
      _query = '';
      _searchController.clear();
      _requestStatusFilter = null;
      _donationStatusFilter = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          var requests = state.allRequests;
          if (_query.trim().isNotEmpty) {
            final q = _query.trim().toLowerCase();
            requests = requests
                .where(
                  (r) =>
                      r.ngoName.toLowerCase().contains(q) ||
                      r.donationName.toLowerCase().contains(q),
                )
                .toList();
          }
          if (_requestStatusFilter != null) {
            requests = requests
                .where((r) => r.status == _requestStatusFilter)
                .toList();
          }
          if (_donationStatusFilter != null) {
            requests = requests.where((r) {
              final donation = state.donationRepository.getById(r.donationId);
              return donation?.status == _donationStatusFilter;
            }).toList();
          }
          return Scaffold(
            appBar: AppBar(title: const Text('Manage Pickup Requests')),
            body: DonorBody(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DonorSpace.page,
                      DonorSpace.lg,
                      DonorSpace.page,
                      DonorSpace.sm,
                    ),
                    child: TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        hintText: 'Search by NGO or food name',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DonorSpace.page,
                    ),
                    child: DropdownButtonFormField<PickupRequestStatus?>(
                      isExpanded: true,
                      value: _requestStatusFilter,
                      decoration: const InputDecoration(
                        labelText: 'Filter by request status',
                      ),
                      items:
                          <PickupRequestStatus?>[
                                null,
                                ...PickupRequestStatus.values,
                              ]
                              .map(
                                (status) =>
                                    DropdownMenuItem<PickupRequestStatus?>(
                                      value: status,
                                      child: Text(status?.label ?? 'All'),
                                    ),
                              )
                              .toList(),
                      onChanged: (value) =>
                          setState(() => _requestStatusFilter = value),
                    ),
                  ),
                  const SizedBox(height: DonorSpace.md),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DonorSpace.page,
                    ),
                    child: DropdownButtonFormField<DonationStatus?>(
                      isExpanded: true,
                      value: _donationStatusFilter,
                      decoration: const InputDecoration(
                        labelText: 'Filter by donation status',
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
                          setState(() => _donationStatusFilter = value),
                    ),
                  ),
                  if (_filtersActive)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          DonorSpace.page,
                          DonorSpace.sm,
                          DonorSpace.page,
                          0,
                        ),
                        child: TextButton(
                          onPressed: _clearFilters,
                          child: const Text('Clear filters'),
                        ),
                      ),
                    ),
                  const SizedBox(height: DonorSpace.sm),
                  Expanded(
                    child: requests.isEmpty
                        ? _filtersActive || state.allRequests.isNotEmpty
                              ? ListView(
                                  padding: const EdgeInsets.all(
                                    DonorSpace.page,
                                  ),
                                  children: [
                                    const DonorCard(
                                      child: DonorEmptyState(
                                        icon: Icons.local_shipping_outlined,
                                        title: 'No matching requests',
                                        message:
                                            'Try a different search or filter.',
                                      ),
                                    ),
                                    const SizedBox(height: DonorSpace.sm),
                                    Center(
                                      child: TextButton(
                                        onPressed: _clearFilters,
                                        child: Text('Clear filters'),
                                      ),
                                    ),
                                  ],
                                )
                              : const Padding(
                                  padding: EdgeInsets.all(DonorSpace.page),
                                  child: DonorCard(
                                    child: DonorEmptyState(
                                      icon: Icons.local_shipping_outlined,
                                      title: 'No pickup requests yet',
                                      message: 'Pickup requests from NGOs will appear here.',
                                    ),
                                  ),
                                )
                        : ListView.builder(
                            padding: const EdgeInsets.all(DonorSpace.page),
                            itemCount: requests.length,
                            itemBuilder: (context, index) {
                              final request = requests[index];
                              return Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: DonorRequestCard(
                                  request: request,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => AdminRequestDetailsScreen(
                                        requestId: request.id,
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
          );
        },
      ),
    );
  }
}
