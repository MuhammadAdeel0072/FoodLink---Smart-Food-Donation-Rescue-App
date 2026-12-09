import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';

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
      message: 'The listing will be marked Removed and will no longer be available for new pickup requests. Any pending requests for it will be cancelled. The record and its history are kept.',
      confirmLabel: 'Remove Listing',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      state.removeDonation(donationId);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Listing removed.')));
    } on StateError catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } on ArgumentError catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final donation = state.donationRepository.getById(donationId);
          if (donation == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('Donation Details')),
              body: const DonorBody(
                child: Padding(
                  padding: EdgeInsets.all(DonorSpace.page),
                  child: DonorCard(
                    child: DonorEmptyState(
                      icon: Icons.restaurant,
                      title: 'Donation not found',
                      message: 'This donation may have been removed.',
                    ),
                  ),
                ),
              ),
            );
          }
          final requests = state.requestsFor(donation.id);
          final removable =
              donation.status == DonationStatus.available ||
              donation.status == DonationStatus.requested;
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: const Text('Donation Details')),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  DonorCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CategoryAvatar(
                              category: donation.category,
                              size: 48,
                            ),
                            const SizedBox(width: DonorSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    donation.foodName,
                                    style: theme.titleLarge,
                                  ),
                                  const SizedBox(height: 6),
                                  DonorStatusChip.donation(
                                    donation.status,
                                    dense: true,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: DonorSpace.sm),
                            DeadlineRing(donation: donation, size: 54),
                          ],
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        const Divider(height: 1),
                        DonorInfoRow(
                          icon: Icons.category_outlined,
                          label: 'Category',
                          value: donation.category,
                        ),
                        DonorInfoRow(
                          icon: Icons.inventory_2_outlined,
                          label: 'Quantity',
                          value: DonorFormat.quantity(
                            donation.quantity,
                            donation.unit,
                          ),
                        ),
                        DonorInfoRow(
                          icon: Icons.volunteer_activism_outlined,
                          label: 'Donor',
                          value: donation.donorName,
                        ),
                        DonorInfoRow(
                          icon: Icons.event_available_outlined,
                          label: 'Safe-use deadline',
                          value: DonorFormat.dateTime(donation.safeUseDeadline),
                        ),
                        if (donation.isExpired)
                          const Padding(
                            padding: EdgeInsets.only(bottom: DonorSpace.sm),
                            child: DonorNotice(
                              tone: DonorTone.danger,
                              message: 'Expired — past its safe-use deadline.',
                            ),
                          ),
                        DonorInfoRow(
                          icon: Icons.schedule_outlined,
                          label: 'Pickup window',
                          value: DonorFormat.window(
                            donation.pickupStart,
                            donation.pickupEnd,
                          ),
                        ),
                        DonorInfoRow(
                          icon: Icons.place_outlined,
                          label: 'Pickup area',
                          value: donation.pickupArea,
                        ),
                        if (donation.notes.isNotEmpty)
                          DonorInfoRow(
                            icon: Icons.notes_outlined,
                            label: 'Notes',
                            value: donation.notes,
                          ),
                        DonorInfoRow(
                          icon: Icons.add_circle_outline,
                          label: 'Created',
                          value: DonorFormat.dateTime(donation.createdAt),
                        ),
                        DonorInfoRow(
                          icon: Icons.update_outlined,
                          label: 'Updated',
                          value: DonorFormat.dateTime(donation.updatedAt),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.xl),
                  if (removable)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: DonorColors.danger,
                        ),
                        onPressed: () => _remove(context, state),
                        child: const Text('Remove Listing'),
                      ),
                    )
                  else
                    DonorNotice(
                      tone: DonorTone.neutral,
                      message: _removalNote(donation),
                    ),
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(
                    title: 'Pickup Requests',
                    subtitle: 'Requests made for this listing',
                  ),
                  if (requests.isEmpty)
                    const Text(
                      'No pickup requests for this donation.',
                      style: TextStyle(color: DonorColors.muted),
                    )
                  else
                    for (final request in requests)
                      Padding(
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
                        child: DonorRequestCard(
                          request: request,
                          showDonation: false,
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
