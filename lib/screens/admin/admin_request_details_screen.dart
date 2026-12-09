import 'package:flutter/material.dart';

import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';
import 'admin_donation_details_screen.dart';

/// Admin request details (monitoring-only): complete request and
/// related donation information. No buttons change the request status.
class AdminRequestDetailsScreen extends StatelessWidget {
  const AdminRequestDetailsScreen({
    super.key,
    required this.requestId,
    DonorState? state,
  }) : _state = state;

  final String requestId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final request = state.requestRepository.getById(requestId);
        if (request == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Request Details')),
            body: const EmptyState(
              icon: Icons.local_shipping_outlined,
              title: 'Pickup request not found',
              message: 'This pickup request may have been removed.',
            ),
          );
        }
        final donation = state.donationRepository.getById(request.donationId);
        return Scaffold(
          appBar: AppBar(title: const Text('Request Details')),
          body: Center(
            child: SizedBox(
              width: 600,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  request.donationName,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              StatusChip.request(request.status),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(
                                  width: 140,
                                  child: Text(
                                    'Request ID',
                                    style: TextStyle(color: Colors.black54),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    request.id,
                                    style: const TextStyle(
                                      color: Colors.black54,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _Row('NGO', request.ngoName),
                          if (request.ngoContact.isNotEmpty)
                            _Row('NGO contact', request.ngoContact),
                          _Row(
                            'Donor',
                            donation?.donorName ?? 'Unknown',
                          ),
                          _Row(
                            'Requested quantity',
                            formatQuantity(
                              request.requestedQuantity,
                              request.unit,
                            ),
                          ),
                          _Row(
                            'Proposed pickup time',
                            formatDateTime(request.proposedPickupTime),
                          ),
                          if (request.message.isNotEmpty)
                            _Row('Message', request.message),
                          _Row(
                            'Requested on',
                            formatDateTime(request.createdAt),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Related Donation',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  if (donation != null)
                    DonationCard(
                      donation: donation,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AdminDonationDetailsScreen(
                            donationId: donation.id,
                            state: state,
                          ),
                        ),
                      ),
                    )
                  else
                    const Text(
                      'The related donation is no longer available.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  const SizedBox(height: 20),
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text(
                        'Admin access is monitoring-only. Approving, rejecting, collecting and delivering are handled by the donor and NGO workflows.',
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

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(color: Colors.black54)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
