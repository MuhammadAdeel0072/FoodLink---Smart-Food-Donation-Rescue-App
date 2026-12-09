import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../widgets/donor/donor_components.dart';

/// Shared donation form used by Create (FR-06) and Edit (FR-08).
///
/// All SRS fields are present: food name, category, quantity (positive),
/// unit, safe-use deadline (date + time, must be in the future), pickup
/// start/end (end after start), pickup area/address, and notes. Fields
/// are grouped into three short sections so the form never feels long.
///
/// Validation is done inline by the [Form] (and live for the time
/// fields) and again by [DonorState]; [onSubmit] throws
/// [ArgumentError]/[StateError] with a user-readable message, which this
/// form shows in a snack bar.
class DonationForm extends StatefulWidget {
  const DonationForm({
    super.key,
    required this.title,
    required this.submitLabel,
    required this.onSubmit,
    this.initial,
  });

  final String title;
  final String submitLabel;
  final DonationModel? initial;

  /// Called only after form validation passes. May throw with a
  /// message that is shown to the user.
  final void Function({
    required String foodName,
    required String category,
    required double quantity,
    required String unit,
    required DateTime safeUseDeadline,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required String pickupArea,
    required String notes,
  })
  onSubmit;

  @override
  State<DonationForm> createState() => _DonationFormState();
}

class _DonationFormState extends State<DonationForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _foodNameController;
  late final TextEditingController _quantityController;
  late final TextEditingController _pickupAreaController;
  late final TextEditingController _notesController;

  late String _category;
  late String _unit;
  late DateTime _deadline;
  late DateTime _pickupStart;
  late DateTime _pickupEnd;

  /// Time-field errors are shown after the first submit attempt (or
  /// once the donor changes a time), not before they have done anything.
  bool _showTimeErrors = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final now = DateTime.now();
    _foodNameController = TextEditingController(text: initial?.foodName ?? '');
    _quantityController = TextEditingController(
      text: initial == null
          ? ''
          : (initial.quantity == initial.quantity.truncateToDouble()
                ? initial.quantity.toInt().toString()
                : initial.quantity.toString()),
    );
    _pickupAreaController = TextEditingController(
      text: initial?.pickupArea ?? '',
    );
    _notesController = TextEditingController(text: initial?.notes ?? '');
    _category = initial?.category ?? foodCategories.first;
    _unit = initial?.unit ?? quantityUnits.first;
    _deadline =
        initial?.safeUseDeadline ??
        DateTime(now.year, now.month, now.day + 1, 18);
    _pickupStart =
        initial?.pickupStart ?? DateTime(now.year, now.month, now.day, 17);
    _pickupEnd =
        initial?.pickupEnd ?? DateTime(now.year, now.month, now.day, 19);
  }

  @override
  void dispose() {
    _foodNameController.dispose();
    _quantityController.dispose();
    _pickupAreaController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String? get _deadlineError => _deadline.isBefore(DateTime.now())
      ? 'Safe-use deadline must be in the future.'
      : null;

  String? get _windowError => _pickupEnd.isAfter(_pickupStart)
      ? null
      : 'Pickup end time must be after the start time.';

  /// Picks a date then a time, starting from [current].
  Future<DateTime?> _pickDateTime(DateTime current) async {
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final initialDay = DateUtils.dateOnly(current);
    // The picker requires initialDate >= firstDate, so allow an earlier
    // first date when editing a donation whose time is already past.
    final firstDate = initialDay.isBefore(today) ? initialDay : today;
    var lastDate = today.add(const Duration(days: 365));
    if (initialDay.isAfter(lastDate)) lastDate = initialDay;
    final date = await showDatePicker(
      context: context,
      initialDate: initialDay,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _pickDeadline() async {
    final value = await _pickDateTime(_deadline);
    if (value == null) return;
    setState(() {
      _deadline = value;
      _showTimeErrors = true;
    });
  }

  Future<void> _pickPickupTime({required bool isStart}) async {
    final value = await _pickDateTime(isStart ? _pickupStart : _pickupEnd);
    if (value == null) return;
    setState(() {
      if (isStart) {
        _pickupStart = value;
      } else {
        _pickupEnd = value;
      }
      _showTimeErrors = true;
    });
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    final fieldsValid = _formKey.currentState!.validate();
    setState(() => _showTimeErrors = true);
    if (!fieldsValid) {
      showDonorSnack(
        context,
        'Please check the highlighted fields.',
        error: true,
      );
      return;
    }
    final timeError = _deadlineError ?? _windowError;
    if (timeError != null) {
      showDonorSnack(context, timeError, error: true);
      return;
    }
    final quantity = double.tryParse(_quantityController.text.trim());
    if (quantity == null || quantity <= 0) {
      showDonorSnack(
        context,
        'Quantity must be greater than zero.',
        error: true,
      );
      return;
    }
    try {
      widget.onSubmit(
        foodName: _foodNameController.text,
        category: _category,
        quantity: quantity,
        unit: _unit,
        safeUseDeadline: _deadline,
        pickupStart: _pickupStart,
        pickupEnd: _pickupEnd,
        pickupArea: _pickupAreaController.text,
        notes: _notesController.text,
      );
    } on ArgumentError catch (e) {
      showDonorSnack(context, '${e.message}', error: true);
      return;
    } on StateError catch (e) {
      showDonorSnack(context, e.message, error: true);
      return;
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final startsAfterDeadline = _pickupStart.isAfter(_deadline);
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        bottomNavigationBar: DonorBottomBar(
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _submit,
              child: Text(widget.submitLabel),
            ),
          ),
        ),
        body: Form(
          key: _formKey,
          child: DonorBody(
            // The whole form is one ListView child so every field is
            // built up-front (validation reaches all of them) while the
            // screen still scrolls as a single list.
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                DonorSpace.page,
                DonorSpace.sm,
                DonorSpace.page,
                DonorSpace.xxxl,
              ),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FormSection(
                      step: 1,
                      title: 'What are you donating?',
                      subtitle:
                          'Describe the food so NGOs can judge whether it '
                          'suits the people they serve.',
                      children: [
                        TextFormField(
                          controller: _foodNameController,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Food name',
                            hintText: 'e.g. Vegetable biryani',
                            prefixIcon: Icon(Icons.restaurant_menu_rounded),
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Please enter the food name.'
                              : null,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        const _FieldLabel('Category'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final c in foodCategories)
                              ChoiceChip(
                                selected: c == _category,
                                onSelected: (_) =>
                                    setState(() => _category = c),
                                avatar: Icon(
                                  DonorCategory.icon(c),
                                  size: 18,
                                  color: c == _category
                                      ? DonorColors.primaryDark
                                      : DonorColors.muted,
                                ),
                                label: Text(c),
                                side: BorderSide(
                                  color: c == _category
                                      ? DonorColors.primary
                                      : DonorColors.line,
                                ),
                                labelStyle: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(
                                      fontSize: 13.5,
                                      color: c == _category
                                          ? DonorColors.primaryDark
                                          : DonorColors.ink,
                                    ),
                              ),
                          ],
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _quantityController,
                                textInputAction: TextInputAction.next,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Quantity',
                                  hintText: 'e.g. 20',
                                  prefixIcon: Icon(Icons.scale_outlined),
                                ),
                                validator: (value) {
                                  final parsed = double.tryParse(
                                    value?.trim() ?? '',
                                  );
                                  if (parsed == null) {
                                    return 'Enter a number.';
                                  }
                                  if (parsed <= 0) {
                                    return 'Must be greater than zero.';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: DonorSpace.md),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: _unit,
                                decoration: const InputDecoration(
                                  labelText: 'Unit',
                                ),
                                items: quantityUnits
                                    .map(
                                      (u) => DropdownMenuItem(
                                        value: u,
                                        child: Text(u),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => _unit = value);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    _FormSection(
                      step: 2,
                      title: 'When can it be picked up?',
                      subtitle:
                          'The listing is hidden from NGOs once the '
                          'safe-use deadline passes.',
                      children: [
                        _PickerField(
                          label: 'Safe-use deadline',
                          value: DonorFormat.dateTime(_deadline),
                          icon: Icons.event_available_outlined,
                          errorText: _showTimeErrors ? _deadlineError : null,
                          onTap: _pickDeadline,
                        ),
                        const SizedBox(height: DonorSpace.md),
                        _PickerField(
                          label: 'Pickup available from',
                          value: DonorFormat.dateTime(_pickupStart),
                          icon: Icons.schedule_outlined,
                          onTap: () => _pickPickupTime(isStart: true),
                        ),
                        const SizedBox(height: DonorSpace.md),
                        _PickerField(
                          label: 'Pickup available until',
                          value: DonorFormat.dateTime(_pickupEnd),
                          icon: Icons.schedule_outlined,
                          errorText: _showTimeErrors ? _windowError : null,
                          onTap: () => _pickPickupTime(isStart: false),
                        ),
                        if (startsAfterDeadline) ...[
                          const SizedBox(height: DonorSpace.md),
                          const DonorNotice(
                            tone: DonorTone.warning,
                            message:
                                'Pickup starts after the safe-use deadline. '
                                'NGOs may not be able to collect it in time.',
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    _FormSection(
                      step: 3,
                      title: 'Where should NGOs collect it?',
                      children: [
                        TextFormField(
                          controller: _pickupAreaController,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Pickup area / address',
                            hintText: 'Shop, street, landmark',
                            helperText: 'Visible to NGOs browsing donations.',
                            prefixIcon: Icon(Icons.place_outlined),
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Please enter the pickup area or address.'
                              : null,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 3,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Notes for NGOs (optional)',
                            hintText: 'Packaging, allergens, how to find you…',
                            alignLabelWithHint: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    const FoodSafetyNote(),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A numbered card grouping related fields.
class _FormSection extends StatelessWidget {
  const _FormSection({
    required this.step,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final int step;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return DonorCard(
      padding: const EdgeInsets.all(DonorSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: DonorColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$step',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(title, style: theme.titleMedium),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(subtitle!, style: theme.bodySmall),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DonorSpace.lg),
          ...children,
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.sm, left: 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: DonorColors.muted,
        ),
      ),
    );
  }
}

/// Tappable field that opens a date / time picker. Looks like a text
/// field (label, icon, error) but is not editable by typing.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.errorText,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label: $value. Tap to change.',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DonorRadius.control),
        child: InputDecorator(
          isFocused: false,
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
            suffixIcon: const Icon(Icons.edit_calendar_outlined, size: 20),
            errorText: errorText,
          ),
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: DonorColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}
