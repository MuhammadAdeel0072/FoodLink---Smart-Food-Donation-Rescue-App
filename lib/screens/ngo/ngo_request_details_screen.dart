import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_issue_report_screen.dart';

/// One of the NGO's own pickup requests (SRS FR-30 – FR-33, FR-42 –
/// FR-53): status, the next action, pickup coordination after approval
/// (confirmed time, private pickup details, reschedule, cancel,
/// no-show), collection and distribution outcomes, donation details and
/// the request's own chronological events.
///
/// Privacy (BR-15): donor contact and private pickup instructions appear
/// only once the request is approved, and only for this NGO.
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
    return DonorTheme(
      child: AnimatedBuilder(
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
          final donor = donation == null
              ? null
              : state.userById(donation.donorId);
          // Approved at some point: contacts stay visible to the parties.
          final approvedOnce =
              request.status.holdsAllocation || request.isRefusedAtCollection;
          final coordinating = state.canCoordinatePickup(request);
          final actions = ngoRequestActionButtons(
            context,
            state,
            request,
            stage,
          );
          final timeline = state.requestTimeline(request.id);
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(
              title: const Text('Request Details'),
              actions: [
                IconButton(
                  tooltip: NgoStrings.reportIssue,
                  icon: const Icon(Icons.flag_outlined),
                  onPressed: () =>
                      openReportIssue(context, state, requestId: request.id),
                ),
              ],
            ),
            body: NgoPage(
              children: [
                if (state.isDisputed(request)) ...[
                  const DonorNotice(
                    tone: DonorTone.warning,
                    icon: Icons.report_gmailerrorred,
                    title: 'Pickup disputed',
                    message:
                        'An issue was reported about this pickup. It stays '
                        'visible to you, the donor and administrators until '
                        'an administrator resolves it. Pickup actions are '
                        'paused until then.',
                  ),
                  const SizedBox(height: DonorSpace.lg),
                ],
                DonorCard(
                  padding: const EdgeInsets.all(DonorSpace.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              donation?.foodName ?? request.donationName,
                              style: theme.headlineSmall?.copyWith(
                                fontSize: 22,
                              ),
                            ),
                          ),
                          const SizedBox(width: DonorSpace.sm),
                          NgoStageChip(stage),
                        ],
                      ),
                      const SizedBox(height: DonorSpace.xl),
                      NgoStageTimeline(stage: stage),
                      if (request.decisionReason.isNotEmpty &&
                          stage.isFinal) ...[
                        const SizedBox(height: DonorSpace.md),
                        DonorMetaLine(
                          icon: Icons.chat_outlined,
                          text: 'Reason: ${request.decisionReason}',
                        ),
                      ],
                    ],
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: DonorSpace.lg),
                  for (final action in actions)
                    SizedBox(width: double.infinity, child: action),
                ],
                if (coordinating) ...[
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: NgoStrings.pickupSection),
                  _PickupCoordinationCard(state: state, request: request),
                ],
                if (approvedOnce &&
                    (request.isCollected ||
                        request.isRefusedAtCollection ||
                        request.isDelivered)) ...[
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Outcome'),
                  _OutcomeCard(request: request),
                ],
                const SizedBox(height: DonorSpace.xxl),
                const DonorSectionHeader(title: 'Your request'),
                DonorCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DonorSpace.lg,
                    vertical: DonorSpace.xs,
                  ),
                  child: Column(
                    children: [
                      NgoInfoRow(
                        icon: Icons.scale_outlined,
                        label: 'Requested quantity',
                        value: DonorFormat.quantity(
                          request.requestedQuantity,
                          request.unit,
                        ),
                      ),
                      NgoInfoRow(
                        icon: Icons.event,
                        label: 'Proposed pickup time',
                        value: DonorFormat.dateTime(request.proposedPickupTime),
                      ),
                      NgoInfoRow(
                        icon: Icons.history,
                        label: 'Requested on',
                        value: DonorFormat.dateTime(request.createdAt),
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
                if (donation != null) ...[
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Donation & pickup'),
                  DonorCard(
                    padding: const EdgeInsets.all(DonorSpace.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${donation.category} • ${DonorFormat.quantity(donation.quantity, donation.unit)} offered',
                                style: theme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: DonorSpace.sm),
                            DonorStatusChip.donation(donation.status),
                          ],
                        ),
                        const SizedBox(height: DonorSpace.sm),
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
                        if (approvedOnce && donor != null) ...[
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
                        ] else if (!approvedOnce)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Donor contact details are shared once your request is approved.',
                              style: TextStyle(
                                color: DonorColors.muted,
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
                ],
                if (timeline.isNotEmpty) ...[
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Activity'),
                  DonorCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final h in timeline)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: DonorSpace.sm,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 5),
                                  child: Icon(
                                    Icons.circle,
                                    size: 8,
                                    color: DonorColors.primary,
                                  ),
                                ),
                                const SizedBox(width: DonorSpace.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        h.eventLabel,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        [
                                          DonorFormat.dateTime(h.timestamp),
                                          if (h.actorName.isNotEmpty)
                                            h.actorName,
                                          if (h.hasTransition)
                                            '${h.fromStatus} → ${h.toStatus}',
                                        ].join(' · '),
                                        style: theme.bodySmall,
                                      ),
                                      if (h.reason.isNotEmpty)
                                        Text(h.reason, style: theme.bodySmall),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (stage.isActive) ...[
                  const SizedBox(height: DonorSpace.xxl),
                  const FoodSafetyCard(compact: true),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// After approval and before collection: confirmed time, private
/// pickup details, reschedule proposals and the coordination actions.
class _PickupCoordinationCard extends StatelessWidget {
  const _PickupCoordinationCard({required this.state, required this.request});

  final DonorState state;
  final PickupRequestModel request;

  @override
  Widget build(BuildContext context) {
    final proposal = request.rescheduleProposal;
    final noShow = request.noShowReport;
    return DonorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (request.isPickupConfirmed) ...[
            NgoInfoRow(
              icon: Icons.event_available_rounded,
              label: 'Confirmed pickup time',
              value: DonorFormat.dateTime(request.confirmedPickupTime!),
            ),
            NgoInfoRow(
              icon: Icons.lock_outline_rounded,
              label: 'Pickup details from the donor',
              value: request.pickupInstructions,
            ),
            const DonorMetaLine(
              icon: Icons.visibility_outlined,
              text: NgoStrings.privateDetailsNote,
            ),
          ] else
            const DonorNotice(
              tone: DonorTone.info,
              icon: Icons.pending_actions_rounded,
              message: NgoStrings.awaitingDonorConfirm,
            ),
          if (noShow != null) ...[
            const SizedBox(height: DonorSpace.md),
            DonorNotice(
              tone: DonorTone.warning,
              icon: Icons.person_off_outlined,
              message: [
                'No-show reported by '
                    '${noShow.reportedByRole == 'NGO' ? 'you' : 'the donor'} '
                    'on ${DonorFormat.dateTime(noShow.reportedAt)}.',
                if (noShow.notes.isNotEmpty) noShow.notes,
              ].join('\n'),
            ),
          ],
          if (proposal != null) ...[
            const SizedBox(height: DonorSpace.md),
            Container(
              padding: const EdgeInsets.all(DonorSpace.md),
              decoration: BoxDecoration(
                color: DonorColors.accentSoft,
                borderRadius: BorderRadius.circular(DonorRadius.inner),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    proposal.proposedByRole == 'Donor'
                        ? NgoStrings.rescheduleFromDonor(
                            DonorFormat.dateTime(proposal.proposedTime),
                          )
                        : NgoStrings.rescheduleFromNgo(
                            DonorFormat.dateTime(proposal.proposedTime),
                          ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: DonorColors.ink,
                    ),
                  ),
                  if (proposal.reason.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('“${proposal.reason}”'),
                    ),
                  if (proposal.proposedByRole == 'Donor') ...[
                    const SizedBox(height: DonorSpace.sm),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                declineDonorReschedule(context, state, request),
                            child: const Text(NgoStrings.decline),
                          ),
                        ),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: FilledButton(
                            onPressed: () =>
                                acceptDonorReschedule(context, state, request),
                            child: const Text(NgoStrings.accept),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: DonorSpace.md),
          Wrap(
            spacing: DonorSpace.sm,
            runSpacing: DonorSpace.sm,
            children: [
              if (proposal == null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.update_rounded, size: 18),
                  label: const Text(NgoStrings.proposeNewTime),
                  onPressed: () =>
                      proposeNewPickupTime(context, state, request),
                ),
              if (state.canReportNoShow(request))
                OutlinedButton.icon(
                  icon: const Icon(Icons.person_off_outlined, size: 18),
                  label: const Text(NgoStrings.reportNoShow),
                  onPressed: () =>
                      confirmNgoReportNoShow(context, state, request),
                ),
              // DEC-04: cancelling is possible until the scheduled time.
              if (state.canCancelApprovedPickup(request))
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: DonorColors.danger,
                  ),
                  icon: const Icon(Icons.event_busy_outlined, size: 18),
                  label: const Text(NgoStrings.cancelPickup),
                  onPressed: () =>
                      confirmCancelApprovedPickup(context, state, request),
                ),
            ],
          ),
          if (!state.canCancelApprovedPickup(request)) ...[
            const SizedBox(height: DonorSpace.sm),
            const DonorMetaLine(
              icon: Icons.info_outline,
              text: NgoStrings.cancelCutoffPassed,
            ),
          ],
        ],
      ),
    );
  }
}

/// Collection and distribution records (SRS FR-43, FR-49 – FR-52).
class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({required this.request});

  final PickupRequestModel request;

  @override
  Widget build(BuildContext context) {
    final unit = request.unit;
    final refusal = request.collectionRejection;
    return DonorCard(
      padding: const EdgeInsets.symmetric(
        horizontal: DonorSpace.lg,
        vertical: DonorSpace.xs,
      ),
      child: Column(
        children: [
          if (refusal != null) ...[
            NgoInfoRow(
              icon: Icons.report_gmailerrorred_outlined,
              label: 'Not accepted at collection',
              value: refusal.reason.label,
            ),
            if (refusal.note.isNotEmpty)
              NgoInfoRow(
                icon: Icons.notes,
                label: 'Details',
                value: refusal.note,
              ),
            NgoInfoRow(
              icon: Icons.schedule_outlined,
              label: 'Recorded',
              value: DonorFormat.dateTime(refusal.recordedAt),
            ),
          ],
          if (request.isCollected)
            NgoInfoRow(
              icon: Icons.local_shipping_outlined,
              label: 'Collected',
              value: [
                DonorFormat.quantity(
                  request.collectedQuantity ?? request.requestedQuantity,
                  unit,
                ),
                DonorFormat.dateTime(request.collectedAt!),
              ].join(' · '),
            ),
          if (request.isDelivered) ...[
            NgoInfoRow(
              icon: Icons.volunteer_activism_outlined,
              label: 'Distributed',
              value: [
                DonorFormat.quantity(request.distributedQuantity ?? 0, unit),
                DonorFormat.dateTime(request.deliveredAt!),
              ].join(' · '),
            ),
            if ((request.remainingAfterDistribution ?? 0) > 0)
              NgoInfoRow(
                icon: Icons.inventory_2_outlined,
                label: 'Remaining',
                value:
                    '${DonorFormat.quantity(request.remainingAfterDistribution!, unit)}'
                    '${request.distributionException == null ? '' : ' · ${request.distributionException!.label}'}',
              ),
            if (request.beneficiaryCount != null)
              NgoInfoRow(
                icon: Icons.groups_outlined,
                label: 'People served (approx.)',
                value: '${request.beneficiaryCount}',
              ),
            if (request.distributionNote.isNotEmpty)
              NgoInfoRow(
                icon: Icons.notes,
                label: 'Notes',
                value: request.distributionNote,
              ),
          ],
        ],
      ),
    );
  }
}
