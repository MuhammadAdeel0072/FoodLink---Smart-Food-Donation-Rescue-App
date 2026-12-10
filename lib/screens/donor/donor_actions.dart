import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../add_donation_screen.dart';
import 'edit_donation_screen.dart';
import 'pickup_coordination_screen.dart';

/// Shared Donor action flows.
///
/// Every action still goes through [DonorState], which enforces the SRS
/// business rules; these helpers only add the confirmation dialogs and
/// the success / error feedback so all screens behave identically.

/// Asks for confirmation, signs out and returns to the welcome screen.
Future<void> confirmDonorLogout(BuildContext context, DonorState state) async {
  final confirmed = await showDonorConfirmDialog(
    context,
    title: DonorStrings.logoutTitle,
    message: DonorStrings.logoutMessage,
    confirmLabel: DonorStrings.logoutConfirm,
    cancelLabel: DonorStrings.logoutCancel,
    icon: Icons.logout_rounded,
  );
  if (!confirmed || !context.mounted) return;
  await state.auth.logout();
  if (!context.mounted) return;
  Navigator.popUntil(context, (route) => route.isFirst);
}

/// Opens the create-donation form and confirms success.
Future<void> openAddDonation(BuildContext context, DonorState state) async {
  final created = await Navigator.push<Object>(
    context,
    DonorPageRoute(builder: (_) => AddDonationScreen(state: state)),
  );
  if (!context.mounted) return;
  if (created == true) {
    showDonorSnack(context, DonorStrings.donationCreated);
  } else if (created == 'draft') {
    showDonorSnack(context, DonorStrings.draftSaved);
  }
}

/// Publishes a draft (§6.3 Draft → Available) and reports the outcome.
/// Only shows success after [DonorState.publishDonation] succeeds.
void publishDraft(BuildContext context, DonorState state, String donationId) {
  try {
    state.publishDonation(donationId);
    showDonorSnack(context, DonorStrings.draftPublished);
  } on ArgumentError catch (e) {
    showDonorSnack(context, '${e.message}', error: true);
  } on StateError catch (e) {
    showDonorSnack(context, e.message, error: true);
  }
}

/// Opens the edit form and confirms success.
Future<void> openEditDonation(
  BuildContext context,
  DonorState state,
  String donationId,
) async {
  final updated = await Navigator.push<bool>(
    context,
    DonorPageRoute(
      builder: (_) => EditDonationScreen(donationId: donationId, state: state),
    ),
  );
  if (updated == true && context.mounted) {
    showDonorSnack(context, DonorStrings.donationUpdated);
  }
}

/// Asks for a reason (SRS BR-13), then cancels a donation and its
/// pending requests.
Future<void> confirmCancelDonation(
  BuildContext context,
  DonorState state,
  DonationModel donation,
) async {
  final pending = state
      .requestsFor(donation.id)
      .where((r) => r.status == PickupRequestStatus.pending)
      .length;
  final reason = await showDonorReasonDialog(
    context,
    title: DonorStrings.cancelDonationTitle,
    message: DonorStrings.cancelDonationMessage(donation.foodName, pending),
    confirmLabel: DonorStrings.cancelDonationConfirm,
    cancelLabel: DonorStrings.cancelDonationKeep,
    fieldLabel: DonorStrings.cancelDonationReasonLabel,
    hint: DonorStrings.reasonHint,
    reasonRequired: true,
    missingReasonText: DonorStrings.reasonMissing,
    suggestions: DonorStrings.cancelDonationReasonSuggestions,
  );
  if (reason == null || !context.mounted) return;
  try {
    state.cancelDonation(donation.id, reason: reason);
    if (!context.mounted) return;
    showDonorSnack(context, DonorStrings.donationCancelled(donation.foodName));
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, '${e.message}', error: true);
  }
}

/// Explains why a pending request cannot be approved right now, or
/// returns null when approval is allowed. Mirrors the checks in
/// [DonorState.approveRequest] so the button can be disabled with a
/// reason instead of failing after the tap.
String? approvalBlockedReason(DonorState state, PickupRequestModel request) {
  if (request.status != PickupRequestStatus.pending) return null;
  final donation = state.donationRepository.getById(request.donationId);
  if (donation == null) {
    return DonorStrings.approvalBlockedMissingDonation;
  }
  final active = state.activeAllocations(donation.id);
  if (!donation.divisible && active.isNotEmpty) {
    return DonorStrings.approvalBlockedAlreadyApproved;
  }
  if (donation.status == DonationStatus.reserved && donation.divisible) {
    return DonorStrings.approvalBlockedFullyReserved;
  }
  if (!donation.status.isOpen) {
    return DonorStrings.approvalBlockedStatus(donation.status.label);
  }
  if (donation.isExpired) {
    return DonorStrings.approvalBlockedExpired;
  }
  if (active.any((r) => r.ngoId == request.ngoId)) {
    return DonorStrings.approvalBlockedSameNgo;
  }
  final requester = state.userById(request.ngoId);
  if (requester != null && state.ngoRequestBlockedReason(requester) != null) {
    return DonorStrings.approvalBlockedUnverified;
  }
  final remaining = state.remainingQuantity(donation);
  if (request.requestedQuantity > remaining) {
    return active.isEmpty
        ? DonorStrings.approvalBlockedQuantity
        : DonorStrings.approvalBlockedRemaining(
            DonorFormat.quantity(remaining, donation.unit),
          );
  }
  return null;
}

/// Approves immediately (used in the inbox, where the card already shows
/// all the request details) and confirms the result.
void approveRequestNow(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) {
  final donation = state.donationRepository.getById(request.donationId);
  try {
    state.approveRequest(request.id);
    showDonorSnack(
      context,
      donation != null && donation.divisible
          ? DonorStrings.requestApprovedSplit(
              request.ngoName,
              DonorFormat.quantity(request.requestedQuantity, request.unit),
            )
          : DonorStrings.requestApproved(request.ngoName),
    );
  } on StateError catch (e) {
    showDonorSnack(context, e.message, error: true);
  }
}

/// Confirms, then approves a request. For a divisible donation the
/// dialog says how much stays open to other NGOs (SRS FR-36).
Future<void> confirmApproveRequest(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final donation = state.donationRepository.getById(request.donationId);
  final foodName = donation?.foodName ?? request.donationName;
  final String message;
  if (donation != null && donation.divisible) {
    final after = state.remainingQuantity(donation) - request.requestedQuantity;
    message = DonorStrings.approveMessageSplit(
      DonorFormat.quantity(request.requestedQuantity, request.unit),
      foodName,
      request.ngoName,
      DonorFormat.quantity(after < 0 ? 0 : after, request.unit),
    );
  } else {
    message = DonorStrings.approveMessage(foodName, request.ngoName);
  }
  final confirmed = await showDonorConfirmDialog(
    context,
    title: DonorStrings.approveTitle,
    message: message,
    confirmLabel: DonorStrings.approveConfirm,
    cancelLabel: DonorStrings.approveCancel,
    icon: Icons.check_circle_outline,
  );
  if (!confirmed || !context.mounted) return;
  approveRequestNow(context, state, request);
}

/// Confirms, then rejects a request with an optional reason (SRS FR-17).
Future<void> confirmRejectRequest(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: DonorStrings.rejectTitle,
    message: DonorStrings.rejectMessage(request.ngoName, request.donationName),
    confirmLabel: DonorStrings.rejectConfirm,
    cancelLabel: DonorStrings.rejectCancel,
    fieldLabel: DonorStrings.rejectReasonLabel,
    hint: DonorStrings.reasonHint,
    reasonRequired: false,
    missingReasonText: DonorStrings.reasonMissing,
    suggestions: DonorStrings.rejectReasonSuggestions,
    icon: Icons.cancel_outlined,
  );
  if (reason == null || !context.mounted) return;
  try {
    state.rejectRequest(request.id, reason: reason);
    if (!context.mounted) return;
    showDonorSnack(context, DonorStrings.requestRejected(request.ngoName));
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, '${e.message}', error: true);
  }
}

/// Opens the pickup-coordination form for an approved request (SRS
/// FR-18) and confirms the result.
Future<void> openPickupCoordination(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final wasConfirmed = request.isPickupConfirmed;
  final saved = await Navigator.push<bool>(
    context,
    DonorPageRoute(
      builder: (_) =>
          PickupCoordinationScreen(requestId: request.id, state: state),
    ),
  );
  if (saved == true && context.mounted) {
    showDonorSnack(
      context,
      wasConfirmed
          ? DonorStrings.pickupUpdated(request.ngoName)
          : DonorStrings.pickupConfirmed(request.ngoName),
    );
  }
}

/// Asks for a reason, then cancels an approved pickup (SRS FR-45, BR-13).
Future<void> confirmCancelApprovedPickup(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: DonorStrings.cancelPickupTitle,
    message: DonorStrings.cancelPickupMessage(
      request.ngoName,
      request.donationName,
    ),
    confirmLabel: DonorStrings.cancelPickupConfirm,
    cancelLabel: DonorStrings.cancelPickupKeep,
    fieldLabel: DonorStrings.reasonRequiredLabel,
    hint: DonorStrings.reasonHint,
    reasonRequired: true,
    missingReasonText: DonorStrings.reasonMissing,
    suggestions: DonorStrings.cancelPickupReasonSuggestions,
    icon: Icons.event_busy_outlined,
  );
  if (reason == null || !context.mounted) return;
  try {
    state.cancelApprovedPickup(request.id, reason: reason);
    if (!context.mounted) return;
    showDonorSnack(context, DonorStrings.pickupCancelled(request.ngoName));
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, '${e.message}', error: true);
  }
}

/// Accepts a new pickup time proposed by the NGO (SRS FR-47).
void acceptReschedule(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) {
  try {
    state.respondToReschedule(request.id, accept: true);
    showDonorSnack(context, DonorStrings.rescheduleAccepted);
  } on StateError catch (e) {
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    showDonorSnack(context, '${e.message}', error: true);
  }
}

/// Declines a proposed pickup time with an optional reason (SRS FR-47).
Future<void> confirmDeclineReschedule(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: DonorStrings.rescheduleDeclineTitle,
    message: DonorStrings.rescheduleDeclineMessage(request.ngoName),
    confirmLabel: DonorStrings.rescheduleDecline,
    cancelLabel: DonorStrings.rescheduleKeep,
    fieldLabel: DonorStrings.rescheduleDeclineReasonLabel,
    hint: DonorStrings.reasonHint,
    reasonRequired: false,
    missingReasonText: DonorStrings.reasonMissing,
    icon: Icons.event_busy_outlined,
  );
  if (reason == null || !context.mounted) return;
  try {
    state.respondToReschedule(request.id, accept: false, reason: reason);
    if (!context.mounted) return;
    showDonorSnack(context, DonorStrings.rescheduleDeclined);
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, '${e.message}', error: true);
  }
}

/// Reports a no-show after the scheduled pickup time (SRS FR-46).
/// FR-44 fallback (DEC-03): the donor confirms the handover in the app,
/// with a reason, when the NGO cannot use the pickup code.
Future<void> confirmHandoverWithoutCode(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: DonorStrings.handoverFallbackTitle,
    message: DonorStrings.handoverFallbackMessage,
    confirmLabel: DonorStrings.handoverFallbackConfirm,
    cancelLabel: DonorStrings.rescheduleKeep,
    fieldLabel: DonorStrings.handoverFallbackLabel,
    reasonRequired: true,
    missingReasonText: DonorStrings.reasonMissing,
    destructive: false,
    icon: Icons.how_to_reg_outlined,
  );
  if (reason == null || !context.mounted) return;
  try {
    state.confirmHandoverWithoutCode(request.id, reason: reason);
    if (!context.mounted) return;
    showDonorSnack(context, DonorStrings.handoverConfirmed);
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, '${e.message}', error: true);
  }
}

Future<void> confirmReportNoShow(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final notes = await showDonorReasonDialog(
    context,
    title: DonorStrings.noShowTitle,
    message: DonorStrings.noShowMessage(request.ngoName),
    confirmLabel: DonorStrings.noShowConfirm,
    cancelLabel: DonorStrings.rescheduleKeep,
    fieldLabel: DonorStrings.noShowNotesLabel,
    reasonRequired: false,
    missingReasonText: DonorStrings.reasonMissing,
    icon: Icons.person_off_outlined,
  );
  if (notes == null || !context.mounted) return;
  try {
    state.reportNoShow(request.id, notes: notes);
    if (!context.mounted) return;
    showDonorSnack(context, DonorStrings.noShowReported);
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, '${e.message}', error: true);
  }
}
