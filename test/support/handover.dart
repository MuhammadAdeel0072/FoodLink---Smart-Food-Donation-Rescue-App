/// Test helpers for the Phase B pickup handover (SRS FR-42 – FR-44,
/// decision DEC-03). They drive the real workflow: the donor confirms the
/// pickup (Approved → Scheduled, one-time code issued), then the NGO
/// records collection with that code. Nothing is written to the
/// repositories directly.
library;

import 'package:foodlink/models/pickup_request_model.dart';
import 'package:foodlink/repositories/local_auth_repository.dart';
import 'package:foodlink/state/donor_state.dart';

/// Signs in as [userId] through the normal login, using the credential
/// the test fake holds for that account (test code only). The state
/// must be built on the test fake (see `test/support/test_auth.dart`).
Future<void> signInAs(DonorState s, String userId) async {
  final user = s.auth.getUserById(userId)!;
  final password = (s.auth as InMemoryLocalAuthRepository).credentialForEmail(
    user.email,
  );
  await s.auth.login(email: user.email, password: password!);
}

/// The donor of the request's donation confirms the pickup, moving an
/// Approved request to Scheduled. Restores the previous sign-in.
Future<PickupRequestModel> scheduleAsDonor(
  DonorState s,
  String requestId, {
  DateTime? at,
  String instructions = 'Gate 2, ask for the kitchen manager.',
}) async {
  final previous = s.auth.currentUser;
  final request = s.requestRepository.getById(requestId)!;
  final donation = s.donationRepository.getById(request.donationId)!;
  var when = at ?? DateTime.now().add(const Duration(minutes: 30));
  if (at == null) {
    // Phase 8: confirmed times must sit inside the pickup window.
    final earliest = donation.pickupStart.add(const Duration(minutes: 5));
    if (when.isBefore(earliest)) when = earliest;
    final latest = donation.pickupEnd.subtract(const Duration(minutes: 5));
    if (when.isAfter(latest)) when = latest;
    if (!when.isBefore(donation.safeUseDeadline)) {
      when = donation.safeUseDeadline.subtract(const Duration(minutes: 5));
    }
  }
  await signInAs(s, donation.donorId);
  final scheduled = s.confirmPickup(
    requestId,
    pickupTime: when,
    instructions: instructions,
  );
  if (previous != null) await signInAs(s, previous.id);
  return scheduled;
}

/// Schedules the pickup if needed, then signs in as the requesting NGO
/// and records collection with the donor's pickup code. Leaves the NGO
/// signed in.
Future<void> collectWithCode(
  DonorState s,
  String requestId, {
  double? actualQuantity,
  DateTime? collectedAt,
}) async {
  var request = s.requestRepository.getById(requestId)!;
  if (request.status == PickupRequestStatus.approved) {
    request = await scheduleAsDonor(s, requestId);
  }
  await signInAs(s, request.ngoId);
  s.markRequestCollected(
    requestId,
    actualQuantity: actualQuantity,
    collectedAt: collectedAt,
    pickupCode: s.requestRepository.getById(requestId)!.pickupCode,
  );
}
