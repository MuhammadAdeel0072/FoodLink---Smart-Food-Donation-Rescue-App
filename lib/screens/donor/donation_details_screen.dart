import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../core/strings/issue_strings.dart';
import '../issues/issue_report_screens.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/attachment_widgets.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'approved_pickup_card.dart';
import 'donation_history_screen.dart';
import 'donor_actions.dart';
import 'request_details_screen.dart';

/// Donation details (SRS FR-14): full information including food details
/// (FR-12) and divisibility (FR-11), total / reserved / collected
/// quantities (FR-34), where the donation is in its journey, the approved
/// pickup and its coordination (FR-18, FR-45), the pickup requests
/// received, its status history (FR-19), and the donor actions permitted
/// for its current status (FR-15).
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
          final editable = state.canEditOrCancel(donation);
          final history = state.sortedHistory
              .where((h) => h.donationId == donation.id)
              .toList();
          final closedOut =
              donation.status == DonationStatus.cancelled ||
              donation.status == DonationStatus.expired ||
              donation.status == DonationStatus.draft;
          final allocations = state.activeAllocations(donation.id);
          final quantities = state.quantitiesFor(donation);
          final info = donation.foodInfo;

          return Scaffold(
            appBar: AppBar(
              title: const Text('Donation Details'),
              actions: [
                // FR-60: report a problem with this listing.
                IconButton(
                  tooltip: IssueStrings.reportIssue,
                  icon: const Icon(Icons.flag_outlined),
                  onPressed: () =>
                      openReportIssue(context, state, donationId: donation.id),
                ),
              ],
            ),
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
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.lg),
                      child: DonorNotice(
                        tone: DonorTone.danger,
                        title: 'Expired',
                        message: donation.expiredAt != null
                            ? DonorStrings.expiredClosedNotice
                            : 'This donation is past its safe-use deadline. '
                                  'It is hidden from NGOs and can no longer '
                                  'be approved for pickup.',
                      ),
                    ),
                  if (donation.status == DonationStatus.draft)
                    DonorNotice(
                      tone: DonorTone.info,
                      icon: Icons.edit_note_outlined,
                      title: DonorStrings.draftNoticeTitle,
                      message: DonorStrings.draftNoticeMessage,
                      actionLabel: DonorStrings.publishDraft,
                      onAction: () => publishDraft(context, state, donation.id),
                    )
                  else if (donation.status == DonationStatus.expired)
                    const SizedBox.shrink()
                  else if (closedOut)
                    DonorNotice(
                      tone: donation.status == DonationStatus.cancelled
                          ? DonorTone.danger
                          : DonorTone.neutral,
                      icon: DonorStatusStyle.donation(donation.status).icon,
                      title: donation.status.label,
                      message: donation.cancellationReason.isEmpty
                          ? DonorStatusStyle.donation(donation.status)
                                .description
                          : '${DonorStatusStyle.donation(donation.status).description}\n'
                                '${DonorStrings.cancellationReasonRow}: '
                                '${donation.cancellationReason}',
                    )
                  else
                    DonorCard(child: DonationProgress(status: donation.status)),
                  if (!editable && !closedOut) ...[
                    const SizedBox(height: DonorSpace.md),
                    DonorNotice(
                      tone: DonorTone.neutral,
                      message:
                          donation.status.isEditable && allocations.isNotEmpty
                          ? DonorStrings.editLockedReserved
                          : DonorStrings.editLockedStatus(
                              donation.status.label,
                            ),
                    ),
                  ],
                  if (allocations.isNotEmpty) ...[
                    const SizedBox(height: DonorSpace.xxl),
                    DonorSectionHeader(
                      title: donation.divisible
                          ? DonorStrings.allocationsTitle
                          : DonorStrings.pickupSectionTitle,
                      subtitle: donation.divisible
                          ? DonorStrings.allocationsSubtitle(allocations.length)
                          : null,
                      badge: donation.divisible ? allocations.length : null,
                    ),
                    for (final allocation in allocations)
                      Padding(
                        padding: const EdgeInsets.only(bottom: DonorSpace.md),
                        child: ApprovedPickupCard(
                          state: state,
                          request: allocation,
                          donation: donation,
                        ),
                      ),
                  ],
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: DonorStrings.quantitiesTitle),
                  _QuantitiesCard(quantities: quantities, unit: donation.unit),
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: DonorStrings.photosTitle),
                  DonorCard(
                    shadow: false,
                    child: DonationPhotoStrip(
                      photos: donation.photos,
                      imageRefs: donation.imageRefs,
                      store: state.imageStore,
                    ),
                  ),
                  if (state.imageUploadProgress != null) ...[
                    const SizedBox(height: DonorSpace.md),
                    LinearProgressIndicator(
                      value: state.imageUploadProgress,
                    ),
                    const SizedBox(height: DonorSpace.sm),
                    const Text(DonorStrings.uploadingPhotos),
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
                          icon: donation.divisible
                              ? Icons.call_split_rounded
                              : Icons.inventory_2_outlined,
                          label: DonorStrings.collectionLabel,
                          value: donation.divisible
                              ? '${DonorStrings.divisibleYes} — '
                                    '${DonorStrings.divisibleYesHint}'
                              : '${DonorStrings.divisibleNo} — '
                                    '${DonorStrings.divisibleNoHint}',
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
                          label: DonorStrings.pickupAreaLabel,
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
                  if (info != null) ...[
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(
                      title: DonorStrings.foodDetailsTitle,
                    ),
                    DonorCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DonorSpace.lg,
                        vertical: DonorSpace.sm,
                      ),
                      child: Column(
                        children: [
                          DonorInfoRow(
                            icon: Icons.soup_kitchen_outlined,
                            label: DonorStrings.foodTypeRow,
                            value: info.foodTypeState,
                          ),
                          DonorInfoRow(
                            icon: Icons.kitchen_outlined,
                            label: DonorStrings.storageRow,
                            value: info.storageMethod,
                          ),
                          DonorInfoRow(
                            icon: Icons.takeout_dining_outlined,
                            label: DonorStrings.packagingRow,
                            value: info.packagingCondition,
                          ),
                          if (info.preparedOrPackedAt != null)
                            DonorInfoRow(
                              icon: Icons.more_time_rounded,
                              label: DonorStrings.preparedRow,
                              value: DonorFormat.dateTime(
                                info.preparedOrPackedAt!,
                              ),
                            ),
                          if (info.ingredients.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.list_alt_rounded,
                              label: DonorStrings.ingredientsRow,
                              value: info.ingredients,
                            ),
                          if (info.allergens.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.warning_amber_rounded,
                              label: DonorStrings.allergensRow,
                              value: info.allergens,
                            ),
                          if (donation.declarationAccepted)
                            const DonorInfoRow(
                              icon: Icons.verified_user_outlined,
                              label: DonorStrings.declarationRow,
                              value: DonorStrings.declarationAccepted,
                            ),
                        ],
                      ),
                    ),
                  ],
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
                          verificationLabel: state.ngoVerificationLabel(
                            request.ngoId,
                          ),
                          blockedReason: approvalBlockedReason(state, request),
                          onTap: () => Navigator.push(
                            context,
                            DonorPageRoute(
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
                    // DEC-12: partial stages are stored statuses, so the
                    // one chip shows them.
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

/// Total / reserved / collected / still-open quantities (SRS FR-14,
/// FR-34). Each tile has a text label, so meaning never relies on colour.
class _QuantitiesCard extends StatelessWidget {
  const _QuantitiesCard({required this.quantities, required this.unit});

  final DonationQuantities quantities;
  final String unit;

  @override
  Widget build(BuildContext context) {
    String q(double v) => DonorFormat.quantity(v, unit);
    final tiles = [
      (DonorStrings.quantityTotal, q(quantities.total), DonorColors.ink),
      (
        DonorStrings.quantityOpen,
        q(quantities.availableToNgos),
        DonorColors.primary,
      ),
      (
        DonorStrings.quantityReserved,
        q(quantities.reserved),
        DonorColors.accentInk,
      ),
      // FR-34/FR-43: an unknown amount is "Not recorded", never "0".
      (
        DonorStrings.quantityCollected,
        quantities.collectedUnknown
            ? DonorStrings.notRecorded
            : q(quantities.collected),
        DonorColors.teal,
      ),
      (
        DonorStrings.quantityRequested,
        q(quantities.requested),
        DonorColors.muted,
      ),
    ];
    return DonorCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 320 ? 2 : 3;
          final width =
              (constraints.maxWidth - (columns - 1) * DonorSpace.sm) / columns;
          final grid = Wrap(
            spacing: DonorSpace.sm,
            runSpacing: DonorSpace.md,
            children: [
              for (final (label, value, color) in tiles)
                SizedBox(
                  width: width,
                  child: Semantics(
                    label: '$label: $value',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          value,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          label,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
          // The note explains a partial total (some recorded, some not);
          // a fully unknown total already reads "Not recorded".
          if (quantities.unrecordedCollections == 0 ||
              quantities.collectedUnknown) {
            return grid;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              grid,
              const SizedBox(height: DonorSpace.md),
              DonorMetaLine(
                icon: Icons.info_outline_rounded,
                text: DonorStrings.unrecordedCollectionsNote(
                  quantities.unrecordedCollections,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
