import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/issue_report_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';

/// The signed-in donor's or NGO's own issue reports (SRS FR-60), newest
/// first, with their review status and the administrator's outcome
/// (FR-61), and a button to report a new one. Shared by both roles.
class NgoIssueReportsScreen extends StatelessWidget {
  const NgoIssueReportsScreen({super.key, this.state});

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
            appBar: AppBar(title: const Text(NgoStrings.myReports)),
            body: NgoPage(
              children: [
                const DonorNotice(
                  tone: DonorTone.info,
                  message: NgoStrings.issueAdminNote,
                ),
                const SizedBox(height: DonorSpace.lg),
                FilledButton.icon(
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text(NgoStrings.reportIssue),
                  onPressed: () => openReportIssue(context, s),
                ),
                const SizedBox(height: DonorSpace.xl),
                if (reports.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.flag_outlined,
                    title: 'No reports yet',
                    message:
                        'Issues you report about a donation, your account or '
                        'a pickup appear here.',
                  )
                else
                  for (final r in reports)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.md),
                      child: DonorCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.category.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                DonorStatusChip(
                                  style: issueStyle(r.status),
                                  dense: true,
                                ),
                              ],
                            ),
                            if (r.relatedLabel.isNotEmpty)
                              DonorMetaLine(
                                icon: Icons.fastfood_outlined,
                                text: r.relatedLabel,
                              ),
                            const SizedBox(height: 4),
                            Text(r.description),
                            const SizedBox(height: 6),
                            DonorMetaLine(
                              icon: Icons.hourglass_top_rounded,
                              text:
                                  '${r.statusLabel} · ${DonorFormat.relative(r.createdAt)}',
                            ),
                            if (!r.status.isOpen && r.resolution.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: DonorNotice(
                                  tone: r.status == IssueStatus.resolved
                                      ? DonorTone.success
                                      : DonorTone.neutral,
                                  title: r.status == IssueStatus.resolved
                                      ? 'Administrator resolution'
                                      : 'Reason for dismissal',
                                  message: r.resolution,
                                ),
                              ),
                          ],
                        ),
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

/// Opens the report form; shows the confirmation when submitted.
Future<void> openReportIssue(
  BuildContext context,
  DonorState state, {
  String? requestId,
}) async {
  final sent = await Navigator.push<bool>(
    context,
    DonorPageRoute(
      builder: (_) =>
          NgoReportIssueScreen(state: state, initialRequestId: requestId),
    ),
  );
  if (sent == true && context.mounted) {
    showNgoMessage(context, NgoStrings.issueSubmitted);
  }
}

/// Report form: category, related donation / pickup and description.
class NgoReportIssueScreen extends StatefulWidget {
  const NgoReportIssueScreen({super.key, this.state, this.initialRequestId});

  final DonorState? state;
  final String? initialRequestId;

  @override
  State<NgoReportIssueScreen> createState() => _NgoReportIssueScreenState();
}

class _NgoReportIssueScreenState extends State<NgoReportIssueScreen> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  late IssueCategory _category;
  String? _requestId;

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    _requestId = widget.initialRequestId;
    _category = _requestId == null
        ? IssueCategory.account
        : IssueCategory.transaction;
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    try {
      _state.submitIssueReport(
        category: _category,
        description: _description.text,
        requestId: _category == IssueCategory.account ? '' : _requestId ?? '',
      );
      Navigator.pop(context, true);
    } catch (e) {
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    // The reporter's own pickups: an NGO's requests, or the requests on
    // a donor's donations. The state re-checks participation.
    final requests = _state.currentDonor?.role == 'NGO'
        ? _state.myNgoRequests
        : _state.myRequests;
    final needsRelated = _category != IssueCategory.account;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(NgoStrings.reportIssue)),
        body: Form(
          key: _formKey,
          child: NgoPage(
            children: [
              const DonorSectionHeader(title: 'What is it about?'),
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
              if (needsRelated) ...[
                const SizedBox(height: DonorSpace.lg),
                DropdownButtonFormField<String>(
                  initialValue: requests.any((r) => r.id == _requestId)
                      ? _requestId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Related request',
                  ),
                  items: [
                    for (final r in requests)
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(
                          '${r.donationName} · ${r.ngoName} · '
                          '${DonorFormat.relative(r.createdAt)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _requestId = v),
                  validator: (v) =>
                      v == null ? 'Choose the related request.' : null,
                ),
                if (requests.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'You have no requests yet. Choose "Account issue" '
                      'instead.',
                      style: TextStyle(color: DonorColors.muted),
                    ),
                  ),
              ],
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _description,
                minLines: 4,
                maxLines: 8,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Describe the issue',
                  hintText: 'What happened, and when?',
                  alignLabelWithHint: true,
                ),
                validator: (v) => (v ?? '').trim().length < 10
                    ? 'Please describe the issue (at least 10 characters).'
                    : null,
              ),
              const SizedBox(height: DonorSpace.sm),
              const DonorMetaLine(
                icon: Icons.info_outline,
                text: NgoStrings.issueAdminNote,
              ),
              const SizedBox(height: DonorSpace.xl),
              FilledButton.icon(
                icon: const Icon(Icons.send_rounded),
                label: const Text('Submit report'),
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
