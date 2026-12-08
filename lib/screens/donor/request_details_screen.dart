import 'package:flutter/material.dart';

import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/status_chip.dart';

/// Request details (SRS FR-09, FR-10): complete request and donation
/// information, with approve / reject for pending requests.
class RequestDetailsScreen extends StatelessWidget {
  const RequestDetailsScreen({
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
            body: const Center(child: Text('Pickup request not found.')),
          );
        }
        final donation = state.donationRepository.getById(request.donationId);
        final pending = request.status.name == 'pending';
        return Scaffold(
          appBar: AppBar(title: Text(request.ngoName)),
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
                                  request.ngoName,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              StatusChip.request(request.status),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _Row('Donation', request.donationName),
                          _Row(
                            'Requested quantity',
                            formatQuantity(
                              request.requestedQuantity,
                              request.unit,
                            ),
                          ),
                          _Row(
                            'Proposed pickup',
                            formatDateTime(request.proposedPickupTime),
                          ),
                          _Row(
                            'Request date',
                            formatDateTime(request.createdAt),
                          ),
                          _Row(
                            'NGO contact',
                            request.ngoContact.isEmpty
                                ? 'Not provided'
                                : request.ngoContact,
                          ),
                          if (request.message.isNotEmpty)
                            _Row('Message', request.message),
                        ],
                      ),
                    ),
                  ),
                  if (donation != null) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Related donation',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              donation.foodName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${donation.category} • ${formatQuantity(donation.quantity, donation.unit)}',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Safe-use deadline: ${formatDateTime(donation.safeUseDeadline)}',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Pickup: ${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
                            ),
                            const SizedBox(height: 4),
                            Text(donation.pickupArea),
                            const SizedBox(height: 8),
                            StatusChip.donation(donation.status),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (pending) ...[
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              final confirmed = await showConfirmDialog(
                                context,
                                title: 'Approve request?',
                                message:
                                    '“${donation?.foodName ?? request.donationName}” will be reserved for ${request.ngoName}.',
                                confirmLabel: 'Approve',
                              );
                              if (!confirmed) return;
                              try {
                                state.approveRequest(request.id);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Request approved. Donation is now Reserved.',
                                    ),
                                  ),
                                );
                              } on StateError catch (e) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            },
                            child: const Text('Approve Request'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final confirmed = await showConfirmDialog(
                                context,
                                title: 'Reject request?',
                                message:
                                    'This request from ${request.ngoName} will be rejected.',
                                confirmLabel: 'Reject',
                                destructive: true,
                              );
                              if (!confirmed) return;
                              try {
                                state.rejectRequest(request.id);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Request rejected.'),
                                  ),
                                );
                              } on StateError catch (e) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFB91C1C),
                            ),
                            child: const Text('Reject Request'),
                          ),
                        ),
                      ],
                    ),
                  ],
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
