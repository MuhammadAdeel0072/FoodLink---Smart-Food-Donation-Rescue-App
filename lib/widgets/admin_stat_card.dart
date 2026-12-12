import 'package:flutter/material.dart';

import '../core/theme/donor_theme.dart';
import '../widgets/donor/donor_components.dart';

/// Reusable tappable stat card for the admin screens, in the Donor
/// "Warm Rescue" language: a tinted icon tile, a large bold value and
/// a small muted label on a white card with a hairline border.
///
/// When [onTap] is given the whole card is tappable (InkWell with the
/// Donor theme's InkSparkle feedback). Numeric values count up
/// briefly when first shown, matching [DonorStatCard].
class AdminStatCard extends StatelessWidget {
  const AdminStatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.subtitle,
    this.onTap,
    this.color = DonorColors.primary,
    this.background = DonorColors.primarySoft,
  });

  final IconData icon;
  final String value;
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Icon and tile tint; defaults to the Donor primary.
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final numeric = int.tryParse(value);
    return DonorCard(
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
          if (numeric != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: numeric.toDouble()),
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
            )
          else
            Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                height: 1,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: DonorColors.ink,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 1.3,
              color: DonorColors.muted,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                height: 1.3,
                color: DonorColors.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
