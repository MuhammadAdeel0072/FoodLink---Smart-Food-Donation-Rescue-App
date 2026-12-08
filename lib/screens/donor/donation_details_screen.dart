import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/status_chip.dart';
import 'edit_donation_screen.dart';
import 'request_details_screen.dart';

/// Donation details (SRS FR-07): full information plus the pickup
/// requests received for this donation, and the donor actions that
/// are permitted for its current status.
class DonationDetailsScreen extends StatelessWidget {
  const DonationDetailsScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final donation = state.donationRepository.getById(donationId);
        if (donation == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Donation Details')),
            body: const Center(child: Text('Donation not found.')),
          );
        }
        final requests = state.requestsFor(donation.id);
        final editable = donation.status.isEditable;
        return Scaffold(
          appBar: AppBar(title: Text(donation.foodName)),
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
                                  donation.foodName,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              StatusChip.donation(donation.status),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _Row('Category', donation.category),
                          _Row(
                            'Quantity',
                            formatQuantity(donation.quantity, donation.unit),
                          ),
                          _Row(
                            'Safe-use deadline',
                            formatDateTime(donation.safeUseDeadline),
                          ),
                          _Row(
                            'Pickup window',
                            '${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
                          ),
                          _Row('Pickup area', donation.pickupArea),
                          if (donation.notes.isNotEmpty)
                            _Row('Notes', donation.notes),
                          _Row('Donor', donation.donorName),
                          if (donation.isExpired)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Expired — past its safe-use deadline. '
                                'It is no longer eligible for pickup.',
                                style: TextStyle(
                                  color: Color(0xFFB91C1C),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (editable) ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Edit'),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => EditDonationScreen(
                                  donationId: donation.id,
                                  state: state,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.cancel_outlined),
                            label: const Text('Cancel'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFB91C1C),
                            ),
                            onPressed: () async {
                              final confirmed = await showConfirmDialog(
                                context,
                                title: 'Cancel donation?',
                                message:
                                    '“${donation.foodName}” will be cancelled.',
                                confirmLabel: 'Cancel Donation',
                                destructive: true,
                              );
                              if (!confirmed) return;
                              try {
                                state.cancelDonation(donation.id);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Donation cancelled.'),
                                  ),
                                );
                              } on StateError catch (e) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ] else
                    const Card(
                      child: ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text(
                          'This donation can no longer be edited or cancelled '
                          'because of its current status.',
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    'Pickup Requests',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  if (requests.isEmpty)
                    const Card(
                      child: ListTile(
                        title: Text('No pickup requests yet'),
                        subtitle: Text('Requests from NGOs will appear here.'),
                      ),
                    )
                  else
                    for (final request in requests)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          child: ListTile(
                            leading: const Icon(Icons.local_shipping_outlined),
                            title: Text(request.ngoName),
                            subtitle: Text(
                              '${formatQuantity(request.requestedQuantity, request.unit)} • ${request.status.label}',
                            ),
                            trailing: StatusChip.request(request.status),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RequestDetailsScreen(
                                  requestId: request.id,
                                  state: state,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  const SizedBox(height: 8),
                  const Text(
                    'FoodLink does not certify food safety. Donors remain '
                    'responsible for accurate food information.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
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
