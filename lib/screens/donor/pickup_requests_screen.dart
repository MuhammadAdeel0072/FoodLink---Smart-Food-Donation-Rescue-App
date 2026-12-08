import 'package:flutter/material.dart';

import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
import 'request_details_screen.dart';

/// Pickup requests received by the donor (SRS FR-09, FR-10).
class PickupRequestsScreen extends StatefulWidget {
  const PickupRequestsScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<PickupRequestsScreen> createState() => _PickupRequestsScreenState();
}

class _PickupRequestsScreenState extends State<PickupRequestsScreen> {
  String _filter = 'All';
  DonorState get _state => widget._state ?? DonorState.instance;

  Future<void> _decide(
    BuildContext context,
    PickupRequestModel request,
    bool approve,
  ) async {
    try {
      if (approve) {
        _state.approveRequest(request.id);
      } else {
        _state.rejectRequest(request.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Request approved for ${request.ngoName}. Donation is now Reserved.'
                : 'Request rejected for ${request.ngoName}.',
          ),
        ),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        var requests = state.myRequests;
        if (_filter != 'All') {
          final status = PickupRequestStatus.values.firstWhere(
            (s) => s.label == _filter,
            orElse: () => PickupRequestStatus.pending,
          );
          requests = requests.where((r) => r.status == status).toList();
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Pickup Requests')),
          body: Center(
            child: SizedBox(
              width: 600,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _filter,
                      decoration: const InputDecoration(
                        labelText: 'Filter by status',
                      ),
                      items:
                          [
                                'All',
                                for (final s in PickupRequestStatus.values)
                                  s.label,
                              ]
                              .map(
                                (label) => DropdownMenuItem(
                                  value: label,
                                  child: Text(label),
                                ),
                              )
                              .toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => _filter = value);
                      },
                    ),
                  ),
                  Expanded(
                    child: requests.isEmpty
                        ? const EmptyState(
                            icon: Icons.local_shipping_outlined,
                            title: 'No pickup requests',
                            message: 'When an NGO requests one of your donations, it will appear here.',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(20),
                            itemCount: requests.length,
                            itemBuilder: (context, index) {
                              final request = requests[index];
                              final pending =
                                  request.status == PickupRequestStatus.pending;
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              request.ngoName,
                                              style: const TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          StatusChip.request(request.status),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '${request.donationName} • ${formatQuantity(request.requestedQuantity, request.unit)}',
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Proposed pickup: ${formatDateTime(request.proposedPickupTime)}',
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Requested: ${formatDateTime(request.createdAt)}',
                                      ),
                                      const SizedBox(height: 12),
                                      // Wrap (not Row): the three buttons
                                      // overflowed by ~0.5px in tests; they
                                      // now wrap to a second line on narrow
                                      // screens instead of overflowing.
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 8,
                                        children: [
                                          OutlinedButton(
                                            onPressed: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    RequestDetailsScreen(
                                                      requestId: request.id,
                                                      state: state,
                                                    ),
                                              ),
                                            ),
                                            child: const Text('View Details'),
                                          ),
                                          if (pending) ...[
                                            FilledButton(
                                              onPressed: () => _decide(
                                                context,
                                                request,
                                                true,
                                              ),
                                              child: const Text('Approve'),
                                            ),
                                            OutlinedButton(
                                              onPressed: () => _decide(
                                                context,
                                                request,
                                                false,
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: const Color(
                                                  0xFFB91C1C,
                                                ),
                                              ),
                                              child: const Text('Reject'),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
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
