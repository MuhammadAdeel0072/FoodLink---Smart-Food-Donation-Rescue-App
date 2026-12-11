import 'package:flutter/material.dart';

import '../models/food_info.dart';
import '../models/local_attachment.dart';
import '../state/donor_state.dart';
import 'donor/donation_form.dart';

/// Create donation (SRS FR-10). Donor-only screen; the shared
/// [DonationForm] holds all SRS fields and validation, and
/// [DonorState.createDonation] enforces the business rules.
class AddDonationScreen extends StatelessWidget {
  const AddDonationScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonationForm(
      title: 'Add Donation',
      submitLabel: 'Create Donation',
      allowDraft: true,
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
            required bool divisible,
            required FoodInfo foodInfo,
            required bool declarationAccepted,
            required List<LocalAttachment> photos,
            required List<LocalAttachment> newPhotos,
            required List<String> keptImageRefs,
            required bool publish,
          }) {
            state.createDonation(
              foodName: foodName,
              category: category,
              quantity: quantity,
              unit: unit,
              safeUseDeadline: safeUseDeadline,
              pickupStart: pickupStart,
              pickupEnd: pickupEnd,
              pickupArea: pickupArea,
              notes: notes,
              divisible: divisible,
              foodInfo: foodInfo,
              declarationAccepted: declarationAccepted,
              photos: photos,
              publish: publish,
            );
          },
    );
  }
}
