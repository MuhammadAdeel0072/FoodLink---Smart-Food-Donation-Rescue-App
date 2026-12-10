import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/pickup_request_model.dart';
import '../../core/strings/issue_strings.dart';
import '../issues/issue_report_screens.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'approved_pickup_card.dart';
import 'donation_details_screen.dart';
import 'donor_actions.dart';

/// Request details (SRS FR-16, FR-17, FR-18): complete request and
/// donation information, approve / reject (each confirmed, rejection with
/// an optional reason) for pending requests, the decision reason for
/// closed requests, and pickup coordination once approved. The NGO
/// verification badge (FR-16) waits on NGO verification (FR-20..FR-25).
class RequestDetailsScreen extends StatelessWidget {
  const RequestDetailsScreen({
    super.key,
    required this.requestId,
    DonorState? state,
  }) : _state = state;

  final String requestId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final request = state.requestRepository.getById(requestId);
          if (request == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('Request Details')),
              body: const Center(
                child: DonorEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Pickup request not found',
                  message: 'It may have been withdrawn.',
                ),
              ),
            );
          }
          final donation = state.donationRepository.getById(request.donationId);
          final pending = request.status == PickupRequestStatus.pending;
          final blocked = approvalBlockedReason(state, request);
          final style = DonorStatusStyle.request(request.status);
          final theme = Theme.of(context).textTheme;

          return Scaffold(
            appBar: AppBar(
              title: const Text('Request Details'),
              actions: [
                // FR-60: report a problem with this pickup.
                IconButton(
                  tooltip: IssueStrings.reportIssue,
                  icon: const Icon(Icons.flag_outlined),
                  onPressed: () =>
                      openReportIssue(context, state, requestId: request.id),
                ),
              ],
            ),
            bottomNavigationBar: pending
                ? DonorBottomBar(
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: DonorColors.danger,
                            ),
                            onPressed: () =>
                                confirmRejectRequest(context, state, request),
                            child: const Text('Reject'),
                          ),
                        ),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: FilledButton(
                            onPressed: blocked == null
                                ? () => confirmApproveRequest(
                                    context,
                                    state,
                                    request,
                                  )
                                : null,
                            child: const Text('Approve'),
                          ),
                        ),
                      ],
                    ),
                  )
                : null,
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.sm,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  // SRS §6.4: disputed pickups stay visible to both
                  // participants until an administrator resolves them.
                  if (state.isDisputed(request)) ...[
                    const DonorNotice(
                      tone: DonorTone.warning,
                      icon: Icons.report_gmailerrorred,
                      title: 'Pickup disputed',
                      message:
                          'An issue was reported about this pickup. It stays '
                          'visible to you, the NGO and administrators until '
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
                            InitialsAvatar(name: request.ngoName, size: 52),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DonorStatusChip.request(request.status),
                                  const SizedBox(height: 8),
                                  Text(
                                    request.ngoName,
                                    style: theme.headlineSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${state.ngoVerificationLabel(request.ngoId) ?? ''}'
                                    '${state.ngoVerificationLabel(request.ngoId) == null ? '' : ' · '}'
                                    'Sent ${DonorFormat.relative(request.createdAt)}',
                                    style: theme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        Text(style.description, style: theme.bodyMedium),
                      ],
                    ),
                  ),
                  if (pending && blocked != null) ...[
                    const SizedBox(height: DonorSpace.md),
                    DonorNotice(tone: DonorTone.neutral, message: blocked),
                  ],
                  if (request.decisionReason.isNotEmpty) ...[
                    const SizedBox(height: DonorSpace.md),
                    DonorNotice(
                      tone: DonorTone.neutral,
                      icon: Icons.chat_outlined,
                      title: DonorStrings.decisionReasonRow,
                      message: request.decisionReason,
                    ),
                  ],
                  if (request.status.holdsAllocation && donation != null) ...[
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(
                      title: DonorStrings.pickupSectionTitle,
                    ),
                    ApprovedPickupCard(
                      state: state,
                      request: request,
                      donation: donation,
                      showNgo: false,
                    ),
                  ],
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Request'),
                  DonorCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DonorSpace.lg,
                      vertical: DonorSpace.sm,
                    ),
                    child: Column(
                      children: [
                        DonorInfoRow(
                          icon: Icons.scale_outlined,
                          label: 'Requested quantity',
                          value: donation == null
                              ? DonorFormat.quantity(
                                  request.requestedQuantity,
                                  request.unit,
                                )
                              : '${DonorFormat.quantity(request.requestedQuantity, request.unit)} '
                                    'of ${DonorFormat.quantity(donation.quantity, donation.unit)}',
                        ),
                        DonorInfoRow(
                          icon: Icons.schedule_outlined,
                          label: 'Proposed pickup',
                          value: DonorFormat.dateTime(
                            request.proposedPickupTime,
                          ),
                        ),
                        DonorInfoRow(
                          icon: Icons.event_note_outlined,
                          label: 'Request date',
                          value: DonorFormat.dateTime(request.createdAt),
                        ),
                        DonorInfoRow(
                          icon: Icons.call_outlined,
                          label: 'NGO contact',
                          value: request.ngoContact.isEmpty
                              ? 'Not provided'
                              : request.ngoContact,
                        ),
                        if (request.message.isNotEmpty)
                          DonorInfoRow(
                            icon: Icons.chat_bubble_outline,
                            label: 'Message from the NGO',
                            value: request.message,
                          ),
                      ],
                    ),
                  ),
                  if (donation != null) ...[
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(title: 'Related donation'),
                    DonorDonationCard(
                      donation: donation,
                      onTap: () => Navigator.push(
                        context,
                        DonorPageRoute(
                          builder: (_) => DonationDetailsScreen(
                            donationId: donation.id,
                            state: state,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
