import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';

/// Records collection of one approved pickup (SRS FR-43, BR-12), or that
/// the food was not accepted at collection (FR-49).
///
/// Handover confirmation follows decision DEC-03 (FR-44): the NGO enters
/// the donor's one-time 6-digit pickup code, or — when the donor has
/// confirmed the handover in the app (fallback) — no code is needed.
/// Wrong codes are counted and lock after five attempts. Every rule is
/// enforced again by
/// [DonorState.markRequestCollected] / `refuseAtCollection`; this screen
/// only collects input and shows a review of it. Pops with the success
/// message.
class NgoCollectionScreen extends StatefulWidget {
  const NgoCollectionScreen({super.key, required this.requestId, this.state});

  final String requestId;
  final DonorState? state;

  @override
  State<NgoCollectionScreen> createState() => _NgoCollectionScreenState();
}

class _NgoCollectionScreenState extends State<NgoCollectionScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _quantity;
  final _code = TextEditingController();
  DateTime _collectedAt = DateTime.now();
  bool _submitting = false;

  DonorState get _state => widget.state ?? DonorState.instance;

  PickupRequestModel? get _request =>
      _state.requestRepository.getById(widget.requestId);

  @override
  void initState() {
    super.initState();
    final r = _request;
    _quantity = TextEditingController(
      text: r == null ? '' : _text(r.requestedQuantity),
    );
  }

  @override
  void dispose() {
    _quantity.dispose();
    _code.dispose();
    super.dispose();
  }

  static String _text(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _collectedAt,
      firstDate: now.subtract(const Duration(days: 7)),
      lastDate: now,
      helpText: NgoStrings.collectedAtLabel,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_collectedAt),
      helpText: NgoStrings.collectedAtLabel,
    );
    if (time == null || !mounted) return;
    setState(() {
      _collectedAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  void _submit(PickupRequestModel request) {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      _state.markRequestCollected(
        request.id,
        actualQuantity: double.parse(_quantity.text.trim()),
        collectedAt: _collectedAt,
        pickupCode: request.handover == null ? _code.text.trim() : null,
      );
      Navigator.pop(context, 'Donation marked as collected.');
    } catch (e) {
      // Input is kept so the NGO can correct it (SRS §11.1).
      setState(() => _submitting = false);
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  Future<void> _refuse(PickupRequestModel request) async {
    final result = await showDialog<(CollectionRejectionReason, String)>(
      context: context,
      builder: (_) => const _RefusalDialog(),
    );
    if (result == null || !mounted) return;
    try {
      _state.refuseAtCollection(request.id, reason: result.$1, note: result.$2);
      Navigator.pop(context, NgoStrings.refused);
    } catch (e) {
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    final donation = request == null
        ? null
        : _state.donationRepository.getById(request.donationId);
    final open =
        request != null &&
        donation != null &&
        _state.canCoordinatePickup(request);
    if (open && request.status != PickupRequestStatus.scheduled) {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text(NgoStrings.collectionTitle)),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.event_note_outlined,
              title: NgoStrings.notScheduledTitle,
              message: NgoStrings.notScheduledMessage,
            ),
          ),
        ),
      );
    }
    if (!open) {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text(NgoStrings.collectionTitle)),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Nothing to collect',
              message:
                  'This pickup is not approved, or it has already been '
                  'collected or closed.',
            ),
          ),
        ),
      );
    }
    final theme = Theme.of(context).textTheme;
    final typed = double.tryParse(_quantity.text.trim());
    final donorConfirmed = request.handover != null;
    final locked = !donorConfirmed && request.isCodeLocked;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(NgoStrings.collectionTitle)),
        body: Form(
          key: _formKey,
          child: NgoPage(
            children: [
              DonorCard(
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
                      icon: Icons.scale_outlined,
                      label: 'Approved for you',
                      value: DonorFormat.quantity(
                        request.requestedQuantity,
                        request.unit,
                      ),
                    ),
                    NgoInfoRow(
                      icon: Icons.schedule_outlined,
                      label: 'Scheduled pickup',
                      value: request.confirmedPickupTime == null
                          ? 'Not confirmed by the donor yet'
                          : DonorFormat.dateTime(request.confirmedPickupTime!),
                    ),
                    NgoInfoRow(
                      icon: Icons.health_and_safety_outlined,
                      label: 'Safe until',
                      value: DonorFormat.dateTime(donation.safeUseDeadline),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DonorSpace.lg),
              if (donorConfirmed)
                const DonorNotice(
                  tone: DonorTone.success,
                  icon: Icons.how_to_reg_outlined,
                  message: NgoStrings.handoverConfirmedNote,
                )
              else if (locked)
                const DonorNotice(
                  tone: DonorTone.warning,
                  icon: Icons.lock_outline,
                  message: NgoStrings.codeLockedNote,
                )
              else
                const DonorNotice(
                  tone: DonorTone.info,
                  icon: Icons.verified_user_outlined,
                  message: NgoStrings.collectionConfirmNote,
                ),
              const SizedBox(height: DonorSpace.xl),
              if (!donorConfirmed && !locked) ...[
                TextFormField(
                  key: const ValueKey('pickup-code-field'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: NgoStrings.pickupCodeLabel,
                    helperText: NgoStrings.pickupCodeHelper,
                    prefixIcon: Icon(Icons.pin_outlined),
                  ),
                  validator: (value) =>
                      RegExp(r'^\d{6}$').hasMatch((value ?? '').trim())
                      ? null
                      : NgoStrings.pickupCodeMissing,
                ),
                const SizedBox(height: DonorSpace.lg),
              ],
              TextFormField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: NgoStrings.collectedQuantityLabel,
                  suffixText: request.unit,
                  helperText:
                      'Between 0 and ${DonorFormat.quantity(request.requestedQuantity, request.unit)}',
                ),
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  final v = double.tryParse((value ?? '').trim());
                  if (v == null || !v.isFinite) return 'Enter a number.';
                  if (v < 0) return 'Cannot be negative.';
                  if (v > request.requestedQuantity) {
                    return 'Cannot exceed the approved '
                        '${DonorFormat.quantity(request.requestedQuantity, request.unit)}.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: DonorSpace.lg),
              InkWell(
                borderRadius: BorderRadius.circular(DonorRadius.control),
                onTap: _pickTime,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: NgoStrings.collectedAtLabel,
                    suffixIcon: Icon(Icons.event),
                  ),
                  child: Text(DonorFormat.dateTime(_collectedAt)),
                ),
              ),
              const SizedBox(height: DonorSpace.xl),
              const DonorSectionHeader(title: 'Review'),
              DonorCard(
                color: DonorColors.primarySoft,
                shadow: false,
                child: Text(
                  typed == null
                      ? 'Enter the quantity you collected.'
                      : 'You collected ${DonorFormat.quantity(typed, request.unit)} '
                            'of ${donation.foodName} on '
                            '${DonorFormat.dateTime(_collectedAt)}. The donor '
                            'is notified and the quantities update for both of '
                            'you.',
                  style: theme.bodyMedium,
                ),
              ),
              const SizedBox(height: DonorSpace.xl),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.inventory_outlined),
                  label: const Text('Mark Collected'),
                  onPressed: _submitting || locked
                      ? null
                      : () => _submit(request),
                ),
              ),
              const SizedBox(height: DonorSpace.md),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: DonorColors.danger,
                  ),
                  icon: const Icon(Icons.report_gmailerrorred_outlined),
                  label: const Text(NgoStrings.refuseAction),
                  onPressed: () => _refuse(request),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reason picker for food refused at collection (SRS FR-49).
class _RefusalDialog extends StatefulWidget {
  const _RefusalDialog();

  @override
  State<_RefusalDialog> createState() => _RefusalDialogState();
}

class _RefusalDialogState extends State<_RefusalDialog> {
  CollectionRejectionReason? _reason;
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_reason == null) {
      setState(() => _error = 'Choose a reason.');
      return;
    }
    if (_reason == CollectionRejectionReason.other &&
        _note.text.trim().isEmpty) {
      setState(() => _error = 'Please describe the issue.');
      return;
    }
    Navigator.pop(context, (_reason!, _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(NgoStrings.refuseTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RadioGroup<CollectionRejectionReason>(
              groupValue: _reason,
              onChanged: (v) => setState(() {
                _reason = v;
                _error = null;
              }),
              child: Column(
                children: [
                  for (final r in CollectionRejectionReason.values)
                    RadioListTile<CollectionRejectionReason>(
                      value: r,
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.label),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _note,
              maxLength: DonorState.maxReasonLength,
              decoration: const InputDecoration(
                labelText: NgoStrings.refuseNote,
              ),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: DonorColors.danger)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(NgoStrings.keep),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: DonorColors.danger),
          onPressed: _confirm,
          child: const Text(NgoStrings.refuseConfirm),
        ),
      ],
    );
  }
}
