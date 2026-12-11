/// Central user-facing strings for the Donor module (SRS NFR-12).
///
/// Keeping copy in one place makes it consistent across screens and lets
/// an Urdu translation replace this class later without touching widgets.
/// Strings are migrated here screen by screen as each Donor milestone
/// touches a file; text is copied verbatim, so moving a string never
/// changes what the user sees.
///
/// Parameterised messages are static methods so word order can change
/// per language.
class DonorStrings {
  DonorStrings._();

  // -------------------------------------------------------------------
  // Bottom navigation (lib/widgets/role_nav_shell.dart, Donor bar only)
  // -------------------------------------------------------------------
  static const String navHome = 'Home';
  static const String navMyDonations = 'My Donations';
  static const String navPickupRequests = 'Pickup Requests';
  static const String navProfile = 'Profile';
  static const String navNewDonationTooltip = 'New donation';

  // -------------------------------------------------------------------
  // Shared action flows (lib/screens/donor/donor_actions.dart)
  // -------------------------------------------------------------------

  // Log out
  static const String logoutTitle = 'Log out?';
  static const String logoutMessage =
      'You will be signed out of your donor account.';
  static const String logoutConfirm = 'Log Out';
  static const String logoutCancel = 'Stay signed in';

  // Create / edit donation results
  static const String donationCreated = 'Donation created.';
  static const String donationUpdated = 'Donation updated.';

  // Cancel donation
  static const String cancelDonationTitle = 'Cancel this donation?';
  static const String cancelDonationConfirm = 'Cancel Donation';
  static const String cancelDonationKeep = 'Keep donation';

  /// Extra sentence about pending requests; empty when there are none.
  static String cancelDonationPendingNote(int pending) {
    if (pending == 0) return '';
    if (pending == 1) return ' Its 1 pending request will also be cancelled.';
    return ' Its $pending pending requests will also be cancelled.';
  }

  static String cancelDonationMessage(String foodName, int pending) =>
      '“$foodName” will be removed from NGO listings.'
      '${cancelDonationPendingNote(pending)} This can’t be undone.';

  static String donationCancelled(String foodName) => '“$foodName” cancelled.';

  // Approval blocked reasons
  static const String approvalBlockedMissingDonation =
      'The donation for this request no longer exists.';
  static const String approvalBlockedAlreadyApproved =
      'Another NGO is already approved for this donation. '
      'You can still reject this request.';
  static String approvalBlockedStatus(String statusLabel) =>
      'This donation is $statusLabel and can no longer be approved.';
  static const String approvalBlockedExpired =
      'This donation is past its safe-use deadline and cannot be approved.';
  static const String approvalBlockedQuantity =
      'This request is for more than the donation’s current quantity.';

  // Approve request
  static String requestApproved(String ngoName) =>
      'Request approved for $ngoName. Donation is now Reserved.';
  static const String approveTitle = 'Approve this request?';
  static String approveMessage(String foodName, String ngoName) =>
      '“$foodName” will be reserved for $ngoName. Other pending requests '
      'can still be rejected.';
  static const String approveConfirm = 'Approve';
  static const String approveCancel = 'Not now';

  // Reject request
  static const String rejectTitle = 'Reject this request?';
  static String rejectMessage(String ngoName, String donationName) =>
      'The request from $ngoName for “$donationName” will be marked as '
      'rejected. They will see this in their requests.';
  static const String rejectConfirm = 'Reject';
  static const String rejectCancel = 'Keep request';
  static String requestRejected(String ngoName) =>
      'Request from $ngoName rejected.';

  static const String rejectReasonLabel = 'Reason for the NGO (optional)';
  static const List<String> rejectReasonSuggestions = [
    'Already promised elsewhere',
    'Requested time doesn’t work',
    'Quantity doesn’t match',
  ];

  // -------------------------------------------------------------------
  // Reasons (SRS BR-13: cancellation requires a reason)
  // -------------------------------------------------------------------
  static const String reasonRequiredLabel = 'Reason (required)';
  static const String reasonHint = 'Shared with the affected NGO';
  static const String reasonMissing = 'Please give a reason.';
  static const String cancelDonationReasonLabel = 'Why are you cancelling?';
  static const List<String> cancelDonationReasonSuggestions = [
    'Food no longer available',
    'Food quality changed',
    'Listed by mistake',
  ];

  // -------------------------------------------------------------------
  // Donation form (lib/screens/donor/donation_form.dart) — FR-10..FR-12
  // -------------------------------------------------------------------
  static const String divisibleTitle = 'How can NGOs collect it?';
  static const String divisibleYes = 'Can be split';
  static const String divisibleYesHint = 'Several NGOs may each take a part.';
  static const String divisibleNo = 'One lot';
  static const String divisibleNoHint = 'Must be collected all together.';
  static const String divisibleMissing =
      'Choose whether this donation can be split.';
  static const String divisibleInterimNote =
      'NGOs can request part of it. You approve each request separately, '
      'and FoodLink never lets approvals add up to more than the total.';

  static const String foodDetailsTitle = 'Food details';
  static const String foodDetailsSubtitle =
      'Help NGOs decide whether the food suits the people they serve.';
  static const String foodTypeLabel = 'Food type and state';
  static const String foodTypeHint = 'e.g. Cooked, still warm';
  static const String foodTypeMissing =
      'Please describe the food type and state.';
  static const String storageLabel = 'Storage method';
  static const String storageHint = 'e.g. Refrigerated';
  static const String storageMissing = 'Please describe how it is stored.';
  static const String packagingLabel = 'Packaging condition';
  static const String packagingHint = 'e.g. Sealed containers';
  static const String packagingMissing =
      'Please describe the packaging condition.';
  static const String preparedLabel = 'Prepared or packed at (if applicable)';
  static const String preparedAdd = 'Add preparation / packing time';
  static const String preparedClear = 'Remove time';
  static const String preparedFuture =
      'Preparation or packaging time cannot be in the future.';
  static const String ingredientsLabel = 'Ingredients (if known)';
  static const String allergensLabel = 'Allergens (if known)';
  static const String allergensHint = 'e.g. Nuts, gluten, dairy';

  static const String pickupAreaLabel = 'General pickup area';
  static const String pickupAreaHint = 'e.g. F-7 Markaz, Islamabad';
  static const String pickupAreaHelper =
      'Shown to NGOs. Share the exact address privately after you approve '
      'a request.';
  static const String pickupAreaMissing =
      'Please enter the general pickup area.';
  static const String windowEndedError =
      'The pickup window must end in the future.';
  static const String notesHint = 'Packaging notes, how much each portion is…';

  /// Interim declaration wording. Final legal wording is pending decision
  /// DEC-07 (local food-handling guidance and legal obligations).
  static const String declarationText =
      'I confirm these details are accurate and, to my knowledge, the food '
      'has been handled and stored safely. I understand FoodLink does not '
      'certify food safety.';
  static const String declarationMissing =
      'Please confirm the food safety declaration.';

  // -------------------------------------------------------------------
  // Donation details — quantities and pickup (FR-14, FR-18, FR-42)
  // -------------------------------------------------------------------
  static const String quantitiesTitle = 'Quantities';
  static const String quantityTotal = 'Total';
  static const String quantityReserved = 'Reserved';
  static const String quantityCollected = 'Collected';
  static const String quantityOpen = 'Open to NGOs';
  static const String collectionLabel = 'Collection';
  static const String foodTypeRow = 'Food type';
  static const String storageRow = 'Storage';
  static const String packagingRow = 'Packaging';
  static const String preparedRow = 'Prepared / packed';
  static const String ingredientsRow = 'Ingredients';
  static const String allergensRow = 'Allergens';
  static const String declarationRow = 'Safety declaration';
  static const String declarationAccepted = 'Accepted by donor';
  static const String cancellationReasonRow = 'Cancellation reason';
  static const String decisionReasonRow = 'Reason';

  static const String pickupSectionTitle = 'Pickup';
  static const String pickupNeedsConfirmTitle = 'Confirm the pickup';
  static String pickupNeedsConfirmMessage(String ngoName) =>
      'Share the pickup time, exact address and handover instructions '
      'with $ngoName. Only they can see them.';
  static const String pickupConfirmAction = 'Confirm pickup';
  static const String pickupUpdateAction = 'Update details';
  static const String pickupCancelAction = 'Cancel pickup';
  static const String pickupConfirmedLabel = 'Pickup confirmed';
  static const String pickupAwaitingLabel = 'Awaiting your confirmation';
  static const String pickupTimeRow = 'Pickup time';
  static const String pickupDetailsRow = 'Private pickup details';
  static const String privateDetailsNote =
      'Visible only to you, this NGO and administrators.';

  // Pickup coordination screen
  static const String coordinationTitle = 'Pickup details';
  static const String coordinationTimeLabel = 'Pickup time';
  static const String coordinationInstructionsLabel =
      'Exact address and instructions';
  static const String coordinationInstructionsHint =
      'House / shop number, street, landmark, who to ask for…';
  static const String coordinationInstructionsMissing =
      'Please add the pickup address and instructions.';
  static const String coordinationPrivacy =
      'These details are shared only with the approved NGO. They are '
      'never shown on public listings or in notifications.';
  static const String coordinationSave = 'Confirm Pickup';
  static const String coordinationUpdate = 'Save Changes';
  static String pickupConfirmed(String ngoName) =>
      'Pickup confirmed with $ngoName.';
  static String pickupUpdated(String ngoName) =>
      'Pickup details updated for $ngoName.';
  static String proposedByNgo(String time) => 'The NGO proposed $time.';

  // Cancel an approved pickup (FR-45)
  static const String cancelPickupTitle = 'Cancel this approved pickup?';
  static String cancelPickupMessage(String ngoName, String foodName) =>
      '$ngoName will be told why, and “$foodName” becomes available to '
      'other NGOs again if it is still within its safe-use deadline.';
  static const String cancelPickupConfirm = 'Cancel Pickup';
  static const String cancelPickupKeep = 'Keep pickup';
  static const List<String> cancelPickupReasonSuggestions = [
    'NGO did not respond',
    'Pickup time no longer works',
    'Food no longer available',
  ];
  static String pickupCancelled(String ngoName) =>
      'Pickup with $ngoName cancelled.';

  // -------------------------------------------------------------------
  // Notifications (FR-55, FR-57)
  // -------------------------------------------------------------------
  static const String notificationsTitle = 'Notifications';
  static const String notificationsTooltip = 'Notifications';
  static String notificationsUnreadTooltip(int count) =>
      'Notifications, $count unread';
  static const String notificationsMarkAll = 'Mark all read';
  static const String notificationsEmptyTitle = 'You’re all caught up';
  static const String notificationsEmptyMessage =
      'Updates about requests and pickups will appear here.';
  static const String notificationUnread = 'Unread';
  static const String pickupsToConfirmTitle = 'Pickups to confirm';
  static String pickupsToConfirm(int count) => count == 1
      ? '1 approved pickup needs details'
      : '$count approved pickups need details';
  static const String pickupsToConfirmSubtitle =
      'Share the pickup time and address with the NGO.';

  // -------------------------------------------------------------------
  // Divisible allocations (FR-11, FR-34 – FR-37)
  // -------------------------------------------------------------------
  static const String approvalBlockedFullyReserved =
      'All of this donation is already reserved.';
  static String approvalBlockedRemaining(String remaining) =>
      'Only $remaining is still unreserved, which is less than this request.';
  static const String approvalBlockedUnverified =
      'This NGO is not currently verified and active, so it cannot be '
      'approved.';
  static const String approvalBlockedSameNgo =
      'This NGO already has an approved pickup for this donation.';
  static String approveMessageSplit(
    String quantity,
    String foodName,
    String ngoName,
    String remainingAfter,
  ) =>
      '$quantity of “$foodName” will be reserved for $ngoName. '
      '$remainingAfter will stay open to other NGOs.';
  static String requestApprovedSplit(String ngoName, String quantity) =>
      'Request approved for $ngoName. $quantity reserved.';
  static const String quantityRequested = 'Requested (pending)';
  static const String allocationsTitle = 'Approved pickups';
  static String allocationsSubtitle(int count) => count == 1
      ? '1 NGO is collecting part of this donation'
      : '$count NGOs are collecting parts of this donation';
  static const String editLockedReserved =
      'Editing and cancelling are locked while part of this donation is '
      'reserved. Cancel the approved pickups first if plans change.';
  static String editLockedStatus(String statusLabel) =>
      'Editing and cancelling are locked because this donation is '
      '$statusLabel.';
  static const String expiredClosedNotice =
      'This donation passed its safe-use deadline. It is hidden from NGOs '
      'and its pending requests were closed. Approved pickups stay open '
      'until you or the NGO record an outcome.';

  // -------------------------------------------------------------------
  // Reschedule (FR-47) and no-show (FR-46)
  // -------------------------------------------------------------------
  static String rescheduleFromNgo(String ngoName, String time) =>
      '$ngoName asks to move the pickup to $time.';
  static String rescheduleFromDonor(String time) =>
      'You proposed $time. Waiting for the NGO to reply.';
  static const String rescheduleAccept = 'Accept';
  static const String rescheduleDecline = 'Decline';
  static const String rescheduleAccepted = 'New pickup time accepted.';
  static const String rescheduleDeclined = 'New pickup time declined.';
  static const String rescheduleDeclineTitle = 'Decline the new time?';
  static String rescheduleDeclineMessage(String ngoName) =>
      'The pickup stays at the current time. $ngoName will be told.';
  static const String rescheduleDeclineReasonLabel =
      'Reason for the NGO (optional)';
  static const String rescheduleKeep = 'Go back';
  static const String noShowAction = 'Report no-show';
  static const String noShowTitle = 'Report a no-show?';
  static String noShowMessage(String ngoName) =>
      'Use this if $ngoName did not arrive at the scheduled time. The report '
      'is recorded neutrally; you can then set a new time or cancel the '
      'pickup.';
  static const String noShowConfirm = 'Report No-show';
  static const String noShowNotesLabel = 'What happened? (optional)';
  static const String noShowReported = 'No-show reported.';
  static String noShowRecorded(String who, String when) =>
      'No-show reported by $who on $when.';

  // Collection and distribution records (shown when the NGO records them)
  static const String collectedRow = 'Collected';

  /// A collection whose quantity was never recorded (SRS FR-43). The
  /// approved quantity is never shown in its place.
  static const String quantityNotRecorded = 'Quantity not recorded';

  /// Short form for the quantity tiles.
  static const String notRecorded = 'Not recorded';
  static String unrecordedCollectionsNote(int count) => count == 1
      ? 'One collection has no recorded quantity; it is not included in '
            'the collected total.'
      : '$count collections have no recorded quantity; they are not '
            'included in the collected total.';
  static const String distributedRow = 'Distributed';
  static const String beneficiariesRow = 'People served (approx.)';
  static const String distributionNoteRow = 'NGO note';
  static const String expiredRequestLabel = 'Expired';
  static const String attentionTitleSuffix = 'need your attention';
  static String pickupsNeedAttention(int count) => count == 1
      ? '1 pickup needs your attention'
      : '$count pickups need your attention';
  static const String pickupsNeedAttentionSubtitle =
      'Confirm pickup details or reply to a new pickup time.';

  // Photos (FR-13; decision DEC-19)
  static const String photosSectionTitle = 'Photos (optional)';
  static const String photosSectionSubtitle =
      'Clear photos help NGOs judge the food. They upload when you '
      'save the donation.';
  static String photosRules(String types, String size, int count) =>
      '$types only, up to $size each, at most $count photos.';
  static String addPhotos(int have, int max) =>
      have == 0 ? 'Add photos' : 'Add photos ($have of $max)';
  static String photosFull(int max) => '$max of $max photos added';
  static const String photoFromGallery = 'Choose from gallery';
  static const String photoFromCamera = 'Take a photo';
  static String removePhoto(String name) => 'Remove photo $name';
  static String photoSemantics(String name) => 'Donation photo $name';
  static const String photoUnavailable = 'Photo unavailable';
  static const String noPhotos = 'No photographs provided.';
  static const String photosTitle = 'Photos';
  static const String uploadingPhotos = 'Uploading photos…';

  // Drafts (§6.3 Draft)
  static const String saveDraft = 'Save as draft';
  static const String draftSaved = 'Draft saved. NGOs cannot see it yet.';
  static const String draftNoticeTitle = 'Draft — not visible to NGOs';
  static const String draftNoticeMessage =
      'Publish this donation when it is ready. It is checked again when you '
      'publish, so update the times if they have passed.';
  static const String publishDraft = 'Publish donation';
  static const String draftPublished =
      'Donation published. NGOs can now see it.';

  // Pickup code and handover (FR-44; decision DEC-03)
  static const String pickupCodeTitle = 'Pickup code';
  static const String pickupCodeHint =
      'Share this code only with the NGO volunteer at the handover. They '
      'enter it to record the collection.';
  static String pickupCodeSemantics(String code) =>
      'Pickup code ${code.split('').join(' ')}';
  static const String handoverFallbackAction = 'Confirm handover without code';
  static const String handoverFallbackTitle = 'Confirm the handover?';
  static const String handoverFallbackMessage =
      'Use this only if the NGO cannot enter the pickup code (for example, '
      'no signal). The NGO can then record the collection without the code.';
  static const String handoverFallbackLabel = 'Why is the code not used?';
  static const String handoverFallbackConfirm = 'Confirm handover';
  static const String handoverConfirmed = 'Handover confirmed.';
  static const String handoverRow = 'Handover';
  static const String codeLockedDonor =
      'The NGO entered too many wrong codes. Confirm the handover in the app '
      'if the food was handed over.';

  // Cancellation cut-off and expiry (DEC-04)
  static const String cancelCutoffPassed =
      'The scheduled time has passed, so this pickup can no longer be '
      'cancelled. Report a no-show if the NGO did not come.';
  static const String pickupExpiredNote =
      'Closed at the safe-use deadline; the reserved quantity was released.';
}
