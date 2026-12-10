/// User-facing Administrator strings, kept in one place so Urdu can be
/// added later (SRS NFR-12). Strings already used by earlier Admin
/// screens and tests stay where they are.
class AdminStrings {
  AdminStrings._();

  // Management hub
  static const String verificationQueue = 'NGO Verification';
  static const String verificationQueueSub =
      'Review organisations waiting for a decision';
  static const String verificationSearchHint = 'Search by NGO name';
  static const String verificationNoMatchTitle = 'No matching NGOs';
  static const String verificationNoMatchBody =
      'No organisation with this name is in the selected verification '
      'state. Try another name or filter.';
  static const String issues = 'Issues & Complaints';
  static const String issuesSub = 'Review reports from donors and NGOs';
  static const String reports = 'Reports & Impact';
  static const String reportsSub = 'Donation, collection and impact figures';
  static const String auditLog = 'Audit Log';
  static const String auditLogSub = 'Every recorded action and transition';
  static const String notifications = 'Notifications';
  static const String notificationsSub =
      'Verification, issue and pickup alerts';

  // Prototype honesty notes
  static const String prototypeAuditNote =
      'Prototype: this log is kept in app memory on this device. It is not '
      'tamper-proof and is cleared on restart. In the Firebase release it is '
      'written only by trusted server code.';
  static const String prototypeDocumentsNote =
      'Prototype: the files were chosen and checked (type and size) on the '
      'NGO\'s device and are kept there, private to the NGO and '
      'administrators (DEC-19). Image documents can be inspected here. '
      'Private upload arrives with Firebase Storage.';
  static const String pdfNoPreview =
      'PDF — there is no in-app PDF viewer in this prototype. Check the '
      'original with the organisation before approving.';
  static const String documentMissingFile =
      'No file attached. Ask the NGO to choose the file again.';
  static String viewDocument(String name) => 'View $name';

  // Disputes (§6.2, §6.4; decision DEC-12)
  static const String disputeTitle = 'This pickup is disputed';
  static const String disputeMessage =
      'Resolve lets the pickup continue where it stopped. Resolve and cancel '
      'pickup closes it and releases its quantity. Both parties are told; '
      'the original events stay in the history.';
  static const String resolveCancelPickup = 'Resolve and cancel pickup';
  static const String resolveCancelTitle = 'Resolve and cancel the pickup?';
  static const String resolveCancelMessage =
      'The pickup is cancelled and its reserved quantity released. Describe '
      'the decision; the donor and NGO are notified.';
  static const String resolveCancelConfirm = 'Cancel pickup';
  static const String resolveCancelDone = 'Report resolved; pickup cancelled.';
  static const String provisioningNote =
      'Admin provisioning policy is pending (DEC-06). In this prototype any '
      'administrator account may review NGOs.';

  // Reasons
  static const String reasonMissing = 'Please give a reason.';
  static const List<String> suspendSuggestions = [
    'Repeated no-shows',
    'Misleading listings',
    'Abusive behaviour reported',
    'Verification concerns',
  ];
  static const List<String> reactivateSuggestions = [
    'Issue resolved after review',
    'Suspension applied in error',
  ];
  static const List<String> rejectSuggestions = [
    'Registration number could not be confirmed',
    'Registration certificate missing or unreadable',
    'Organisation details do not match the documents',
  ];
  static const List<String> moderationSuggestions = [
    'Listing reported by an NGO',
    'Food description is unclear',
    'Possible duplicate listing',
    'Inappropriate content',
  ];
}
