import 'package:flutter/material.dart';

import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';
import '../add_donation_screen.dart';
import 'donation_details_screen.dart';
import 'edit_donation_screen.dart';

/// My Donations (SRS FR-07, FR-08, FR-19, FR-20).
///
/// Own donations only, earliest safe-use deadline first. A filter
/// lets the donor show all donations or only eligible ones
/// (expired / cancelled excluded, FR-19).
class MyDonationsScreen extends StatefulWidget {
  const MyDonationsScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<MyDonationsScreen> createState() => _MyDonationsScreenState();
}

class _MyDonationsScreenState extends State<MyDonationsScreen> {
  String _query = '';
  String _filter = 'All';
  DonorState get _state => widget._state ?? DonorState.instance;

  Future<void> _cancel(DonationModel donation) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel donation?',
      message:
          '“${donation.foodName}” will be cancelled. Pending requests for it will also be cancelled.',
      confirmLabel: 'Cancel Donation',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      _state.cancelDonation(donation.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('“${donation.foodName}” cancelled.')),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        var donations = state.myDonationsByDeadline;
        if (_filter == 'Eligible only') {
          donations = donations
              .where((d) => d.isEligible && !d.isExpired)
              .toList();
        } else if (_filter != 'All') {
          final status = DonationStatus.values.firstWhere(
            (s) => s.label == _filter,
            orElse: () => DonationStatus.available,
          );
          donations = donations.where((d) => d.status == status).toList();
        }
        if (_query.trim().isNotEmpty) {
          final q = _query.trim().toLowerCase();
          donations = donations
              .where(
                (d) =>
                    d.foodName.toLowerCase().contains(q) ||
                    d.category.toLowerCase().contains(q),
              )
              .toList();
        }
        return Scaffold(
          appBar: AppBar(title: const Text('My Donations')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              final created = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => AddDonationScreen(state: state),
                ),
              );
              if (created == true && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Donation created.')),
                );
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Add Donation'),
          ),
          body: Center(
            child: SizedBox(
              width: 600,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search by food or category',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _filter,
                      decoration: const InputDecoration(
                        labelText: 'Filter by status',
                      ),
                      items:
                          [
                                'All',
                                'Eligible only',
                                for (final s in DonationStatus.values) s.label,
                              ]
                              .map(
                                (label) => DropdownMenuItem(
                                  value: label,
                                  child: Text(label),
                                ),
                              )
                              .toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => _filter = value);
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: donations.isEmpty
                        ? const EmptyState(
                            icon: Icons.restaurant,
                            title: 'No donations found',
                            message: 'Try a different search or filter, or tap Add Donation to create one.',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(20),
                            itemCount: donations.length,
                            itemBuilder: (context, index) {
                              final donation = donations[index];
                              final editable = donation.status.isEditable;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: DonationCard(
                                  donation: donation,
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => DonationDetailsScreen(
                                        donationId: donation.id,
                                        state: state,
                                      ),
                                    ),
                                  ),
                                  onEdit: editable
                                      ? () async {
                                          final updated =
                                              await Navigator.push<bool>(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      EditDonationScreen(
                                                        donationId: donation.id,
                                                        state: state,
                                                      ),
                                                ),
                                              );
                                          if (updated == true &&
                                              context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Donation updated.',
                                                    ),
                                                  ),
                                                );
                                          }
                                        }
                                      : null,
                                  onCancel: editable
                                      ? () => _cancel(donation)
                                      : null,
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
