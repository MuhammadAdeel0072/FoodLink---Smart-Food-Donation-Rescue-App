import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../core/utils/validators.dart';
import '../../models/donation_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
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
      text: donation == null
          ? ''
          : _quantityText(_state.remainingQuantity(donation)),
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

  static String _quantityText(double value) => value == value.truncateToDouble()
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
    final blocked = _state.myNgoRequestBlockedReason;
    if (blocked != null) {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text('Request Pickup')),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: DonorEmptyState(
                icon: Icons.verified_user_outlined,
                title: 'Requests are locked',
                message: blocked,
              ),
            ),
          ),
        ),
      );
    }
    if (donation == null || !donation.isEligible) {
      return DonorTheme(
        child: Scaffold(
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
        ),
      );
    }
    final pickup = _pickupTime;
    final outsideWindow =
        pickup != null &&
        (pickup.isBefore(donation.pickupStart) ||
            pickup.isAfter(donation.pickupEnd));
    final theme = Theme.of(context).textTheme;
    final available = _state.remainingQuantity(donation);
    final typed = double.tryParse(_quantityController.text.trim());
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text('Request Pickup')),
        body: Form(
          key: _formKey,
          child: NgoPage(
            children: [
              DonorCard(
                padding: const EdgeInsets.all(DonorSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CategoryAvatar(category: donation.category, size: 44),
                        const SizedBox(width: DonorSpace.md),
                        Expanded(
                          child: Text(
                            donation.foodName,
                            style: theme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: DonorSpace.sm),
                    NgoInfoRow(
                      label: 'Available quantity',
                      value: DonorFormat.quantity(available, donation.unit),
                    ),
                    NgoInfoRow(
                      label: 'Donor pickup window',
                      value: DonorFormat.window(
                        donation.pickupStart,
                        donation.pickupEnd,
                      ),
                    ),
                    NgoInfoRow(
                      label: 'Safe-use deadline',
                      value: DonorFormat.dateTime(donation.safeUseDeadline),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DonorSpace.xxl),
              DonorSectionHeader(
                title: 'Your request',
                subtitle: donation.divisible
                    ? 'Can be split — request only what you can use'
                    : 'Single lot — the donor approves one NGO for all of it',
              ),
              TextFormField(
                controller: _quantityController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Quantity needed',
                  suffixText: donation.unit,
                  helperText:
                      'Up to ${DonorFormat.quantity(available, donation.unit)}',
                ),
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  final base = Validators.validatePositiveFiniteNumber(value);
                  if (base != null) return base;
                  if (double.parse(value!.trim()) > available) {
                    return 'Cannot exceed ${DonorFormat.quantity(available, donation.unit)}.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: DonorSpace.lg),
              InkWell(
                borderRadius: BorderRadius.circular(DonorRadius.control),
                onTap: () => _pickTime(donation),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Proposed pickup time',
                    errorText: _timeError,
                    suffixIcon: const Icon(Icons.event),
                  ),
                  child: Text(
                    pickup == null
                        ? 'Choose a time'
                        : DonorFormat.dateTime(pickup),
                  ),
                ),
              ),
              if (outsideWindow && _timeError == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    'This is outside the donor\'s pickup window — the donor may '
                    'not be available then.',
                    style: TextStyle(
                      color: DonorColors.accentInk,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              const SizedBox(height: DonorSpace.lg),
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
              const SizedBox(height: DonorSpace.sm),
              DonorSectionHeader(title: NgoStrings.reviewTitle),
              DonorCard(
                color: DonorColors.primarySoft,
                shadow: false,
                child: Text(
                  typed == null || typed <= 0 || pickup == null
                      ? 'Enter a quantity and choose a pickup time.'
                      : 'You will ask for ${DonorFormat.quantity(typed, donation.unit)} '
                            'of ${donation.foodName}, pickup around '
                            '${DonorFormat.dateTime(pickup)}. Nothing is '
                            'reserved until the donor approves; you can '
                            'cancel while it is pending.',
                  style: theme.bodyMedium,
                ),
              ),
              const SizedBox(height: DonorSpace.lg),
              const FoodSafetyCard(compact: true),
              const SizedBox(height: DonorSpace.xxl),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.send),
                  label: const Text('Submit Request'),
                  onPressed: () => _submit(donation),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
