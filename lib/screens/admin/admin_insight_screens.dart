import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/audit_log_model.dart';
import '../../models/notification_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donor/donor_components.dart';
import '../donor/donor_notifications_screen.dart';
import 'admin_donation_details_screen.dart';
import 'admin_issue_screens.dart';
import 'admin_request_details_screen.dart';
import 'admin_verification_screens.dart';

/// Reporting period for the admin reports.
enum ReportPeriod { week, month, all }

extension ReportPeriodX on ReportPeriod {
  String get label => switch (this) {
    ReportPeriod.week => 'Last 7 days',
    ReportPeriod.month => 'Last 30 days',
    ReportPeriod.all => 'All time',
  };

  DateTime? since(DateTime now) => switch (this) {
    ReportPeriod.week => now.subtract(const Duration(days: 7)),
    ReportPeriod.month => now.subtract(const Duration(days: 30)),
    ReportPeriod.all => null,
  };
}

/// Platform reports and impact summary (SRS FR-54, FR-69). Every figure
/// is computed from the shared in-memory data; nothing is hardcoded.
class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key, this.state});

  final DonorState? state;

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  ReportPeriod _period = ReportPeriod.all;

  @override
  Widget build(BuildContext context) {
    final s = widget.state ?? DonorState.instance;
    return AdminPage(
      state: s,
      title: AdminStrings.reports,
      builder: (context) {
        final report = s.platformReport(since: _period.since(DateTime.now()));
        return [
          AdminFilterChips<ReportPeriod>(
            options: ReportPeriod.values,
            selected: _period,
            labelOf: (p) => p.label,
            onSelected: (p) => setState(() => _period = p),
          ),
          const SizedBox(height: DonorSpace.lg),
          if (report.isEmpty)
            const DonorEmptyState(
              icon: Icons.insights_outlined,
              title: 'No activity in this period',
              message:
                  'Choose a longer period, or check back once donors and '
                  'NGOs have used FoodLink.',
            )
          else ...[
            const DonorSectionHeader(title: 'Impact'),
            _Figures(
              figures: [
                ('People served (approx.)', '${report.peopleServed}'),
                ('Collections', '${report.collections}'),
                ('Distributions', '${report.distributions}'),
                ('Completed donations', '${report.completedDonations}'),
              ],
            ),
            const SizedBox(height: DonorSpace.lg),
            _QuantityCard(
              title: 'Food quantities',
              rows: [
                ('Listed', report.quantityListed),
                ('Collected', report.quantityCollected),
                ('Distributed', report.quantityDistributed),
              ],
            ),
            const SizedBox(height: DonorSpace.xl),
            const DonorSectionHeader(title: 'Donations'),
            _Figures(
              figures: [
                ('Created', '${report.donationsCreated}'),
                ('Expired', '${report.expiredDonations}'),
                ('Cancelled', '${report.cancelledDonations}'),
                ('Removed by admin', '${report.removedDonations}'),
              ],
            ),
            const SizedBox(height: DonorSpace.xl),
            const DonorSectionHeader(title: 'Pickup requests'),
            _Figures(
              figures: [
                ('Requests made', '${report.requestsMade}'),
                ('Approved', '${report.requestsApproved}'),
                ('Rejected', '${report.requestsRejected}'),
                ('Cancelled / expired', '${report.requestsCancelled}'),
                ('No-shows reported', '${report.noShows}'),
                ('Refused at collection', '${report.refusedAtCollection}'),
              ],
            ),
            const SizedBox(height: DonorSpace.xl),
            const DonorSectionHeader(title: 'Participation'),
            _Figures(
              figures: [
                ('NGOs that requested', '${report.participatingNgos}'),
                ('Verified NGOs (now)', '${report.verifiedNgos}'),
                ('Active users', '${report.activeUsers}'),
              ],
            ),
            const SizedBox(height: DonorSpace.xl),
            const DonorSectionHeader(title: 'Issues and disputes'),
            _Figures(
              figures: [
                ('Reported', '${report.issuesReported}'),
                ('Open', '${report.issuesOpen}'),
                ('Resolved', '${report.issuesResolved}'),
                ('Disputed pickups', '${report.disputes}'),
              ],
            ),
          ],
          const SizedBox(height: DonorSpace.lg),
          const DonorMetaLine(
            icon: Icons.info_outline,
            text:
                'Beneficiary figures are aggregate counts entered by NGOs; '
                'no individual identities are stored (BR-18). Prototype data '
                'lives only in this app session.',
          ),
        ];
      },
    );
  }
}

class _Figures extends StatelessWidget {
  const _Figures({required this.figures});

  final List<(String, String)> figures;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, c) {
        final columns = c.maxWidth > 520 ? 3 : 2;
        final width = (c.maxWidth - (columns - 1) * DonorSpace.md) / columns;
        return Wrap(
          spacing: DonorSpace.md,
          runSpacing: DonorSpace.md,
          children: [
            for (final f in figures)
              SizedBox(
                width: width,
                child: Semantics(
                  label: '${f.$1}: ${f.$2}',
                  excludeSemantics: true,
                  child: DonorCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          f.$2,
                          style: theme.headlineSmall?.copyWith(
                            color: DonorColors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(f.$1, style: theme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _QuantityCard extends StatelessWidget {
  const _QuantityCard({required this.title, required this.rows});

  final String title;
  final List<(String, Map<String, double>)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    String text(Map<String, double> m) => m.isEmpty
        ? 'None'
        : (m.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
              .map((e) => DonorFormat.quantity(e.value, e.key))
              .join(' · ');
    return DonorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.titleMedium),
          const SizedBox(height: DonorSpace.sm),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 92,
                    child: Text(r.$1, style: theme.bodySmall),
                  ),
                  Expanded(child: Text(text(r.$2))),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'Quantities are totalled per unit; units are never mixed.',
            style: theme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Audit log (SRS FR-68, BR-16, NFR-10): every recorded transition and
/// administrator action, newest first, filterable by record type.
class AdminAuditLogScreen extends StatefulWidget {
  const AdminAuditLogScreen({super.key, this.state});

  final DonorState? state;

  @override
  State<AdminAuditLogScreen> createState() => _AdminAuditLogScreenState();
}

class _AdminAuditLogScreenState extends State<AdminAuditLogScreen> {
  AuditTargetType? _type;
  bool _adminOnly = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = widget.state ?? DonorState.instance;
    return AdminPage(
      state: s,
      title: AdminStrings.auditLog,
      builder: (context) {
        final entries = s.auditLog(
          targetType: _type,
          adminActionsOnly: _adminOnly,
          query: _query,
        );
        return [
          const DonorNotice(
            tone: DonorTone.info,
            message: AdminStrings.prototypeAuditNote,
          ),
          const SizedBox(height: DonorSpace.lg),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search actor, record, action or reason',
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: DonorSpace.md),
          AdminFilterChips<AuditTargetType?>(
            options: const [null, ...AuditTargetType.values],
            selected: _type,
            labelOf: (t) => t == null ? 'All records' : t.label,
            onSelected: (t) => setState(() => _type = t),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Administrator actions only'),
            value: _adminOnly,
            onChanged: (v) => setState(() => _adminOnly = v),
          ),
          if (entries.isEmpty)
            const DonorEmptyState(
              icon: Icons.history_rounded,
              title: 'No matching entries',
              message: 'Recorded actions matching these filters appear here.',
            )
          else
            DonorCard(
              child: Column(
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    AuditEntryTile(entry: entries[i]),
                  ],
                ],
              ),
            ),
        ];
      },
    );
  }
}

/// Administrator notifications (SRS FR-55, FR-57): the shared list,
/// opening the related verification queue, issue, request or donation.
class AdminNotificationsScreen extends StatelessWidget {
  const AdminNotificationsScreen({super.key, this.state});

  final DonorState? state;

  static Widget? targetFor(DonorState s, NotificationModel n) {
    if (n.type.startsWith('verification')) {
      return AdminVerificationQueueScreen(state: s);
    }
    if (n.type == 'issueReported') return AdminIssuesScreen(state: s);
    if (n.relatedRequestId.isNotEmpty &&
        s.requestRepository.getById(n.relatedRequestId) != null) {
      return AdminRequestDetailsScreen(requestId: n.relatedRequestId, state: s);
    }
    if (n.relatedDonationId.isNotEmpty &&
        s.donationRepository.getById(n.relatedDonationId) != null) {
      return AdminDonationDetailsScreen(
        donationId: n.relatedDonationId,
        state: s,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return DonorNotificationsScreen(state: state, targetFor: targetFor);
  }
}
