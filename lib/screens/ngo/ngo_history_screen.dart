import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_request_details_screen.dart';

/// Date filters for NGO history.
enum _Period { any, week, month }

extension on _Period {
  String get label => switch (this) {
    _Period.any => 'Any time',
    _Period.week => 'Last 7 days',
    _Period.month => 'Last 30 days',
  };

  Duration? get window => switch (this) {
    _Period.any => null,
    _Period.week => const Duration(days: 7),
    _Period.month => const Duration(days: 30),
  };
}

/// NGO transaction history (SRS FR-53): completed (delivered), not
/// collected, rejected, cancelled and expired requests, with their
/// collection and distribution outcomes, filterable by status and date.
/// Each entry opens the request with its full chronological events.
/// "Disputed" waits for complaints (FR-60 – FR-62) and DEC-12.
class NgoHistoryScreen extends StatefulWidget {
  const NgoHistoryScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<NgoHistoryScreen> createState() => _NgoHistoryScreenState();
}

class _NgoHistoryScreenState extends State<NgoHistoryScreen> {
  NgoRequestStage? _stage;
  _Period _period = _Period.any;

  static const _stages = <NgoRequestStage>[
    NgoRequestStage.delivered,
    NgoRequestStage.notCollected,
    NgoRequestStage.rejected,
    NgoRequestStage.cancelled,
    NgoRequestStage.expired,
  ];

  @override
  Widget build(BuildContext context) {
    final state = widget._state ?? DonorState.instance;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final all = state.ngoHistory();
          final shown = state.ngoHistory(
            stage: _stage,
            since: _period.window,
          );
          final impact = state.ngoImpact;
          return Scaffold(
            appBar: AppBar(title: const Text(NgoStrings.historyTitle)),
            body: NgoPage(
              children: [
                Row(
                  children: [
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
                        label: 'People served',
                        value: impact.peopleServed,
                        icon: Icons.groups_outlined,
                        color: DonorColors.primary,
                      ),
                    ),
                    const SizedBox(width: DonorSpace.md),
                    Expanded(
                      child: NgoStatTile(
                        label: 'Closed',
                        value: all.length,
                        icon: Icons.inventory_2_outlined,
                        color: DonorColors.neutral,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DonorSpace.xl),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('All (${all.length})'),
                      selected: _stage == null,
                      onSelected: (_) => setState(() => _stage = null),
                    ),
                    for (final s in _stages)
                      ChoiceChip(
                        label: Text(
                          '${s.label} (${all.where((r) => state.requestStage(r) == s).length})',
                        ),
                        selected: _stage == s,
                        onSelected: (_) =>
                            setState(() => _stage = _stage == s ? null : s),
                      ),
                  ],
                ),
                const SizedBox(height: DonorSpace.md),
                DropdownButtonFormField<_Period>(
                  initialValue: _period,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Date'),
                  items: [
                    for (final p in _Period.values)
                      DropdownMenuItem(value: p, child: Text(p.label)),
                  ],
                  onChanged: (v) => setState(() => _period = v ?? _Period.any),
                ),
                const SizedBox(height: DonorSpace.lg),
                if (all.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.history_rounded,
                    title: 'No collection history yet',
                    message:
                        'Requests appear here once they are delivered, '
                        'rejected, cancelled, expired or not collected.',
                  )
                else if (shown.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.filter_alt_off_outlined,
                    title: 'Nothing matches these filters',
                    message: 'Choose another status or date.',
                  )
                else
                  for (final request in shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.md),
                      child: _HistoryTile(
                        state: state,
                        request: request,
                        onTap: () => Navigator.push(
                          context,
                          DonorPageRoute(
                            builder: (_) => NgoRequestDetailsScreen(
                              requestId: request.id,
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

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.state,
    required this.request,
    required this.onTap,
  });

  final DonorState state;
  final PickupRequestModel request;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stage = state.requestStage(request);
    final unit = request.unit;
    final theme = Theme.of(context).textTheme;
    return DonorCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(request.donationName, style: theme.titleMedium),
              ),
              const SizedBox(width: DonorSpace.sm),
              NgoStageChip(stage),
            ],
          ),
          const SizedBox(height: 6),
          DonorMetaLine(
            icon: Icons.scale_outlined,
            text:
                'Requested ${DonorFormat.quantity(request.requestedQuantity, unit)}',
          ),
          if (request.isCollected)
            DonorMetaLine(
              icon: Icons.local_shipping_outlined,
              text:
                  'Collected ${DonorFormat.quantity(request.collectedQuantity ?? request.requestedQuantity, unit)} · '
                  '${DonorFormat.dateTime(request.collectedAt!)}',
            ),
          if (request.isDelivered)
            DonorMetaLine(
              icon: Icons.volunteer_activism_outlined,
              text: [
                'Distributed ${DonorFormat.quantity(request.distributedQuantity ?? 0, unit)}',
                if ((request.remainingAfterDistribution ?? 0) > 0)
                  '${DonorFormat.quantity(request.remainingAfterDistribution!, unit)} '
                      '${request.distributionException?.label.toLowerCase() ?? 'remaining'}',
                if (request.beneficiaryCount != null)
                  '~${request.beneficiaryCount} people',
              ].join(' · '),
            ),
          if (request.collectionRejection != null)
            DonorMetaLine(
              icon: Icons.report_gmailerrorred_outlined,
              text: request.collectionRejection!.reason.label,
              color: DonorColors.danger,
            ),
          if (request.decisionReason.isNotEmpty &&
              stage != NgoRequestStage.delivered)
            DonorMetaLine(
              icon: Icons.chat_outlined,
              text: request.decisionReason,
            ),
          DonorMetaLine(
            icon: Icons.history,
            text: 'Last update ${DonorFormat.relative(state.lastActivityAt(request))}',
          ),
        ],
      ),
    );
  }
}
