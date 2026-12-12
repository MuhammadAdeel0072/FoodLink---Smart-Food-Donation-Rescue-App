import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/common/dashboard_data_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_donation_details_screen.dart';

/// Deadline filter options for browsing.
enum DeadlineFilter { any, within24h, within3d }

extension DeadlineFilterX on DeadlineFilter {
  String get label {
    switch (this) {
      case DeadlineFilter.any:
        return 'Any deadline';
      case DeadlineFilter.within24h:
        return 'Within 24 hours';
      case DeadlineFilter.within3d:
        return 'Within 3 days';
    }
  }

  Duration? get window {
    switch (this) {
      case DeadlineFilter.any:
        return null;
      case DeadlineFilter.within24h:
        return const Duration(hours: 24);
      case DeadlineFilter.within3d:
        return const Duration(days: 3);
    }
  }
}

/// Explore available donations (SRS FR-26 – FR-28): only eligible
/// donations from every donor, earliest safe-use deadline first, with
/// search by food name or description and filters for category,
/// deadline, general area, available quantity and pickup availability;
/// pull to refresh. Uses [DonorState.filterNgoDonations] so the screen and
/// tests share one rule.
class NgoBrowseDonationsScreen extends StatefulWidget {
  const NgoBrowseDonationsScreen({
    super.key,
    DonorState? state,
    this.showBack = true,
  }) : _state = state;

  final DonorState? _state;

  /// False when the screen is the Explore tab.
  final bool showBack;

  @override
  State<NgoBrowseDonationsScreen> createState() =>
      _NgoBrowseDonationsScreenState();
}

class _NgoBrowseDonationsScreenState extends State<NgoBrowseDonationsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _category;
  String? _area;
  DeadlineFilter _deadline = DeadlineFilter.any;
  double? _minQuantity;
  PickupAvailability _pickup = PickupAvailability.any;

  static const _quantityOptions = <double?>[null, 5, 10, 25];

  DonorState get _state => widget._state ?? DonorState.instance;

  int get _activeFilterCount =>
      (_category != null ? 1 : 0) +
      (_area != null ? 1 : 0) +
      (_deadline != DeadlineFilter.any ? 1 : 0) +
      (_minQuantity != null ? 1 : 0) +
      (_pickup != PickupAvailability.any ? 1 : 0);

  bool get _hasFilters =>
      _query.isNotEmpty ||
      _category != null ||
      _area != null ||
      _deadline != DeadlineFilter.any ||
      _minQuantity != null ||
      _pickup != PickupAvailability.any;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _category = null;
      _area = null;
      _deadline = DeadlineFilter.any;
      _minQuantity = null;
      _pickup = PickupAvailability.any;
    });
  }

  /// Real refresh (Phase 4): re-read donations + pickup data
  /// from Firestore, then re-run expiry over the fresh cache.
  /// This used to only process expiry over the stale cache and
  /// repaint, so new donations never appeared on refresh.
  Future<void> _refresh() async {
    final state = _state;
    await refreshDashboardData(state);
    state.processExpiry();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final all = state.ngoAvailableDonations;
          final areas = state.ngoPickupAreas;
          // A filter value that disappeared (e.g. last donation in an
          // area was reserved) must not break the dropdown.
          final area = areas.contains(_area) ? _area : null;
          final results = DonorState.filterNgoDonations(
            all,
            query: _query,
            category: _category,
            area: area,
            deadlineWithin: _deadline.window,
            minQuantity: _minQuantity,
            availableOf: state.remainingQuantity,
            pickup: _pickup,
          );
          final blocked = state.myNgoRequestBlockedReason;
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: widget.showBack,
              title: const Text('Explore Donations'),
              actions: [
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _refresh,
                ),
              ],
            ),
            body: NgoPage(
              onRefresh: _refresh,
              children: [
                if (blocked != null) ...[
                  DonorNotice(
                    tone: DonorTone.warning,
                    icon: Icons.verified_user_outlined,
                    message: '$blocked You can still browse donations.',
                  ),
                  const SizedBox(height: DonorSpace.md),
                ],
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    labelText: 'Search food, area or donor',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: DonorSpace.md),
                // Filters collapse behind one row so the donation list
                // is what fills the screen; the subtitle keeps the
                // active-filter count visible while collapsed.
                DonorCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DonorSpace.lg,
                  ),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(
                      bottom: DonorSpace.lg,
                    ),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    leading: const Icon(
                      Icons.tune_rounded,
                      color: DonorColors.primary,
                    ),
                    title: const Text(
                      'Filters',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _activeFilterCount == 0
                          ? 'Category, deadline, location and more'
                          : '$_activeFilterCount active',
                      style: const TextStyle(color: DonorColors.muted),
                    ),
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 520;
                          final width = wide
                              ? (constraints.maxWidth - 24) / 3
                              : constraints.maxWidth;
                          return Wrap(
                            spacing: DonorSpace.md,
                            runSpacing: DonorSpace.md,
                            children: [
                              SizedBox(
                                width: width,
                                child: DropdownButtonFormField<String?>(
                                  key: ValueKey('category-$_category'),
                                  initialValue: _category,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Category',
                                  ),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All categories'),
                                    ),
                                    for (final c in foodCategories)
                                      DropdownMenuItem<String?>(
                                        value: c,
                                        child: Text(c),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _category = v),
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child: DropdownButtonFormField<DeadlineFilter>(
                                  key: ValueKey('deadline-$_deadline'),
                                  initialValue: _deadline,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Safe-use deadline',
                                  ),
                                  items: [
                                    for (final f in DeadlineFilter.values)
                                      DropdownMenuItem(
                                        value: f,
                                        child: Text(f.label),
                                      ),
                                  ],
                                  onChanged: (v) => setState(
                                    () => _deadline = v ?? DeadlineFilter.any,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child: DropdownButtonFormField<String?>(
                                  key: ValueKey('area-$area-${areas.length}'),
                                  initialValue: area,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Location',
                                  ),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All locations'),
                                    ),
                                    for (final a in areas)
                                      DropdownMenuItem<String?>(
                                        value: a,
                                        child: Text(
                                          a,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) => setState(() => _area = v),
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child: DropdownButtonFormField<double?>(
                                  key: ValueKey('qty-$_minQuantity'),
                                  initialValue: _minQuantity,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Available quantity',
                                  ),
                                  items: [
                                    for (final q in _quantityOptions)
                                      DropdownMenuItem<double?>(
                                        value: q,
                                        child: Text(
                                          q == null
                                              ? 'Any quantity'
                                              : 'At least ${q.toInt()}',
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _minQuantity = v),
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child:
                                    DropdownButtonFormField<PickupAvailability>(
                                      key: ValueKey('pickup-$_pickup'),
                                      initialValue: _pickup,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Pickup availability',
                                      ),
                                      items: [
                                        for (final p
                                            in PickupAvailability.values)
                                          DropdownMenuItem(
                                            value: p,
                                            child: Text(p.label),
                                          ),
                                      ],
                                      onChanged: (v) => setState(
                                        () => _pickup =
                                            v ?? PickupAvailability.any,
                                      ),
                                    ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${results.length} of ${all.length} donations • earliest deadline first',
                        style: const TextStyle(color: DonorColors.muted),
                      ),
                    ),
                    if (_hasFilters)
                      TextButton(
                        onPressed: _clearFilters,
                        child: const Text('Clear filters'),
                      ),
                  ],
                ),
                const SizedBox(height: DonorSpace.sm),
                if (all.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.no_food_outlined,
                    title: 'No donations available',
                    message:
                        'There is no food available right now. New donations '
                        'appear here as soon as donors post them.',
                  )
                else if (results.isEmpty)
                  const DonorEmptyState(
                    icon: Icons.search_off,
                    title: 'No matching donations',
                    message: 'Try a different search or clear the filters.',
                  )
                else
                  for (final donation in results)
                    Padding(
                      padding: const EdgeInsets.only(bottom: DonorSpace.md),
                      child: NgoDonationCard(
                        donation: donation,
                        available: state.remainingQuantity(donation),
                        alreadyRequested:
                            state.myOpenRequestFor(donation.id) != null,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => NgoDonationDetailsScreen(
                              donationId: donation.id,
                              state: state,
                            ),
                          ),
                        ),
                        onRequest: blocked != null
                            ? null
                            : () =>
                                  startPickupRequest(context, state, donation),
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
