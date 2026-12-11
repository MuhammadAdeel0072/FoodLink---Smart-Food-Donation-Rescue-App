import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../donor/attachment_widgets.dart';
import '../donor/donor_components.dart' hide DeadlinePill;

/// Shared visual building blocks for the NGO module, restyled to the
/// Donor "Warm Rescue" design language: [DonorColors] tokens,
/// [DonorSpace] / [DonorRadius] geometry, [DonorShadows] elevation and
/// the [DonorTheme] typography. The widget APIs used by the NGO
/// screens are unchanged, so every call site keeps working.
///
/// (The old NGO palette — green 0xFF16845B on 0xFFF7FAF8 — is gone:
/// it was referenced only from this file and the NGO screens, and
/// every reference now uses [DonorColors].)
class NgoPage extends StatelessWidget {
  const NgoPage({
    super.key,
    required this.children,
    this.maxWidth = 640,
    this.onRefresh,
  });

  final List<Widget> children;
  final double maxWidth;

  /// When set, pull-to-refresh calls it (SRS FR-26 "refresh listings").
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final refresh = onRefresh;
    final view = _scroll(
      refresh == null ? null : const AlwaysScrollableScrollPhysics(),
    );
    if (refresh == null) return view;
    return RefreshIndicator(
      color: DonorColors.primary,
      onRefresh: refresh,
      child: view,
    );
  }

  Widget _scroll(ScrollPhysics? physics) {
    return SingleChildScrollView(
      physics: physics,
      padding: const EdgeInsets.fromLTRB(
        DonorSpace.page,
        DonorSpace.sm,
        DonorSpace.page,
        DonorSpace.xxxl,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Pill-shaped stage label with icon, in Donor status colours.
/// Colour is never the only signal: every stage also has an icon.
class NgoStageChip extends StatelessWidget {
  const NgoStageChip(this.stage, {super.key});

  final NgoRequestStage stage;

  (Color, Color) get _palette {
    switch (stage) {
      case NgoRequestStage.pending:
        return (DonorColors.accentInk, DonorColors.accentSoft);
      case NgoRequestStage.approved:
      case NgoRequestStage.scheduled:
        return (DonorColors.primary, DonorColors.primarySoft);
      case NgoRequestStage.noShow:
      case NgoRequestStage.disputed:
        return (DonorColors.warning, DonorColors.warningSoft);
      case NgoRequestStage.collected:
        return (DonorColors.violet, DonorColors.violetSoft);
      case NgoRequestStage.delivered:
        return (DonorColors.teal, DonorColors.tealSoft);
      case NgoRequestStage.rejected:
        return (DonorColors.danger, DonorColors.dangerSoft);
      case NgoRequestStage.cancelled:
      case NgoRequestStage.expired:
        return (DonorColors.neutral, DonorColors.neutralSoft);
      case NgoRequestStage.notCollected:
        return (DonorColors.danger, DonorColors.dangerSoft);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = _palette;
    return Semantics(
      label: 'Status: ${stage.label}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(DonorRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(stage.icon, size: 15, color: fg),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                stage.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NgoSectionTitle extends StatelessWidget {
  const NgoSectionTitle(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => DonorSectionHeader(
    title: title,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// One statistic tile. Tappable when [onTap] is given.
class NgoStatTile extends StatelessWidget {
  const NgoStatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = DonorColors.primary,
    this.onTap,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: '$label: $value',
      excludeSemantics: true,
      child: DonorCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 12),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value.toDouble()),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => Text(
                v.round().toString(),
                style: const TextStyle(
                  fontSize: 26,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: DonorColors.ink,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: DonorColors.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Responsive grid: 2 columns on phones, 3 on wider screens.
class NgoStatGrid extends StatelessWidget {
  const NgoStatGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = DonorSpace.md;
        final columns = constraints.maxWidth >= 520 ? 3 : 2;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
        );
      },
    );
  }
}

/// Label / value row with an optional leading icon.
class NgoInfoRow extends StatelessWidget {
  const NgoInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
  });

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: DonorColors.surfaceAlt,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: DonorColors.primary),
            ),
            const SizedBox(width: DonorSpace.md),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.bodySmall),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: theme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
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

/// Small pill showing time left before the safe-use deadline; gold
/// when under 24 hours, red when past.
class DeadlinePill extends StatelessWidget {
  const DeadlinePill({super.key, required this.deadline});

  final DateTime deadline;

  @override
  Widget build(BuildContext context) {
    final soon = DateTimeUtils.isExpiringSoon(deadline);
    final past = DateTimeUtils.isPastDeadline(deadline);
    final (fg, bg) = past
        ? (DonorColors.danger, DonorColors.dangerSoft)
        : soon
        ? (DonorColors.accentInk, DonorColors.accentSoft)
        : (DonorColors.primary, DonorColors.primarySoft);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DonorRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule, size: 14, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              DateTimeUtils.timeLeftLabel(deadline),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

IconData categoryIcon(String category) {
  switch (category) {
    case 'Cooked Food':
      return Icons.rice_bowl_outlined;
    case 'Bakery':
      return Icons.bakery_dining_outlined;
    case 'Fruits':
      return Icons.apple;
    case 'Vegetables':
      return Icons.eco_outlined;
    case 'Dairy':
      return Icons.egg_alt_outlined;
    case 'Beverages':
      return Icons.local_drink_outlined;
    case 'Packaged Food':
      return Icons.inventory_2_outlined;
    default:
      return Icons.restaurant;
  }
}

/// Donation card for NGO browsing. Shows the key facts an NGO needs
/// to decide (quantity, deadline, pickup window and area) and a
/// Request Pickup button, replaced by "Request Submitted" when the NGO
/// already has an open request for the donation.
class NgoDonationCard extends StatelessWidget {
  const NgoDonationCard({
    super.key,
    required this.donation,
    required this.alreadyRequested,
    this.onTap,
    this.onRequest,
    this.available,
  });

  final DonationModel donation;
  final bool alreadyRequested;

  /// Quantity still open to NGOs (SRS FR-34). Defaults to the total.
  final double? available;
  final VoidCallback? onTap;
  final VoidCallback? onRequest;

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
              // First photo in the avatar's place, same size (FR-13).
              if (donation.imageRefs.isNotEmpty)
                StoredPhoto(
                  imageRef: donation.imageRefs.first,
                  size: 48,
                  radius: 48 * 0.32,
                )
              else if (donation.photos.isNotEmpty)
                LocalPhoto(
                  attachment: donation.photos.first,
                  size: 48,
                  radius: 48 * 0.32,
                )
              else
                CategoryAvatar(category: donation.category, size: 48),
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
                      '${DonorFormat.quantity(available ?? donation.quantity, donation.unit)}'
                      '${available != null && available! < donation.quantity ? ' left of ${DonorFormat.quantity(donation.quantity, donation.unit)}' : ''}'
                      ' · ${info.leftText}',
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
          DonorMetaLine(
            icon: Icons.place_outlined,
            text: '${donation.pickupArea} (general area)',
          ),
          if (donation.foodInfo != null)
            DonorMetaLine(
              icon: Icons.kitchen_outlined,
              text:
                  '${donation.foodInfo!.foodTypeState} · ${donation.foodInfo!.storageMethod}',
            ),
          DonorMetaLine(
            icon: donation.divisible
                ? Icons.call_split_rounded
                : Icons.inventory_2_outlined,
            text: donation.divisible
                ? 'Can be split — request part of it'
                : 'Single lot — collected as a whole',
          ),
          DonorMetaLine(
            icon: Icons.storefront_outlined,
            text: 'Donor: ${donation.donorName}',
          ),
          if (donation.isExpired)
            const DonorMetaLine(
              icon: Icons.error_outline,
              text: 'Expired — past its safe-use deadline.',
              color: DonorColors.danger,
              bold: true,
            ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: alreadyRequested ? null : onRequest,
              icon: Icon(
                alreadyRequested
                    ? Icons.check_circle_outline
                    : Icons.volunteer_activism,
              ),
              label: Text(
                alreadyRequested ? 'Request Submitted' : 'Request Pickup',
              ),
            ),
          ),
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

/// Request card for My Requests and the dashboard.
class NgoRequestCard extends StatelessWidget {
  const NgoRequestCard({
    super.key,
    required this.request,
    required this.stage,
    this.donation,
    this.onTap,
    this.actions = const <Widget>[],
  });

  final PickupRequestModel request;
  final NgoRequestStage stage;
  final DonationModel? donation;
  final VoidCallback? onTap;
  final List<Widget> actions;

  String? get _hint {
    final d = donation;
    switch (stage) {
      case NgoRequestStage.pending:
        if (d != null && d.status == DonationStatus.reserved) {
          return 'This donation was reserved for another NGO. You can cancel this request.';
        }
        if (d != null && !d.isEligible) {
          return 'This donation is no longer available.';
        }
        return 'Waiting for the donor to approve or reject.';
      case NgoRequestStage.noShow:
        return 'A no-show was reported. Agree a new time or cancel.';
      case NgoRequestStage.disputed:
        return 'An issue was reported. An administrator will decide.';
      case NgoRequestStage.approved:
      case NgoRequestStage.scheduled:
        if (request.rescheduleProposal?.proposedByRole == 'Donor') {
          return 'The donor proposed a new pickup time — open to reply.';
        }
        if (request.rescheduleProposal != null) {
          return 'Your new pickup time is waiting for the donor.';
        }
        if (request.isPickupConfirmed) {
          return 'Scheduled for ${DonorFormat.dateTime(request.confirmedPickupTime!)}. '
              'Open for the private pickup details.';
        }
        return d == null
            ? 'Approved — waiting for the donor to confirm pickup details.'
            : 'Approved — collect in ${d.pickupArea} by ${DonorFormat.dateTime(d.pickupEnd)}. '
                  'The donor will confirm the exact details.';
      case NgoRequestStage.collected:
        return 'Collected — record distribution once the food reaches people in need.';
      case NgoRequestStage.delivered:
        return 'Delivered. Thank you for rescuing this food.';
      case NgoRequestStage.rejected:
        return 'The donor rejected this request.';
      case NgoRequestStage.cancelled:
        return request.decisionReason.isEmpty
            ? 'This request was cancelled.'
            : 'Cancelled: ${request.decisionReason}';
      case NgoRequestStage.expired:
        return request.decisionReason.isEmpty
            ? 'Closed at the safe-use deadline.'
            : 'Expired: ${request.decisionReason}';
      case NgoRequestStage.notCollected:
        return 'You did not accept this food at collection.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final (fg, bg) = switch (stage) {
      NgoRequestStage.pending => (
        DonorColors.accentInk,
        DonorColors.accentSoft,
      ),
      NgoRequestStage.approved || NgoRequestStage.scheduled => (
        DonorColors.primary,
        DonorColors.primarySoft,
      ),
      NgoRequestStage.noShow || NgoRequestStage.disputed => (
        DonorColors.warning,
        DonorColors.warningSoft,
      ),
      NgoRequestStage.collected => (DonorColors.violet, DonorColors.violetSoft),
      NgoRequestStage.delivered => (DonorColors.teal, DonorColors.tealSoft),
      NgoRequestStage.rejected => (DonorColors.danger, DonorColors.dangerSoft),
      NgoRequestStage.cancelled ||
      NgoRequestStage.expired => (DonorColors.neutral, DonorColors.neutralSoft),
      NgoRequestStage.notCollected => (
        DonorColors.danger,
        DonorColors.dangerSoft,
      ),
    };
    return DonorCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(stage.icon, size: 20, color: fg),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      donation?.foodName ?? request.donationName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Requested ${DonorFormat.relative(request.createdAt)}',
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DonorSpace.sm),
              NgoStageChip(stage),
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
                      const TextSpan(text: ' of '),
                      TextSpan(
                        text: request.donationName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                DonorMetaLine(
                  icon: Icons.schedule_outlined,
                  text:
                      'Pickup ${DonorFormat.dateTime(request.proposedPickupTime)}',
                ),
              ],
            ),
          ),
          if (_hint != null) ...[
            const SizedBox(height: 10),
            Text(
              _hint!,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

/// Requested → Approved → Collected → Delivered progress, with the
/// rejected / cancelled outcome shown instead when the request ended
/// early.
class NgoStageTimeline extends StatelessWidget {
  const NgoStageTimeline({super.key, required this.stage});

  final NgoRequestStage stage;

  @override
  Widget build(BuildContext context) {
    if (stage.isFinal && stage != NgoRequestStage.delivered) {
      final (fg, bg) =
          stage == NgoRequestStage.rejected ||
              stage == NgoRequestStage.notCollected
          ? (DonorColors.danger, DonorColors.dangerSoft)
          : (DonorColors.neutral, DonorColors.neutralSoft);
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(DonorRadius.inner),
        ),
        child: Row(
          children: [
            Icon(stage.icon, color: fg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(switch (stage) {
                NgoRequestStage.rejected => 'Request rejected by the donor',
                NgoRequestStage.expired =>
                  'Request expired at the safe-use deadline',
                NgoRequestStage.notCollected =>
                  'Food not accepted at collection',
                _ => 'Request cancelled',
              }, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
    }
    const steps = <NgoRequestStage>[
      NgoRequestStage.pending,
      NgoRequestStage.approved,
      NgoRequestStage.collected,
      NgoRequestStage.delivered,
    ];
    const labels = <String>['Requested', 'Approved', 'Collected', 'Delivered'];
    // Scheduled / no-show / disputed sit between Approved and Collected.
    final current = switch (stage) {
      NgoRequestStage.scheduled ||
      NgoRequestStage.noShow ||
      NgoRequestStage.disputed => 1,
      _ => steps.indexOf(stage),
    };
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: i <= current
                        ? DonorColors.primary
                        : DonorColors.surfaceAlt,
                    shape: BoxShape.circle,
                    border: i <= current
                        ? null
                        : Border.all(color: DonorColors.line),
                  ),
                  child: Icon(
                    i < current || stage == NgoRequestStage.delivered
                        ? Icons.check
                        : Icons.circle,
                    size: i < current || stage == NgoRequestStage.delivered
                        ? 16
                        : 8,
                    color: i <= current ? Colors.white : DonorColors.subtle,
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == current
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: i <= current ? DonorColors.ink : DonorColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Food-safety guidance shown to NGOs before requesting and in the
/// About screen.
const List<String> foodSafetyGuidance = <String>[
  'Never collect or distribute food after its safe-use deadline.',
  'Collect within the donor\'s pickup window and keep travel time short.',
  'Keep hot food hot and cold food cold; use clean, covered containers.',
  'Check smell, colour and packaging on pickup — refuse anything doubtful.',
  'Tell recipients about the food type so they can avoid allergens.',
  'Distribute cooked food as soon as possible after collection.',
];

class FoodSafetyCard extends StatelessWidget {
  const FoodSafetyCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final items = compact ? foodSafetyGuidance.take(3) : foodSafetyGuidance;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DonorColors.accentSoft,
        borderRadius: BorderRadius.circular(DonorRadius.inner),
        border: Border.all(color: const Color(0xFFF1DFB5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.health_and_safety_outlined,
                color: DonorColors.accentInk,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Food-safety guidance',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: DonorColors.accentInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final line in items)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  ', style: TextStyle(color: DonorColors.ink)),
                  Expanded(
                    child: Text(
                      line,
                      style: const TextStyle(
                        height: 1.35,
                        color: DonorColors.ink,
                      ),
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
