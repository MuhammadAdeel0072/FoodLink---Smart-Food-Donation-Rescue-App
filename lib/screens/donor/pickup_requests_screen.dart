import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_cards.dart';
import '../../widgets/donor/donor_components.dart';
import 'donor_actions.dart';
import 'request_details_screen.dart';

/// Pickup requests received by the donor (SRS FR-16, FR-17).
///
/// Each pending request can be approved or rejected right from its card.
/// Approval is disabled, with the reason shown, when the business rules
/// would refuse it (e.g. another NGO is already approved). Rejecting asks
/// for confirmation first.
class PickupRequestsScreen extends StatefulWidget {
  const PickupRequestsScreen({
    super.key,
    DonorState? state,
    this.initialFilter = 'All',
  }) : _state = state;

  final DonorState? _state;

  /// 'All' or a [PickupRequestStatus] label.
  final String initialFilter;

  @override
  State<PickupRequestsScreen> createState() => _PickupRequestsScreenState();
}

class _PickupRequestsScreenState extends State<PickupRequestsScreen> {
  late String _filter = widget.initialFilter;
  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final all = state.myRequests;
          final options = <(String, int)>[
            ('All', all.length),
            for (final s in PickupRequestStatus.values)
              (s.label, all.where((r) => r.status == s).length),
          ];
          final requests = _filter == 'All'
              ? all
              : all.where((r) => r.status.label == _filter).toList();

          return Scaffold(
            appBar: AppBar(title: const Text('Pickup Requests')),
            body: DonorBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DonorSpace.page,
                      0,
                      DonorSpace.page,
                      DonorSpace.md,
                    ),
                    child: Text(
                      'Requests NGOs have sent for your donations. Approve '
                      'one NGO per donation.',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: DonorColors.muted),
                    ),
                  ),
                  DonorFilterBar(
                    options: options,
                    selected: _filter,
                    onSelected: (value) => setState(() => _filter = value),
                  ),
                  const SizedBox(height: DonorSpace.sm),
                  Expanded(
                    child: requests.isEmpty
                        ? SingleChildScrollView(
                            child: DonorEmptyState(
                              icon: Icons.inbox_outlined,
                              title: _filter == 'Pending'
                                  ? 'You’re all caught up'
                                  : 'No pickup requests',
                              message: _filter == 'All'
                                  ? 'When an NGO requests one of your '
                                        'donations, it will appear here.'
                                  : 'No ${_filter.toLowerCase()} requests '
                                        'right now.',
                              actionLabel: _filter == 'All'
                                  ? null
                                  : 'Show all requests',
                              onAction: () => setState(() => _filter = 'All'),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(
                              DonorSpace.page,
                              DonorSpace.sm,
                              DonorSpace.page,
                              DonorSpace.xxxl,
                            ),
                            itemCount: requests.length,
                            itemBuilder: (context, index) {
                              final request = requests[index];
                              return Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DonorSpace.md,
                                ),
                                child: DonorRequestCard(
                                  request: request,
                                  verificationLabel: state.ngoVerificationLabel(
                                    request.ngoId,
                                  ),
                                  blockedReason: approvalBlockedReason(
                                    state,
                                    request,
                                  ),
                                  onTap: () => Navigator.push(
                                    context,
                                    DonorPageRoute(
                                      builder: (_) => RequestDetailsScreen(
                                        requestId: request.id,
                                        state: state,
                                      ),
                                    ),
                                  ),
                                  onApprove: () => approveRequestNow(
                                    context,
                                    state,
                                    request,
                                  ),
                                  onReject: () => confirmRejectRequest(
                                    context,
                                    state,
                                    request,
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
