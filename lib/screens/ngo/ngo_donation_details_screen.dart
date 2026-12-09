import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart' hide DeadlinePill;
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_request_details_screen.dart';

/// Donation details for NGOs (SRS FR-12 / FR-13): quantity, safe-use
/// deadline, pickup window and permitted pickup information, the
/// NGO's own request on it (if any) and the Request Pickup action.
/// Donor contact details are shared only after approval, on the
/// request details screen.
class NgoDonationDetailsScreen extends StatelessWidget {
  const NgoDonationDetailsScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  @override
  Widget build(BuildContext context) {
    final state = _state ?? DonorState.instance;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final donation = state.donationRepository.getById(donationId);
          if (donation == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('Donation Details')),
              body: const Center(child: Text('Donation not found.')),
            );
          }
          final openRequest = state.myOpenRequestFor(donation.id);
          final canRequest = donation.isEligible && openRequest == null;
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: const Text('Donation Details')),
            body: NgoPage(
              children: [
                DonorCard(
                  padding: const EdgeInsets.all(DonorSpace.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CategoryAvatar(category: donation.category, size: 52),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  donation.foodName,
                                  style: theme.headlineSmall?.copyWith(
                                    fontSize: 22,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(donation.category, style: theme.bodySmall),
                              ],
                            ),
                          ),
                          const SizedBox(width: DonorSpace.sm),
                          DonorStatusChip.donation(donation.status),
                        ],
                      ),
                      const SizedBox(height: DonorSpace.md),
                      DeadlinePill(deadline: donation.safeUseDeadline),
                      const Divider(height: 28),
                      NgoInfoRow(
                        icon: Icons.scale_outlined,
                        label: 'Quantity',
                        value: DonorFormat.quantity(
                          donation.quantity,
                          donation.unit,
                        ),
                      ),
                      NgoInfoRow(
                        icon: Icons.health_and_safety_outlined,
                        label: 'Safe-use deadline',
                        value: DonorFormat.dateTime(donation.safeUseDeadline),
                      ),
                      NgoInfoRow(
                        icon: Icons.access_time,
                        label: 'Pickup window',
                        value: DonorFormat.window(
                          donation.pickupStart,
                          donation.pickupEnd,
                        ),
                      ),
                      NgoInfoRow(
                        icon: Icons.place_outlined,
                        label: 'Pickup location',
                        value: donation.pickupArea,
                      ),
                      NgoInfoRow(
                        icon: Icons.storefront_outlined,
                        label: 'Donor',
                        value: donation.donorName,
                      ),
                      if (donation.notes.isNotEmpty)
                        NgoInfoRow(
                          icon: Icons.notes,
                          label: 'Donor notes',
                          value: donation.notes,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                if (openRequest != null)
                  DonorCard(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NgoRequestDetailsScreen(
                          requestId: openRequest.id,
                          state: state,
                        ),
                      ),
                    ),
                    padding: const EdgeInsets.all(DonorSpace.lg),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: DonorColors.primarySoft,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.assignment_turned_in_outlined,
                            color: DonorColors.primary,
                          ),
                        ),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'You have requested this donation',
                                style: theme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${DonorFormat.quantity(openRequest.requestedQuantity, openRequest.unit)} • '
                                'pickup ${DonorFormat.dateTime(openRequest.proposedPickupTime)}',
                                style: theme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: DonorSpace.sm),
                        NgoStageChip(state.requestStage(openRequest)),
                      ],
                    ),
                  )
                else if (!donation.isEligible)
                  DonorCard(
                    padding: const EdgeInsets.all(DonorSpace.lg),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: DonorColors.dangerSoft,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.info_outline,
                            color: DonorColors.danger,
                          ),
                        ),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Not available for requests',
                                style: theme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                donation.isExpired
                                    ? 'This donation is past its safe-use deadline.'
                                    : 'This donation is ${donation.status.label.toLowerCase()}.',
                                style: theme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: DonorSpace.lg),
                const FoodSafetyCard(compact: true),
                const SizedBox(height: DonorSpace.xl),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: Icon(
                      openRequest != null
                          ? Icons.check_circle_outline
                          : Icons.volunteer_activism,
                    ),
                    label: Text(
                      openRequest != null
                          ? 'Request Submitted'
                          : 'Request Pickup',
                    ),
                    onPressed: canRequest
                        ? () => startPickupRequest(context, state, donation)
                        : null,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
