import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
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
    return AnimatedBuilder(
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
                        hintText: 'Search by NGO or food name',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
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
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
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
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: TextButton(
                          onPressed: _clearFilters,
                          child: const Text('Clear filters'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: requests.isEmpty
                        ? _filtersActive || state.allRequests.isNotEmpty
                              ? Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const EmptyState(
                                      icon: Icons.local_shipping_outlined,
                                      title: 'No matching requests',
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
                                  icon: Icons.local_shipping_outlined,
                                  title: 'No pickup requests yet',
                                  message:
                                      'Pickup requests from NGOs will appear here.',
                                )
                        : ListView.builder(
                            padding: const EdgeInsets.all(20),
                            itemCount: requests.length,
                            itemBuilder: (context, index) {
                              final request = requests[index];
                              final donation = state.donationRepository
                                  .getById(request.donationId);
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Card(
                                  // Custom row instead of ListTile: same
                                  // 56px trailing cap as the users screen —
                                  // the two chips (request + donation
                                  // status, 58px) overflowed by 2px.
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            AdminRequestDetailsScreen(
                                              requestId: request.id,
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
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  request.donationName,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 16,
                                                  ),
                                                ),
                                                Text(
                                                  'NGO: ${request.ngoName}',
                                                ),
                                                Text(
                                                  'Quantity: ${formatQuantity(request.requestedQuantity, request.unit)}',
                                                ),
                                                Text(
                                                  'Pickup: ${formatDateTime(request.proposedPickupTime)}',
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              StatusChip.request(
                                                request.status,
                                              ),
                                              const SizedBox(height: 4),
                                              if (donation != null)
                                                StatusChip.donation(
                                                  donation.status,
                                                )
                                              else
                                                const Text(
                                                  'Unknown',
                                                  style: TextStyle(
                                                    color: Colors.black54,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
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
