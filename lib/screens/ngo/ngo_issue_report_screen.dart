// The issue-report screens are shared by donors and NGOs (SRS FR-60) and
// live in `screens/issues/issue_report_screens.dart`. These names are
// kept so existing NGO and donor code keeps compiling.
import '../issues/issue_report_screens.dart';

export '../issues/issue_report_screens.dart';

/// The signed-in user's own reports (donor or NGO).
typedef NgoIssueReportsScreen = MyReportsScreen;

/// The report form (donor or NGO).
typedef NgoReportIssueScreen = ReportIssueScreen;
