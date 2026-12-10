import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../models/issue_report_model.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_issue_screens.dart';
import 'admin_request_details_screen.dart';

/// Admin donation details: full listing information, quantities and
/// allocations, its pickup requests, related reports and audit history,
/// and moderation (SRS FR-62, FR-67): hide for review / restore, and
/// removal of listings that are still Available or Requested, each with
/// a recorded reason. No edit or cancel actions here.
class AdminDonationDetailsScreen extends StatelessWidget {
  const AdminDonationDetailsScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  String _removalNote(DonationModel donation) {
    switch (donation.status) {
      case DonationStatus.reserved:
      case DonationStatus.collected:
      case DonationStatus.delivered:
        final note =
            'This listing cannot be removed because it is ${donation.status.label}.';
        if (donation.status == DonationStatus.reserved) {
          return '$note It has an approved pickup request in progress.';
        }
        return note;
      case DonationStatus.cancelled:
        return 'This listing was already cancelled by the donor.';
      case DonationStatus.removed:
        return 'This listing was already removed by an administrator.';
      case DonationStatus.available:
      case DonationStatus.requested:
        return '';
    }
  }

  Future<void> _remove(BuildContext context, DonorState state) async {
    final reason = await askAdminReason(
      context,
      title: 'Remove this listing?',
      message:
          'The listing will be marked Removed and will no longer be '
          'available for new pickup requests. Any pending requests for it '
          'will be cancelled. The record and its history are kept.',
      confirmLabel: 'Remove Listing',
      suggestions: AdminStrings.moderationSuggestions,
    );
    if (reason == null || !context.mounted) return;
    runAdminAction(
      context,
      () => state.removeDonation(donationId, reason: reason),
      success: 'Listing removed.',
    );
  }

  Future<void> _hide(BuildContext context, DonorState state) async {
    final reason = await askAdminReason(
      context,
      title: 'Hide for review?',
      message:
          'NGOs will not see this listing and pending requests cannot be '
          'approved until you restore it. The donor is told it is under '
          'review.',
      confirmLabel: 'Hide listing',
      suggestions: AdminStrings.moderationSuggestions,
      icon: Icons.visibility_off_outlined,
    );
    if (reason == null || !context.mounted) return;
    runAdminAction(
      context,
      () => state.hideDonation(donationId, reason: reason),
      success: 'Listing hidden for review.',
    );
  }

  Future<void> _restore(BuildContext context, DonorState state) async {
    final reason = await askAdminReason(
      context,
      title: 'Restore listing?',
      message: 'The listing becomes visible to NGOs again.',
      confirmLabel: 'Restore',
      suggestions: const ['Review complete, no problem found'],
      destructive: false,
      icon: Icons.visibility_outlined,
    );
    if (reason == null || !context.mounted) return;
    runAdminAction(
      context,
      () => state.restoreDonation(donationId, reason: reason),
      success: 'Listing restored.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final donation = state.donationRepository.getById(donationId);
          if (donation == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('Donation Details')),
              body: const DonorBody(
                child: Padding(
                  padding: EdgeInsets.all(DonorSpace.page),
                  child: DonorCard(
                    child: DonorEmptyState(
                      icon: Icons.restaurant,
                      title: 'Donation not found',
                      message: 'This donation may have been removed.',
                    ),
                  ),
                ),
              ),
            );
          }
          final requests = state.requestsFor(donation.id);
          final removable =
              donation.status == DonationStatus.available ||
              donation.status == DonationStatus.requested;
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: const Text('Donation Details')),
            body: DonorBody(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DonorCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CategoryAvatar(
                                category: donation.category,
                                size: 48,
                              ),
                              const SizedBox(width: DonorSpace.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      donation.foodName,
                                      style: theme.titleLarge,
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        DonorStatusChip.donation(
                                          donation.status,
                                          dense: true,
                                        ),
                                        if (donation.underReview)
                                          const DonorStatusChip(
                                            dense: true,
                                            style: DonorStatusStyle(
                                              label: 'Under review',
                                              foreground: DonorColors.warning,
                                              background:
                                                  DonorColors.warningSoft,
                                              icon:
                                                  Icons.visibility_off_outlined,
                                              description: '',
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: DonorSpace.sm),
                              DeadlineRing(donation: donation, size: 54),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.lg),
                          const Divider(height: 1),
                          DonorInfoRow(
                            icon: Icons.category_outlined,
                            label: 'Category',
                            value: donation.category,
                          ),
                          DonorInfoRow(
                            icon: Icons.inventory_2_outlined,
                            label: 'Quantity',
                            value: DonorFormat.quantity(
                              donation.quantity,
                              donation.unit,
                            ),
                          ),
                          DonorInfoRow(
                            icon: Icons.pie_chart_outline_rounded,
                            label: 'Reserved / collected / open',
                            value: () {
                              final q = state.quantitiesFor(donation);
                              String f(double v) =>
                                  DonorFormat.quantity(v, donation.unit);
                              return '${f(q.reserved)} / ${f(q.collected)} / '
                                  '${f(q.availableToNgos)}';
                            }(),
                          ),
                          DonorInfoRow(
                            icon: Icons.call_split_rounded,
                            label: 'Allocation',
                            value: donation.divisible
                                ? 'Divisible: several NGOs may share it'
                                : 'Single lot: one NGO collects all',
                          ),
                          DonorInfoRow(
                            icon: Icons.volunteer_activism_outlined,
                            label: 'Donor',
                            value: donation.donorName,
                          ),
                          DonorInfoRow(
                            icon: Icons.event_available_outlined,
                            label: 'Safe-use deadline',
                            value: DonorFormat.dateTime(
                              donation.safeUseDeadline,
                            ),
                          ),
                          if (donation.isExpired)
                            const Padding(
                              padding: EdgeInsets.only(bottom: DonorSpace.sm),
                              child: DonorNotice(
                                tone: DonorTone.danger,
                                message:
                                    'Expired — past its safe-use deadline.',
                              ),
                            ),
                          DonorInfoRow(
                            icon: Icons.schedule_outlined,
                            label: 'Pickup window',
                            value: DonorFormat.window(
                              donation.pickupStart,
                              donation.pickupEnd,
                            ),
                          ),
                          DonorInfoRow(
                            icon: Icons.place_outlined,
                            label: 'Pickup area',
                            value: donation.pickupArea,
                          ),
                          if (donation.notes.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.notes_outlined,
                              label: 'Notes',
                              value: donation.notes,
                            ),
                          DonorInfoRow(
                            icon: Icons.add_circle_outline,
                            label: 'Created',
                            value: DonorFormat.dateTime(donation.createdAt),
                          ),
                          DonorInfoRow(
                            icon: Icons.update_outlined,
                            label: 'Updated',
                            value: DonorFormat.dateTime(donation.updatedAt),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DonorSpace.xl),
                    if (donation.moderationReason.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: DonorSpace.lg),
                        child: DonorNotice(
                          tone: DonorTone.warning,
                          title: donation.underReview
                              ? 'Hidden for review'
                              : 'Last moderation note',
                          message: donation.moderationReason,
                        ),
                      ),
                    if (removable) ...[
                      if (donation.underReview)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('Restore listing'),
                          onPressed: () => _restore(context, state),
                        )
                      else
                        OutlinedButton.icon(
                          icon: const Icon(Icons.visibility_off_outlined),
                          label: const Text('Hide for review'),
                          onPressed: () => _hide(context, state),
                        ),
                      const SizedBox(height: DonorSpace.md),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: DonorColors.danger,
                          ),
                          onPressed: () => _remove(context, state),
                          child: const Text('Remove Listing'),
                        ),
                      ),
                    ] else
                      DonorNotice(
                        tone: DonorTone.neutral,
                        message: _removalNote(donation),
                      ),
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(
                      title: 'Pickup Requests',
                      subtitle: 'Requests made for this listing',
                    ),
                    if (requests.isEmpty)
                      const Text(
                        'No pickup requests for this donation.',
                        style: TextStyle(color: DonorColors.muted),
                      )
                    else
                      for (final request in requests)
                        Padding(
                          padding: const EdgeInsets.only(bottom: DonorSpace.md),
                          child: DonorRequestCard(
                            request: request,
                            showDonation: false,
                            onTap: () => Navigator.push(
                              context,
                              DonorPageRoute(
                                builder: (_) => AdminRequestDetailsScreen(
                                  requestId: request.id,
                                  state: state,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ..._reports(context, state),
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(title: 'Audit history'),
                    DonorCard(
                      child: Column(
                        children: [
                          for (final e in state.auditFor(donation.id))
                            AuditEntryTile(entry: e),
                          if (state.auditFor(donation.id).isEmpty)
                            const Text('No recorded events.'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _reports(BuildContext context, DonorState state) {
    final reports = state.issuesForDonation(donationId);
    if (reports.isEmpty) return const [];
    return [
      const SizedBox(height: DonorSpace.xxl),
      DonorSectionHeader(
        title: 'Reported problems',
        badge: reports.where((r) => r.status.isOpen).length,
      ),
      for (final r in reports)
        Padding(
          padding: const EdgeInsets.only(bottom: DonorSpace.md),
          child: DonorCard(
            onTap: () => Navigator.push(
              context,
              DonorPageRoute(
                builder: (_) =>
                    AdminIssueDetailsScreen(issueId: r.id, state: state),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${r.category.label} · ${r.reporterName}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DonorStatusChip(style: issueStyle(r.status), dense: true),
              ],
            ),
          ),
        ),
    ];
  }
}
