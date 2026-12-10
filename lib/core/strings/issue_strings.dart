/// User-facing strings for issue reports (SRS FR-60, FR-61), shared by
/// the Donor and NGO screens. Centralised so Urdu can be added later
/// (NFR-12).
class IssueStrings {
  IssueStrings._();

  static const String reportIssue = 'Report an issue';
  static const String myReports = 'My reports';
  static const String reportDetails = 'Report details';
  static const String whatAbout = 'What is it about?';
  static const String relatedDonation = 'Related donation';
  static const String relatedRequest = 'Related pickup request';
  static const String chooseDonation = 'Choose the related donation.';
  static const String chooseRequest = 'Choose the related pickup request.';
  static const String noDonations =
      'You have no donations to report. Choose "Account issue" instead.';
  static const String noRequests =
      'You have no pickup requests yet. Choose "Account issue" instead.';
  static const String describe = 'Describe the issue';
  static const String describeHint = 'What happened, and when?';
  static const String describeTooShort =
      'Please describe the issue (at least 10 characters).';
  static const String submit = 'Submit report';
  static const String submittedTitle = 'Report sent';
  static String submittedMessage(String reference) =>
      'Your report $reference was sent. An administrator will review it '
      'and record the outcome, which you can follow in My reports.';
  static const String viewMyReports = 'View my reports';
  static const String done = 'Done';
  static const String disputeWarningTitle = 'This will dispute the pickup';
  static const String disputeWarning =
      'Reporting a pickup or transaction issue marks this pickup as '
      'Disputed. It is paused for both of you until an administrator '
      'resolves the report. Use "Donation issue" for a problem with the '
      'listing itself.';
  static const String disputeLinked =
      'This report disputed the related pickup. It stays paused until an '
      'administrator resolves the report.';
  static const String adminNote =
      'An administrator reviews each report and records the outcome here. '
      'Only you and administrators can see your reports. Prototype: '
      'reports are kept only for this app session.';
  static const String noReportsTitle = 'No reports yet';
  static const String noReportsMessage =
      'Issues you report about a donation, your account or a pickup '
      'appear here.';
  static const String notFoundTitle = 'Report not found';
  static const String notFoundMessage =
      'This report does not exist or belongs to another account.';
  static const String resolutionTitle = 'Administrator resolution';
  static const String dismissalTitle = 'Reason for dismissal';
  static const String timelineTitle = 'Status history';
  static const String awaitingOutcome =
      'No outcome yet. You will be notified when an administrator decides.';
}
