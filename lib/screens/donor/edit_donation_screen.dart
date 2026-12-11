import 'package:flutter/material.dart';

import '../../models/food_info.dart';
import '../../models/donation_model.dart';
import '../../models/local_attachment.dart';
import '../../core/theme/donor_theme.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import 'donation_form.dart';

/// Edit donation (SRS FR-15). Only Available / Requested donations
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
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Edit Donation')),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Donation not found',
              message: 'It may have been removed.',
            ),
          ),
        ),
      );
    }
    if (!state.canEditOrCancel(donation)) {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Edit Donation')),
          body: Center(
            child: SingleChildScrollView(
              child: DonorBody(
                child: Padding(
                  padding: const EdgeInsets.all(DonorSpace.page),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DonorEmptyState(
                        icon: Icons.lock_outline_rounded,
                        title: 'This donation can’t be edited',
                        message: donation.status.isEditable
                            ? '“${donation.foodName}” cannot be edited while '
                                  'part of it is reserved.'
                            : '“${donation.foodName}” cannot be edited because '
                                  'it is ${donation.status.label}. Only draft or '
                                  'Available donations can be edited.',
                      ),
                      OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Go back'),
                      ),
                    ],
                  ),
                ),
              ),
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
            required bool divisible,
            required FoodInfo foodInfo,
            required bool declarationAccepted,
            required List<LocalAttachment> photos,
            required List<LocalAttachment> newPhotos,
            required List<String> keptImageRefs,
            required bool publish,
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
              divisible: divisible,
              foodInfo: foodInfo,
              declarationAccepted: declarationAccepted,
              photos: photos,
              newPhotos: newPhotos,
              keptImageRefs: keptImageRefs,
            );
          },
    );
  }
}
