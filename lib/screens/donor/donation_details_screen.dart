import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'donation_history_screen.dart';
import 'donor_actions.dart';
import 'request_details_screen.dart';

/// Donation details (SRS FR-07): full information, where the donation is
/// in its journey, the pickup requests received for it, its own status
/// history, and the donor actions permitted for its current status.
class DonationDetailsScreen extends StatelessWidget {
  const DonationDetailsScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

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
              body: const Center(
                child: DonorEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Donation not found',
                  message: 'It may have been removed.',
                ),
              ),
            );
          }
          final requests = state.requestsFor(donation.id);
          final editable = donation.status.isEditable;
          final history = state.sortedHistory
              .where((h) => h.donationId == donation.id)
              .toList();
          final closedOut =
              donation.status == DonationStatus.cancelled ||
              donation.status == DonationStatus.removed;

          return Scaffold(
            appBar: AppBar(title: const Text('Donation Details')),
            bottomNavigationBar: editable
                ? DonorBottomBar(
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: DonorColors.danger,
                            ),
                            icon: const Icon(Icons.close_rounded),
                            label: const Text('Cancel'),
                            onPressed: () =>
                                confirmCancelDonation(context, state, donation),
                          ),
                        ),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Edit'),
                            onPressed: () =>
                                openEditDonation(context, state, donation.id),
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
                  _Summary(donation: donation),
                  const SizedBox(height: DonorSpace.lg),
                  if (donation.isExpired)
                    const Padding(
                      padding: EdgeInsets.only(bottom: DonorSpace.lg),
                      child: DonorNotice(
                        tone: DonorTone.danger,
                        title: 'Expired',
                        message:
                            'This donation is past its safe-use deadline. It '
                            'is hidden from NGOs and can no longer be '
                            'approved for pickup.',
                      ),
                    ),
                  if (closedOut)
                    DonorNotice(
                      tone: donation.status == DonationStatus.cancelled
                          ? DonorTone.danger
                          : DonorTone.neutral,
                      icon: DonorStatusStyle.donation(donation.status).icon,
                      title: donation.status.label,
                      message: DonorStatusStyle.donation(donation.status)
                          .description,
                    )
                  else
                    DonorCard(child: DonationProgress(status: donation.status)),
                  if (!editable && !closedOut) ...[
                    const SizedBox(height: DonorSpace.md),
                    DonorNotice(
                      tone: DonorTone.neutral,
                      message:
                          'Editing and cancelling are locked because this '
                          'donation is ${donation.status.label}.',
                    ),
                  ],
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Details'),
                  DonorCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DonorSpace.lg,
                      vertical: DonorSpace.sm,
                    ),
                    child: Column(
                      children: [
                        DonorInfoRow(
                          icon: Icons.scale_outlined,
                          label: 'Quantity',
                          value: DonorFormat.quantity(
                            donation.quantity,
                            donation.unit,
                          ),
                        ),
                        DonorInfoRow(
                          icon: Icons.event_available_outlined,
                          label: 'Safe-use deadline',
                          value: DonorFormat.dateTime(donation.safeUseDeadline),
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
                            icon: Icons.sticky_note_2_outlined,
                            label: 'Notes for NGOs',
                            value: donation.notes,
                          ),
                        DonorInfoRow(
                          icon: Icons.person_outline,
                          label: 'Donor',
                          value: donation.donorName,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.xxl),
                  DonorSectionHeader(
                    title: 'Pickup Requests',
                    subtitle: 'Only you can approve or reject these',
                    badge: requests.length,
                  ),
                  if (requests.isEmpty)
                    const DonorCard(
                      child: DonorEmptyState(
                        icon: Icons.inbox_outlined,
                        title: 'No pickup requests yet',
                        message: 'Requests from NGOs will appear here.',
                      ),
                    )
                  else
                    for (final request in requests)
                      Padding(
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
                        child: DonorRequestCard(
                          request: request,
                          showDonation: false,
                          blockedReason: approvalBlockedReason(state, request),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RequestDetailsScreen(
                                requestId: request.id,
                                state: state,
                              ),
                            ),
                          ),
                          onApprove: () =>
                              confirmApproveRequest(context, state, request),
                          onReject: () =>
                              confirmRejectRequest(context, state, request),
                        ),
                      ),
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: DonorSpace.lg),
                    const DonorSectionHeader(title: 'Status history'),
                    DonorCard(
                      child: Column(
                        children: [
                          for (var i = 0; i < history.length; i++)
                            HistoryTimelineEntry(
                              entry: history[i],
                              isLast: i == history.length - 1,
                              showDonationName: false,
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: DonorSpace.xxl),
                  const FoodSafetyNote(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.donation});

  final DonationModel donation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final info = DeadlineInfo.of(donation);
    return DonorCard(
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
                    DonorStatusChip.donation(donation.status),
                    const SizedBox(height: 8),
                    Text(donation.foodName, style: theme.headlineSmall),
                    const SizedBox(height: 4),
                    Text(
                      '${donation.category} · Listed ${DonorFormat.relative(donation.createdAt)}',
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DonorSpace.lg),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: info.softColor.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(DonorRadius.inner),
            ),
            child: Row(
              children: [
                DeadlineRing(donation: donation, size: 60),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.urgency == DeadlineUrgency.closed
                            ? donation.status.label
                            : info.label,
                        style: TextStyle(
                          color: info.color,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Safe until ${DonorFormat.dateTime(donation.safeUseDeadline)}',
                        style: theme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
