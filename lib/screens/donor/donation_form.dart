import 'package:flutter/material.dart';

import '../../models/donation_model.dart';

/// Shared donation form used by Create (FR-06) and Edit (FR-08).
///
/// All SRS fields are present: food name, category dropdown, quantity
/// (positive), unit dropdown, safe-use deadline (date + time picker,
/// must be in the future), pickup start/end (time pickers, end after
/// start), pickup area/address, and notes. Validation is done by the
/// [Form] and again by [DonorState]; [onSubmit] throws
/// [ArgumentError]/[StateError] with a user-readable message, which
/// this form shows in a SnackBar.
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

  String _dateLabel(DateTime value) {
    return '${value.day}/${value.month}/${value.year}';
  }

  String _timeLabel(DateTime value) {
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<void> _pickDeadline() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _deadline,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_deadline),
    );
    if (time == null || !mounted) return;
    setState(() {
      _deadline = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _pickPickupTime({required bool isStart}) async {
    final current = isStart ? _pickupStart : _pickupEnd;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    setState(() {
      final updated = DateTime(
        current.year,
        current.month,
        current.day,
        time.hour,
        time.minute,
      );
      if (isStart) {
        _pickupStart = updated;
      } else {
        _pickupEnd = updated;
      }
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final quantity = double.tryParse(_quantityController.text.trim());
    if (quantity == null || quantity <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Quantity must be greater than zero.')),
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      return;
    } on StateError catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: SizedBox(
          width: 440,
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                TextFormField(
                  controller: _foodNameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Food name'),
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? 'Please enter the food name.'
                      : null,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: foodCategories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => _category = value);
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _quantityController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Quantity',
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(value?.trim() ?? '');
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
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _unit,
                        decoration: const InputDecoration(labelText: 'Unit'),
                        items: quantityUnits
                            .map(
                              (u) => DropdownMenuItem(value: u, child: Text(u)),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) setState(() => _unit = value);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Safe-use deadline'),
                  subtitle: Text(
                    '${_dateLabel(_deadline)} at ${_timeLabel(_deadline)}',
                  ),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: _pickDeadline,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pickup start'),
                  subtitle: Text(
                    '${_dateLabel(_pickupStart)} at ${_timeLabel(_pickupStart)}',
                  ),
                  trailing: const Icon(Icons.access_time),
                  onTap: () => _pickPickupTime(isStart: true),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pickup end'),
                  subtitle: Text(
                    '${_dateLabel(_pickupEnd)} at ${_timeLabel(_pickupEnd)}',
                  ),
                  trailing: const Icon(Icons.access_time),
                  onTap: () => _pickPickupTime(isStart: false),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _pickupAreaController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Pickup area / address',
                  ),
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? 'Please enter the pickup area or address.'
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notesController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Additional notes (optional)',
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _submit,
                  child: Text(widget.submitLabel),
                ),
                const SizedBox(height: 12),
                const Text(
                  'FoodLink does not certify food safety. Only share food '
                  'you believe is safe to eat.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
