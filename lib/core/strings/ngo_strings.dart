/// User-facing NGO strings, kept in one place so Urdu can be added later
/// (SRS NFR-12). Strings already used by existing NGO screens and tests
/// stay where they are.
class NgoStrings {
  NgoStrings._();

  // Navigation
  static const String navHome = 'Home';
  static const String navExplore = 'Explore';
  static const String navRequests = 'My Requests';
  static const String navNotifications = 'Notifications';
  static const String navProfile = 'Profile';

  // Verification (FR-21 – FR-25)
  static const String verificationTitle = 'Verification';
  static const String demoVerifiedNote =
      'Demo data: this sample organisation is marked verified for the '
      'prototype. It has not been reviewed by a real administrator.';
  static String verificationExplain(String status) {
    switch (status) {
      case 'Draft':
        return 'Submit your registration details and documents. An '
            'administrator reviews them before you can request donations.';
      case 'Pending review':
        return 'Your information is waiting for an administrator. You can '
            'browse donations meanwhile, but requests open once you are '
            'verified.';
      case 'Verified':
        return 'Your organisation is verified. You can request donations.';
      case 'Rejected':
        return 'Your verification was not approved. Read the reason, '
            'correct your information and resubmit.';
      case 'Suspended':
        return 'Your verification is suspended. You cannot request '
            'donations until an administrator reinstates it.';
    }
    return '';
  }

  static const String documentsPrototypeNote =
      'Prototype: documents stay private on this device and are shown only '
      'to you and FoodLink administrators. They are not uploaded; secure '
      'private upload arrives with Firebase Storage.';
  static const String documentNotUploaded = 'Stored on this device';
  static const String addDocument = 'Add document';
  static String documentRules(String types, String size, int count) =>
      '$types · up to $size each · registration certificate required · up '
      'to $count files';
  static const String documentTypeLabel = 'Document type';
  static const String documentNoFile =
      'No file attached — remove it and choose the file again.';
  static const String noDocuments = 'No documents attached yet.';
  static const String certificateMissing =
      'Attach the registration certificate.';
  static const String saveDraft = 'Save draft';
  static const String draftSaved = 'Verification draft saved.';
  static const String submitVerification = 'Submit for review';
  static const String resubmitVerification = 'Resubmit for review';
  static const String verificationSubmitted =
      'Verification submitted for administrator review.';
  static const String submitConfirmTitle = 'Submit for review?';
  static const String submitConfirmMessage =
      'An administrator will review your information. You cannot change it '
      'while the review is pending.';
  static const String completeProfileFirst =
      'Complete your organisation profile before submitting verification.';
  static const String adminPhaseNote =
      'A FoodLink administrator reviews your submission and records the '
      'decision, reviewer and time. You are notified of the outcome.';

  // Requests (FR-30 – FR-33)
  static const String requestReasonLabel = 'Reason for the donor';
  static const String reasonMissing = 'Please give a reason.';
  static const String cancelRequestTitle = 'Cancel this request?';
  static const String keep = 'Keep';
  static const String reviewTitle = 'Review your request';

  // Pickup coordination (FR-42 – FR-49)
  static const String pickupSection = 'Pickup';
  static const String awaitingDonorConfirm =
      'Approved. The donor will confirm the pickup time and share the '
      'private pickup details here.';
  static const String privateDetailsNote =
      'Private — shared only with your organisation for this pickup.';
  static const String proposeNewTime = 'Propose new time';
  static const String proposeTimeTitle = 'Propose this time?';
  static String proposeTimeMessage(String time) =>
      'The donor will be asked to accept $time. The current time stays '
      'until they accept.';
  static const String proposeConfirm = 'Send proposal';
  static const String proposeReasonLabel = 'Reason for the donor (optional)';
  static const String proposalSent = 'New pickup time sent to the donor.';
  static String rescheduleFromDonor(String time) =>
      'The donor proposes a new pickup time: $time.';
  static String rescheduleFromNgo(String time) =>
      'You proposed $time. Waiting for the donor to reply.';
  static const String accept = 'Accept';
  static const String decline = 'Decline';
  static const String accepted = 'New pickup time accepted.';
  static const String declined = 'New pickup time declined.';
  static const String declineTitle = 'Decline the new time?';
  static const String declineMessage =
      'The pickup stays at the current time. The donor will be told.';
  static const String cancelPickup = 'Cancel pickup';
  static const String cancelPickupTitle = 'Cancel this approved pickup?';
  static const String cancelPickupMessage =
      'The reserved food is released back to the donor and the donor is '
      'told your reason.';
  static const String pickupCancelled = 'Approved pickup cancelled.';
  static const String reportNoShow = 'Report no-show';
  static const String noShowTitle = 'Report a no-show?';
  static const String noShowMessage =
      'Use this if the pickup did not happen at the scheduled time. The '
      'report is neutral; you can then propose a new time or cancel.';
  static const String noShowConfirm = 'Report No-show';
  static const String noShowNotes = 'What happened? (optional)';
  static const String noShowReported = 'No-show reported.';

  // Collection (FR-43, FR-44, FR-49; decision DEC-03)
  static const String collectionTitle = 'Record collection';
  static const String collectionConfirmNote =
      'Ask the donor for the 6-digit pickup code at the handover and enter '
      'it here. The donor sees the collection immediately.';
  static const String pickupCodeLabel = 'Pickup code from the donor';
  static const String pickupCodeHelper = '6 digits, shown in the donor\'s app';
  static const String pickupCodeMissing = 'Enter the 6-digit pickup code.';
  static const String handoverConfirmedNote =
      'The donor confirmed the handover in the app, so no pickup code is '
      'needed. Record the quantity you collected.';
  static const String codeLockedNote =
      'Too many wrong pickup codes. Ask the donor to confirm the handover '
      'in their app, then record the collection.';
  static const String cancelCutoffPassed =
      'The scheduled time has passed, so this pickup can no longer be '
      'cancelled. Record the collection or report a no-show.';
  static const String notScheduledTitle = 'Pickup not scheduled yet';
  static const String notScheduledMessage =
      'Collection can be recorded once the donor confirms the pickup time '
      'and instructions.';
  static const String collectedQuantityLabel = 'Quantity collected';
  static const String collectedAtLabel = 'Collection time';
  static const String refuseAction = 'Food not acceptable?';
  static const String refuseTitle = 'Record food not accepted';
  static const String refuseConfirm = 'Record refusal';
  static const String refuseNote = 'Details (required for "Other issue")';
  static const String refused = 'Recorded that the food was not accepted.';

  // Distribution (FR-50 – FR-52)
  static const String distributionTitle = 'Record distribution';
  static const String distributedLabel = 'Quantity distributed';
  static const String remainingLabel = 'Quantity remaining';
  static const String exceptionLabel = 'Why was some food not distributed?';
  static const String peopleServedLabel =
      'Approximate people served (optional)';
  static const String distributionDateLabel = 'Distribution date';
  static const String distributionNoteLabel = 'Notes (optional)';
  static const String aggregateOnly =
      'Record a total only — never names or details of the people served.';

  // Dashboard and history
  static const String upcomingPickups = 'Upcoming pickups';
  static const String impactTitle = 'Your impact';
  static const String recentActivity = 'Recent activity';
  static const String latestNotifications = 'Latest notifications';
  static const String historyTitle = 'Collection History';

  // Issues (FR-60)
  static const String reportIssue = 'Report an issue';
  static const String myReports = 'My reports';
  static const String issueSubmitted =
      'Issue reported. An administrator will review it.';
  static const String issueAdminNote =
      'An administrator reviews each report and records the outcome here. '
      'Prototype: reports are kept only for this app session.';
}
