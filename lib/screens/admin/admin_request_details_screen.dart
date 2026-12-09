import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/donor/donor_components.dart';
import 'admin_donation_details_screen.dart';

/// Admin request details (monitoring-only): complete request and
/// related donation information. No buttons change the request status.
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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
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
                                  DonorStatusChip.request(
                                    request.status,
                                    dense: true,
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
                  const DonorNotice(
                    tone: DonorTone.neutral,
                    message: 'Admin access is monitoring-only. Approving, rejecting, collecting and delivering are handled by the donor and NGO workflows.',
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
