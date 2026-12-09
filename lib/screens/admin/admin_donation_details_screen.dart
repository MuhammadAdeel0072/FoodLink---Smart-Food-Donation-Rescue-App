import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';

/// Admin donation details: full listing information, its associated
/// pickup requests, and removal for listings that are still
/// Available or Requested. No edit or cancel actions here.
class AdminDonationDetailsScreen extends StatelessWidget {
  const AdminDonationDetailsScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  String _removalNote(DonationModel donation) {
    switch (donation.status) {
      case DonationStatus.reserved:
      case DonationStatus.collected:
      case DonationStatus.delivered:
        final note =
            'This listing cannot be removed because it is ${donation.status.label}.';
        if (donation.status == DonationStatus.reserved) {
          return '$note It has an approved pickup request in progress.';
        }
        return note;
      case DonationStatus.cancelled:
        return 'This listing was already cancelled by the donor.';
      case DonationStatus.removed:
        return 'This listing was already removed by an administrator.';
      case DonationStatus.available:
      case DonationStatus.requested:
        return '';
    }
  }

  Future<void> _remove(BuildContext context, DonorState state) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove this listing?',
      message:
          'The listing will be marked Removed and will no longer be available for new pickup requests. Any pending requests for it will be cancelled. The record and its history are kept.',
      confirmLabel: 'Remove Listing',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      state.removeDonation(donationId);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Listing removed.')),
      );
    } on StateError catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } on ArgumentError catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message.toString())),
      );
    }
  }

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
            body: const EmptyState(
              icon: Icons.restaurant,
              title: 'Donation not found',
              message: 'This donation may have been removed.',
            ),
          );
        }
        final requests = state.requestsFor(donation.id);
        final removable =
            donation.status == DonationStatus.available ||
            donation.status == DonationStatus.requested;
        return Scaffold(
          appBar: AppBar(title: const Text('Donation Details')),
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
                                    fontSize: 20,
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
                          _Row('Donor', donation.donorName),
                          _Row(
                            'Safe-use deadline',
                            formatDateTime(donation.safeUseDeadline),
                          ),
                          if (donation.isExpired)
                            const Padding(
                              padding: EdgeInsets.only(top: 8, bottom: 8),
                              child: Text(
                                'Expired — past its safe-use deadline.',
                                style: TextStyle(
                                  color: Color(0xFFB91C1C),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          _Row(
                            'Pickup window',
                            '${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
                          ),
                          _Row('Pickup area', donation.pickupArea),
                          if (donation.notes.isNotEmpty)
                            _Row('Notes', donation.notes),
                          _Row(
                            'Created',
                            formatDateTime(donation.createdAt),
                          ),
                          _Row(
                            'Updated',
                            formatDateTime(donation.updatedAt),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (removable)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFB91C1C),
                        ),
                        onPressed: () => _remove(context, state),
                        child: const Text('Remove Listing'),
                      ),
                    )
                  else
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: Text(_removalNote(donation)),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const Text(
                    'Pickup Requests',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  if (requests.isEmpty)
                    const Text(
                      'No pickup requests for this donation.',
                      style: TextStyle(color: Colors.black54),
                    )
                  else
                    for (final request in requests)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.local_shipping_outlined,
                              color: Color(0xFF16845B),
                            ),
                            title: Text(request.ngoName),
                            subtitle: Text(
                              '${formatQuantity(request.requestedQuantity, request.unit)} • ${formatDateTime(request.proposedPickupTime)}',
                            ),
                            trailing: StatusChip.request(request.status),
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
