import 'package:flutter/material.dart';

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
    return Scaffold(
      appBar: AppBar(title: const Text('About & Food Safety')),
      body: NgoPage(
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: NgoColors.softGreen,
                        foregroundColor: NgoColors.green,
                        child: Icon(Icons.eco),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'FoodLink',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  Text(
                    'FoodLink connects donors who have safe surplus food with '
                    'NGOs that can deliver it to people in need, so good food '
                    'is rescued instead of wasted.',
                    style: TextStyle(height: 1.45),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const NgoSectionTitle('How it works for NGOs'),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < _steps.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: NgoColors.softGreen,
                      foregroundColor: NgoColors.green,
                      child: Icon(_steps[i].$1, size: 20),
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
          const SizedBox(height: 20),
          const FoodSafetyCard(),
          const SizedBox(height: 16),
          const Text(
            'Prototype: data is kept in memory and is not saved after the app restarts.',
            textAlign: TextAlign.center,
            style: TextStyle(color: NgoColors.muted),
          ),
        ],
      ),
    );
  }
}
