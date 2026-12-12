import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/issue_report_model.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_donation_details_screen.dart';
import 'admin_request_details_screen.dart';
import 'admin_user_details_screen.dart';

/// Issue and complaint queue (SRS FR-61, FR-64, FR-67, §11.4), with
/// status and category filters and a search.
class AdminIssuesScreen extends StatefulWidget {
  const AdminIssuesScreen({super.key, this.state});

  final DonorState? state;

  @override
  State<AdminIssuesScreen> createState() => _AdminIssuesScreenState();
}

class _AdminIssuesScreenState extends State<AdminIssuesScreen> {
  // null = all open (submitted + in review).
  IssueStatus? _status;
  bool _openOnly = true;
  IssueCategory? _category;
  String _query = '';

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final s = _state;
    return AdminPage(
      state: s,
      title: AdminStrings.issues,
      builder: (context) {
        final list = s
            .adminIssues(status: _status, category: _category, query: _query)
            .where((r) => !_openOnly || r.status.isOpen)
            .toList();
        return [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search reports',
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search reporter, food or description',
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: DonorSpace.lg),
          const _FilterCaption('Status'),
          AdminFilterChips<String>(
            options: const ['open', 'all', 'resolved', 'dismissed'],
            selected: _openOnly
                ? 'open'
                : _status == null
                ? 'all'
                : _status!.name,
            labelOf: (v) => switch (v) {
              'open' => 'Open (${s.openIssueCount})',
              'all' => 'All',
              'resolved' => 'Resolved',
              _ => 'Dismissed',
            },
            onSelected: (v) => setState(() {
              _openOnly = v == 'open';
              _status = switch (v) {
                'resolved' => IssueStatus.resolved,
                'dismissed' => IssueStatus.dismissed,
                _ => null,
              };
            }),
          ),
          const SizedBox(height: DonorSpace.md),
          const _FilterCaption('Category'),
          AdminFilterChips<IssueCategory?>(
            options: const [null, ...IssueCategory.values],
            selected: _category,
            labelOf: (c) => c == null ? 'Any category' : c.label,
            onSelected: (c) => setState(() => _category = c),
          ),
          const SizedBox(height: DonorSpace.lg),
          if (list.isEmpty)
            const DonorEmptyState(
              icon: Icons.flag_outlined,
              title: 'No reports',
              message:
                  'Reports from donors and NGOs matching these filters '
                  'appear here.',
            )
          else
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: DonorSpace.md),
                child: _IssueCard(state: s, report: r),
              ),
        ];
      },
    );
  }
}

class _IssueCard extends StatelessWidget {
  const _IssueCard({required this.state, required this.report});

  final DonorState state;
  final IssueReportModel report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return DonorCard(
      onTap: () => Navigator.push(
        context,
        DonorPageRoute(
          builder: (_) =>
              AdminIssueDetailsScreen(issueId: report.id, state: state),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(report.category.label, style: theme.titleMedium),
              ),
              DonorStatusChip(style: issueStyle(report.status), dense: true),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            report.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          DonorMetaLine(
            icon: Icons.person_outline,
            text:
                '${report.reporterName} (${report.reporterRole}) · '
                '${DonorFormat.relative(report.createdAt)}',
          ),
          if (report.relatedLabel.isNotEmpty)
            DonorMetaLine(
              icon: Icons.fastfood_outlined,
              text: report.relatedLabel,
            ),
        ],
      ),
    );
  }
}

/// One report: details, related records, notes timeline and actions.
class AdminIssueDetailsScreen extends StatelessWidget {
  const AdminIssueDetailsScreen({super.key, required this.issueId, this.state});

  final String issueId;
  final DonorState? state;

  @override
  Widget build(BuildContext context) {
    final s = state ?? DonorState.instance;
    return AdminPage(
      state: s,
      title: 'Issue report',
      builder: (context) {
        final r = s.issueById(issueId);
        if (r == null) {
          return const [
            DonorEmptyState(
              icon: Icons.flag_outlined,
              title: 'Report not found',
              message: 'This report is not available.',
            ),
          ];
        }
        final theme = Theme.of(context).textTheme;
        return [
          DonorCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(r.category.label, style: theme.titleLarge),
                    ),
                    DonorStatusChip(style: issueStyle(r.status)),
                  ],
                ),
                const SizedBox(height: DonorSpace.md),
                Text(r.description),
                const SizedBox(height: DonorSpace.md),
                DonorMetaLine(
                  icon: Icons.schedule_rounded,
                  text:
                      '${r.reference} · Reported '
                      '${DonorFormat.dateTime(r.createdAt)}',
                ),
              ],
            ),
          ),
          const SizedBox(height: DonorSpace.xl),
          const DonorSectionHeader(title: 'Related records'),
          DonorCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                AdminLinkRow(
                  icon: Icons.person_outline,
                  title: '${r.reporterName} (${r.reporterRole})',
                  subtitle: 'Reporter account',
                  onTap: () => _push(
                    context,
                    AdminUserDetailsScreen(userId: r.reporterId, state: s),
                  ),
                ),
                if (r.relatedDonationId.isNotEmpty &&
                    s.donationRepository.getById(r.relatedDonationId) != null)
                  AdminLinkRow(
                    icon: Icons.inventory_2_outlined,
                    title: r.relatedLabel.isEmpty ? 'Donation' : r.relatedLabel,
                    subtitle: 'Related donation',
                    onTap: () => _push(
                      context,
                      AdminDonationDetailsScreen(
                        donationId: r.relatedDonationId,
                        state: s,
                      ),
                    ),
                  ),
                if (r.relatedRequestId.isNotEmpty &&
                    s.requestRepository.getById(r.relatedRequestId) != null)
                  AdminLinkRow(
                    icon: Icons.local_shipping_outlined,
                    title: 'Pickup request',
                    subtitle: r.opensDispute && r.status.isOpen
                        ? 'Related pickup · disputed until resolved'
                        : 'Related pickup',
                    onTap: () => _push(
                      context,
                      AdminRequestDetailsScreen(
                        requestId: r.relatedRequestId,
                        state: s,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (!r.status.isOpen) ...[
            const SizedBox(height: DonorSpace.xl),
            const DonorSectionHeader(title: 'Outcome'),
            DonorNotice(
              tone: r.status == IssueStatus.resolved
                  ? DonorTone.success
                  : DonorTone.neutral,
              title: r.status.label,
              message:
                  '${r.resolution}\n${r.decidedBy} · '
                  '${r.decidedAt == null ? '' : DonorFormat.dateTime(r.decidedAt!)}',
            ),
          ],
          const SizedBox(height: DonorSpace.xl),
          const DonorSectionHeader(title: 'Review history'),
          if (r.events.isEmpty)
            const DonorNotice(
              tone: DonorTone.neutral,
              message: 'No administrator activity yet.',
            )
          else
            DonorCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final e in r.events)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.isStatusChange
                                ? '${e.fromStatus!.label} → ${e.toStatus!.label}'
                                : 'Note',
                            style: theme.titleSmall,
                          ),
                          Text(e.text),
                          Text(
                            '${e.actorName} · ${DonorFormat.dateTime(e.at)}',
                            style: theme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (r.status.isOpen) ...[
            const SizedBox(height: DonorSpace.xl),
            if (r.status == IssueStatus.open) ...[
              FilledButton.tonalIcon(
                icon: const Icon(Icons.manage_search_rounded),
                label: const Text('Start review'),
                onPressed: () => runAdminAction(
                  context,
                  () => s.startIssueReview(r.id),
                  success: 'Report moved to review.',
                ),
              ),
              const SizedBox(height: DonorSpace.md),
            ],
            OutlinedButton.icon(
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('Add internal note'),
              onPressed: () => _note(context, s, r.id),
            ),
            const SizedBox(height: DonorSpace.md),
            if (s.requestRepository.getById(r.relatedRequestId)?.status ==
                PickupRequestStatus.disputed) ...[
              // §6.2 Disputed: the administrator decides how it ends.
              const DonorNotice(
                tone: DonorTone.warning,
                icon: Icons.report_gmailerrorred,
                title: AdminStrings.disputeTitle,
                message: AdminStrings.disputeMessage,
              ),
              const SizedBox(height: DonorSpace.md),
            ],
            FilledButton.icon(
              icon: const Icon(Icons.task_alt_rounded),
              label: const Text('Resolve'),
              onPressed: () => _close(context, s, r.id, resolve: true),
            ),
            const SizedBox(height: DonorSpace.md),
            // Only the transaction report behind the dispute can end it.
            if (r.category == IssueCategory.transaction &&
                s.requestRepository.getById(r.relatedRequestId)?.status ==
                    PickupRequestStatus.disputed) ...[
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: DonorColors.danger,
                ),
                icon: const Icon(Icons.event_busy_outlined),
                label: const Text(AdminStrings.resolveCancelPickup),
                onPressed: () =>
                    _close(context, s, r.id, resolve: true, cancel: true),
              ),
              const SizedBox(height: DonorSpace.md),
            ],
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: DonorColors.danger,
              ),
              icon: const Icon(Icons.do_not_disturb_on_outlined),
              label: const Text('Dismiss with reason'),
              onPressed: () => _close(context, s, r.id, resolve: false),
            ),
          ],
        ];
      },
    );
  }

  void _push(BuildContext context, Widget screen) =>
      Navigator.push(context, DonorPageRoute(builder: (_) => screen));

  Future<void> _note(BuildContext context, DonorState s, String id) async {
    final text = await askAdminReason(
      context,
      title: 'Add a note',
      message:
          'Internal note for administrators. The reporter does not see it.',
      confirmLabel: 'Add note',
      fieldLabel: 'Note',
      destructive: false,
      icon: Icons.note_add_outlined,
    );
    if (text == null || !context.mounted) return;
    runAdminAction(
      context,
      () => s.addIssueNote(id, text),
      success: 'Note added.',
    );
  }

  Future<void> _close(
    BuildContext context,
    DonorState s,
    String id, {
    required bool resolve,
    bool cancel = false,
  }) async {
    final text = await askAdminReason(
      context,
      title: cancel
          ? AdminStrings.resolveCancelTitle
          : resolve
          ? 'Resolve report?'
          : 'Dismiss report?',
      message: cancel
          ? AdminStrings.resolveCancelMessage
          : resolve
          ? 'Describe what was done. The reporter is told the report was '
                'resolved.'
          : 'Explain why no action is needed. The reporter is told the '
                'report was dismissed.',
      confirmLabel: cancel
          ? AdminStrings.resolveCancelConfirm
          : resolve
          ? 'Resolve'
          : 'Dismiss',
      fieldLabel: resolve ? 'Resolution' : 'Reason',
      destructive: !resolve || cancel,
      icon: resolve ? Icons.task_alt_rounded : null,
    );
    if (text == null || !context.mounted) return;
    runAdminAction(
      context,
      () => resolve
          ? s.resolveIssue(id, resolution: text, cancelPickup: cancel)
          : s.dismissIssue(id, reason: text),
      success: cancel
          ? AdminStrings.resolveCancelDone
          : resolve
          ? 'Report resolved.'
          : 'Report dismissed.',
    );
  }
}

/// Small caption above a filter chip row, so stacked groups read as
/// labelled groups instead of one undifferentiated chip cloud.
class _FilterCaption extends StatelessWidget {
  const _FilterCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.sm, left: 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: DonorColors.muted,
        ),
      ),
    );
  }
}
