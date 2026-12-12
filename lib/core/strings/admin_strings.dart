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

  // Donor types manager (Phase 3, Admin More > Management)
  static const String donorTypes = 'Donor Types';
  static const String donorTypesSub =
      'Categories donors choose at registration';
  static const String donorTypesIntro =
      'Active categories appear at donor registration and on donor '
      'profiles. Donors can always choose "Other" and type their own. '
      'Deactivating a category hides it without changing accounts '
      'that already use it.';
  static const String donorTypesNotSeededTitle =
      'Default categories are in use';
  static const String donorTypesNotSeededBody =
      'No category list has been saved yet, so donors see the '
      'built-in defaults. Create the list to start managing it.';
  static const String donorTypesSeed = 'Create default categories';
  static const String donorTypesLoadFailed =
      'The donor type list could not be loaded. Check your '
      'connection and try again.';
  static const String donorTypesRetry = 'Try again';
  static const String donorTypesAdd = 'Add category';
  static const String donorTypesAddTitle = 'Add donor type';
  static const String donorTypesEditTitle = 'Rename donor type';
  static const String donorTypesNameLabel = 'Category name';
  static const String donorTypesActive = 'Active';
  static const String donorTypesInactive = 'Inactive';
  static const String donorTypesRemoveTitle = 'Remove category?';
  static String donorTypesRemoveBody(String name) =>
      '"$name" will be removed from the list. No account uses it, '
      'so no profile changes.';
  static const String donorTypesRemove = 'Remove';
  static String donorTypesInUse(String name) =>
      '"$name" is used by existing donor accounts, so it cannot be '
      'removed. Deactivate it instead — it will disappear from '
      'registration while those accounts keep their type.';
  static const String donorTypesSaved = 'Donor types updated.';
  static const String donorTypesSaveFailed =
      'The change could not be saved. Please try again.';
  static const String donorTypesAdminOnly =
      'Only an administrator can manage donor types.';

  // Document and audit notes
  static const String auditNote =
      'Entries are recorded with each donation, pickup and '
      'administrator action, newest first.';
  static const String documentsNote =
      'Documents are stored privately and shown only to the NGO and '
      'FoodLink administrators. Image documents can be inspected here.';
  static const String pdfNoPreview =
      'PDF — there is no in-app PDF viewer. Check the original with '
      'the organisation before approving.';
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
      'Administrator accounts are provisioned by the project owner. '
      'Any administrator account may review NGOs.';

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
