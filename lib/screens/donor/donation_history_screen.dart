import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_history_model.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';

/// Donation history (SRS FR-19): created, request received,
/// approved / rejected, collected, delivered, cancelled.
///
/// Shows a short outcome summary and a timeline grouped by day. Only
/// events for the signed-in donor's own donations are listed (the shared
/// history log also holds NGO profile updates and other donors' events).
class DonationHistoryScreen extends StatelessWidget {
  const DonationHistoryScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final myIds = state.myDonations.map((d) => d.id).toSet();
          final history = state.sortedHistory
              .where((h) => myIds.contains(h.donationId))
              .toList();

          // Group consecutive entries (already newest first) by day.
          final groups = <(String, List<DonationHistoryModel>)>[];
          for (final entry in history) {
            final label = DonorFormat.day(entry.timestamp);
            if (groups.isEmpty || groups.last.$1 != label) {
              groups.add((label, [entry]));
            } else {
              groups.last.$2.add(entry);
            }
          }

          final donations = state.myDonations;
          final delivered = donations
              .where((d) => d.status == DonationStatus.delivered)
              .length;
          final approved = state.myRequests
              .where((r) => r.status == PickupRequestStatus.approved)
              .length;
          final cancelled = donations
              .where((d) => d.status == DonationStatus.cancelled)
              .length;

          return Scaffold(
            appBar: AppBar(title: const Text('History')),
            body: DonorBody(
              child: history.isEmpty
                  ? const Center(
                      child: SingleChildScrollView(
                        child: DonorEmptyState(
                          icon: Icons.history_rounded,
                          title: 'No history yet',
                          message:
                              'Donation activity — created, requested, approved, '
                              'collected, delivered or cancelled — will appear here.',
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(
                        DonorSpace.page,
                        DonorSpace.sm,
                        DonorSpace.page,
                        DonorSpace.xxxl,
                      ),
                      itemCount: groups.length + 1,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: DonorSpace.lg,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _Outcome(
                                    value: delivered,
                                    label: 'Delivered',
                                    color: DonorColors.teal,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _Outcome(
                                    value: approved,
                                    label: 'Approved',
                                    color: DonorColors.primary,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _Outcome(
                                    value: cancelled,
                                    label: 'Cancelled',
                                    color: DonorColors.danger,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        final (label, entries) = groups[index - 1];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: DonorSpace.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 4,
                                  bottom: DonorSpace.sm,
                                ),
                                child: Text(
                                  label.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: DonorColors.muted,
                                  ),
                                ),
                              ),
                              DonorCard(
                                child: Column(
                                  children: [
                                    for (var i = 0; i < entries.length; i++)
                                      HistoryTimelineEntry(
                                        entry: entries[i],
                                        isLast: i == entries.length - 1,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _Outcome extends StatelessWidget {
  const _Outcome({
    required this.value,
    required this.label,
    required this.color,
  });

  final int value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: DonorColors.muted),
          ),
        ],
      ),
    );
  }
}

/// Icon and colour for each history event type.
(IconData, Color) historyEventStyle(String eventType) {
  switch (eventType) {
    case 'created':
      return (Icons.add_circle_outline, DonorColors.primary);
    case 'requestReceived':
      return (Icons.mark_email_unread_outlined, DonorColors.accentInk);
    case 'requestApproved':
      return (Icons.check_circle_outline, DonorColors.primary);
    case 'requestRejected':
      return (Icons.cancel_outlined, DonorColors.danger);
    case 'requestCancelled':
      return (Icons.do_not_disturb_on_outlined, DonorColors.neutral);
    case 'donationCollected':
      return (Icons.local_shipping_outlined, DonorColors.violet);
    case 'donationDelivered':
      return (Icons.volunteer_activism_outlined, DonorColors.teal);
    case 'donationCancelled':
      return (Icons.block_outlined, DonorColors.danger);
    case 'donationUpdated':
      return (Icons.edit_outlined, DonorColors.info);
    case 'donationRemoved':
      return (Icons.remove_circle_outline, DonorColors.neutral);
    case 'pickupConfirmed':
      return (Icons.event_available_rounded, DonorColors.primary);
    case 'pickupUpdated':
      return (Icons.edit_calendar_outlined, DonorColors.info);
    case 'pickupCancelled':
      return (Icons.event_busy_outlined, DonorColors.danger);
    case 'donationExpired':
      return (Icons.timer_off_outlined, DonorColors.danger);
    case 'rescheduleProposed':
      return (Icons.update_rounded, DonorColors.accentInk);
    case 'rescheduleAccepted':
      return (Icons.event_available_rounded, DonorColors.primary);
    case 'rescheduleDeclined':
      return (Icons.event_busy_outlined, DonorColors.neutral);
    case 'noShowReported':
      return (Icons.person_off_outlined, DonorColors.danger);
    default:
      return (Icons.history_rounded, DonorColors.neutral);
  }
}

/// One row of a vertical timeline: coloured icon, connecting line,
/// event label, donation name, description and time.
class HistoryTimelineEntry extends StatelessWidget {
  const HistoryTimelineEntry({
    super.key,
    required this.entry,
    required this.isLast,
    this.showDonationName = true,
  });

  final DonationHistoryModel entry;
  final bool isLast;
  final bool showDonationName;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = historyEventStyle(entry.eventType);
    final theme = Theme.of(context).textTheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: DonorColors.line,
                  ),
                ),
            ],
          ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : DonorSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(entry.eventLabel, style: theme.titleSmall),
                      ),
                      const SizedBox(width: DonorSpace.sm),
                      Text(
                        showDonationName
                            ? DonorFormat.time(entry.timestamp)
                            : DonorFormat.dateTime(entry.timestamp),
                        style: theme.bodySmall,
                      ),
                    ],
                  ),
                  if (showDonationName) ...[
                    const SizedBox(height: 2),
                    Text(
                      entry.donationName,
                      style: theme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: DonorColors.primaryDark,
                      ),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(entry.description, style: theme.bodySmall),
                  // SRS FR-39: who made the change, the transition and why.
                  if (entry.hasTransition || entry.actorName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (entry.hasTransition)
                            _TransitionPill(
                              from: entry.fromStatus,
                              to: entry.toStatus,
                            ),
                          if (entry.actorName.isNotEmpty)
                            Text(
                              'by ${entry.actorName}',
                              style: theme.bodySmall?.copyWith(
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (entry.reason.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Reason: ${entry.reason}',
                        style: theme.bodySmall?.copyWith(
                          color: DonorColors.ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Available → Reserved" label for a history transition.
class _TransitionPill extends StatelessWidget {
  const _TransitionPill({required this.from, required this.to});

  final String from;
  final String to;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Status changed from $from to $to',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: DonorColors.surfaceAlt,
          borderRadius: BorderRadius.circular(DonorRadius.pill),
        ),
        child: Text(
          '$from → $to',
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: DonorColors.muted,
          ),
        ),
      ),
    );
  }
}
