import 'package:flutter/material.dart';

import '../models/donation_model.dart';
import '../models/pickup_request_model.dart';

Color _donationColor(DonationStatus status) {
  switch (status) {
    case DonationStatus.available:
      return const Color(0xFF16845B);
    case DonationStatus.requested:
      return const Color(0xFF8A6D00);
    case DonationStatus.reserved:
      return const Color(0xFF1D4ED8);
    case DonationStatus.collected:
      return const Color(0xFF6D28D9);
    case DonationStatus.delivered:
      return const Color(0xFF047857);
    case DonationStatus.cancelled:
      return const Color(0xFFB91C1C);
    case DonationStatus.removed:
      return const Color(0xFF6B7280);
  }
}

Color _requestColor(PickupRequestStatus status) {
  switch (status) {
    case PickupRequestStatus.pending:
      return const Color(0xFF8A6D00);
    case PickupRequestStatus.approved:
      return const Color(0xFF16845B);
    case PickupRequestStatus.rejected:
      return const Color(0xFFB91C1C);
    case PickupRequestStatus.cancelled:
      return const Color(0xFF6B7280);
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  factory StatusChip.donation(DonationStatus status) {
    return StatusChip(label: status.label, color: _donationColor(status));
  }

  factory StatusChip.request(PickupRequestStatus status) {
    return StatusChip(label: status.label, color: _requestColor(status));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }
}
