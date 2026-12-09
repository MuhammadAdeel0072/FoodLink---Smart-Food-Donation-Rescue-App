import 'package:flutter/material.dart';

import '../../core/utils/validators.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donation_card.dart';
import '../../widgets/ngo/ngo_widgets.dart';

/// Submit a pickup request (SRS FR-13 / FR-14): selectable quantity
/// (up to what the donor offered), proposed pickup time and an
/// optional message. Every rule is re-checked by
/// [DonorState.requestPickup]; the form only gives early feedback.
/// Pops `true` when the request was created.
class NgoRequestPickupScreen extends StatefulWidget {
  const NgoRequestPickupScreen({
    super.key,
    required this.donationId,
    DonorState? state,
  }) : _state = state;

  final String donationId;
  final DonorState? _state;

  @override
  State<NgoRequestPickupScreen> createState() => _NgoRequestPickupScreenState();
}

class _NgoRequestPickupScreenState extends State<NgoRequestPickupScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _quantityController;
  final _messageController = TextEditingController();
  DateTime? _pickupTime;
  String? _timeError;

  DonorState get _state => widget._state ?? DonorState.instance;

  DonationModel? get _donation =>
      _state.donationRepository.getById(widget.donationId);

  @override
  void initState() {
    super.initState();
    final donation = _donation;
    _quantityController = TextEditingController(
      text: donation == null ? '' : _quantityText(donation.quantity),
    );
    if (donation != null) {
      _pickupTime = _defaultPickupTime(donation);
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  static String _quantityText(double value) =>
      value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();

  /// Start of the donor's pickup window, or — if that has passed —
  /// 30 minutes from now rounded to the next quarter hour; never after
  /// the safe-use deadline.
  static DateTime _defaultPickupTime(DonationModel donation) {
    final now = DateTime.now();
    var candidate = donation.pickupStart;
    if (!candidate.isAfter(now)) {
      final soon = now.add(const Duration(minutes: 30));
      final roundUp = (15 - soon.minute % 15) % 15;
      candidate = DateTime(
        soon.year,
        soon.month,
        soon.day,
        soon.hour,
        soon.minute + roundUp,
      );
    }
    if (candidate.isAfter(donation.safeUseDeadline)) {
      candidate = donation.safeUseDeadline;
    }
    return candidate;
  }

  String? _validateTime(DonationModel donation, DateTime? time) {
    if (time == null) return 'Please choose a proposed pickup time.';
    if (time.isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      return 'Proposed pickup time cannot be in the past.';
    }
    if (time.isAfter(donation.safeUseDeadline)) {
      return 'Proposed pickup time must be before the safe-use deadline.';
    }
    return null;
  }

  Future<void> _pickTime(DonationModel donation) async {
    final now = DateTime.now();
    final initial = _pickupTime ?? now;
    final lastDate = donation.safeUseDeadline.isAfter(now)
        ? donation.safeUseDeadline
        : now;
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now)
          ? now
          : (initial.isAfter(lastDate) ? lastDate : initial),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: lastDate,
      helpText: 'Proposed pickup date',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: 'Proposed pickup time',
    );
    if (time == null || !mounted) return;
    final picked = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      _pickupTime = picked;
      _timeError = _validateTime(donation, picked);
    });
  }

  void _submit(DonationModel donation) {
    final formOk = _formKey.currentState!.validate();
    final timeError = _validateTime(donation, _pickupTime);
    setState(() => _timeError = timeError);
    if (!formOk || timeError != null) return;
    try {
      _state.requestPickup(
        donation.id,
        quantity: double.parse(_quantityController.text.trim()),
        proposedPickupTime: _pickupTime,
        message: _messageController.text,
      );
      Navigator.pop(context, true);
    } on StateError catch (e) {
      _showError(e.message);
    } on ArgumentError catch (e) {
      _showError('${e.message}');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final donation = _donation;
    if (donation == null || !donation.isEligible) {
      return Scaffold(
        appBar: AppBar(title: const Text('Request Pickup')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'This donation is no longer available for pickup requests.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final pickup = _pickupTime;
    final outsideWindow =
        pickup != null &&
        (pickup.isBefore(donation.pickupStart) ||
            pickup.isAfter(donation.pickupEnd));
    return Scaffold(
      appBar: AppBar(title: const Text('Request Pickup')),
      body: Form(
        key: _formKey,
        child: NgoPage(
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: NgoColors.softGreen,
                          foregroundColor: NgoColors.green,
                          child: Icon(categoryIcon(donation.category)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            donation.foodName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    NgoInfoRow(
                      label: 'Available quantity',
                      value: formatQuantity(donation.quantity, donation.unit),
                    ),
                    NgoInfoRow(
                      label: 'Donor pickup window',
                      value:
                          '${formatDateTime(donation.pickupStart)} – ${formatDateTime(donation.pickupEnd)}',
                    ),
                    NgoInfoRow(
                      label: 'Safe-use deadline',
                      value: formatDateTime(donation.safeUseDeadline),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const NgoSectionTitle('Your request'),
            TextFormField(
              controller: _quantityController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Quantity needed',
                suffixText: donation.unit,
                helperText:
                    'Up to ${formatQuantity(donation.quantity, donation.unit)}',
              ),
              validator: (value) {
                final base = Validators.validatePositiveFiniteNumber(value);
                if (base != null) return base;
                if (double.parse(value!.trim()) > donation.quantity) {
                  return 'Cannot exceed ${formatQuantity(donation.quantity, donation.unit)}.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _pickTime(donation),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Proposed pickup time',
                  errorText: _timeError,
                  suffixIcon: const Icon(Icons.event),
                ),
                child: Text(
                  pickup == null ? 'Choose a time' : formatDateTime(pickup),
                ),
              ),
            ),
            if (outsideWindow && _timeError == null)
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  'This is outside the donor\'s pickup window — the donor may '
                  'not be available then.',
                  style: TextStyle(color: NgoColors.amber, fontSize: 12.5),
                ),
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _messageController,
              decoration: const InputDecoration(
                labelText: 'Message to the donor (optional)',
                hintText: 'e.g. who will collect and how it will be used',
                alignLabelWithHint: true,
              ),
              minLines: 2,
              maxLines: 4,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 8),
            const FoodSafetyCard(compact: true),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.send),
              label: const Text('Submit Request'),
              onPressed: () => _submit(donation),
            ),
          ],
        ),
      ),
    );
  }
}
