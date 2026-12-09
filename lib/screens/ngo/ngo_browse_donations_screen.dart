import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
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

/// Browse available donations (SRS FR-12, FR-19, FR-20): only eligible
/// donations from every donor, earliest safe-use deadline first, with
/// search by food name and filters for category, deadline and
/// location. Uses [DonorState.filterNgoDonations] so the screen and
/// tests share one rule.
class NgoBrowseDonationsScreen extends StatefulWidget {
  const NgoBrowseDonationsScreen({super.key, DonorState? state})
    : _state = state;

  final DonorState? _state;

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

  DonorState get _state => widget._state ?? DonorState.instance;

  bool get _hasFilters =>
      _query.isNotEmpty ||
      _category != null ||
      _area != null ||
      _deadline != DeadlineFilter.any;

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
    });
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
          );
          return Scaffold(
            appBar: AppBar(title: const Text('Browse Donations')),
            body: NgoPage(
              children: [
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
                            onChanged: (v) => setState(() => _category = v),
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
                      ],
                    );
                  },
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
                        onRequest: () =>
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
