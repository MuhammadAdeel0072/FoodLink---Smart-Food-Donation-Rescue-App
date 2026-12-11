import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';
import 'ngo_collection_screen.dart';
import 'ngo_distribution_screen.dart';
import 'ngo_request_pickup_screen.dart';

/// NGO actions shared by the dashboard, My Requests and details
/// screens: each one confirms, calls the shared [DonorState] (which
/// enforces every business rule) and reports success or the rule's
/// error message. No business rule lives here.

void showNgoMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String ngoErrorText(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) return '${error.message}';
  return 'Something went wrong. Please try again.';
}

/// Runs [action]; shows [success] or the rule's error message.
bool _run(BuildContext context, void Function() action, String success) {
  try {
    action();
    if (context.mounted) showNgoMessage(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showNgoMessage(context, ngoErrorText(e));
    return false;
  }
}

/// Opens the request form for [donation]; shows the success message
/// when the request is submitted.
Future<void> startPickupRequest(
  BuildContext context,
  DonorState state,
  DonationModel donation,
) async {
  final submitted = await Navigator.push<bool>(
    context,
    DonorPageRoute(
      builder: (_) =>
          NgoRequestPickupScreen(donationId: donation.id, state: state),
    ),
  );
  if (submitted == true && context.mounted) {
    showNgoMessage(context, 'Pickup request submitted successfully.');
  }
}

/// Cancels a pending request with a required reason (SRS FR-32).
Future<void> confirmCancelRequest(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: NgoStrings.cancelRequestTitle,
    message:
        'Your pickup request for ${request.donationName} will be withdrawn. '
        'You can request it again while it is still available.',
    confirmLabel: 'Cancel Request',
    cancelLabel: NgoStrings.keep,
    fieldLabel: NgoStrings.requestReasonLabel,
    reasonRequired: true,
    missingReasonText: NgoStrings.reasonMissing,
    suggestions: const [
      'No longer needed',
      'Transport not available',
      'Requested by mistake',
    ],
    icon: Icons.close_rounded,
  );
  if (reason == null || !context.mounted) return;
  _run(
    context,
    () => state.cancelPickupRequest(request.id, reason: reason),
    'Pickup request cancelled.',
  );
}

/// Opens the collection screen (SRS FR-43, FR-49).
Future<void> confirmMarkCollected(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final result = await Navigator.push<String>(
    context,
    DonorPageRoute(
      builder: (_) => NgoCollectionScreen(requestId: request.id, state: state),
    ),
  );
  if (result != null && context.mounted) showNgoMessage(context, result);
}

/// Opens the distribution screen (SRS FR-50 – FR-52).
Future<void> confirmMarkDelivered(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final result = await Navigator.push<String>(
    context,
    DonorPageRoute(
      builder: (_) =>
          NgoDistributionScreen(requestId: request.id, state: state),
    ),
  );
  if (result != null && context.mounted) showNgoMessage(context, result);
}

/// NGO proposes a new pickup time for an approved pickup (SRS FR-33,
/// FR-47). The current time stays until the donor accepts.
Future<void> proposeNewPickupTime(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final donation = state.donationRepository.getById(request.donationId);
  if (donation == null) return;
  final now = DateTime.now();
  final last = donation.safeUseDeadline.isAfter(now)
      ? donation.safeUseDeadline
      : now;
  final current = request.confirmedPickupTime ?? request.proposedPickupTime;
  final initial = current.isBefore(now)
      ? now
      : (current.isAfter(last) ? last : current);
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: last,
    helpText: 'New pickup date',
  );
  if (date == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
    helpText: 'New pickup time',
  );
  if (time == null || !context.mounted) return;
  final picked = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  final reason = await showDonorReasonDialog(
    context,
    title: NgoStrings.proposeTimeTitle,
    message: NgoStrings.proposeTimeMessage(DonorFormat.dateTime(picked)),
    confirmLabel: NgoStrings.proposeConfirm,
    cancelLabel: NgoStrings.keep,
    fieldLabel: NgoStrings.proposeReasonLabel,
    reasonRequired: false,
    missingReasonText: NgoStrings.reasonMissing,
    destructive: false,
    icon: Icons.update_rounded,
  );
  if (reason == null || !context.mounted) return;
  _run(
    context,
    () => state.proposeReschedule(request.id, newTime: picked, reason: reason),
    NgoStrings.proposalSent,
  );
}

/// Accepts the donor's proposed pickup time (SRS FR-47).
void acceptDonorReschedule(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) {
  _run(
    context,
    () => state.respondToReschedule(request.id, accept: true),
    NgoStrings.accepted,
  );
}

/// Declines the donor's proposed pickup time with an optional reason.
Future<void> declineDonorReschedule(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: NgoStrings.declineTitle,
    message: NgoStrings.declineMessage,
    confirmLabel: NgoStrings.decline,
    cancelLabel: NgoStrings.keep,
    fieldLabel: NgoStrings.proposeReasonLabel,
    reasonRequired: false,
    missingReasonText: NgoStrings.reasonMissing,
    icon: Icons.event_busy_outlined,
  );
  if (reason == null || !context.mounted) return;
  _run(
    context,
    () => state.respondToReschedule(request.id, accept: false, reason: reason),
    NgoStrings.declined,
  );
}

/// Cancels an approved pickup with a required reason (SRS FR-45).
Future<void> confirmCancelApprovedPickup(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final reason = await showDonorReasonDialog(
    context,
    title: NgoStrings.cancelPickupTitle,
    message: NgoStrings.cancelPickupMessage,
    confirmLabel: NgoStrings.cancelPickup,
    cancelLabel: NgoStrings.keep,
    fieldLabel: NgoStrings.requestReasonLabel,
    reasonRequired: true,
    missingReasonText: NgoStrings.reasonMissing,
    suggestions: const ['Vehicle unavailable', 'Cannot reach in time'],
    icon: Icons.event_busy_outlined,
  );
  if (reason == null || !context.mounted) return;
  _run(
    context,
    () => state.cancelApprovedPickup(request.id, reason: reason),
    NgoStrings.pickupCancelled,
  );
}

/// Reports a no-show after the scheduled time (SRS FR-46).
Future<void> confirmNgoReportNoShow(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final notes = await showDonorReasonDialog(
    context,
    title: NgoStrings.noShowTitle,
    message: NgoStrings.noShowMessage,
    confirmLabel: NgoStrings.noShowConfirm,
    cancelLabel: NgoStrings.keep,
    fieldLabel: NgoStrings.noShowNotes,
    reasonRequired: false,
    missingReasonText: NgoStrings.reasonMissing,
    icon: Icons.person_off_outlined,
  );
  if (notes == null || !context.mounted) return;
  _run(
    context,
    () => state.reportNoShow(request.id, notes: notes),
    NgoStrings.noShowReported,
  );
}

Future<void> confirmNgoLogout(BuildContext context, DonorState state) async {
  final ok = await showConfirmDialog(
    context,
    title: 'Log out?',
    message: 'You will be signed out of the NGO account.',
    confirmLabel: 'Log Out',
  );
  if (!ok || !context.mounted) return;
  // The auth gate listens to auth-state changes and returns to the
  // welcome screen — no navigation happens here.
  await state.auth.logout();
}

/// The primary action available for a request at its current stage.
List<Widget> ngoRequestActionButtons(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
  NgoRequestStage stage,
) {
  switch (stage) {
    case NgoRequestStage.pending:
      return [
        OutlinedButton.icon(
          icon: const Icon(Icons.close, size: 18),
          label: const Text('Cancel Request'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFB91C1C),
          ),
          onPressed: () => confirmCancelRequest(context, state, request),
        ),
      ];
    case NgoRequestStage.approved:
    case NgoRequestStage.noShow:
    case NgoRequestStage.disputed:
      // Collection needs a scheduled pickup (§6.2 Scheduled → Collected).
      return const <Widget>[];
    case NgoRequestStage.scheduled:
      return [
        FilledButton.icon(
          icon: const Icon(Icons.inventory_outlined, size: 18),
          label: const Text('Mark Collected'),
          onPressed: () => confirmMarkCollected(context, state, request),
        ),
      ];
    case NgoRequestStage.collected:
      return [
        FilledButton.icon(
          icon: const Icon(Icons.task_alt, size: 18),
          label: const Text('Mark Delivered'),
          onPressed: () => confirmMarkDelivered(context, state, request),
        ),
      ];
    case NgoRequestStage.delivered:
    case NgoRequestStage.rejected:
    case NgoRequestStage.cancelled:
    case NgoRequestStage.expired:
    case NgoRequestStage.notCollected:
      return const <Widget>[];
  }
}
