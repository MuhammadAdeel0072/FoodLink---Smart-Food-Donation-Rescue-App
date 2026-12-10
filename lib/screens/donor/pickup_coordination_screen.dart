import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';

/// Pickup coordination after approval (SRS FR-18, FR-42, BR-15).
///
/// The donor confirms (or later updates) the pickup time and writes the
/// exact address and handover instructions. These private details are
/// stored on the approved request only, so they are visible to the
/// donor, the approved NGO and administrators — never on public listings
/// or in notification text (FR-59).
class PickupCoordinationScreen extends StatefulWidget {
  const PickupCoordinationScreen({
    super.key,
    required this.requestId,
    this.state,
  });

  final String requestId;
  final DonorState? state;

  @override
  State<PickupCoordinationScreen> createState() =>
      _PickupCoordinationScreenState();
}

class _PickupCoordinationScreenState extends State<PickupCoordinationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _instructionsController;
  DateTime? _pickupTime;

  DonorState get _state => widget.state ?? DonorState.instance;

  PickupRequestModel? get _request =>
      _state.requestRepository.getById(widget.requestId);

  @override
  void initState() {
    super.initState();
    final request = _request;
    _instructionsController = TextEditingController(
      text: request?.pickupInstructions ?? '',
    );
    if (request != null) {
      final now = DateTime.now();
      final initial = request.confirmedPickupTime ?? request.proposedPickupTime;
      _pickupTime = initial.isBefore(now)
          ? DateTime(now.year, now.month, now.day, now.hour + 1)
          : initial;
    }
  }

  @override
  void dispose() {
    _instructionsController.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final current = _pickupTime ?? DateTime.now();
    final today = DateUtils.dateOnly(DateTime.now());
    final initialDay = DateUtils.dateOnly(current);
    final date = await showDatePicker(
      context: context,
      initialDate: initialDay.isBefore(today) ? today : initialDay,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    setState(() {
      _pickupTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  void _submit(PickupRequestModel request) {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    try {
      _state.confirmPickup(
        request.id,
        pickupTime: _pickupTime!,
        instructions: _instructionsController.text,
      );
    } on ArgumentError catch (e) {
      showDonorSnack(context, '${e.message}', error: true);
      return;
    } on StateError catch (e) {
      showDonorSnack(context, e.message, error: true);
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    if (request == null) {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text(DonorStrings.coordinationTitle)),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Pickup request not found',
              message: 'It may have been withdrawn.',
            ),
          ),
        ),
      );
    }
    final donation = _state.donationRepository.getById(request.donationId);
    final theme = Theme.of(context).textTheme;
    final pastDeadline =
        donation != null &&
        _pickupTime != null &&
        _pickupTime!.isAfter(donation.safeUseDeadline);
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(DonorStrings.coordinationTitle)),
        bottomNavigationBar: DonorBottomBar(
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => _submit(request),
              child: Text(
                request.isPickupConfirmed
                    ? DonorStrings.coordinationUpdate
                    : DonorStrings.coordinationSave,
              ),
            ),
          ),
        ),
        body: Form(
          key: _formKey,
          child: DonorBody(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                DonorSpace.page,
                DonorSpace.sm,
                DonorSpace.page,
                DonorSpace.xxxl,
              ),
              children: [
                DonorCard(
                  child: Row(
                    children: [
                      InitialsAvatar(name: request.ngoName),
                      const SizedBox(width: DonorSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(request.ngoName, style: theme.titleMedium),
                            const SizedBox(height: 2),
                            Text(
                              '${DonorFormat.quantity(request.requestedQuantity, request.unit)} '
                              'of ${request.donationName}',
                              style: theme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                DonorCard(
                  padding: const EdgeInsets.all(DonorSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        button: true,
                        label:
                            '${DonorStrings.coordinationTimeLabel}: '
                            '${_pickupTime == null ? '' : DonorFormat.dateTime(_pickupTime!)}. '
                            'Tap to change.',
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: _pickTime,
                          borderRadius: BorderRadius.circular(
                            DonorRadius.control,
                          ),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: DonorStrings.coordinationTimeLabel,
                              prefixIcon: const Icon(Icons.schedule_outlined),
                              suffixIcon: const Icon(
                                Icons.edit_calendar_outlined,
                                size: 20,
                              ),
                              helperText: DonorStrings.proposedByNgo(
                                DonorFormat.dateTime(
                                  request.proposedPickupTime,
                                ),
                              ),
                              errorText: pastDeadline
                                  ? 'Pickup time must be before the safe-use deadline.'
                                  : null,
                            ),
                            child: Text(
                              _pickupTime == null
                                  ? ''
                                  : DonorFormat.dateTime(_pickupTime!),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: DonorColors.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (donation != null) ...[
                        const SizedBox(height: DonorSpace.sm),
                        DonorMetaLine(
                          icon: Icons.event_available_outlined,
                          text:
                              'Safe until ${DonorFormat.dateTime(donation.safeUseDeadline)}',
                        ),
                      ],
                      const SizedBox(height: DonorSpace.lg),
                      TextFormField(
                        controller: _instructionsController,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: DonorState.maxInstructionsLength,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: DonorStrings.coordinationInstructionsLabel,
                          hintText: DonorStrings.coordinationInstructionsHint,
                          prefixIcon: Icon(Icons.lock_outline_rounded),
                          alignLabelWithHint: true,
                        ),
                        validator: (value) =>
                            (value == null || value.trim().isEmpty)
                            ? DonorStrings.coordinationInstructionsMissing
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                const DonorNotice(
                  tone: DonorTone.info,
                  icon: Icons.privacy_tip_outlined,
                  message: DonorStrings.coordinationPrivacy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
