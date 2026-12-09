import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import 'ngo_request_pickup_screen.dart';

/// NGO actions shared by the dashboard, My Requests and details
/// screens: each one confirms, calls the shared [DonorState] (which
/// enforces every business rule) and reports success or the rule's
/// error message.

void showNgoMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _errorText(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) return '${error.message}';
  return 'Something went wrong. Please try again.';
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
    MaterialPageRoute(
      builder: (_) =>
          NgoRequestPickupScreen(donationId: donation.id, state: state),
    ),
  );
  if (submitted == true && context.mounted) {
    showNgoMessage(context, 'Pickup request submitted successfully.');
  }
}

Future<void> confirmCancelRequest(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final ok = await showConfirmDialog(
    context,
    title: 'Cancel this request?',
    message:
        'Your pickup request for ${request.donationName} will be withdrawn. '
        'You can request it again while it is still available.',
    confirmLabel: 'Cancel Request',
    cancelLabel: 'Keep',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  try {
    state.cancelPickupRequest(request.id);
    showNgoMessage(context, 'Pickup request cancelled.');
  } catch (e) {
    showNgoMessage(context, _errorText(e));
  }
}

Future<void> confirmMarkCollected(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final ok = await showConfirmDialog(
    context,
    title: 'Mark as collected?',
    message:
        'Confirm that you have picked up ${request.donationName} from the '
        'donor and checked it is safe to use.',
    confirmLabel: 'Mark Collected',
  );
  if (!ok || !context.mounted) return;
  try {
    state.markRequestCollected(request.id);
    showNgoMessage(context, 'Donation marked as collected.');
  } catch (e) {
    showNgoMessage(context, _errorText(e));
  }
}

Future<void> confirmMarkDelivered(
  BuildContext context,
  DonorState state,
  PickupRequestModel request,
) async {
  final ok = await showConfirmDialog(
    context,
    title: 'Mark as delivered?',
    message:
        'Confirm that ${request.donationName} has been delivered to the '
        'people you serve. This completes the rescue.',
    confirmLabel: 'Mark Delivered',
  );
  if (!ok || !context.mounted) return;
  try {
    state.markRequestDelivered(request.id);
    showNgoMessage(context, 'Donation marked as delivered. Thank you!');
  } catch (e) {
    showNgoMessage(context, _errorText(e));
  }
}

Future<void> confirmNgoLogout(BuildContext context, DonorState state) async {
  final ok = await showConfirmDialog(
    context,
    title: 'Log out?',
    message: 'You will be signed out of the NGO account.',
    confirmLabel: 'Log Out',
  );
  if (!ok || !context.mounted) return;
  state.auth.logout();
  Navigator.popUntil(context, (route) => route.isFirst);
}

/// The action buttons available for a request at its current stage.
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
      return const <Widget>[];
  }
}
