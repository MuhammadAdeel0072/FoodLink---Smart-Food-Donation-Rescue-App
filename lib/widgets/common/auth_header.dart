import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';

/// Shared centred header for the entry screens (log in, sign up, role
/// selection, forgot password): the FoodLink brand mark, a heading and
/// supporting text, all centred so every entry screen opens the same
/// way. The supporting text reserves two lines, so the form below
/// starts at the same position on the login and sign-up forms instead
/// of jumping with the length of the supporting sentence.
class AuthHeader extends StatelessWidget {
  const AuthHeader({super.key, required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = DonorTheme.data.textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: FoodLinkBrandMark(size: 52)),
        const SizedBox(height: DonorSpace.xl),
        Text(title, textAlign: TextAlign.center, style: theme.headlineMedium),
        const SizedBox(height: 6),
        // Reserved two-line height: login and sign-up supporting text
        // differ in length, and the form must not shift between them.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Text(
            subtitle,
            textAlign: TextAlign.center,
            style: theme.bodyLarge?.copyWith(color: DonorColors.muted),
          ),
        ),
      ],
    );
  }
}

/// The FoodLink brand mark: a white volunteer icon on the green
/// gradient tile. One size/shape everywhere it appears (entry screens,
/// welcome hero, dashboard app bars use their smaller variant).
class FoodLinkBrandMark extends StatelessWidget {
  const FoodLinkBrandMark({super.key, this.size = 52});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [DonorColors.primary, DonorColors.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Icon(Icons.volunteer_activism_rounded, color: Colors.white),
    );
  }
}

/// Centred "prompt + link" row used at the bottom of the entry
/// screens (for example "Already have an account? Sign in"), so the
/// secondary action sits in the same place on every form.
class AuthBottomLink extends StatelessWidget {
  const AuthBottomLink({
    super.key,
    required this.prompt,
    required this.linkLabel,
    required this.onPressed,
  });

  final String prompt;
  final String linkLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(prompt, style: const TextStyle(color: DonorColors.muted)),
        TextButton(onPressed: onPressed, child: Text(linkLabel)),
      ],
    );
  }
}
