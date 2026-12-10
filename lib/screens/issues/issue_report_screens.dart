import 'package:flutter/material.dart';

import '../../core/strings/issue_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/issue_report_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';

/// Issue reports for donors and NGOs (SRS FR-60), with the administrator
/// outcome (FR-61). Shared by both roles; every rule (participation,
/// ownership, duplicates, the link to a pickup dispute) is enforced in
/// [DonorState.submitIssueReport], not here.
///
/// A report (complaint) and a pickup dispute are different records: the
/// report has its own Submitted → In review → Resolved / Dismissed
/// lifecycle; only a pickup or transaction report about an active pickup
/// also puts that pickup into the §6.2 "Disputed" status.

/// Opens the report form. [requestId] or [donationId] preselects the
/// related record. Returns the report when one was sent.
Future<IssueReportModel?> openReportIssue(
  BuildContext context,
  DonorState state, {
  String? requestId,
  String? donationId,
}) {
  return Navigator.push<IssueReportModel>(
    context,
    DonorPageRoute(
      builder: (_) => ReportIssueScreen(
        state: state,
        initialRequestId: requestId,
        initialDonationId: donationId,
      ),
    ),
  );
}

/// Opens the signed-in user's own reports.
Future<void> openMyReports(BuildContext context, DonorState state) {
  return Navigator.push<void>(
    context,
    DonorPageRoute(builder: (_) => MyReportsScreen(state: state)),
  );
}

/// The signed-in donor's or NGO's own reports, newest first. Nobody else's
/// reports are ever listed ([DonorState.myIssueReports]).
class MyReportsScreen extends StatelessWidget {
  const MyReportsScreen({super.key, this.state});

  final DonorState? state;

  @override
  Widget build(BuildContext context) {
    final s = state ?? DonorState.instance;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: s,
        builder: (context, _) {
          final reports = s.myIssueReports;
          return Scaffold(
            appBar: AppBar(title: const Text(IssueStrings.myReports)),
            body: NgoPage(
              children: [
                const DonorNotice(
                  tone: DonorTone.info,
                  message: IssueStrings.adminNote,
                ),
                const SizedBox(height: DonorSpace.lg),
                FilledButton.icon(
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text(IssueStrings.reportIssue),
                  onPressed: () => openReportIssue(context, s),
                ),
                const SizedBox(height: DonorSpace.xl),
                if (reports.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.flag_outlined,
                    title: IssueStrings.noReportsTitle,
                    message: IssueStrings.noReportsMessage,
                  )
                else
                  for (final r in reports)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.md),
                      child: _ReportCard(report: r, state: s),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.state});

  final IssueReportModel report;
  final DonorState state;

  @override
  Widget build(BuildContext context) {
    final r = report;
    return Semantics(
      button: true,
      label: '${r.category.label}, ${r.status.label}. Open report details.',
      child: InkWell(
        borderRadius: BorderRadius.circular(DonorRadius.card),
        onTap: () => Navigator.push<void>(
          context,
          DonorPageRoute(
            builder: (_) =>
                IssueReportDetailsScreen(reportId: r.id, state: state),
          ),
        ),
        child: DonorCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      r.category.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  DonorStatusChip(style: issueStyle(r.status), dense: true),
                ],
              ),
              if (r.relatedLabel.isNotEmpty)
                DonorMetaLine(
                  icon: Icons.fastfood_outlined,
                  text: r.relatedLabel,
                ),
              const SizedBox(height: 4),
              Text(r.description, maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              DonorMetaLine(
                icon: Icons.hourglass_top_rounded,
                text:
                    '${r.reference} · ${r.statusLabel} · '
                    '${DonorFormat.relative(r.createdAt)}',
              ),
              if (!r.status.isOpen && r.resolution.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _OutcomeNotice(report: r),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OutcomeNotice extends StatelessWidget {
  const _OutcomeNotice({required this.report});

  final IssueReportModel report;

  @override
  Widget build(BuildContext context) {
    final resolved = report.status == IssueStatus.resolved;
    return DonorNotice(
      tone: resolved ? DonorTone.success : DonorTone.neutral,
      title: resolved
          ? IssueStrings.resolutionTitle
          : IssueStrings.dismissalTitle,
      message: report.resolution,
    );
  }
}

/// One of the signed-in user's reports: details, status history and the
/// administrator's outcome. Administrator notes are internal and not
/// shown; another user's report is "not found" ([DonorState.issueById]).
class IssueReportDetailsScreen extends StatelessWidget {
  const IssueReportDetailsScreen({
    super.key,
    required this.reportId,
    this.state,
  });

  final String reportId;
  final DonorState? state;

  @override
  Widget build(BuildContext context) {
    final s = state ?? DonorState.instance;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: s,
        builder: (context, _) {
          final r = s.issueById(reportId);
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: const Text(IssueStrings.reportDetails)),
            body: NgoPage(
              children: r == null
                  ? const [
                      DonorEmptyState(
                        icon: Icons.flag_outlined,
                        title: IssueStrings.notFoundTitle,
                        message: IssueStrings.notFoundMessage,
                      ),
                    ]
                  : [
                      DonorCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.category.label,
                                    style: theme.titleLarge,
                                  ),
                                ),
                                DonorStatusChip(style: issueStyle(r.status)),
                              ],
                            ),
                            const SizedBox(height: DonorSpace.sm),
                            DonorMetaLine(
                              icon: Icons.tag_rounded,
                              text: 'Reference ${r.reference}',
                            ),
                            DonorMetaLine(
                              icon: Icons.schedule_rounded,
                              text: 'Sent ${DonorFormat.dateTime(r.createdAt)}',
                            ),
                            if (r.relatedLabel.isNotEmpty)
                              DonorMetaLine(
                                icon: Icons.fastfood_outlined,
                                text: r.relatedLabel,
                              ),
                            const SizedBox(height: DonorSpace.md),
                            Text(r.description),
                          ],
                        ),
                      ),
                      if (r.opensDispute && r.status.isOpen) ...[
                        const SizedBox(height: DonorSpace.lg),
                        const DonorNotice(
                          tone: DonorTone.warning,
                          icon: Icons.report_gmailerrorred,
                          message: IssueStrings.disputeLinked,
                        ),
                      ],
                      const SizedBox(height: DonorSpace.lg),
                      if (r.status.isOpen)
                        DonorNotice(
                          tone: DonorTone.info,
                          title: r.statusLabel,
                          message: IssueStrings.awaitingOutcome,
                        )
                      else if (r.resolution.isNotEmpty)
                        _OutcomeNotice(report: r),
                      const SizedBox(height: DonorSpace.xl),
                      const DonorSectionHeader(
                        title: IssueStrings.timelineTitle,
                      ),
                      DonorCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DonorMetaLine(
                              icon: Icons.flag_outlined,
                              text:
                                  '${IssueStatus.open.label} · '
                                  '${DonorFormat.dateTime(r.createdAt)}',
                            ),
                            for (final e in r.statusTimeline)
                              DonorMetaLine(
                                icon: Icons.arrow_forward_rounded,
                                text:
                                    '${e.toStatus!.label} · '
                                    '${DonorFormat.dateTime(e.at)}',
                              ),
                          ],
                        ),
                      ),
                    ],
            ),
          );
        },
      ),
    );
  }
}

/// Report form: category, the related donation or pickup, and a
/// description. After sending, the form is replaced by a confirmation
/// with the report reference.
class ReportIssueScreen extends StatefulWidget {
  const ReportIssueScreen({
    super.key,
    this.state,
    this.initialRequestId,
    this.initialDonationId,
  });

  final DonorState? state;
  final String? initialRequestId;
  final String? initialDonationId;

  @override
  State<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends State<ReportIssueScreen> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  late IssueCategory _category;
  String? _requestId;
  String? _donationId;
  bool _sending = false;
  IssueReportModel? _sent;

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    _requestId = widget.initialRequestId;
    _donationId = widget.initialDonationId;
    _category = _requestId != null
        ? IssueCategory.transaction
        : _donationId != null
        ? IssueCategory.donation
        : IssueCategory.account;
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  bool get _isNgo => _state.currentDonor?.role == 'NGO';

  /// The reporter's own pickups: an NGO's requests, or the requests on a
  /// donor's donations.
  List<PickupRequestModel> get _requests =>
      _isNgo ? _state.myNgoRequests : _state.myRequests;

  /// Donations the reporter may report: a donor's own listings; for an
  /// NGO, listings it requested or can browse now.
  List<DonationModel> get _donations {
    if (!_isNgo) return _state.myDonations;
    final seen = <String>{};
    final list = <DonationModel>[];
    for (final r in _state.myNgoRequests) {
      final d = _state.donationRepository.getById(r.donationId);
      if (d != null && seen.add(d.id)) list.add(d);
    }
    for (final d in _state.ngoAvailableDonations) {
      if (seen.add(d.id)) list.add(d);
    }
    return list;
  }

  void _submit() {
    if (_sending) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      final report = _state.submitIssueReport(
        category: _category,
        description: _description.text,
        requestId: _category == IssueCategory.transaction
            ? _requestId ?? ''
            : '',
        donationId: _category == IssueCategory.donation
            ? _donationId ?? ''
            : '',
      );
      setState(() {
        _sent = report;
        _sending = false;
      });
    } catch (e) {
      // The form keeps every value so the reporter can correct it.
      setState(() => _sending = false);
      showDonorSnack(context, _errorText(e), error: true);
    }
  }

  static String _errorText(Object e) {
    if (e is ArgumentError) return '${e.message}';
    if (e is StateError) return e.message;
    return 'The report could not be sent. Your text is kept; please try '
        'again.';
  }

  @override
  Widget build(BuildContext context) {
    final sent = _sent;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(IssueStrings.reportIssue)),
        body: sent != null ? _confirmation(sent) : _form(context),
      ),
    );
  }

  Widget _confirmation(IssueReportModel report) {
    return NgoPage(
      children: [
        DonorNotice(
          tone: DonorTone.success,
          icon: Icons.check_circle_outline_rounded,
          title: IssueStrings.submittedTitle,
          message: IssueStrings.submittedMessage(report.reference),
        ),
        if (report.opensDispute) ...[
          const SizedBox(height: DonorSpace.md),
          const DonorNotice(
            tone: DonorTone.warning,
            icon: Icons.report_gmailerrorred,
            message: IssueStrings.disputeLinked,
          ),
        ],
        const SizedBox(height: DonorSpace.xl),
        FilledButton(
          onPressed: () => Navigator.pop(context, report),
          child: const Text(IssueStrings.done),
        ),
        const SizedBox(height: DonorSpace.md),
        OutlinedButton(
          onPressed: () => Navigator.pushReplacement(
            context,
            DonorPageRoute(builder: (_) => MyReportsScreen(state: _state)),
            result: report,
          ),
          child: const Text(IssueStrings.viewMyReports),
        ),
      ],
    );
  }

  Widget _form(BuildContext context) {
    final requests = _requests;
    final donations = _donations;
    final disputeWarning =
        _category == IssueCategory.transaction &&
        _requestId != null &&
        _state.wouldOpenDispute(_requestId!);
    return Form(
      key: _formKey,
      child: NgoPage(
        children: [
          const DonorSectionHeader(title: IssueStrings.whatAbout),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in IssueCategory.values)
                ChoiceChip(
                  label: Text(c.label),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          if (_category == IssueCategory.transaction) ...[
            const SizedBox(height: DonorSpace.lg),
            DropdownButtonFormField<String>(
              key: const ValueKey('issue-request-field'),
              initialValue: requests.any((r) => r.id == _requestId)
                  ? _requestId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: IssueStrings.relatedRequest,
              ),
              items: [
                for (final r in requests)
                  DropdownMenuItem(
                    value: r.id,
                    child: Text(
                      '${r.donationName} · ${r.ngoName} · ${r.status.label}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _requestId = v),
              validator: (v) => v == null ? IssueStrings.chooseRequest : null,
            ),
            if (requests.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  IssueStrings.noRequests,
                  style: TextStyle(color: DonorColors.muted),
                ),
              ),
            if (disputeWarning) ...[
              const SizedBox(height: DonorSpace.md),
              const DonorNotice(
                tone: DonorTone.warning,
                icon: Icons.report_gmailerrorred,
                title: IssueStrings.disputeWarningTitle,
                message: IssueStrings.disputeWarning,
              ),
            ],
          ],
          if (_category == IssueCategory.donation) ...[
            const SizedBox(height: DonorSpace.lg),
            DropdownButtonFormField<String>(
              key: const ValueKey('issue-donation-field'),
              initialValue: donations.any((d) => d.id == _donationId)
                  ? _donationId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: IssueStrings.relatedDonation,
              ),
              items: [
                for (final d in donations)
                  DropdownMenuItem(
                    value: d.id,
                    child: Text(
                      '${d.foodName} · ${d.status.label}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _donationId = v),
              validator: (v) => v == null ? IssueStrings.chooseDonation : null,
            ),
            if (donations.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  IssueStrings.noDonations,
                  style: TextStyle(color: DonorColors.muted),
                ),
              ),
          ],
          const SizedBox(height: DonorSpace.lg),
          TextFormField(
            key: const ValueKey('issue-description-field'),
            controller: _description,
            minLines: 4,
            maxLines: 8,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: IssueStrings.describe,
              hintText: IssueStrings.describeHint,
              alignLabelWithHint: true,
            ),
            validator: (v) => (v ?? '').trim().length < 10
                ? IssueStrings.describeTooShort
                : null,
          ),
          const SizedBox(height: DonorSpace.sm),
          const DonorMetaLine(
            icon: Icons.info_outline,
            text: IssueStrings.adminNote,
          ),
          const SizedBox(height: DonorSpace.xl),
          FilledButton.icon(
            icon: const Icon(Icons.send_rounded),
            label: const Text(IssueStrings.submit),
            onPressed: _sending ? null : _submit,
          ),
        ],
      ),
    );
  }
}
