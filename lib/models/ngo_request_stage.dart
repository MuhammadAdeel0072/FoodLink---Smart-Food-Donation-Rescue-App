import 'package:flutter/material.dart';

/// Where an NGO's pickup request stands in the full rescue workflow
/// (SRS FR-15 – FR-18).
///
/// [PickupRequestStatus] only covers the donor's decision (Pending /
/// Approved / Rejected / Cancelled). Collection and delivery are
/// recorded on the donation ([DonationStatus.collected] /
/// [DonationStatus.delivered]), so an approved request's stage is
/// derived from its donation — see `DonorState.requestStage`. This
/// keeps one source of truth and leaves the request enum (used by the
/// Donor and Admin modules) unchanged.
enum NgoRequestStage {
  pending,
  approved,
  collected,
  delivered,
  rejected,
  cancelled,

  /// The request lapsed at the donation's safe-use deadline (SRS FR-48).
  /// Stored as a cancelled request with an expiry marker until DEC-12.
  expired,

  /// The NGO refused the food at collection (SRS FR-49).
  notCollected,
}

extension NgoRequestStageX on NgoRequestStage {
  String get label {
    switch (this) {
      case NgoRequestStage.pending:
        return 'Pending';
      case NgoRequestStage.approved:
        return 'Approved';
      case NgoRequestStage.collected:
        return 'Collected';
      case NgoRequestStage.delivered:
        return 'Delivered';
      case NgoRequestStage.rejected:
        return 'Rejected';
      case NgoRequestStage.cancelled:
        return 'Cancelled';
      case NgoRequestStage.expired:
        return 'Expired';
      case NgoRequestStage.notCollected:
        return 'Not collected';
    }
  }

  /// Colours match the existing donation / request [StatusChip]s.
  Color get color {
    switch (this) {
      case NgoRequestStage.pending:
        return const Color(0xFF8A6D00);
      case NgoRequestStage.approved:
        return const Color(0xFF16845B);
      case NgoRequestStage.collected:
        return const Color(0xFF6D28D9);
      case NgoRequestStage.delivered:
        return const Color(0xFF047857);
      case NgoRequestStage.rejected:
        return const Color(0xFFB91C1C);
      case NgoRequestStage.cancelled:
      case NgoRequestStage.expired:
        return const Color(0xFF6B7280);
      case NgoRequestStage.notCollected:
        return const Color(0xFFB91C1C);
    }
  }

  IconData get icon {
    switch (this) {
      case NgoRequestStage.pending:
        return Icons.hourglass_top;
      case NgoRequestStage.approved:
        return Icons.check_circle_outline;
      case NgoRequestStage.collected:
        return Icons.local_shipping_outlined;
      case NgoRequestStage.delivered:
        return Icons.task_alt;
      case NgoRequestStage.rejected:
        return Icons.block;
      case NgoRequestStage.cancelled:
        return Icons.cancel_outlined;
      case NgoRequestStage.expired:
        return Icons.timer_off_outlined;
      case NgoRequestStage.notCollected:
        return Icons.report_gmailerrorred_outlined;
    }
  }

  /// Still in progress: pending, approved or collected.
  bool get isActive =>
      this == NgoRequestStage.pending ||
      this == NgoRequestStage.approved ||
      this == NgoRequestStage.collected;

  /// Final: delivered, rejected, cancelled, expired or not collected.
  bool get isFinal => !isActive;
}
