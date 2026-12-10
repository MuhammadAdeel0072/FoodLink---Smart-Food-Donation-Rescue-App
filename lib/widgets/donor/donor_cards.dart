import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import 'donor_components.dart';

/// Donation summary card used on the dashboard and in My Donations.
///
/// Shows the deadline ring first (earliest deadlines matter most), then
/// the food, its status, quantity, pickup window and area. Edit / Cancel
/// buttons appear only when the callbacks are given (i.e. when the
/// donation's status still allows them).
class DonorDonationCard extends StatelessWidget {
  const DonorDonationCard({
    super.key,
    required this.donation,
    this.onTap,
    this.onEdit,
    this.onCancel,
    this.pendingRequests = 0,
    this.compact = false,
  });

  final DonationModel donation;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onCancel;
  final int pendingRequests;

  /// Compact cards (dashboard) hide the pickup area and actions.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final info = DeadlineInfo.of(donation);
    return DonorCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DeadlineRing(donation: donation, size: compact ? 48 : 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DonorStatusChip.donation(donation.status, dense: true),
                        _CategoryTag(category: donation.category),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      donation.foodName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleMedium?.copyWith(fontSize: 17),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${DonorFormat.quantity(donation.quantity, donation.unit)} · ${info.leftText}',
                      style: theme.bodySmall?.copyWith(
                        color:
                            info.urgency == DeadlineUrgency.urgent ||
                                info.urgency == DeadlineUrgency.expired
                            ? DonorColors.danger
                            : DonorColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Padding(
                  padding: EdgeInsets.only(left: 4, top: 2),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: DonorColors.subtle,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          DonorMetaLine(
            icon: Icons.event_available_outlined,
            text:
                'Safe until ${DonorFormat.dateTime(donation.safeUseDeadline)}',
          ),
          DonorMetaLine(
            icon: Icons.schedule_outlined,
            text:
                'Pickup ${DonorFormat.window(donation.pickupStart, donation.pickupEnd)}',
          ),
          if (!compact)
            DonorMetaLine(
              icon: Icons.place_outlined,
              text: donation.pickupArea,
            ),
          if (donation.isExpired)
            const DonorMetaLine(
              icon: Icons.error_outline,
              text: 'Expired — past its safe-use deadline.',
              color: DonorColors.danger,
              bold: true,
            ),
          if (pendingRequests > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: DonorColors.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.mark_email_unread_outlined,
                      size: 16,
                      color: DonorColors.accentInk,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        pendingRequests == 1
                            ? '1 pending request to review'
                            : '$pendingRequests pending requests to review',
                        style: const TextStyle(
                          color: DonorColors.accentInk,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (onEdit != null || onCancel != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (onEdit != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit'),
                      onPressed: onEdit,
                    ),
                  ),
                if (onEdit != null && onCancel != null)
                  const SizedBox(width: 10),
                if (onCancel != null)
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        foregroundColor: DonorColors.danger,
                      ),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Cancel'),
                      onPressed: onCancel,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.category});

  final String category;

  @override
  Widget build(BuildContext context) {
    final (fg, _) = DonorCategory.tint(category);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(DonorCategory.icon(category), size: 14, color: fg),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            category,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: DonorColors.muted,
            ),
          ),
        ),
      ],
    );
  }
}

/// Pickup request card used in the Pickup Requests inbox and on the
/// donation details screen.
///
/// When [onApprove] / [onReject] are given (pending requests only) the
/// decision buttons are shown. [blockedReason] explains why approval
/// is not possible right now instead of letting the action fail.
class DonorRequestCard extends StatelessWidget {
  const DonorRequestCard({
    super.key,
    required this.request,
    this.onTap,
    this.onApprove,
    this.onReject,
    this.blockedReason,
    this.showDonation = true,
    this.verificationLabel,
  });

  final PickupRequestModel request;
  final VoidCallback? onTap;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final String? blockedReason;
  final bool showDonation;

  /// NGO verification status shown next to the name (SRS FR-16).
  final String? verificationLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final pending = request.status == PickupRequestStatus.pending;
    return DonorCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(name: request.ngoName),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.ngoName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      verificationLabel == null
                          ? 'Sent ${DonorFormat.relative(request.createdAt)}'
                          : '$verificationLabel · Sent ${DonorFormat.relative(request.createdAt)}',
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DonorSpace.sm),
              DonorStatusChip.request(request.status, dense: true),
            ],
          ),
          const SizedBox(height: DonorSpace.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: DonorColors.surfaceAlt,
              borderRadius: BorderRadius.circular(DonorRadius.control),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    style: theme.bodyMedium,
                    children: [
                      const TextSpan(text: 'Wants '),
                      TextSpan(
                        text: DonorFormat.quantity(
                          request.requestedQuantity,
                          request.unit,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (showDonation) ...[
                        const TextSpan(text: ' of '),
                        TextSpan(
                          text: request.donationName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ],
                  ),
                ),
                DonorMetaLine(
                  icon: Icons.schedule_outlined,
                  text:
                      'Pickup ${DonorFormat.dateTime(request.confirmedPickupTime ?? request.proposedPickupTime)}',
                ),
                if (request.status == PickupRequestStatus.approved)
                  DonorMetaLine(
                    icon: request.isPickupConfirmed
                        ? Icons.event_available_rounded
                        : Icons.pending_actions_rounded,
                    text: request.isPickupConfirmed
                        ? DonorStrings.pickupConfirmedLabel
                        : DonorStrings.pickupAwaitingLabel,
                    color: request.isPickupConfirmed
                        ? DonorColors.primary
                        : DonorColors.accentInk,
                    bold: true,
                  ),
                if (request.isExpiredRequest)
                  const DonorMetaLine(
                    icon: Icons.timer_off_outlined,
                    text: DonorStrings.expiredRequestLabel,
                    bold: true,
                  ),
                if (request.rescheduleProposal?.proposedByRole == 'NGO' &&
                    request.status == PickupRequestStatus.approved)
                  DonorMetaLine(
                    icon: Icons.update_rounded,
                    text: DonorStrings.rescheduleFromNgo(
                      request.ngoName,
                      DonorFormat.dateTime(
                        request.rescheduleProposal!.proposedTime,
                      ),
                    ),
                    color: DonorColors.accentInk,
                  ),
                if (request.decisionReason.isNotEmpty)
                  DonorMetaLine(
                    icon: Icons.chat_outlined,
                    text:
                        '${DonorStrings.decisionReasonRow}: ${request.decisionReason}',
                  ),
              ],
            ),
          ),
          if (pending && blockedReason != null) ...[
            const SizedBox(height: DonorSpace.md),
            DonorNotice(tone: DonorTone.neutral, message: blockedReason!),
          ],
          if (pending && (onApprove != null || onReject != null)) ...[
            const SizedBox(height: DonorSpace.md),
            Row(
              children: [
                if (onReject != null)
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor: DonorColors.danger,
                      ),
                      onPressed: onReject,
                      child: const Text('Reject'),
                    ),
                  ),
                if (onReject != null && onApprove != null)
                  const SizedBox(width: 10),
                if (onApprove != null)
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: blockedReason == null ? onApprove : null,
                      child: const Text('Approve'),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal, scrollable filter chips with counts.
///
/// Uses a [SingleChildScrollView] (not a ListView) so screens keep a
/// single primary list.
class DonorFilterBar extends StatelessWidget {
  const DonorFilterBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  /// (label, count) pairs.
  final List<(String, int)> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: DonorSpace.page),
      child: Row(
        children: [
          for (final (label, count) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: label == selected,
                onSelected: (_) => onSelected(label),
                label: Text('$label  $count'),
                labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontSize: 13.5,
                  color: label == selected
                      ? DonorColors.primaryDark
                      : DonorColors.ink,
                ),
                side: BorderSide(
                  color: label == selected
                      ? DonorColors.primary
                      : DonorColors.line,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
