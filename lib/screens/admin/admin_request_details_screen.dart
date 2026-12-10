import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_donation_details_screen.dart';

/// Admin request details (monitoring-only, SRS FR-64, §11.4): request,
/// related donation, pickup coordination and outcome records, exceptions
/// (cancellation, no-show, refusal at collection, dispute) and the audit
/// history. No buttons change the request status, and the private pickup
/// instructions are not shown (BR-15: donor and approved NGO only).
class AdminRequestDetailsScreen extends StatelessWidget {
  const AdminRequestDetailsScreen({
    super.key,
    required this.requestId,
    DonorState? state,
  }) : _state = state;

  final String requestId;
  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final request = state.requestRepository.getById(requestId);
          if (request == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('Request Details')),
              body: const DonorBody(
                child: Padding(
                  padding: EdgeInsets.all(DonorSpace.page),
                  child: DonorCard(
                    child: DonorEmptyState(
                      icon: Icons.local_shipping_outlined,
                      title: 'Pickup request not found',
                      message: 'This pickup request may have been removed.',
                    ),
                  ),
                ),
              ),
            );
          }
          final donation = state.donationRepository.getById(request.donationId);
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: const Text('Request Details')),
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
                              InitialsAvatar(name: request.ngoName, size: 48),
                              const SizedBox(width: DonorSpace.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      request.donationName,
                                      style: theme.titleLarge,
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        DonorStatusChip.request(
                                          request.status,
                                          dense: true,
                                        ),
                                        if (state.isDisputed(request))
                                          const DonorStatusChip(
                                            dense: true,
                                            style: DonorStatusStyle(
                                              label: 'Disputed',
                                              foreground: DonorColors.danger,
                                              background:
                                                  DonorColors.dangerSoft,
                                              icon: Icons.report_gmailerrorred,
                                              description: '',
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DonorSpace.lg),
                          const Divider(height: 1),
                          DonorInfoRow(
                            icon: Icons.badge_outlined,
                            label: 'Request ID',
                            value: request.id,
                          ),
                          DonorInfoRow(
                            icon: Icons.business_outlined,
                            label: 'NGO',
                            value: request.ngoName,
                          ),
                          if (request.ngoContact.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.contact_phone_outlined,
                              label: 'NGO contact',
                              value: request.ngoContact,
                            ),
                          DonorInfoRow(
                            icon: Icons.volunteer_activism_outlined,
                            label: 'Donor',
                            value: donation?.donorName ?? 'Unknown',
                          ),
                          DonorInfoRow(
                            icon: Icons.inventory_2_outlined,
                            label: 'Requested quantity',
                            value: DonorFormat.quantity(
                              request.requestedQuantity,
                              request.unit,
                            ),
                          ),
                          DonorInfoRow(
                            icon: Icons.schedule_outlined,
                            label: 'Proposed pickup time',
                            value: DonorFormat.dateTime(
                              request.proposedPickupTime,
                            ),
                          ),
                          if (request.message.isNotEmpty)
                            DonorInfoRow(
                              icon: Icons.message_outlined,
                              label: 'Message',
                              value: request.message,
                            ),
                          DonorInfoRow(
                            icon: Icons.add_circle_outline,
                            label: 'Requested on',
                            value: DonorFormat.dateTime(request.createdAt),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(title: 'Pickup and outcome'),
                    _OutcomeCard(state: state, request: request),
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(title: 'Related Donation'),
                    if (donation != null)
                      DonationCard(
                        donation: donation,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AdminDonationDetailsScreen(
                              donationId: donation.id,
                              state: state,
                            ),
                          ),
                        ),
                      )
                    else
                      const Text(
                        'The related donation is no longer available.',
                        style: TextStyle(color: DonorColors.muted),
                      ),
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorSectionHeader(title: 'Audit history'),
                    DonorCard(
                      child: Column(
                        children: [
                          for (final e in state.auditFor(request.id))
                            AuditEntryTile(entry: e),
                          if (state.auditFor(request.id).isEmpty)
                            const Text('No recorded events.'),
                        ],
                      ),
                    ),
                    const SizedBox(height: DonorSpace.xxl),
                    const DonorNotice(
                      tone: DonorTone.neutral,
                      message: 'Admin access is monitoring-only. Approving, rejecting, collecting and delivering are handled by the donor and NGO workflows.',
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
}

/// Coordination and outcome fields recorded on the request.
class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({required this.state, required this.request});

  final DonorState state;
  final PickupRequestModel request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    String qty(double v) => DonorFormat.quantity(v, r.unit);
    final rows = <Widget>[
      DonorInfoRow(
        icon: Icons.timeline_rounded,
        label: 'Stage',
        value: state.requestStage(r).label,
      ),
      if (r.decisionReason.isNotEmpty)
        DonorInfoRow(
          icon: Icons.comment_outlined,
          label: 'Decision / cancellation reason',
          value: r.decisionReason,
        ),
      if (r.confirmedPickupTime != null)
        DonorInfoRow(
          icon: Icons.event_available_rounded,
          label: 'Confirmed pickup time',
          value: DonorFormat.dateTime(r.confirmedPickupTime!),
        ),
      if (r.rescheduleProposal != null)
        DonorInfoRow(
          icon: Icons.update_rounded,
          label:
              'Reschedule proposed by ${r.rescheduleProposal!.proposedByRole}',
          value: DonorFormat.dateTime(r.rescheduleProposal!.proposedTime),
        ),
      if (r.noShowReport != null)
        DonorInfoRow(
          icon: Icons.person_off_outlined,
          label: 'No-show reported by ${r.noShowReport!.reportedByRole}',
          value:
              '${DonorFormat.dateTime(r.noShowReport!.reportedAt)}'
              '${r.noShowReport!.notes.isEmpty ? '' : ' · ${r.noShowReport!.notes}'}',
        ),
      if (r.collectionRejection != null)
        DonorInfoRow(
          icon: Icons.do_not_disturb_on_outlined,
          label: 'Refused at collection',
          value:
              '${r.collectionRejection!.reason.label}'
              '${r.collectionRejection!.note.isEmpty ? '' : ' · ${r.collectionRejection!.note}'}',
        ),
      if (r.collectedQuantity != null && r.collectionRejection == null)
        DonorInfoRow(
          icon: Icons.inventory_rounded,
          label: 'Collected',
          value:
              '${qty(r.collectedQuantity!)}'
              '${r.collectedAt == null ? '' : ' · ${DonorFormat.dateTime(r.collectedAt!)}'}',
        ),
      if (r.distributedQuantity != null)
        DonorInfoRow(
          icon: Icons.volunteer_activism_rounded,
          label: 'Distributed',
          value:
              '${qty(r.distributedQuantity!)}'
              '${r.deliveredAt == null ? '' : ' · ${DonorFormat.dateTime(r.deliveredAt!)}'}',
        ),
      if (r.remainingAfterDistribution != null &&
          r.remainingAfterDistribution! > 0)
        DonorInfoRow(
          icon: Icons.inventory_2_outlined,
          label: 'Remaining',
          value:
              '${qty(r.remainingAfterDistribution!)}'
              '${r.distributionException == null ? '' : ' · ${r.distributionException!.label}'}',
        ),
      if (r.beneficiaryCount != null)
        DonorInfoRow(
          icon: Icons.groups_outlined,
          label: 'People served (approx.)',
          value: '${r.beneficiaryCount}',
        ),
      if (r.expiredAt != null)
        DonorInfoRow(
          icon: Icons.timer_off_outlined,
          label: 'Expired',
          value: DonorFormat.dateTime(r.expiredAt!),
        ),
    ];
    return DonorCard(child: Column(children: rows));
  }
}
