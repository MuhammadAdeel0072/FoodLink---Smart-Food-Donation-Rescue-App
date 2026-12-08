import 'package:flutter/material.dart';

import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/empty_state.dart';

/// Donation history (SRS FR-11): created, request received,
/// approved / rejected, collected, delivered, cancelled.
class DonationHistoryScreen extends StatelessWidget {
  const DonationHistoryScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  DonorState get _donorState => _state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final state = _donorState;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final history = state.sortedHistory;
        return Scaffold(
          appBar: AppBar(title: const Text('History')),
          body: Center(
            child: SizedBox(
              width: 600,
              child: history.isEmpty
                  ? const EmptyState(
                      icon: Icons.history,
                      title: 'No history yet',
                      message: 'Donation activity — created, requested, approved, collected, delivered or cancelled — will appear here.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(20),
                      itemCount: history.length,
                      itemBuilder: (context, index) {
                        final entry = history[index];
                        return Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.history,
                              color: Color(0xFF16845B),
                            ),
                            title: Text(entry.eventLabel),
                            subtitle: Text(
                              '${entry.donationName}\n${entry.description}',
                            ),
                            isThreeLine: true,
                            trailing: Text(
                              formatDateTime(entry.timestamp),
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        );
      },
    );
  }
}
