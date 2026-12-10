import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import 'donor_actions.dart';

/// One approved pickup (allocation) of a donation (SRS FR-18, FR-42,
/// FR-45 – FR-47, FR-50 – FR-52).
///
/// Shows the allocated quantity, whether the donor has confirmed the
/// pickup, the confirmed time and private pickup details, an open
/// reschedule proposal (accept / decline), a no-show report, and the
/// collection / distribution figures once the NGO records them. Actions
/// are offered only while the pickup can still be coordinated.
class ApprovedPickupCard extends StatelessWidget {
  const ApprovedPickupCard({
    super.key,
    required this.state,
    required this.request,
    required this.donation,
    this.showNgo = true,
  });

  final DonorState state;
  final PickupRequestModel request;
  final DonationModel donation;
  final bool showNgo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final open = state.canCoordinatePickup(request);
    final collected = state.isAllocationCollected(request, donation);
    final delivered = state.isAllocationDelivered(request, donation);
    final confirmed = request.isPickupConfirmed;
    final proposal = request.rescheduleProposal;
    final noShow = request.noShowReport;

    final (String label, IconData icon, Color tone, Color soft) = delivered
        ? (
            'Delivered',
            Icons.volunteer_activism_outlined,
            DonorColors.teal,
            DonorColors.tealSoft,
          )
        : collected
        ? (
            'Collected',
            Icons.local_shipping_outlined,
            DonorColors.violet,
            DonorColors.violetSoft,
          )
        : noShow != null
        ? (
            'No-show reported',
            Icons.person_off_outlined,
            DonorColors.danger,
            DonorColors.dangerSoft,
          )
        : confirmed
        ? (
            DonorStrings.pickupConfirmedLabel,
            Icons.event_available_rounded,
            DonorColors.primary,
            DonorColors.primarySoft,
          )
        : (
            DonorStrings.pickupAwaitingLabel,
            Icons.pending_actions_rounded,
            DonorColors.accentInk,
            DonorColors.accentSoft,
          );

    return DonorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showNgo)
            Row(
              children: [
                InitialsAvatar(name: request.ngoName, size: 40),
                const SizedBox(width: DonorSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(request.ngoName, style: theme.titleMedium),
                      Text(
                        DonorFormat.quantity(
                          request.requestedQuantity,
                          request.unit,
                        ),
                        style: theme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (showNgo) const SizedBox(height: DonorSpace.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: AnimatedSwitcher(
              duration: DonorMotion.duration(context, DonorMotion.fast),
              child: Container(
                key: ValueKey(label),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(DonorRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: tone),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: tone,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: DonorSpace.md),
          if (confirmed || request.confirmedPickupTime != null)
            DonorInfoRow(
              icon: Icons.schedule_outlined,
              label: DonorStrings.pickupTimeRow,
              value: DonorFormat.dateTime(request.confirmedPickupTime!),
            ),
          if (request.pickupInstructions.isNotEmpty) ...[
            DonorInfoRow(
              icon: Icons.lock_outline_rounded,
              label: DonorStrings.pickupDetailsRow,
              value: request.pickupInstructions,
            ),
            const Padding(
              padding: EdgeInsets.only(top: 2, bottom: DonorSpace.sm),
              child: DonorMetaLine(
                icon: Icons.visibility_outlined,
                text: DonorStrings.privateDetailsNote,
              ),
            ),
          ] else if (open)
            Padding(
              padding: const EdgeInsets.only(bottom: DonorSpace.md),
              child: Text(
                DonorStrings.pickupNeedsConfirmMessage(request.ngoName),
                style: theme.bodyMedium,
              ),
            ),
          if (collected)
            DonorInfoRow(
              icon: Icons.local_shipping_outlined,
              label: DonorStrings.collectedRow,
              value: [
                DonorFormat.quantity(
                  request.collectedQuantity ?? request.requestedQuantity,
                  request.unit,
                ),
                if (request.collectedAt != null)
                  DonorFormat.dateTime(request.collectedAt!),
              ].join(' · '),
            ),
          if (request.distributedQuantity != null)
            DonorInfoRow(
              icon: Icons.volunteer_activism_outlined,
              label: DonorStrings.distributedRow,
              value: [
                DonorFormat.quantity(
                  request.distributedQuantity!,
                  request.unit,
                ),
                if (request.deliveredAt != null)
                  DonorFormat.dateTime(request.deliveredAt!),
              ].join(' · '),
            ),
          if (request.beneficiaryCount != null)
            DonorInfoRow(
              icon: Icons.groups_outlined,
              label: DonorStrings.beneficiariesRow,
              value: '${request.beneficiaryCount}',
            ),
          if (request.distributionNote.isNotEmpty)
            DonorInfoRow(
              icon: Icons.chat_outlined,
              label: DonorStrings.distributionNoteRow,
              value: request.distributionNote,
            ),
          if (noShow != null) ...[
            DonorNotice(
              tone: DonorTone.danger,
              icon: Icons.person_off_outlined,
              message: [
                DonorStrings.noShowRecorded(
                  noShow.reportedByRole == 'Donor' ? 'you' : request.ngoName,
                  DonorFormat.dateTime(noShow.reportedAt),
                ),
                if (noShow.notes.isNotEmpty) noShow.notes,
              ].join('\n'),
            ),
            const SizedBox(height: DonorSpace.md),
          ],
          if (open && proposal != null)
            _RescheduleBanner(
              state: state,
              request: request,
              proposal: proposal,
            ),
          if (open) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DonorColors.danger,
                    ),
                    onPressed: () =>
                        confirmCancelApprovedPickup(context, state, request),
                    child: const Text(DonorStrings.pickupCancelAction),
                  ),
                ),
                const SizedBox(width: DonorSpace.md),
                Expanded(
                  child: FilledButton(
                    onPressed: () =>
                        openPickupCoordination(context, state, request),
                    child: Text(
                      confirmed
                          ? DonorStrings.pickupUpdateAction
                          : DonorStrings.pickupConfirmAction,
                    ),
                  ),
                ),
              ],
            ),
            if (state.canReportNoShow(request))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: DonorColors.danger,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () => confirmReportNoShow(context, state, request),
                  icon: const Icon(Icons.person_off_outlined),
                  label: const Text(DonorStrings.noShowAction),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// An open pickup-time proposal (SRS FR-47). The donor can reply to an
/// NGO proposal; their own proposals wait for the NGO.
class _RescheduleBanner extends StatelessWidget {
  const _RescheduleBanner({
    required this.state,
    required this.request,
    required this.proposal,
  });

  final DonorState state;
  final PickupRequestModel request;
  final RescheduleProposal proposal;

  @override
  Widget build(BuildContext context) {
    final fromNgo = proposal.proposedByRole == 'NGO';
    final time = DonorFormat.dateTime(proposal.proposedTime);
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.md),
      child: Container(
        padding: const EdgeInsets.all(DonorSpace.md),
        decoration: BoxDecoration(
          color: DonorColors.accentSoft,
          borderRadius: BorderRadius.circular(DonorRadius.inner),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.update_rounded, color: DonorColors.accentInk),
                const SizedBox(width: DonorSpace.sm),
                Expanded(
                  child: Text(
                    fromNgo
                        ? DonorStrings.rescheduleFromNgo(request.ngoName, time)
                        : DonorStrings.rescheduleFromDonor(time),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: DonorColors.ink,
                    ),
                  ),
                ),
              ],
            ),
            if (proposal.reason.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '“${proposal.reason}”',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            if (fromNgo) ...[
              const SizedBox(height: DonorSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          confirmDeclineReschedule(context, state, request),
                      child: const Text(DonorStrings.rescheduleDecline),
                    ),
                  ),
                  const SizedBox(width: DonorSpace.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: () =>
                          acceptReschedule(context, state, request),
                      child: const Text(DonorStrings.rescheduleAccept),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
