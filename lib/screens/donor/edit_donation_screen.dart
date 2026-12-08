import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import 'donation_form.dart';

/// Edit donation (SRS FR-08). Only Available / Requested donations
/// may be edited; every other status is refused with a clear message.
class EditDonationScreen extends StatefulWidget {
  const EditDonationScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  @override
  State<EditDonationScreen> createState() => _EditDonationScreenState();
}

class _EditDonationScreenState extends State<EditDonationScreen> {
  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final donation = state.donationRepository.getById(widget.donationId);
    if (donation == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit Donation')),
        body: const Center(child: Text('Donation not found.')),
      );
    }
    if (!donation.status.isEditable) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit Donation')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.block, size: 48, color: Color(0xFFB91C1C)),
                const SizedBox(height: 16),
                Text(
                  '“${donation.foodName}” cannot be edited because it is ${donation.status.label}.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, height: 1.5),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Only Available or Requested donations can be edited.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return DonationForm(
      title: 'Edit Donation',
      submitLabel: 'Save Changes',
      initial: donation,
      onSubmit:
          ({
            required String foodName,
            required String category,
            required double quantity,
            required String unit,
            required DateTime safeUseDeadline,
            required DateTime pickupStart,
            required DateTime pickupEnd,
            required String pickupArea,
            required String notes,
          }) {
            state.updateDonation(
              donation,
              foodName: foodName,
              category: category,
              quantity: quantity,
              unit: unit,
              safeUseDeadline: safeUseDeadline,
              pickupStart: pickupStart,
              pickupEnd: pickupEnd,
              pickupArea: pickupArea,
              notes: notes,
            );
          },
    );
  }
}
