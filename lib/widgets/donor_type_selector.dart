import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../models/donor_type_config.dart';

/// Donor-type picker shared by registration and edit-profile
/// (Phase 3): one [ChoiceChip] per active configured category, plus
/// an always-available "Other" chip that reveals a free-text field.
///
/// Selection model: [selected] is the chosen category name, or null
/// when "Other" is chosen — then the effective value is the trimmed
/// text of [otherController], which is what gets stored on
/// `users/{uid}.donorType` (never the literal "Other"). An existing
/// custom/inactive value is therefore preserved by initialising
/// [selected] to null and the controller to the stored value.
class DonorTypeSelector extends StatelessWidget {
  const DonorTypeSelector({
    super.key,
    required this.options,
    required this.selected,
    required this.otherController,
    required this.onSelected,
    this.otherFieldKey = const ValueKey('donor-type-other-field'),
    this.onOtherChanged,
  });

  /// Active category names in display order.
  final List<String> options;

  /// Chosen category name; null means "Other" (free text).
  final String? selected;

  final TextEditingController otherController;

  /// Called with the category name, or null for "Other".
  final ValueChanged<String?> onSelected;

  final Key otherFieldKey;

  /// Notified as the free text changes (dirty tracking).
  final VoidCallback? onOtherChanged;

  /// The value to persist for the current selection.
  String get effectiveValue => selected ?? otherController.text.trim();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    ChoiceChip chip(String label, bool isSelected, VoidCallback onTap) {
      return ChoiceChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (_) => onTap(),
        side: BorderSide(
          color: isSelected ? DonorColors.primary : DonorColors.line,
        ),
        labelStyle: theme.labelLarge?.copyWith(
          fontSize: 14,
          color: isSelected ? DonorColors.primaryDark : DonorColors.ink,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final type in options)
              chip(type, type == selected, () => onSelected(type)),
            chip(
              DonorTypeConfig.otherLabel,
              selected == null,
              () => onSelected(null),
            ),
          ],
        ),
        if (selected == null) ...[
          const SizedBox(height: DonorSpace.md),
          TextFormField(
            key: otherFieldKey,
            controller: otherController,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            maxLength: DonorTypeConfig.maxNameLength,
            onChanged: (_) => onOtherChanged?.call(),
            decoration: const InputDecoration(
              labelText: AccountStrings.donorTypeOtherLabel,
              hintText: AccountStrings.donorTypeOtherHint,
              prefixIcon: Icon(Icons.storefront_outlined),
              counterText: '',
              helperText: ' ',
              errorMaxLines: 2,
            ),
            validator: (value) =>
                DonorTypeConfig.validateName(value, forCategory: false),
          ),
        ],
      ],
    );
  }
}
