import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import '../../widgets/status_chip.dart';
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
        final openRequest = state.myOpenRequestFor(donation.id);
        final canRequest = donation.isEligible && openRequest == null;
        return Scaffold(
          appBar: AppBar(title: const Text('Donation Details')),
          body: NgoPage(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: NgoColors.softGreen,
                            foregroundColor: NgoColors.green,
                            child: Icon(categoryIcon(donation.category)),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  donation.foodName,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  donation.category,
                                  style: const TextStyle(
                                    color: NgoColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusChip.donation(donation.status),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DeadlinePill(deadline: donation.safeUseDeadline),
                      const Divider(height: 28),
                      NgoInfoRow(
                        icon: Icons.scale_outlined,
                        label: 'Quantity',
                        value: formatQuantity(donation.quantity, donation.unit),
                      ),
                      NgoInfoRow(
                        icon: Icons.health_and_safety_outlined,
                        label: 'Safe-use deadline',
                        value: formatDateTime(donation.safeUseDeadline),
                      ),
                      NgoInfoRow(
                        icon: Icons.access_time,
                        label: 'Pickup window',
                        value:
                            '${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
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
              ),
              const SizedBox(height: 16),
              if (openRequest != null)
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.assignment_turned_in_outlined,
                      color: NgoColors.green,
                    ),
                    title: const Text('You have requested this donation'),
                    subtitle: Text(
                      '${formatQuantity(openRequest.requestedQuantity, openRequest.unit)} • '
                      'pickup ${formatDateTime(openRequest.proposedPickupTime)}',
                    ),
                    trailing: NgoStageChip(state.requestStage(openRequest)),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NgoRequestDetailsScreen(
                          requestId: openRequest.id,
                          state: state,
                        ),
                      ),
                    ),
                  ),
                )
              else if (!donation.isEligible)
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.info_outline,
                      color: NgoColors.red,
                    ),
                    title: const Text('Not available for requests'),
                    subtitle: Text(
                      donation.isExpired
                          ? 'This donation is past its safe-use deadline.'
                          : 'This donation is ${donation.status.label.toLowerCase()}.',
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              const FoodSafetyCard(compact: true),
              const SizedBox(height: 20),
              FilledButton.icon(
                icon: Icon(
                  openRequest != null
                      ? Icons.check_circle_outline
                      : Icons.volunteer_activism,
                ),
                label: Text(
                  openRequest != null ? 'Request Submitted' : 'Request Pickup',
                ),
                onPressed: canRequest
                    ? () => startPickupRequest(context, state, donation)
                    : null,
              ),
            ],
          ),
        );
      },
    );
  }
}
