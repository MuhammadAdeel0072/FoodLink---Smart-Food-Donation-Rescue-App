import 'package:flutter/material.dart';

import '../../core/utils/date_time_utils.dart';
import '../../models/donation_model.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../donation_card.dart';
import '../status_chip.dart';

/// Shared visual building blocks for the NGO module. They follow the
/// existing FoodLink system: green 0xFF16845B, background 0xFFF7FAF8,
/// white cards with border 0xFFE3EBE6 and radius 16 (from the app
/// [CardTheme]), 20px list padding and the existing [StatusChip].
class NgoColors {
  static const green = Color(0xFF16845B);
  static const darkGreen = Color(0xFF0E5E40);
  static const softGreen = Color(0xFFE7F4ED);
  static const background = Color(0xFFF7FAF8);
  static const border = Color(0xFFE3EBE6);
  static const amber = Color(0xFF8A6D00);
  static const softAmber = Color(0xFFFDF6E3);
  static const red = Color(0xFFB91C1C);
  static const muted = Colors.black54;
}

/// Centres page content at a readable width on tablets / desktop while
/// filling small phones. Children are built eagerly (not a lazy
/// ListView) so form fields scrolled off-screen stay mounted and are
/// still validated; NGO pages hold small in-memory lists.
class NgoPage extends StatelessWidget {
  const NgoPage({super.key, required this.children, this.maxWidth = 640});

  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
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

class NgoStageChip extends StatelessWidget {
  const NgoStageChip(this.stage, {super.key});

  final NgoRequestStage stage;

  @override
  Widget build(BuildContext context) =>
      StatusChip(label: stage.label, color: stage.color);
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
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// One statistic tile. Tappable when [onTap] is given.
class NgoStatTile extends StatelessWidget {
  const NgoStatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = NgoColors.green,
    this.onTap,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$value',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: NgoColors.muted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
        const spacing = 12.0;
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: NgoColors.green),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: NgoColors.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small pill showing time left before the safe-use deadline; amber
/// when under 24 hours.
class DeadlinePill extends StatelessWidget {
  const DeadlinePill({super.key, required this.deadline});

  final DateTime deadline;

  @override
  Widget build(BuildContext context) {
    final soon = DateTimeUtils.isExpiringSoon(deadline);
    final past = DateTimeUtils.isPastDeadline(deadline);
    final color = past
        ? NgoColors.red
        : soon
        ? NgoColors.amber
        : NgoColors.green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            DateTimeUtils.timeLeftLabel(deadline),
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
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
  });

  final DonationModel donation;
  final bool alreadyRequested;
  final VoidCallback? onTap;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: NgoColors.softGreen,
                    foregroundColor: NgoColors.green,
                    child: Icon(categoryIcon(donation.category)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          donation.foodName,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${donation.category} • ${formatQuantity(donation.quantity, donation.unit)}',
                          style: const TextStyle(color: NgoColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusChip.donation(donation.status),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DeadlinePill(deadline: donation.safeUseDeadline),
                  Text(
                    'Safe until ${formatDateTime(donation.safeUseDeadline)}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _IconLine(
                icon: Icons.access_time,
                text:
                    'Pickup ${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
              ),
              _IconLine(
                icon: Icons.place_outlined,
                text: donation.pickupArea,
              ),
              _IconLine(
                icon: Icons.storefront_outlined,
                text: 'Donor: ${donation.donorName}',
              ),
              const SizedBox(height: 12),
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
        ),
      ),
    );
  }
}

class _IconLine extends StatelessWidget {
  const _IconLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: NgoColors.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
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
      case NgoRequestStage.approved:
        return d == null
            ? 'Approved — collect the food during the pickup window.'
            : 'Approved — collect from ${d.pickupArea} by ${formatDateTime(d.pickupEnd)}.';
      case NgoRequestStage.collected:
        return 'Collected — mark as delivered once the food reaches people in need.';
      case NgoRequestStage.delivered:
        return 'Delivered. Thank you for rescuing this food.';
      case NgoRequestStage.rejected:
        return 'The donor rejected this request.';
      case NgoRequestStage.cancelled:
        return 'This request was cancelled.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: stage.color.withValues(alpha: 0.12),
                    foregroundColor: stage.color,
                    child: Icon(stage.icon, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      donation?.foodName ?? request.donationName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  NgoStageChip(stage),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${formatQuantity(request.requestedQuantity, request.unit)} • '
                'Pickup ${formatDateTime(request.proposedPickupTime)}',
              ),
              const SizedBox(height: 2),
              Text(
                'Requested ${formatDateTime(request.createdAt)}',
                style: const TextStyle(color: NgoColors.muted, fontSize: 12.5),
              ),
              if (_hint != null) ...[
                const SizedBox(height: 8),
                Text(
                  _hint!,
                  style: TextStyle(
                    color: stage.color,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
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
    if (stage == NgoRequestStage.rejected ||
        stage == NgoRequestStage.cancelled) {
      return Row(
        children: [
          Icon(stage.icon, color: stage.color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              stage == NgoRequestStage.rejected
                  ? 'Request rejected by the donor'
                  : 'Request cancelled',
              style: TextStyle(
                color: stage.color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }
    const steps = <NgoRequestStage>[
      NgoRequestStage.pending,
      NgoRequestStage.approved,
      NgoRequestStage.collected,
      NgoRequestStage.delivered,
    ];
    const labels = <String>['Requested', 'Approved', 'Collected', 'Delivered'];
    final current = steps.indexOf(stage);
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: i <= current
                      ? NgoColors.green
                      : const Color(0xFFE5E7EB),
                  child: Icon(
                    i < current || stage == NgoRequestStage.delivered
                        ? Icons.check
                        : Icons.circle,
                    size: i < current || stage == NgoRequestStage.delivered
                        ? 16
                        : 8,
                    color: i <= current ? Colors.white : Colors.black26,
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          i == current ? FontWeight.bold : FontWeight.normal,
                      color: i <= current ? Colors.black87 : Colors.black45,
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
        color: NgoColors.softAmber,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1E3B8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.health_and_safety_outlined, color: NgoColors.amber),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Food-safety guidance',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: NgoColors.amber,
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
                  const Text('•  '),
                  Expanded(
                    child: Text(line, style: const TextStyle(height: 1.35)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
