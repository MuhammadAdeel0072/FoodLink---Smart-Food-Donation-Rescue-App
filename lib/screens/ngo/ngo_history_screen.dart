import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/ngo_request_stage.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_donation_details_screen.dart';
import 'ngo_request_details_screen.dart';

/// Collection history (tab 4): the NGO's decided requests — approved,
/// collected, delivered, rejected and cancelled — and the donations
/// from its own requests that are now closed. Built only from the
/// existing [DonorState] getters; no invented data and no new
/// actions. Pending requests live under My Requests, not here.
class NgoHistoryScreen extends StatelessWidget {
  const NgoHistoryScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _ngoState => _state ?? DonorState.instance;

  static const _closedStatuses = {
    DonationStatus.collected,
    DonationStatus.delivered,
    DonationStatus.cancelled,
    DonationStatus.removed,
  };

  @override
  Widget build(BuildContext context) {
    final state = _ngoState;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          // Decided = every request except pending, newest first
          // (myNgoRequests is already newest first).
          final decided = state.myNgoRequests
              .where((r) => state.requestStage(r) != NgoRequestStage.pending)
              .toList();
          // Closed donations the NGO itself requested, each shown once.
          final seenIds = <String>{};
          final closed = <DonationModel>[];
          for (final request in state.myNgoRequests) {
            if (!seenIds.add(request.donationId)) continue;
            final donation = state.donationRepository.getById(
              request.donationId,
            );
            if (donation != null && _closedStatuses.contains(donation.status)) {
              closed.add(donation);
            }
          }
          return Scaffold(
            appBar: AppBar(title: const Text('Collection History')),
            body: NgoPage(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: NgoStatTile(
                        label: 'Decided',
                        value: decided.length,
                        icon: Icons.assignment_turned_in_outlined,
                      ),
                    ),
                    const SizedBox(width: DonorSpace.md),
                    Expanded(
                      child: NgoStatTile(
                        label: 'Delivered',
                        value: state.ngoDeliveredCount,
                        icon: Icons.task_alt,
                        color: DonorColors.teal,
                      ),
                    ),
                    const SizedBox(width: DonorSpace.md),
                    Expanded(
                      child: NgoStatTile(
                        label: 'Closed food',
                        value: closed.length,
                        icon: Icons.inventory_2_outlined,
                        color: DonorColors.neutral,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DonorSpace.xxl),
                const DonorSectionHeader(
                  title: 'Decided requests',
                  subtitle:
                      'Approved, collected, delivered, rejected, cancelled',
                ),
                if (decided.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.history_rounded,
                    title: 'No collection history yet',
                    message:
                        'Once a donor decides on one of your requests, it '
                        'appears here with its final status.',
                  )
                else
                  for (final request in decided)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.md),
                      child: NgoRequestCard(
                        request: request,
                        stage: state.requestStage(request),
                        donation: state.donationRepository.getById(
                          request.donationId,
                        ),
                        actions: ngoRequestActionButtons(
                          context,
                          state,
                          request,
                          state.requestStage(request),
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => NgoRequestDetailsScreen(
                              requestId: request.id,
                              state: state,
                            ),
                          ),
                        ),
                      ),
                    ),
                const SizedBox(height: DonorSpace.xxl),
                const DonorSectionHeader(
                  title: 'Closed donations',
                  subtitle: 'Food you requested that is now collected, delivered or closed',
                ),
                if (closed.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.no_food_outlined,
                    title: 'No closed donations yet',
                    message:
                        'Donations you requested appear here once they are '
                        'collected, delivered or closed.',
                  )
                else
                  for (final donation in closed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.md),
                      child: _ClosedDonationTile(
                        donation: donation,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => NgoDonationDetailsScreen(
                              donationId: donation.id,
                              state: state,
                            ),
                          ),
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

/// Read-only summary of a closed donation: no request button, since
/// the food can no longer be requested.
class _ClosedDonationTile extends StatelessWidget {
  const _ClosedDonationTile({required this.donation, required this.onTap});

  final DonationModel donation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final info = DeadlineInfo.of(donation);
    return DonorCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryAvatar(category: donation.category, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    DonorStatusChip.donation(donation.status, dense: true),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  donation.foodName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.titleMedium?.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 2),
                Text(
                  '${DonorFormat.quantity(donation.quantity, donation.unit)} · ${info.leftText}',
                  style: theme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                DonorMetaLine(
                  icon: Icons.place_outlined,
                  text: donation.pickupArea,
                ),
                DonorMetaLine(
                  icon: Icons.storefront_outlined,
                  text: 'Donor: ${donation.donorName}',
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 4, top: 2),
            child: Icon(Icons.chevron_right_rounded, color: DonorColors.subtle),
          ),
        ],
      ),
    );
  }
}
