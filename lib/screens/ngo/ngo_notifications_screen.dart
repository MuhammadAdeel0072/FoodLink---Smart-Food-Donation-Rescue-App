import 'package:flutter/material.dart';

import '../../models/notification_model.dart';
import '../../state/donor_state.dart';
import '../donor/donor_notifications_screen.dart';
import 'ngo_donation_details_screen.dart';
import 'ngo_request_details_screen.dart';
import 'ngo_verification_screen.dart';

/// The NGO's in-app notifications (SRS FR-55, FR-57): the shared
/// notification list, opening the NGO's own request, donation or
/// verification screen. Notification text never contains pickup
/// addresses, instructions or verification documents (FR-59).
class NgoNotificationsScreen extends StatelessWidget {
  const NgoNotificationsScreen({super.key, this.state, this.showBack = true});

  final DonorState? state;
  final bool showBack;

  static Widget? targetFor(DonorState s, NotificationModel n) {
    if (n.type.startsWith('verification')) {
      return NgoVerificationScreen(state: s);
    }
    final request = n.relatedRequestId.isEmpty
        ? null
        : s.requestRepository.getById(n.relatedRequestId);
    if (request != null && request.ngoId == s.currentDonor?.id) {
      return NgoRequestDetailsScreen(requestId: request.id, state: s);
    }
    if (n.relatedDonationId.isNotEmpty &&
        s.donationRepository.getById(n.relatedDonationId) != null) {
      return NgoDonationDetailsScreen(donationId: n.relatedDonationId, state: s);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return DonorNotificationsScreen(
      state: state,
      targetFor: targetFor,
      showBack: showBack,
    );
  }
}
