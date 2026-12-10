import 'package:flutter/material.dart';

/// Where an NGO's pickup request stands in the full rescue workflow
/// (SRS FR-15 – FR-18).
///
/// Since decision DEC-12 the stage follows the stored §6.2 request status
/// (see `DonorState.requestStage`); it adds "Not collected" for a pickup
/// refused at collection (FR-49), which is stored as Cancelled.
enum NgoRequestStage {
  pending,
  approved,
  scheduled,
  collected,
  delivered,
  rejected,
  cancelled,

  /// The request lapsed at the donation's safe-use deadline (SRS FR-48).
  /// Stored as a cancelled request with an expiry marker until DEC-12.
  expired,

  /// The NGO refused the food at collection (SRS FR-49).
  notCollected,

  /// §6.2 No-show: the scheduled pickup was missed and reported.
  noShow,

  /// §6.2 Disputed: an unresolved transaction issue is open.
  disputed,
}

extension NgoRequestStageX on NgoRequestStage {
  String get label {
    switch (this) {
      case NgoRequestStage.pending:
        return 'Pending';
      case NgoRequestStage.approved:
        return 'Approved';
      case NgoRequestStage.scheduled:
        return 'Scheduled';
      case NgoRequestStage.noShow:
        return 'No-show';
      case NgoRequestStage.disputed:
        return 'Disputed';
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
      case NgoRequestStage.scheduled:
        return const Color(0xFF16845B);
      case NgoRequestStage.noShow:
      case NgoRequestStage.disputed:
        return const Color(0xFFB45309);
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
      case NgoRequestStage.scheduled:
        return Icons.event_available_outlined;
      case NgoRequestStage.noShow:
        return Icons.event_busy_outlined;
      case NgoRequestStage.disputed:
        return Icons.report_gmailerrorred;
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

  /// Still in progress: pending, approved, scheduled, collected, no-show
  /// or disputed (a dispute stays visible until resolved, §6.4).
  bool get isActive =>
      this == NgoRequestStage.pending ||
      this == NgoRequestStage.approved ||
      this == NgoRequestStage.scheduled ||
      this == NgoRequestStage.collected ||
      this == NgoRequestStage.noShow ||
      this == NgoRequestStage.disputed;

  /// Final: delivered, rejected, cancelled, expired or not collected.
  bool get isFinal => !isActive;
}
