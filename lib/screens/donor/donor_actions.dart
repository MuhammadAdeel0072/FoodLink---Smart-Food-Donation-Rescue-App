import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../add_donation_screen.dart';
import 'edit_donation_screen.dart';

/// Shared Donor action flows.
///
/// Every action still goes through [DonorState], which enforces the SRS
/// business rules; these helpers only add the confirmation dialogs and
/// the success / error feedback so all screens behave identically.

/// Asks for confirmation, signs out and returns to the welcome screen.
Future<void> confirmDonorLogout(BuildContext context, DonorState state) async {
  final confirmed = await showDonorConfirmDialog(
    context,
    title: 'Log out?',
    message: 'You will be signed out of your donor account.',
    confirmLabel: 'Log Out',
    cancelLabel: 'Stay signed in',
    icon: Icons.logout_rounded,
  );
  if (!confirmed || !context.mounted) return;
  state.auth.logout();
  Navigator.popUntil(context, (route) => route.isFirst);
}

/// Opens the create-donation form and confirms success.
Future<void> openAddDonation(BuildContext context, DonorState state) async {
  final created = await Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => AddDonationScreen(state: state)),
  );
  if (created == true && context.mounted) {
    showDonorSnack(context, 'Donation created.');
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
    MaterialPageRoute(
      builder: (_) => EditDonationScreen(donationId: donationId, state: state),
    ),
  );
  if (updated == true && context.mounted) {
    showDonorSnack(context, 'Donation updated.');
  }
}

/// Confirms, then cancels a donation (and its pending requests).
Future<void> confirmCancelDonation(
  BuildContext context,
  DonorState state,
  DonationModel donation,
) async {
  final pending = state
      .requestsFor(donation.id)
      .where((r) => r.status == PickupRequestStatus.pending)
      .length;
  final pendingText = pending == 0
      ? ''
      : pending == 1
      ? ' Its 1 pending request will also be cancelled.'
      : ' Its $pending pending requests will also be cancelled.';
  final confirmed = await showDonorConfirmDialog(
    context,
    title: 'Cancel this donation?',
    message:
        '“${donation.foodName}” will be removed from NGO listings.'
        '$pendingText This can’t be undone.',
    confirmLabel: 'Cancel Donation',
    cancelLabel: 'Keep donation',
    destructive: true,
  );
  if (!confirmed || !context.mounted) return;
  try {
    state.cancelDonation(donation.id);
    if (!context.mounted) return;
    showDonorSnack(context, '“${donation.foodName}” cancelled.');
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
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
    return 'The donation for this request no longer exists.';
  }
  final hasApproved = state
      .requestsFor(donation.id)
      .any((r) => r.isActiveApproved);
  if (hasApproved) {
    return 'Another NGO is already approved for this donation. '
        'You can still reject this request.';
  }
  switch (donation.status) {
    case DonationStatus.reserved:
    case DonationStatus.collected:
    case DonationStatus.delivered:
    case DonationStatus.cancelled:
    case DonationStatus.removed:
      return 'This donation is ${donation.status.label} and can no longer '
          'be approved.';
    case DonationStatus.available:
    case DonationStatus.requested:
      break;
  }
  if (donation.isExpired) {
    return 'This donation is past its safe-use deadline and cannot be '
        'approved.';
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
  try {
    state.approveRequest(request.id);
    showDonorSnack(
      context,
      'Request approved for ${request.ngoName}. Donation is now Reserved.',
    );
  } on StateError catch (e) {
    showDonorSnack(context, e.message, error: true);
  }
}

/// Confirms, then approves a request.
Future<void> confirmApproveRequest(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final donation = state.donationRepository.getById(request.donationId);
  final confirmed = await showDonorConfirmDialog(
    context,
    title: 'Approve this request?',
    message:
        '“${donation?.foodName ?? request.donationName}” will be reserved '
        'for ${request.ngoName}. Other pending requests can still be '
        'rejected.',
    confirmLabel: 'Approve',
    cancelLabel: 'Not now',
    icon: Icons.check_circle_outline,
  );
  if (!confirmed || !context.mounted) return;
  approveRequestNow(context, state, request);
}

/// Confirms, then rejects a request.
Future<void> confirmRejectRequest(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final confirmed = await showDonorConfirmDialog(
    context,
    title: 'Reject this request?',
    message:
        'The request from ${request.ngoName} for '
        '“${request.donationName}” will be marked as rejected. '
        'They will see this in their requests.',
    confirmLabel: 'Reject',
    cancelLabel: 'Keep request',
    destructive: true,
    icon: Icons.cancel_outlined,
  );
  if (!confirmed || !context.mounted) return;
  try {
    state.rejectRequest(request.id);
    if (!context.mounted) return;
    showDonorSnack(context, 'Request from ${request.ngoName} rejected.');
  } on StateError catch (e) {
    if (!context.mounted) return;
    showDonorSnack(context, e.message, error: true);
  }
}
