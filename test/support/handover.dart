/// Test helpers for the Phase B pickup handover (SRS FR-42 – FR-44,
/// decision DEC-03). They drive the real workflow: the donor confirms the
/// pickup (Approved → Scheduled, one-time code issued), then the NGO
/// records collection with that code. Nothing is written to the
/// repositories directly.
library;

import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/state/donor_state.dart';

/// Signs in as [userId] through the normal login (prototype demo
/// passwords).
void signInAs(DonorState s, String userId) {
  final user = s.auth.getUserById(userId)!;
  s.auth.login(email: user.email, password: user.password);
}

/// The donor of the request's donation confirms the pickup, moving an
/// Approved request to Scheduled. Restores the previous sign-in.
PickupRequestModel scheduleAsDonor(
  DonorState s,
  String requestId, {
  DateTime? at,
  String instructions = 'Gate 2, ask for the kitchen manager.',
}) {
  final previous = s.auth.currentUser;
  final request = s.requestRepository.getById(requestId)!;
  final donation = s.donationRepository.getById(request.donationId)!;
  var when = at ?? DateTime.now().add(const Duration(minutes: 30));
  if (at == null && !when.isBefore(donation.safeUseDeadline)) {
    when = DateTime.now();
  }
  signInAs(s, donation.donorId);
  final scheduled = s.confirmPickup(
    requestId,
    pickupTime: when,
    instructions: instructions,
  );
  if (previous != null) signInAs(s, previous.id);
  return scheduled;
}

/// Schedules the pickup if needed, then signs in as the requesting NGO
/// and records collection with the donor's pickup code. Leaves the NGO
/// signed in.
void collectWithCode(
  DonorState s,
  String requestId, {
  double? actualQuantity,
  DateTime? collectedAt,
}) {
  var request = s.requestRepository.getById(requestId)!;
  if (request.status == PickupRequestStatus.approved) {
    request = scheduleAsDonor(s, requestId);
  }
  signInAs(s, request.ngoId);
  s.markRequestCollected(
    requestId,
    actualQuantity: actualQuantity,
    collectedAt: collectedAt,
    pickupCode: s.requestRepository.getById(requestId)!.pickupCode,
  );
}
