import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';

/// About FoodLink and food-safety guidance for NGOs.
class NgoAboutScreen extends StatelessWidget {
  const NgoAboutScreen({super.key});

  static const _steps = <(IconData, String, String)>[
    (
      Icons.search,
      'Browse',
      'Find surplus food near you, sorted by the earliest safe-use deadline.',
    ),
    (
      Icons.volunteer_activism,
      'Request',
      'Choose the quantity you can use and propose a pickup time.',
    ),
    (
      Icons.check_circle_outline,
      'Get approved',
      'The donor approves one NGO per donation and shares contact details.',
    ),
    (
      Icons.local_shipping_outlined,
      'Collect & deliver',
      'Mark the food Collected at pickup and Delivered once it reaches people in need.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text('About & Food Safety')),
        body: NgoPage(
          children: [
            DonorCard(
              padding: const EdgeInsets.all(DonorSpace.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: DonorColors.primarySoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.eco,
                          color: DonorColors.primary,
                        ),
                      ),
                      const SizedBox(width: DonorSpace.md),
                      Expanded(
                        child: Text(
                          'FoodLink',
                          style: theme.headlineSmall?.copyWith(fontSize: 22),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DonorSpace.md),
                  Text(
                    'FoodLink connects donors who have safe surplus food with '
                    'NGOs that can deliver it to people in need, so good food '
                    'is rescued instead of wasted.',
                    style: theme.bodyLarge?.copyWith(height: 1.45),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DonorSpace.xxl),
            const DonorSectionHeader(title: 'How it works for NGOs'),
            DonorCard(
              padding: EdgeInsets.zero,
              shadow: false,
              child: Column(
                children: [
                  for (var i = 0; i < _steps.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: DonorColors.primarySoft,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          _steps[i].$1,
                          size: 20,
                          color: DonorColors.primary,
                        ),
                      ),
                      title: Text(
                        '${i + 1}. ${_steps[i].$2}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(_steps[i].$3),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: DonorSpace.xxl),
            const FoodSafetyCard(),
            const SizedBox(height: DonorSpace.lg),
            const Text(
              'Prototype: data is kept in memory and is not saved after the app restarts.',
              textAlign: TextAlign.center,
              style: TextStyle(color: DonorColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
