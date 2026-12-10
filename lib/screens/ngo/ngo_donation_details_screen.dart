import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart' hide DeadlinePill;
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_request_details_screen.dart';
import 'ngo_verification_screen.dart';

/// Donation details for NGOs (SRS FR-26, FR-29): food information,
/// storage and packaging, allergens, photographs (when available),
/// total / available / reserved quantities, divisibility, safe-use
/// deadline and pickup window, the NGO's own request on it (if any) and
/// the Request Pickup action. Only the general pickup area is shown;
/// exact address and donor contact are shared after approval, on the
/// request details screen (BR-15).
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
          final blocked = state.myNgoRequestBlockedReason;
          final quantities = state.quantitiesFor(donation);
          final info = donation.foodInfo;
          final canRequest =
              donation.isEligible &&
              openRequest == null &&
              blocked == null &&
              quantities.availableToNgos > 0;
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
                        icon: Icons.inventory_outlined,
                        label: 'Available to request',
                        value: DonorFormat.quantity(
                          quantities.availableToNgos,
                          donation.unit,
                        ),
                      ),
                      if (quantities.reserved + quantities.collected > 0)
                        NgoInfoRow(
                          icon: Icons.lock_clock_outlined,
                          label: 'Already reserved or collected',
                          value: DonorFormat.quantity(
                            quantities.reserved + quantities.collected,
                            donation.unit,
                          ),
                        ),
                      NgoInfoRow(
                        icon: donation.divisible
                            ? Icons.call_split_rounded
                            : Icons.inventory_2_outlined,
                        label: 'Splitting',
                        value: donation.divisible
                            ? 'Can be split — you may request part of it'
                            : 'Single lot — one NGO collects all of it',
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
                        label: 'General pickup area',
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
                      const DonorMetaLine(
                        icon: Icons.lock_outline_rounded,
                        text:
                            'The exact address and donor contact are shared '
                            'only after the donor approves your request.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.xxl),
                const DonorSectionHeader(title: 'Food information'),
                DonorCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DonorSpace.lg,
                    vertical: DonorSpace.xs,
                  ),
                  child: info == null
                      ? const Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: DonorSpace.md,
                          ),
                          child: DonorMetaLine(
                            icon: Icons.info_outline,
                            text:
                                'The donor did not add food details to this '
                                'older listing. Ask before collecting.',
                          ),
                        )
                      : Column(
                          children: [
                            NgoInfoRow(
                              icon: Icons.restaurant_outlined,
                              label: 'Food type and state',
                              value: info.foodTypeState,
                            ),
                            NgoInfoRow(
                              icon: Icons.kitchen_outlined,
                              label: 'Storage',
                              value: info.storageMethod,
                            ),
                            NgoInfoRow(
                              icon: Icons.inventory_2_outlined,
                              label: 'Packaging',
                              value: info.packagingCondition,
                            ),
                            if (info.preparedOrPackedAt != null)
                              NgoInfoRow(
                                icon: Icons.schedule_outlined,
                                label: 'Prepared or packed',
                                value: DonorFormat.dateTime(
                                  info.preparedOrPackedAt!,
                                ),
                              ),
                            NgoInfoRow(
                              icon: Icons.list_alt_outlined,
                              label: 'Ingredients',
                              value: info.ingredients.isEmpty
                                  ? 'Not provided'
                                  : info.ingredients,
                            ),
                            NgoInfoRow(
                              icon: Icons.warning_amber_rounded,
                              label: 'Allergens',
                              value: info.allergens.isEmpty
                                  ? 'Not provided — ask the donor'
                                  : info.allergens,
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: DonorSpace.lg),
                DonorCard(
                  shadow: false,
                  child: DonorMetaLine(
                    icon: Icons.photo_library_outlined,
                    text: donation.photoRefs.isEmpty
                        ? 'No photographs provided.'
                        : '${donation.photoRefs.length} photograph(s) — '
                              'viewing photos arrives with photo upload '
                              '(DEC-19).',
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                if (blocked != null && openRequest == null) ...[
                  DonorNotice(
                    tone: DonorTone.warning,
                    icon: Icons.verified_user_outlined,
                    title: 'Requests are locked',
                    message: blocked,
                    actionLabel: NgoStrings.verificationTitle,
                    onAction: () => Navigator.push(
                      context,
                      DonorPageRoute(
                        builder: (_) => NgoVerificationScreen(state: state),
                      ),
                    ),
                  ),
                  const SizedBox(height: DonorSpace.lg),
                ],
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
