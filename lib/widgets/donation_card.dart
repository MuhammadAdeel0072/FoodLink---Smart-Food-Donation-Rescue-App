import 'package:flutter/material.dart';

import '../models/donation_model.dart';
import 'status_chip.dart';

String formatDateTime(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$day/$month/${value.year} $hour:$minute';
}

String formatQuantity(double quantity, String unit) {
  final text = quantity == quantity.truncateToDouble()
      ? quantity.toInt().toString()
      : quantity.toString();
  return '$text $unit';
}

class DonationCard extends StatelessWidget {
  const DonationCard({
    super.key,
    required this.donation,
    this.onTap,
    this.onEdit,
    this.onCancel,
  });

  final DonationModel donation;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      donation.foodName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  StatusChip.donation(donation.status),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${donation.category} • ${formatQuantity(donation.quantity, donation.unit)}',
              ),
              const SizedBox(height: 4),
              Text(
                'Safe-use deadline: ${formatDateTime(donation.safeUseDeadline)}',
              ),
              const SizedBox(height: 4),
              Text(
                'Pickup: ${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
              ),
              const SizedBox(height: 4),
              Text(donation.pickupArea),
              if (donation.isExpired)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Expired — past its safe-use deadline.',
                    style: TextStyle(
                      color: Color(0xFFB91C1C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (onEdit != null || onCancel != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      if (onEdit != null)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit'),
                          onPressed: onEdit,
                        ),
                      if (onEdit != null && onCancel != null)
                        const SizedBox(width: 12),
                      if (onCancel != null)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: const Text('Cancel'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFB91C1C),
                          ),
                          onPressed: onCancel,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
