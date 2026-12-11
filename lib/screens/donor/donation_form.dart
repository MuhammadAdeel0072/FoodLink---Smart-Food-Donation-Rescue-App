import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/donation_model.dart';
import '../../models/food_info.dart';
import '../../models/local_attachment.dart';
import '../../widgets/donor/attachment_widgets.dart';
import '../../widgets/donor/donor_components.dart';

/// Shared donation form used by Create (FR-10) and Edit (FR-15).
///
/// SRS fields: food name, category, quantity (positive), unit and
/// divisibility (FR-10, FR-11); food type/state, storage, packaging,
/// optional preparation time, ingredients and allergens (FR-12);
/// safe-use deadline and pickup window (BR-01: deadline in the future,
/// window ends in the future and after it starts); general pickup area
/// (never the exact address — that is shared privately after approval,
/// BR-15); notes; and the safety declaration (FR-12). Fields are grouped
/// into short numbered sections so the form never feels long. Photos
/// (FR-13) are optional local files under decision DEC-19. With
/// [allowDraft] the listing can be saved as a §6.3 Draft (not shown to
/// NGOs); it is validated in full either way. Pops with `true` when
/// published or saved, or `'draft'` when saved as a draft.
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
    this.allowDraft = false,
  });

  final String title;
  final String submitLabel;
  final DonationModel? initial;

  /// Shows "Save as draft" next to the submit button (create only).
  final bool allowDraft;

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
    required bool divisible,
    required FoodInfo foodInfo,
    required bool declarationAccepted,
    required List<LocalAttachment> photos,

    /// Newly picked photos to upload (Phase 7); [photos] is the
    /// full local list for display.
    required List<LocalAttachment> newPhotos,

    /// Already-uploaded photos kept on the donation; any initial
    /// reference missing here is deleted on save.
    required List<String> keptImageRefs,
    required bool publish,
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
  late final TextEditingController _foodTypeController;
  late final TextEditingController _storageController;
  late final TextEditingController _packagingController;
  late final TextEditingController _ingredientsController;
  late final TextEditingController _allergensController;

  /// Null until the donor chooses (FR-11 requires an explicit choice).
  bool? _divisible;
  DateTime? _preparedAt;
  bool _declared = false;

  late String _category;
  late String _unit;
  late DateTime _deadline;
  late DateTime _pickupStart;
  late DateTime _pickupEnd;

  /// Time-field errors are shown after the first submit attempt (or
  /// once the donor changes a time), not before they have done anything.
  bool _showTimeErrors = false;
  late List<LocalAttachment> _photos;
  late List<String> _keptImageRefs;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _photos = List<LocalAttachment>.of(initial?.photos ?? const []);
    _keptImageRefs = List<String>.of(initial?.imageRefs ?? const []);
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
    final info = initial?.foodInfo;
    _foodTypeController = TextEditingController(
      text: info?.foodTypeState ?? '',
    );
    _storageController = TextEditingController(text: info?.storageMethod ?? '');
    _packagingController = TextEditingController(
      text: info?.packagingCondition ?? '',
    );
    _ingredientsController = TextEditingController(
      text: info?.ingredients ?? '',
    );
    _allergensController = TextEditingController(text: info?.allergens ?? '');
    _preparedAt = info?.preparedOrPackedAt;
    _divisible = initial?.divisible;
    _declared = initial?.declarationAccepted ?? false;
    _category = initial?.category ?? foodCategories.first;
    _unit = initial?.unit ?? quantityUnits.first;
    _deadline =
        initial?.safeUseDeadline ??
        DateTime(now.year, now.month, now.day + 1, 18);
    // Default window today 17:00–19:00; once that has passed, the next
    // two hours from now (BR-01: the window must end in the future).
    final evening = DateTime(now.year, now.month, now.day, 19);
    final late = !evening.isAfter(now);
    final soon = DateTime(now.year, now.month, now.day, now.hour + 1);
    _pickupStart =
        initial?.pickupStart ??
        (late ? soon : DateTime(now.year, now.month, now.day, 17));
    _pickupEnd =
        initial?.pickupEnd ??
        (late ? soon.add(const Duration(hours: 2)) : evening);
  }

  @override
  void dispose() {
    _foodNameController.dispose();
    _quantityController.dispose();
    _pickupAreaController.dispose();
    _notesController.dispose();
    _foodTypeController.dispose();
    _storageController.dispose();
    _packagingController.dispose();
    _ingredientsController.dispose();
    _allergensController.dispose();
    super.dispose();
  }

  String? get _deadlineError => _deadline.isBefore(DateTime.now())
      ? 'Safe-use deadline must be in the future.'
      : null;

  String? get _windowError {
    if (!_pickupEnd.isAfter(_pickupStart)) {
      return 'Pickup end time must be after the start time.';
    }
    if (!_pickupEnd.isAfter(DateTime.now())) {
      return DonorStrings.windowEndedError;
    }
    return null;
  }

  String? get _preparedError =>
      _preparedAt != null &&
          _preparedAt!.isAfter(DateTime.now().add(const Duration(minutes: 5)))
      ? DonorStrings.preparedFuture
      : null;

  /// Errors for the choice fields, shown after the first submit attempt.
  String? get _divisibleError =>
      _divisible == null ? DonorStrings.divisibleMissing : null;
  String? get _declarationError =>
      _declared ? null : DonorStrings.declarationMissing;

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

  Future<void> _pickPreparedAt() async {
    final now = DateTime.now();
    final value = await _pickDateTime(
      _preparedAt ?? DateTime(now.year, now.month, now.day, now.hour),
    );
    if (value == null) return;
    setState(() {
      _preparedAt = value;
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

  void _submit({bool publish = true}) {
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
    final timeError =
        _divisibleError ??
        _preparedError ??
        _deadlineError ??
        _windowError ??
        _declarationError;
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
        divisible: _divisible!,
        foodInfo: FoodInfo(
          foodTypeState: _foodTypeController.text,
          storageMethod: _storageController.text,
          packagingCondition: _packagingController.text,
          preparedOrPackedAt: _preparedAt,
          ingredients: _ingredientsController.text,
          allergens: _allergensController.text,
        ),
        declarationAccepted: _declared,
        photos: _photos,
        newPhotos: [
          for (final photo in _photos)
            if (!(widget.initial?.photos ?? const <LocalAttachment>[])
                .any((initial) => identical(initial, photo)))
              photo,
        ],
        keptImageRefs: _keptImageRefs,
        publish: publish,
      );
    } on ArgumentError catch (e) {
      showDonorSnack(context, '${e.message}', error: true);
      return;
    } on StateError catch (e) {
      showDonorSnack(context, e.message, error: true);
      return;
    }
    if (!mounted) return;
    Navigator.pop<Object>(context, publish ? true : 'draft');
  }

  @override
  Widget build(BuildContext context) {
    final startsAfterDeadline = _pickupStart.isAfter(_deadline);
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        bottomNavigationBar: DonorBottomBar(
          child: widget.allowDraft
              ? Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _submit(publish: false),
                        child: const Text(DonorStrings.saveDraft),
                      ),
                    ),
                    const SizedBox(width: DonorSpace.md),
                    Expanded(
                      child: FilledButton(
                        onPressed: _submit,
                        child: Text(widget.submitLabel),
                      ),
                    ),
                  ],
                )
              : SizedBox(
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
                        const SizedBox(height: DonorSpace.lg),
                        const _FieldLabel(DonorStrings.divisibleTitle),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _ChoiceTile(
                                icon: Icons.call_split_rounded,
                                title: DonorStrings.divisibleYes,
                                subtitle: DonorStrings.divisibleYesHint,
                                selected: _divisible == true,
                                onTap: () => setState(() => _divisible = true),
                              ),
                            ),
                            const SizedBox(width: DonorSpace.md),
                            Expanded(
                              child: _ChoiceTile(
                                icon: Icons.inventory_2_outlined,
                                title: DonorStrings.divisibleNo,
                                subtitle: DonorStrings.divisibleNoHint,
                                selected: _divisible == false,
                                onTap: () => setState(() => _divisible = false),
                              ),
                            ),
                          ],
                        ),
                        _AnimatedError(
                          text: _showTimeErrors ? _divisibleError : null,
                        ),
                        AnimatedSize(
                          duration: DonorMotion.duration(
                            context,
                            DonorMotion.standard,
                          ),
                          curve: DonorMotion.standardCurve,
                          child: _divisible == true
                              ? const Padding(
                                  padding: EdgeInsets.only(top: DonorSpace.md),
                                  child: DonorNotice(
                                    tone: DonorTone.info,
                                    message: DonorStrings.divisibleInterimNote,
                                  ),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    _FormSection(
                      step: 2,
                      title: DonorStrings.foodDetailsTitle,
                      subtitle: DonorStrings.foodDetailsSubtitle,
                      children: [
                        _TextField(
                          controller: _foodTypeController,
                          label: DonorStrings.foodTypeLabel,
                          hint: DonorStrings.foodTypeHint,
                          icon: Icons.soup_kitchen_outlined,
                          missing: DonorStrings.foodTypeMissing,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        _TextField(
                          controller: _storageController,
                          label: DonorStrings.storageLabel,
                          hint: DonorStrings.storageHint,
                          icon: Icons.kitchen_outlined,
                          missing: DonorStrings.storageMissing,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        _TextField(
                          controller: _packagingController,
                          label: DonorStrings.packagingLabel,
                          hint: DonorStrings.packagingHint,
                          icon: Icons.takeout_dining_outlined,
                          missing: DonorStrings.packagingMissing,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        if (_preparedAt == null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: _pickPreparedAt,
                              icon: const Icon(Icons.more_time_rounded),
                              label: const Text(DonorStrings.preparedAdd),
                            ),
                          )
                        else ...[
                          _PickerField(
                            label: DonorStrings.preparedLabel,
                            value: DonorFormat.dateTime(_preparedAt!),
                            icon: Icons.more_time_rounded,
                            errorText: _showTimeErrors ? _preparedError : null,
                            onTap: _pickPreparedAt,
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: () =>
                                  setState(() => _preparedAt = null),
                              child: const Text(DonorStrings.preparedClear),
                            ),
                          ),
                        ],
                        const SizedBox(height: DonorSpace.md),
                        _TextField(
                          controller: _ingredientsController,
                          label: DonorStrings.ingredientsLabel,
                          icon: Icons.list_alt_rounded,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        _TextField(
                          controller: _allergensController,
                          label: DonorStrings.allergensLabel,
                          hint: DonorStrings.allergensHint,
                          icon: Icons.warning_amber_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    _FormSection(
                      step: 3,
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
                      step: 4,
                      title: 'Where should NGOs collect it?',
                      children: [
                        TextFormField(
                          controller: _pickupAreaController,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: DonorStrings.pickupAreaLabel,
                            hintText: DonorStrings.pickupAreaHint,
                            helperText: DonorStrings.pickupAreaHelper,
                            helperMaxLines: 3,
                            prefixIcon: Icon(Icons.place_outlined),
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? DonorStrings.pickupAreaMissing
                              : null,
                        ),
                        const SizedBox(height: DonorSpace.lg),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 3,
                          maxLength: 500,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Notes for NGOs (optional)',
                            hintText: DonorStrings.notesHint,
                            alignLabelWithHint: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    _FormSection(
                      step: 5,
                      title: DonorStrings.photosSectionTitle,
                      subtitle: DonorStrings.photosSectionSubtitle,
                      children: [
                        DonationPhotosField(
                          photos: _photos,
                          onChanged: (photos) =>
                              setState(() => _photos = photos),
                          existingRefs: _keptImageRefs,
                          onExistingRefsChanged: (refs) =>
                              setState(() => _keptImageRefs = refs),
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.lg),
                    _DeclarationCard(
                      accepted: _declared,
                      errorText: _showTimeErrors ? _declarationError : null,
                      onChanged: (value) => setState(() => _declared = value),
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

/// Text field with an optional "required" validator.
class _TextField extends StatelessWidget {
  const _TextField({
    required this.controller,
    required this.label,
    required this.icon,
    this.hint,
    this.missing,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData icon;

  /// Message when empty; null makes the field optional.
  final String? missing;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.next,
      maxLength: FoodInfo.maxTextLength,
      buildCounter: (
        _, {
        required currentLength,
        required isFocused,
        maxLength,
      }) => null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
      ),
      validator: missing == null
          ? null
          : (value) => (value == null || value.trim().isEmpty) ? missing : null,
    );
  }
}

/// A selectable card for a two-way choice (used for divisibility).
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DonorRadius.control),
          child: AnimatedContainer(
            duration: DonorMotion.duration(context, DonorMotion.fast),
            curve: DonorMotion.standardCurve,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.all(DonorSpace.md),
            decoration: BoxDecoration(
              color: selected ? DonorColors.primarySoft : DonorColors.surface,
              borderRadius: BorderRadius.circular(DonorRadius.control),
              border: Border.all(
                color: selected ? DonorColors.primary : DonorColors.line,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      selected ? Icons.check_circle_rounded : icon,
                      size: 20,
                      color: selected ? DonorColors.primary : DonorColors.muted,
                    ),
                    const SizedBox(width: DonorSpace.sm),
                    Expanded(
                      child: Text(
                        title,
                        style: theme.titleSmall?.copyWith(
                          color: selected
                              ? DonorColors.primaryDark
                              : DonorColors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: theme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Error text that fades in under a non-text field.
class _AnimatedError extends StatelessWidget {
  const _AnimatedError({required this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: DonorMotion.duration(context, DonorMotion.fast),
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              key: ValueKey(text),
              padding: const EdgeInsets.only(top: DonorSpace.sm, left: 4),
              child: Text(
                text!,
                style: const TextStyle(
                  color: DonorColors.danger,
                  fontSize: 12.5,
                ),
              ),
            ),
    );
  }
}

/// Safety declaration checkbox (SRS FR-12). Wording is interim pending
/// decision DEC-07.
class _DeclarationCard extends StatelessWidget {
  const _DeclarationCard({
    required this.accepted,
    required this.onChanged,
    this.errorText,
  });

  final bool accepted;
  final ValueChanged<bool> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      padding: const EdgeInsets.symmetric(
        horizontal: DonorSpace.sm,
        vertical: DonorSpace.sm,
      ),
      borderColor: errorText != null ? DonorColors.danger : DonorColors.line,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            value: accepted,
            onChanged: (value) => onChanged(value ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text(
              DonorStrings.declarationText,
              style: TextStyle(fontSize: 14, color: DonorColors.ink),
            ),
          ),
          _AnimatedError(text: errorText),
        ],
      ),
    );
  }
}
