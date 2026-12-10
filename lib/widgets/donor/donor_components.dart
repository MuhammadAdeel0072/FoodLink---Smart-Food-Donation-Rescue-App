import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';

// ---------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------

/// Centres donor content and caps its width on large screens, so cards
/// never stretch across a tablet or desktop window.
class DonorBody extends StatelessWidget {
  const DonorBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DonorSpace.maxContentWidth),
        child: child,
      ),
    );
  }
}

/// Pinned bottom action area (primary form / decision buttons).
class DonorBottomBar extends StatelessWidget {
  const DonorBottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: DonorColors.surface,
        border: Border(top: BorderSide(color: DonorColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            DonorSpace.page,
            DonorSpace.md,
            DonorSpace.page,
            DonorSpace.md,
          ),
          // heightFactor: 1 keeps the bar as tall as its content; a plain
          // Align would expand to fill the whole bottom slot.
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: DonorSpace.maxContentWidth,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// White rounded card with a hairline border and soft shadow.
class DonorCard extends StatelessWidget {
  const DonorCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(DonorSpace.lg),
    this.onTap,
    this.color = DonorColors.surface,
    this.borderColor = DonorColors.line,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;
  final Color borderColor;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(DonorRadius.card);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow ? DonorShadows.card : null,
      ),
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Section title with optional subtitle and a trailing text action.
class DonorSectionHeader extends StatelessWidget {
  const DonorSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.badge,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(title, style: theme.titleLarge)),
                    if (badge != null && badge! > 0) ...[
                      const SizedBox(width: DonorSpace.sm),
                      DonorCountBadge(count: badge!),
                    ],
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: theme.bodySmall),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: theme.labelLarge?.copyWith(fontSize: 14),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// Small rounded count used beside titles and in quick actions.
class DonorCountBadge extends StatelessWidget {
  const DonorCountBadge({
    super.key,
    required this.count,
    this.color = DonorColors.accent,
    this.textColor = DonorColors.deep,
  });

  final int count;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(DonorRadius.pill),
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Status
// ---------------------------------------------------------------------

/// Colour, icon and plain-language meaning for each status. Every status
/// has a text label and an icon, so colour is never the only signal.
class DonorStatusStyle {
  const DonorStatusStyle({
    required this.label,
    required this.foreground,
    required this.background,
    required this.icon,
    required this.description,
  });

  final String label;
  final Color foreground;
  final Color background;
  final IconData icon;
  final String description;

  static DonorStatusStyle donation(DonationStatus status) {
    switch (status) {
      case DonationStatus.draft:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.neutral,
          background: DonorColors.neutralSoft,
          icon: Icons.edit_note_outlined,
          description: 'Saved but not published. NGOs cannot see it yet.',
        );
      case DonationStatus.available:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.primary,
          background: DonorColors.primarySoft,
          icon: Icons.storefront_outlined,
          description: 'Listed and visible to NGOs.',
        );
      case DonationStatus.partiallyReserved:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.info,
          background: DonorColors.infoSoft,
          icon: Icons.bookmark_add_outlined,
          description: 'Part is reserved; the rest is still open to NGOs.',
        );
      case DonationStatus.partiallyCollected:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.violet,
          background: DonorColors.violetSoft,
          icon: Icons.local_shipping_outlined,
          description: 'Part has been collected; more pickups are open.',
        );
      case DonationStatus.reserved:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.info,
          background: DonorColors.infoSoft,
          icon: Icons.bookmark_added_outlined,
          description: 'Reserved for the NGO you approved.',
        );
      case DonationStatus.collected:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.violet,
          background: DonorColors.violetSoft,
          icon: Icons.local_shipping_outlined,
          description: 'The NGO has collected the food.',
        );
      case DonationStatus.completed:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.teal,
          background: DonorColors.tealSoft,
          icon: Icons.volunteer_activism_outlined,
          description: 'Delivered to people in need.',
        );
      case DonationStatus.expired:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.warning,
          background: DonorColors.warningSoft,
          icon: Icons.timer_off_outlined,
          description: 'Passed its safe-use deadline before collection.',
        );
      case DonationStatus.cancelled:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.danger,
          background: DonorColors.dangerSoft,
          icon: Icons.block_outlined,
          description: 'You cancelled this donation.',
        );
      case DonationStatus.underReview:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.accentInk,
          background: DonorColors.accentSoft,
          icon: Icons.visibility_off_outlined,
          description: 'Hidden from NGOs while an administrator reviews it.',
        );
    }
  }

  static DonorStatusStyle request(PickupRequestStatus status) {
    switch (status) {
      case PickupRequestStatus.pending:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.accentInk,
          background: DonorColors.accentSoft,
          icon: Icons.schedule,
          description: 'Waiting for your decision.',
        );
      case PickupRequestStatus.approved:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.primary,
          background: DonorColors.primarySoft,
          icon: Icons.check_circle_outline,
          description: 'Approved. Confirm the pickup time and instructions.',
        );
      case PickupRequestStatus.scheduled:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.primary,
          background: DonorColors.primarySoft,
          icon: Icons.event_available_outlined,
          description: 'Pickup confirmed. Share the pickup code at handover.',
        );
      case PickupRequestStatus.collected:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.violet,
          background: DonorColors.violetSoft,
          icon: Icons.local_shipping_outlined,
          description: 'The NGO collected the food.',
        );
      case PickupRequestStatus.delivered:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.teal,
          background: DonorColors.tealSoft,
          icon: Icons.volunteer_activism_outlined,
          description: 'The NGO recorded the distribution.',
        );
      case PickupRequestStatus.expired:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.warning,
          background: DonorColors.warningSoft,
          icon: Icons.timer_off_outlined,
          description: 'Closed at the safe-use deadline.',
        );
      case PickupRequestStatus.noShow:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.warning,
          background: DonorColors.warningSoft,
          icon: Icons.event_busy_outlined,
          description: 'The pickup was missed. Reschedule or cancel it.',
        );
      case PickupRequestStatus.disputed:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.warning,
          background: DonorColors.warningSoft,
          icon: Icons.report_gmailerrorred,
          description: 'An issue was reported. An administrator will decide.',
        );
      case PickupRequestStatus.rejected:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.danger,
          background: DonorColors.dangerSoft,
          icon: Icons.cancel_outlined,
          description: 'You declined this request.',
        );
      case PickupRequestStatus.cancelled:
        return DonorStatusStyle(
          label: status.label,
          foreground: DonorColors.neutral,
          background: DonorColors.neutralSoft,
          icon: Icons.do_not_disturb_on_outlined,
          description: 'This request was withdrawn or closed.',
        );
    }
  }
}

/// Pill-shaped status label with icon.
class DonorStatusChip extends StatelessWidget {
  const DonorStatusChip({super.key, required this.style, this.dense = false});

  factory DonorStatusChip.donation(
    DonationStatus status, {
    bool dense = false,
  }) => DonorStatusChip(style: DonorStatusStyle.donation(status), dense: dense);

  factory DonorStatusChip.request(
    PickupRequestStatus status, {
    bool dense = false,
  }) => DonorStatusChip(style: DonorStatusStyle.request(status), dense: dense);

  final DonorStatusStyle style;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Status: ${style.label}',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: dense ? 8 : 10,
          vertical: dense ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: style.background,
          borderRadius: BorderRadius.circular(DonorRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(style.icon, size: dense ? 13 : 15, color: style.foreground),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                style.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: style.foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: dense ? 11.5 : 12.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Deadline
// ---------------------------------------------------------------------

enum DeadlineUrgency { onTrack, soon, urgent, expired, closed }

/// Safe-use deadline summary derived from a donation's own data.
///
/// - On track: 6 hours or more left
/// - Pick up soon: 2 – 6 hours left
/// - Urgent: under 2 hours left
/// - Expired: past the deadline (hidden from NGOs)
/// - Closed: collected, delivered, cancelled or removed
class DeadlineInfo {
  const DeadlineInfo._({
    required this.urgency,
    required this.remaining,
    required this.fraction,
  });

  factory DeadlineInfo.of(DonationModel donation, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final closed =
        donation.status == DonationStatus.collected ||
        donation.status == DonationStatus.completed ||
        donation.status == DonationStatus.cancelled ||
        donation.status == DonationStatus.expired ||
        donation.status == DonationStatus.draft;
    final remaining = donation.safeUseDeadline.difference(current);
    final total = donation.safeUseDeadline.difference(donation.createdAt);
    final fraction = total.inSeconds <= 0
        ? 0.0
        : (remaining.inSeconds / total.inSeconds).clamp(0.0, 1.0);
    DeadlineUrgency urgency;
    if (closed) {
      urgency = DeadlineUrgency.closed;
    } else if (!remaining.isNegative && remaining.inSeconds > 0) {
      if (remaining.inHours >= 6) {
        urgency = DeadlineUrgency.onTrack;
      } else if (remaining.inHours >= 2) {
        urgency = DeadlineUrgency.soon;
      } else {
        urgency = DeadlineUrgency.urgent;
      }
    } else {
      urgency = DeadlineUrgency.expired;
    }
    return DeadlineInfo._(
      urgency: urgency,
      remaining: remaining,
      fraction: urgency == DeadlineUrgency.closed ? 1 : fraction.toDouble(),
    );
  }

  final DeadlineUrgency urgency;
  final Duration remaining;
  final double fraction;

  String get label {
    switch (urgency) {
      case DeadlineUrgency.onTrack:
        return 'On track';
      case DeadlineUrgency.soon:
        return 'Pick up soon';
      case DeadlineUrgency.urgent:
        return 'Urgent pickup';
      case DeadlineUrgency.expired:
        return 'Expired';
      case DeadlineUrgency.closed:
        return 'Closed';
    }
  }

  /// "19h left", "Expired" or "Closed".
  String get leftText {
    switch (urgency) {
      case DeadlineUrgency.expired:
        return 'Expired';
      case DeadlineUrgency.closed:
        return 'Closed';
      default:
        return '${DonorFormat.shortDuration(remaining)} left';
    }
  }

  Color get color {
    switch (urgency) {
      case DeadlineUrgency.onTrack:
        return DonorColors.primary;
      case DeadlineUrgency.soon:
        return DonorColors.warning;
      case DeadlineUrgency.urgent:
      case DeadlineUrgency.expired:
        return DonorColors.danger;
      case DeadlineUrgency.closed:
        return DonorColors.neutral;
    }
  }

  Color get softColor {
    switch (urgency) {
      case DeadlineUrgency.onTrack:
        return DonorColors.primarySoft;
      case DeadlineUrgency.soon:
        return DonorColors.warningSoft;
      case DeadlineUrgency.urgent:
      case DeadlineUrgency.expired:
        return DonorColors.dangerSoft;
      case DeadlineUrgency.closed:
        return DonorColors.neutralSoft;
    }
  }
}

/// Circular indicator showing how much safe-use time is left.
///
/// The arc animates in once when first shown. The centre shows the
/// remaining time, a check for closed donations, or "!" when expired.
class DeadlineRing extends StatelessWidget {
  const DeadlineRing({super.key, required this.donation, this.size = 54});

  final DonationModel donation;
  final double size;

  @override
  Widget build(BuildContext context) {
    final info = DeadlineInfo.of(donation);
    final Widget centre;
    switch (info.urgency) {
      case DeadlineUrgency.closed:
        centre = Icon(
          donation.status == DonationStatus.cancelled ||
                  donation.status == DonationStatus.expired
              ? Icons.close_rounded
              : Icons.check_rounded,
          color: info.color,
          size: size * 0.42,
        );
      case DeadlineUrgency.expired:
        centre = Icon(
          Icons.priority_high_rounded,
          color: info.color,
          size: size * 0.42,
        );
      default:
        centre = Text(
          DonorFormat.shortDuration(info.remaining),
          style: TextStyle(
            color: info.color,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.3,
            letterSpacing: -0.3,
          ),
        );
    }
    return Semantics(
      label: 'Safe-use deadline: ${info.leftText}, ${info.label}',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: info.fraction),
          duration: DonorMotion.duration(context, DonorMotion.progress),
          curve: DonorMotion.standardCurve,
          builder: (context, value, child) => CustomPaint(
            painter: _RingPainter(
              fraction: value,
              color: info.color,
              track: info.softColor,
              stroke: size * 0.09,
            ),
            child: child,
          ),
          child: Center(child: centre),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.stroke,
  });

  final double fraction;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inset = rect.deflate(stroke / 2);
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(inset, 0, math.pi * 2, false, trackPaint);
    if (fraction <= 0) return;
    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(
      inset,
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color;
}

/// Compact "19h left · On track" pill.
class DeadlinePill extends StatelessWidget {
  const DeadlinePill({super.key, required this.donation});

  final DonationModel donation;

  @override
  Widget build(BuildContext context) {
    final info = DeadlineInfo.of(donation);
    final text = info.urgency == DeadlineUrgency.closed
        ? donation.status.label
        : info.urgency == DeadlineUrgency.expired
        ? 'Expired'
        : '${info.leftText} · ${info.label}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: info.softColor,
        borderRadius: BorderRadius.circular(DonorRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: 14, color: info.color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: info.color,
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

// ---------------------------------------------------------------------
// Category
// ---------------------------------------------------------------------

class DonorCategory {
  DonorCategory._();

  static IconData icon(String category) {
    switch (category) {
      case 'Cooked Food':
        return Icons.rice_bowl_outlined;
      case 'Bakery':
        return Icons.bakery_dining_outlined;
      case 'Fruits':
        return Icons.spa_outlined;
      case 'Vegetables':
        return Icons.eco_outlined;
      case 'Dairy':
        return Icons.icecream_outlined;
      case 'Beverages':
        return Icons.local_cafe_outlined;
      case 'Packaged Food':
        return Icons.inventory_2_outlined;
      default:
        return Icons.fastfood_outlined;
    }
  }

  /// (foreground, background) tint per category.
  static (Color, Color) tint(String category) {
    switch (category) {
      case 'Cooked Food':
        return (const Color(0xFFB45309), const Color(0xFFFDF0DE));
      case 'Bakery':
        return (const Color(0xFF9A5B13), const Color(0xFFF8EBD9));
      case 'Fruits':
        return (const Color(0xFFBE185D), const Color(0xFFFCE8F1));
      case 'Vegetables':
        return (DonorColors.primary, DonorColors.primarySoft);
      case 'Dairy':
        return (DonorColors.info, DonorColors.infoSoft);
      case 'Beverages':
        return (const Color(0xFF7C4A2D), const Color(0xFFF3E9E2));
      case 'Packaged Food':
        return (DonorColors.violet, DonorColors.violetSoft);
      default:
        return (DonorColors.neutral, DonorColors.neutralSoft);
    }
  }
}

/// Rounded tile with the category icon.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.size = 44});

  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = DonorCategory.tint(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(DonorCategory.icon(category), color: fg, size: size * 0.52),
    );
  }
}

/// Circular avatar with initials (NGOs and the donor).
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.name,
    this.size = 44,
    this.background = DonorColors.primarySoft,
    this.foreground = DonorColors.primaryDark,
  });

  final String name;
  final double size;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Text(
        DonorFormat.initials(name),
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Information blocks
// ---------------------------------------------------------------------

/// Label / value row with a leading icon, for details screens.
class DonorInfoRow extends StatelessWidget {
  const DonorInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          if (trailing != null) ...[
            const SizedBox(width: DonorSpace.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Small icon + text line used inside cards.
class DonorMetaLine extends StatelessWidget {
  const DonorMetaLine({
    super.key,
    required this.icon,
    required this.text,
    this.color = DonorColors.muted,
    this.bold = false,
  });

  final IconData icon;
  final String text;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: bold ? DonorColors.ink : DonorColors.muted,
                fontSize: 13,
                height: 1.35,
                fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum DonorTone { info, success, warning, danger, neutral }

/// Inline banner for guidance, warnings and locked-action explanations.
class DonorNotice extends StatelessWidget {
  const DonorNotice({
    super.key,
    required this.message,
    this.title,
    this.icon,
    this.tone = DonorTone.info,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? title;
  final IconData? icon;
  final DonorTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  (Color, Color, IconData) get _palette {
    switch (tone) {
      case DonorTone.info:
        return (
          DonorColors.primaryDark,
          DonorColors.primarySoft,
          Icons.info_outline,
        );
      case DonorTone.success:
        return (
          DonorColors.primary,
          DonorColors.primarySoft,
          Icons.check_circle_outline,
        );
      case DonorTone.warning:
        return (
          DonorColors.accentInk,
          DonorColors.accentSoft,
          Icons.warning_amber_rounded,
        );
      case DonorTone.danger:
        return (
          DonorColors.danger,
          DonorColors.dangerSoft,
          Icons.error_outline,
        );
      case DonorTone.neutral:
        return (
          DonorColors.neutral,
          DonorColors.surfaceAlt,
          Icons.lock_outline,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (fg, bg, defaultIcon) = _palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DonorRadius.inner),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? defaultIcon, color: fg, size: 20),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(
                    color: tone == DonorTone.neutral ? DonorColors.muted : fg,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                if (actionLabel != null && onAction != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: fg,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 40),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(child: Text(actionLabel!)),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_forward_rounded, size: 18),
                        ],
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

/// The standard food-safety reminder shown on donor screens.
class FoodSafetyNote extends StatelessWidget {
  const FoodSafetyNote({super.key});

  @override
  Widget build(BuildContext context) {
    return const DonorNotice(
      tone: DonorTone.warning,
      icon: Icons.health_and_safety_outlined,
      title: 'Food-safety reminder',
      message:
          'FoodLink does not certify food safety. Only share food you '
          'believe is safe to eat, and keep the details accurate.',
    );
  }
}

// ---------------------------------------------------------------------
// Statistics
// ---------------------------------------------------------------------

/// Tappable statistic tile for the dashboard.
class DonorStatCard extends StatelessWidget {
  const DonorStatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.color = DonorColors.primary,
    this.background = DonorColors.primarySoft,
    this.onTap,
  });

  final IconData icon;
  final int value;
  final String label;
  final Color color;
  final Color background;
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
                color: background,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 12),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value.toDouble()),
              duration: DonorMotion.duration(context, DonorMotion.count),
              curve: DonorMotion.standardCurve,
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

// ---------------------------------------------------------------------
// Progress
// ---------------------------------------------------------------------

/// Where a donation is in its journey, as a segmented bar plus the
/// current step and what happens next.
class DonationProgress extends StatelessWidget {
  const DonationProgress({super.key, required this.status});

  final DonationStatus status;

  static const _flow = [
    DonationStatus.available,
    DonationStatus.reserved,
    DonationStatus.collected,
    DonationStatus.completed,
  ];

  /// Step of a status in [_flow]; partial statuses share the step of
  /// the full one. -1 when the status is off the normal flow.
  static int _step(DonationStatus status) {
    switch (status) {
      case DonationStatus.partiallyReserved:
        return 1;
      case DonationStatus.partiallyCollected:
        return 2;
      default:
        return _flow.indexOf(status);
    }
  }

  static String _next(DonationStatus status) {
    switch (status) {
      case DonationStatus.available:
        return 'Next: review NGO requests and approve one.';
      case DonationStatus.partiallyReserved:
        return 'Next: the approved NGOs collect; the rest stays open.';
      case DonationStatus.reserved:
        return 'Next: the approved NGO collects the food.';
      case DonationStatus.partiallyCollected:
        return 'Next: the remaining pickups are collected.';
      case DonationStatus.collected:
        return 'Next: the NGO confirms delivery.';
      case DonationStatus.completed:
        return 'Completed — thank you for donating!';
      case DonationStatus.draft:
      case DonationStatus.expired:
      case DonationStatus.cancelled:
      case DonationStatus.underReview:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = _step(status);
    final style = DonorStatusStyle.donation(status);
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Step ${index + 1} of ${_flow.length} · ${style.label}',
                style: theme.titleSmall,
              ),
            ),
            Icon(style.icon, size: 18, color: style.foreground),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < _flow.length; i++) ...[
              Expanded(
                child: AnimatedContainer(
                  duration: DonorMotion.duration(context, DonorMotion.emphasis),
                  height: 6,
                  decoration: BoxDecoration(
                    color: i <= index
                        ? DonorColors.secondary
                        : DonorColors.line,
                    borderRadius: BorderRadius.circular(DonorRadius.pill),
                  ),
                ),
              ),
              if (i < _flow.length - 1) const SizedBox(width: 4),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Text(_next(status), style: theme.bodySmall),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Empty state
// ---------------------------------------------------------------------

class DonorEmptyState extends StatelessWidget {
  const DonorEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: DonorColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 32, color: DonorColors.primary),
          ),
          const SizedBox(height: DonorSpace.lg),
          Text(title, textAlign: TextAlign.center, style: theme.titleMedium),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.bodyMedium?.copyWith(color: DonorColors.muted),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: DonorSpace.lg),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Dialog
// ---------------------------------------------------------------------

/// Donor confirmation dialog. Returns true when the user confirms.
///
/// The confirm button is full-width and on top; the dismiss action sits
/// below it so both remain readable on the narrowest phones.
Future<bool> showDonorConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Not now',
  bool destructive = false,
  IconData? icon,
}) async {
  final color = destructive ? DonorColors.danger : DonorColors.primary;
  final soft = destructive ? DonorColors.dangerSoft : DonorColors.primarySoft;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext).textTheme;
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: soft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      icon ??
                          (destructive
                              ? Icons.warning_amber_rounded
                              : Icons.help_outline),
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                Text(title, style: theme.titleLarge),
                const SizedBox(height: DonorSpace.sm),
                Text(
                  message,
                  style: theme.bodyMedium?.copyWith(color: DonorColors.muted),
                ),
                const SizedBox(height: DonorSpace.xxl),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: color),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(confirmLabel),
                ),
                const SizedBox(height: DonorSpace.xs),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: DonorColors.muted,
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(cancelLabel),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return result ?? false;
}

/// Shows a themed snack bar, replacing any one already visible.
void showDonorSnack(
  BuildContext context,
  String message, {
  bool error = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: error ? DonorColors.danger : null,
      content: Row(
        children: [
          Icon(
            error ? Icons.error_outline : Icons.check_circle_outline,
            color: error ? Colors.white : DonorColors.secondary,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------
// Reason capture (SRS BR-13, FR-17, FR-45)
// ---------------------------------------------------------------------

/// Asks for a decision with a reason. Returns the trimmed reason when the
/// user confirms (possibly empty when [reasonRequired] is false), or null
/// when they dismiss. Tapping a suggestion fills the field; the text can
/// still be edited.
Future<String?> showDonorReasonDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
  required String fieldLabel,
  required bool reasonRequired,
  required String missingReasonText,
  List<String> suggestions = const [],
  String? hint,
  bool destructive = true,
  IconData? icon,
  int maxLength = 300,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      fieldLabel: fieldLabel,
      reasonRequired: reasonRequired,
      missingReasonText: missingReasonText,
      suggestions: suggestions,
      hint: hint,
      destructive: destructive,
      icon: icon,
      maxLength: maxLength,
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.fieldLabel,
    required this.reasonRequired,
    required this.missingReasonText,
    required this.suggestions,
    required this.hint,
    required this.destructive,
    required this.icon,
    required this.maxLength,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final String fieldLabel;
  final bool reasonRequired;
  final String missingReasonText;
  final List<String> suggestions;
  final String? hint;
  final bool destructive;
  final IconData? icon;
  final int maxLength;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final reason = _controller.text.trim();
    if (widget.reasonRequired && reason.isEmpty) {
      setState(() => _error = widget.missingReasonText);
      return;
    }
    Navigator.pop(context, reason);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final color = widget.destructive ? DonorColors.danger : DonorColors.primary;
    final soft = widget.destructive
        ? DonorColors.dangerSoft
        : DonorColors.primarySoft;
    // The content scrolls while the two actions stay pinned at the
    // bottom, so they are reachable on short screens and with the
    // keyboard open.
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: soft,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            widget.icon ?? Icons.warning_amber_rounded,
                            color: color,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: Text(widget.title, style: theme.titleLarge),
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.md),
                    Text(
                      widget.message,
                      style: theme.bodyMedium?.copyWith(
                        color: DonorColors.muted,
                      ),
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    if (widget.suggestions.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in widget.suggestions)
                            ActionChip(
                              label: Text(s),
                              onPressed: () => setState(() {
                                _controller.text = s;
                                _controller.selection = TextSelection.collapsed(
                                  offset: s.length,
                                );
                                _error = null;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: DonorSpace.md),
                    ],
                    TextField(
                      controller: _controller,
                      maxLines: 3,
                      minLines: 1,
                      maxLength: widget.maxLength,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      decoration: InputDecoration(
                        labelText: widget.fieldLabel,
                        hintText: widget.hint,
                        errorText: _error,
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, DonorSpace.sm, 24, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: DonorColors.muted,
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        widget.cancelLabel,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  const SizedBox(width: DonorSpace.sm),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: color,
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: _confirm,
                      child: Text(
                        widget.confirmLabel,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Page transition
// ---------------------------------------------------------------------

/// Donor page route: a short fade with a slight upward slide
/// ([DonorMotion.standard]). Under reduced motion the page appears
/// immediately.
class DonorPageRoute<T> extends PageRouteBuilder<T> {
  DonorPageRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: DonorMotion.standard,
        reverseTransitionDuration: DonorMotion.fast,
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: (context, animation, _, child) {
          if (DonorMotion.reduceMotion(context)) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: DonorMotion.standardCurve,
            reverseCurve: Curves.easeIn,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.04),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      );
}
