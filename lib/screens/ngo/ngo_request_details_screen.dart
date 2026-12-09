import 'package:flutter/material.dart';

import '../../models/ngo_request_stage.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import '../../widgets/status_chip.dart';
import 'ngo_actions.dart';

/// One of the NGO's own pickup requests (SRS FR-15 – FR-18): status
/// timeline, request and donation details, donor contact once
/// approved, and the stage's action (Cancel / Mark Collected / Mark
/// Delivered).
class NgoRequestDetailsScreen extends StatelessWidget {
  const NgoRequestDetailsScreen({
    super.key,
    required this.requestId,
    DonorState? state,
  }) : _state = state;

  final String requestId;
  final DonorState? _state;

  @override
  Widget build(BuildContext context) {
    final state = _state ?? DonorState.instance;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final request = state.requestRepository.getById(requestId);
        final me = state.currentDonor;
        if (request == null || me == null || request.ngoId != me.id) {
          return Scaffold(
            appBar: AppBar(title: const Text('Request Details')),
            body: const Center(child: Text('Pickup request not found.')),
          );
        }
        final stage = state.requestStage(request);
        final donation = state.donationRepository.getById(request.donationId);
        final donor = donation == null ? null : state.userById(donation.donorId);
        final contactShared =
            stage == NgoRequestStage.approved ||
            stage == NgoRequestStage.collected ||
            stage == NgoRequestStage.delivered;
        final actions = ngoRequestActionButtons(context, state, request, stage);
        return Scaffold(
          appBar: AppBar(title: const Text('Request Details')),
          body: NgoPage(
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
                              donation?.foodName ?? request.donationName,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          NgoStageChip(stage),
                        ],
                      ),
                      const SizedBox(height: 20),
                      NgoStageTimeline(stage: stage),
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final action in actions)
                  SizedBox(width: double.infinity, child: action),
              ],
              const SizedBox(height: 20),
              const NgoSectionTitle('Your request'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      NgoInfoRow(
                        icon: Icons.scale_outlined,
                        label: 'Requested quantity',
                        value: formatQuantity(
                          request.requestedQuantity,
                          request.unit,
                        ),
                      ),
                      NgoInfoRow(
                        icon: Icons.event,
                        label: 'Proposed pickup time',
                        value: formatDateTime(request.proposedPickupTime),
                      ),
                      NgoInfoRow(
                        icon: Icons.history,
                        label: 'Requested on',
                        value: formatDateTime(request.createdAt),
                      ),
                      if (request.message.isNotEmpty)
                        NgoInfoRow(
                          icon: Icons.chat_bubble_outline,
                          label: 'Message',
                          value: request.message,
                        ),
                    ],
                  ),
                ),
              ),
              if (donation != null) ...[
                const SizedBox(height: 20),
                const NgoSectionTitle('Donation & pickup'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${donation.category} • ${formatQuantity(donation.quantity, donation.unit)} offered',
                              ),
                            ),
                            StatusChip.donation(donation.status),
                          ],
                        ),
                        const SizedBox(height: 4),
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
                        if (contactShared && donor != null) ...[
                          if (donor.phone.isNotEmpty)
                            NgoInfoRow(
                              icon: Icons.phone_outlined,
                              label: 'Donor phone',
                              value: donor.phone,
                            ),
                          NgoInfoRow(
                            icon: Icons.email_outlined,
                            label: 'Donor email',
                            value: donor.email,
                          ),
                        ] else if (!contactShared)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Donor contact details are shared once your request is approved.',
                              style: TextStyle(
                                color: NgoColors.muted,
                                fontSize: 12.5,
                              ),
                            ),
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
              ],
              if (stage.isActive) ...[
                const SizedBox(height: 20),
                const FoodSafetyCard(compact: true),
              ],
            ],
          ),
        );
      },
    );
  }
}
