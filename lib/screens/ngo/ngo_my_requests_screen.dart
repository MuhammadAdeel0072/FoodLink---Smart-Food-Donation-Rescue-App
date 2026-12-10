import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_request_details_screen.dart';

/// The NGO's own pickup requests (SRS FR-15 – FR-18): Current
/// (pending / approved / collected) and Previous (delivered /
/// rejected / cancelled), each filterable by stage, with the stage's
/// action on every card.
class NgoMyRequestsScreen extends StatefulWidget {
  const NgoMyRequestsScreen({super.key, DonorState? state, this.initialStage})
    : _state = state;

  final DonorState? _state;

  /// Opens the matching tab with this stage filter applied.
  final NgoRequestStage? initialStage;

  @override
  State<NgoMyRequestsScreen> createState() => _NgoMyRequestsScreenState();
}

class _NgoMyRequestsScreenState extends State<NgoMyRequestsScreen> {
  NgoRequestStage? _currentFilter;
  NgoRequestStage? _previousFilter;

  DonorState get _state => widget._state ?? DonorState.instance;

  static const _currentStages = <NgoRequestStage>[
    NgoRequestStage.pending,
    NgoRequestStage.approved,
    NgoRequestStage.scheduled,
    NgoRequestStage.noShow,
    NgoRequestStage.disputed,
    NgoRequestStage.collected,
  ];
  static const _previousStages = <NgoRequestStage>[
    NgoRequestStage.delivered,
    NgoRequestStage.rejected,
    NgoRequestStage.cancelled,
    NgoRequestStage.expired,
    NgoRequestStage.notCollected,
  ];

  @override
  void initState() {
    super.initState();
    final stage = widget.initialStage;
    if (stage != null) {
      if (stage.isActive) {
        _currentFilter = stage;
      } else {
        _previousFilter = stage;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final initialIndex =
        widget.initialStage != null && widget.initialStage!.isFinal ? 1 : 0;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final current = state.ngoActiveRequests;
          final previous = state.ngoPastRequests;
          return DefaultTabController(
            length: 2,
            initialIndex: initialIndex,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('My Requests'),
                bottom: TabBar(
                  tabs: [
                    Tab(text: 'Current (${current.length})'),
                    Tab(text: 'Previous (${previous.length})'),
                  ],
                ),
              ),
              body: TabBarView(
                children: [
                  _RequestList(
                    state: state,
                    requests: current,
                    stages: _currentStages,
                    filter: _currentFilter,
                    onFilter: (s) => setState(() => _currentFilter = s),
                    emptyTitle: 'No current requests',
                    emptyMessage:
                        'Browse available donations and request a pickup. '
                        'Pending, approved and collected requests appear here.',
                  ),
                  _RequestList(
                    state: state,
                    requests: previous,
                    stages: _previousStages,
                    filter: _previousFilter,
                    onFilter: (s) => setState(() => _previousFilter = s),
                    emptyTitle: 'No previous requests',
                    emptyMessage:
                        'Delivered, rejected, cancelled, expired and '
                        'not-collected requests are kept here with their '
                        'final status.',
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

class _RequestList extends StatelessWidget {
  const _RequestList({
    required this.state,
    required this.requests,
    required this.stages,
    required this.filter,
    required this.onFilter,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  final DonorState state;
  final List<PickupRequestModel> requests;
  final List<NgoRequestStage> stages;
  final NgoRequestStage? filter;
  final ValueChanged<NgoRequestStage?> onFilter;
  final String emptyTitle;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final shown = filter == null
        ? requests
        : requests.where((r) => state.requestStage(r) == filter).toList();
    return NgoPage(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text('All (${requests.length})'),
              selected: filter == null,
              onSelected: (_) => onFilter(null),
            ),
            for (final stage in stages)
              ChoiceChip(
                label: Text(
                  '${stage.label} (${requests.where((r) => state.requestStage(r) == stage).length})',
                ),
                selected: filter == stage,
                onSelected: (_) => onFilter(filter == stage ? null : stage),
              ),
          ],
        ),
        const SizedBox(height: DonorSpace.lg),
        if (requests.isEmpty)
          DonorEmptyState(
            icon: Icons.assignment_outlined,
            title: emptyTitle,
            message: emptyMessage,
          )
        else if (shown.isEmpty)
          const DonorEmptyState(
            icon: Icons.filter_alt_off_outlined,
            title: 'Nothing with this status',
            message: 'Choose another status filter.',
          )
        else
          for (final request in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: DonorSpace.md),
              child: NgoRequestCard(
                request: request,
                stage: state.requestStage(request),
                donation: state.donationRepository.getById(request.donationId),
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
      ],
    );
  }
}
