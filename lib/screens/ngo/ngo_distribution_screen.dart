import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_request_stage.dart';
import '../../models/pickup_request_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';

/// Records the distribution outcome of a collected allocation (SRS FR-50
/// – FR-52, BR-11, BR-12, BR-18): quantity distributed, quantity
/// remaining with an exception reason when not everything was
/// distributed, distribution date and an aggregate count of people
/// served. [DonorState.markRequestDelivered] enforces every rule again.
/// Pops with the success message.
class NgoDistributionScreen extends StatefulWidget {
  const NgoDistributionScreen({
    super.key,
    required this.requestId,
    this.state,
  });

  final String requestId;
  final DonorState? state;

  @override
  State<NgoDistributionScreen> createState() => _NgoDistributionScreenState();
}

class _NgoDistributionScreenState extends State<NgoDistributionScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _distributed;
  late final TextEditingController _remaining;
  final _people = TextEditingController();
  final _note = TextEditingController();
  DistributionException? _exception;
  DateTime _date = DateTime.now();
  bool _remainingEdited = false;
  bool _submitting = false;

  DonorState get _state => widget.state ?? DonorState.instance;

  PickupRequestModel? get _request =>
      _state.requestRepository.getById(widget.requestId);

  double get _collected {
    final r = _request;
    if (r == null) return 0;
    return r.collectedQuantity ?? r.requestedQuantity;
  }

  @override
  void initState() {
    super.initState();
    _distributed = TextEditingController(text: _text(_collected));
    _remaining = TextEditingController(text: '0');
  }

  @override
  void dispose() {
    _distributed.dispose();
    _remaining.dispose();
    _people.dispose();
    _note.dispose();
    super.dispose();
  }

  static String _text(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  double? get _distributedValue => double.tryParse(_distributed.text.trim());
  double? get _remainingValue => double.tryParse(_remaining.text.trim());

  bool get _fullyDistributed {
    final d = _distributedValue;
    return d != null && d >= _collected - 1e-9;
  }

  void _onDistributedChanged(String _) {
    final d = _distributedValue;
    if (!_remainingEdited && d != null && d <= _collected) {
      _remaining.text = _text(_collected - d);
    }
    setState(() {});
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final collectedAt = _request?.collectedAt ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(collectedAt.year, collectedAt.month, collectedAt.day),
      lastDate: now,
      helpText: NgoStrings.distributionDateLabel,
    );
    if (date == null || !mounted) return;
    final sameDay =
        date.year == now.year && date.month == now.month && date.day == now.day;
    setState(() {
      _date = sameDay ? now : DateTime(date.year, date.month, date.day, 18);
      if (_date.isBefore(collectedAt)) _date = collectedAt;
    });
  }

  String? _validateQty(String? value) {
    final v = double.tryParse((value ?? '').trim());
    if (v == null || !v.isFinite) return 'Enter a number.';
    if (v < 0) return 'Cannot be negative.';
    if (v > _collected) {
      return 'Cannot exceed the ${_text(_collected)} collected.';
    }
    return null;
  }

  void _submit(PickupRequestModel request) {
    if (_submitting || !_formKey.currentState!.validate()) return;
    final people = _people.text.trim();
    setState(() => _submitting = true);
    try {
      _state.markRequestDelivered(
        request.id,
        distributedQuantity: _distributedValue,
        remainingQuantity: _remainingValue,
        exception: _fullyDistributed ? null : _exception,
        beneficiaryCount: people.isEmpty ? null : int.parse(people),
        distributedAt: _date,
        note: _note.text,
      );
      Navigator.pop(context, 'Donation marked as delivered. Thank you!');
    } catch (e) {
      setState(() => _submitting = false);
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    if (request == null ||
        _state.requestStage(request) != NgoRequestStage.collected) {
      return DonorTheme(
        child: Scaffold(
          appBar: AppBar(title: const Text(NgoStrings.distributionTitle)),
          body: const Center(
            child: DonorEmptyState(
              icon: Icons.volunteer_activism_outlined,
              title: 'Nothing to record',
              message:
                  'Distribution can be recorded only after collection, and '
                  'only once.',
            ),
          ),
        ),
      );
    }
    final theme = Theme.of(context).textTheme;
    final unit = request.unit;
    final d = _distributedValue;
    final r = _remainingValue;
    final overTotal = d != null && r != null && d + r > _collected + 1e-9;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(NgoStrings.distributionTitle)),
        body: Form(
          key: _formKey,
          child: NgoPage(
            children: [
              DonorCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(request.donationName, style: theme.titleLarge),
                    const SizedBox(height: DonorSpace.sm),
                    NgoInfoRow(
                      icon: Icons.local_shipping_outlined,
                      label: 'Collected',
                      value: [
                        DonorFormat.quantity(_collected, unit),
                        if (request.collectedAt != null)
                          DonorFormat.dateTime(request.collectedAt!),
                      ].join(' · '),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DonorSpace.xl),
              TextFormField(
                controller: _distributed,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: NgoStrings.distributedLabel,
                  suffixText: unit,
                ),
                onChanged: _onDistributedChanged,
                validator: _validateQty,
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _remaining,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: NgoStrings.remainingLabel,
                  suffixText: unit,
                  helperText: 'Food left over (kept, spoiled or disposed of)',
                ),
                onChanged: (_) => setState(() => _remainingEdited = true),
                validator: (v) {
                  final base = _validateQty(v);
                  if (base != null) return base;
                  if (overTotal) {
                    return 'Distributed + remaining cannot exceed '
                        '${_text(_collected)} $unit.';
                  }
                  return null;
                },
              ),
              AnimatedSize(
                duration: DonorMotion.duration(context, DonorMotion.standard),
                child: _fullyDistributed
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: DonorSpace.lg),
                        child: DropdownButtonFormField<DistributionException>(
                          initialValue: _exception,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: NgoStrings.exceptionLabel,
                          ),
                          items: [
                            for (final e in DistributionException.values)
                              DropdownMenuItem(value: e, child: Text(e.label)),
                          ],
                          onChanged: (v) => setState(() => _exception = v),
                          validator: (v) => !_fullyDistributed && v == null
                              ? 'Choose a reason.'
                              : null,
                        ),
                      ),
              ),
              const SizedBox(height: DonorSpace.lg),
              InkWell(
                borderRadius: BorderRadius.circular(DonorRadius.control),
                onTap: _pickDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: NgoStrings.distributionDateLabel,
                    suffixIcon: Icon(Icons.event),
                  ),
                  child: Text(DonorFormat.dateTime(_date)),
                ),
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _people,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: NgoStrings.peopleServedLabel,
                  helperText: NgoStrings.aggregateOnly,
                  helperMaxLines: 2,
                ),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return null;
                  final n = int.tryParse(t);
                  if (n == null || n < 0) return 'Enter a whole number.';
                  return null;
                },
              ),
              const SizedBox(height: DonorSpace.lg),
              TextFormField(
                controller: _note,
                maxLength: DonorState.maxReasonLength,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: _exception == DistributionException.other &&
                          !_fullyDistributed
                      ? 'What happened to the rest? (required)'
                      : NgoStrings.distributionNoteLabel,
                  alignLabelWithHint: true,
                ),
                validator: (v) => _exception == DistributionException.other &&
                        !_fullyDistributed &&
                        (v ?? '').trim().isEmpty
                    ? 'Please describe what happened to the rest.'
                    : null,
              ),
              const SizedBox(height: DonorSpace.md),
              const DonorSectionHeader(title: 'Review'),
              DonorCard(
                color: DonorColors.primarySoft,
                shadow: false,
                child: Text(
                  d == null
                      ? 'Enter the quantity you distributed.'
                      : '${DonorFormat.quantity(d, unit)} distributed'
                            '${r != null && r > 0 ? ', ${DonorFormat.quantity(r, unit)} remaining' : ''}'
                            ' on ${DonorFormat.dateTime(_date)}. The donor sees '
                            'this in their history.',
                  style: theme.bodyMedium,
                ),
              ),
              const SizedBox(height: DonorSpace.xl),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.task_alt),
                  label: const Text('Mark Delivered'),
                  onPressed: _submitting ? null : () => _submit(request),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
