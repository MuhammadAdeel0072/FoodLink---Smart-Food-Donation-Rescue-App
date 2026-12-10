import 'package:flutter/material.dart';

import '../../core/strings/ngo_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/ngo_verification_model.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import '../../widgets/ngo/ngo_widgets.dart';
import 'ngo_actions.dart';
import 'ngo_profile_screen.dart';

/// NGO verification status and submission (SRS FR-21 – FR-25).
///
/// Shows the current state (Draft, Pending review, Verified, Rejected,
/// Suspended) with an explanation, the last decision and its reason,
/// and — while the NGO may submit — the form for registration details
/// and supporting documents. Documents are only *selected* in this
/// prototype; nothing is uploaded (Firebase Storage, DEC-19). The NGO
/// can never mark itself verified: that is an administrator decision.
class NgoVerificationScreen extends StatefulWidget {
  const NgoVerificationScreen({super.key, this.state});

  final DonorState? state;

  @override
  State<NgoVerificationScreen> createState() => _NgoVerificationScreenState();
}

class _NgoVerificationScreenState extends State<NgoVerificationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _reg;
  late final TextEditingController _authority;
  late final TextEditingController _year;
  late final TextEditingController _notes;
  late List<VerificationDocument> _documents;
  String? _documentsError;

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    final record = _state.myVerification;
    _reg = TextEditingController(text: record?.registrationNumber ?? '');
    _authority = TextEditingController(
      text: record?.registeringAuthority ?? '',
    );
    _year = TextEditingController(text: record?.yearEstablished ?? '');
    _notes = TextEditingController(text: record?.notes ?? '');
    _documents = List<VerificationDocument>.from(
      record?.documents ?? const <VerificationDocument>[],
    );
  }

  @override
  void dispose() {
    _reg.dispose();
    _authority.dispose();
    _year.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _addDocument() async {
    final doc = await showDialog<VerificationDocument>(
      context: context,
      builder: (_) => const _AddDocumentDialog(),
    );
    if (doc == null) return;
    setState(() {
      _documents.add(doc);
      _documentsError = null;
    });
  }

  void _saveDraft() {
    try {
      _state.saveVerificationDraft(
        registrationNumber: _reg.text,
        registeringAuthority: _authority.text,
        yearEstablished: _year.text,
        notes: _notes.text,
        documents: _documents,
      );
      showNgoMessage(context, NgoStrings.draftSaved);
    } catch (e) {
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  Future<void> _submit() async {
    final formOk = _formKey.currentState!.validate();
    final hasCertificate = _documents.any(
      (d) => d.type == VerificationDocumentType.registrationCertificate,
    );
    setState(() {
      _documentsError = hasCertificate
          ? null
          : 'Attach the registration certificate.';
    });
    if (!formOk || !hasCertificate) return;
    final ok = await showDonorConfirmDialog(
      context,
      title: NgoStrings.submitConfirmTitle,
      message: NgoStrings.submitConfirmMessage,
      confirmLabel: NgoStrings.submitVerification,
      cancelLabel: NgoStrings.keep,
      icon: Icons.verified_user_outlined,
    );
    if (!ok || !mounted) return;
    try {
      _state.submitVerification(
        registrationNumber: _reg.text,
        registeringAuthority: _authority.text,
        yearEstablished: _year.text,
        notes: _notes.text,
        documents: _documents,
      );
      showNgoMessage(context, NgoStrings.verificationSubmitted);
    } catch (e) {
      showNgoMessage(context, ngoErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final ngo = state.currentDonor;
          if (ngo == null || ngo.role != 'NGO') {
            return Scaffold(
              appBar: AppBar(title: const Text(NgoStrings.verificationTitle)),
              body: const Center(child: Text('Please sign in as an NGO.')),
            );
          }
          final status = ngo.verificationStatus;
          final record = state.myVerification;
          final profileReady = state.isNgoProfileComplete(ngo);
          return Scaffold(
            appBar: AppBar(title: const Text(NgoStrings.verificationTitle)),
            body: NgoPage(
              children: [
                NgoVerificationStatusCard(user: ngo, record: record),
                if (status.canSubmit) ...[
                  const SizedBox(height: DonorSpace.xl),
                  if (!profileReady) ...[
                    DonorNotice(
                      tone: DonorTone.warning,
                      title: 'Profile incomplete',
                      message: NgoStrings.completeProfileFirst,
                      actionLabel: 'Complete profile',
                      onAction: () => Navigator.push(
                        context,
                        DonorPageRoute(
                          builder: (_) => NgoEditProfileScreen(state: state),
                        ),
                      ),
                    ),
                    const SizedBox(height: DonorSpace.lg),
                  ],
                  _form(context),
                ] else if (record != null && record.submittedAt != null) ...[
                  const SizedBox(height: DonorSpace.xl),
                  const DonorSectionHeader(title: 'Submitted information'),
                  _SubmittedSummary(record: record),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _form(BuildContext context) {
    final resubmit = _state.currentDonor?.verificationStatus ==
        NgoVerificationStatus.rejected;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DonorSectionHeader(title: 'Registration details'),
          TextFormField(
            controller: _reg,
            decoration: const InputDecoration(
              labelText: 'Registration number',
            ),
            validator: (v) {
              final t = (v ?? '').trim();
              if (t.length < 3 || t.length > 40) {
                return 'Enter the registration number (3 to 40 characters).';
              }
              return null;
            },
          ),
          const SizedBox(height: DonorSpace.lg),
          TextFormField(
            controller: _authority,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Registered with (authority)',
              hintText: 'e.g. Social Welfare Department',
            ),
            validator: (v) => (v ?? '').trim().isEmpty
                ? 'Enter the authority the NGO is registered with.'
                : null,
          ),
          const SizedBox(height: DonorSpace.lg),
          TextFormField(
            controller: _year,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Year established (optional)',
            ),
            validator: (v) {
              final t = (v ?? '').trim();
              if (t.isEmpty) return null;
              final y = int.tryParse(t);
              if (y == null || y < 1900 || y > DateTime.now().year) {
                return 'Enter a valid year.';
              }
              return null;
            },
          ),
          const SizedBox(height: DonorSpace.lg),
          TextFormField(
            controller: _notes,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Notes for the reviewer (optional)',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: DonorSpace.md),
          DonorSectionHeader(
            title: 'Supporting documents',
            subtitle: 'Registration certificate required · up to 5',
            actionLabel: _documents.length < 5 ? NgoStrings.addDocument : null,
            onAction: _addDocument,
          ),
          if (_documents.isEmpty)
            const DonorCard(
              shadow: false,
              child: DonorMetaLine(
                icon: Icons.attach_file_rounded,
                text: 'No documents attached yet.',
              ),
            )
          else
            for (final (i, doc) in _documents.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: DonorSpace.sm),
                child: DonorCard(
                  shadow: false,
                  padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        color: DonorColors.primary,
                      ),
                      const SizedBox(width: DonorSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doc.fileName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${doc.type.label} · ${NgoStrings.documentNotUploaded}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove ${doc.fileName}',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () =>
                            setState(() => _documents.removeAt(i)),
                      ),
                    ],
                  ),
                ),
              ),
          if (_documentsError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _documentsError!,
                style: const TextStyle(color: DonorColors.danger),
              ),
            ),
          const SizedBox(height: DonorSpace.sm),
          const DonorMetaLine(
            icon: Icons.lock_outline_rounded,
            text: NgoStrings.documentsPrototypeNote,
          ),
          const SizedBox(height: DonorSpace.xl),
          FilledButton.icon(
            icon: const Icon(Icons.send_rounded),
            label: Text(
              resubmit
                  ? NgoStrings.resubmitVerification
                  : NgoStrings.submitVerification,
            ),
            onPressed: _submit,
          ),
          const SizedBox(height: DonorSpace.md),
          OutlinedButton.icon(
            icon: const Icon(Icons.save_outlined),
            label: const Text(NgoStrings.saveDraft),
            onPressed: _saveDraft,
          ),
        ],
      ),
    );
  }
}

/// Status card: state chip, explanation, demo label, last decision.
class NgoVerificationStatusCard extends StatelessWidget {
  const NgoVerificationStatusCard({
    super.key,
    required this.user,
    this.record,
    this.onTap,
  });

  final UserModel user;
  final NgoVerificationRecord? record;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final status = user.verificationStatus;
    final (fg, bg, icon) = ngoVerificationStyle(status);
    final theme = Theme.of(context).textTheme;
    final r = record;
    return DonorCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(icon, color: fg),
              ),
              const SizedBox(width: DonorSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Verification status', style: theme.bodySmall),
                    Text(
                      user.verificationIsDemo
                          ? '${status.label} (demo)'
                          : status.label,
                      style: theme.titleMedium?.copyWith(color: fg),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: DonorColors.subtle,
                ),
            ],
          ),
          const SizedBox(height: DonorSpace.md),
          Text(
            NgoStrings.verificationExplain(status.label),
            style: theme.bodyMedium,
          ),
          if (user.verificationIsDemo) ...[
            const SizedBox(height: DonorSpace.sm),
            const DonorMetaLine(
              icon: Icons.science_outlined,
              text: NgoStrings.demoVerifiedNote,
            ),
          ],
          if (r != null && r.submittedAt != null && onTap == null)
            DonorMetaLine(
              icon: Icons.send_outlined,
              text:
                  'Submitted ${DonorFormat.dateTime(r.submittedAt!)}'
                  '${r.submissionCount > 1 ? ' (submission ${r.submissionCount})' : ''}',
            ),
          if (r != null && r.reviewedAt != null && onTap == null)
            DonorMetaLine(
              icon: Icons.how_to_reg_outlined,
              text:
                  'Last reviewed by ${r.reviewerName} on '
                  '${DonorFormat.dateTime(r.reviewedAt!)}',
            ),
          if (r != null &&
              r.decisionReason.isNotEmpty &&
              (status == NgoVerificationStatus.rejected ||
                  status == NgoVerificationStatus.suspended)) ...[
            const SizedBox(height: DonorSpace.sm),
            DonorNotice(
              tone: DonorTone.danger,
              title: 'Reason',
              message: r.decisionReason,
            ),
          ],
          if (status == NgoVerificationStatus.pending && onTap == null) ...[
            const SizedBox(height: DonorSpace.sm),
            const DonorMetaLine(
              icon: Icons.info_outline,
              text: NgoStrings.adminPhaseNote,
            ),
          ],
        ],
      ),
    );
  }
}

/// Colours and icon for a verification state (never colour alone: the
/// label is always shown too).
(Color, Color, IconData) ngoVerificationStyle(NgoVerificationStatus s) {
  switch (s) {
    case NgoVerificationStatus.verified:
      return (DonorColors.primary, DonorColors.primarySoft, Icons.verified);
    case NgoVerificationStatus.pending:
      return (
        DonorColors.accentInk,
        DonorColors.accentSoft,
        Icons.hourglass_top_rounded,
      );
    case NgoVerificationStatus.rejected:
      return (DonorColors.danger, DonorColors.dangerSoft, Icons.gpp_bad_outlined);
    case NgoVerificationStatus.suspended:
      return (DonorColors.danger, DonorColors.dangerSoft, Icons.block);
    case NgoVerificationStatus.notSubmitted:
      return (
        DonorColors.neutral,
        DonorColors.neutralSoft,
        Icons.edit_document,
      );
  }
}

class _SubmittedSummary extends StatelessWidget {
  const _SubmittedSummary({required this.record});

  final NgoVerificationRecord record;

  @override
  Widget build(BuildContext context) {
    return DonorCard(
      padding: const EdgeInsets.symmetric(
        horizontal: DonorSpace.lg,
        vertical: DonorSpace.xs,
      ),
      child: Column(
        children: [
          NgoInfoRow(
            icon: Icons.badge_outlined,
            label: 'Registration number',
            value: record.registrationNumber,
          ),
          NgoInfoRow(
            icon: Icons.account_balance_outlined,
            label: 'Registered with',
            value: record.registeringAuthority,
          ),
          if (record.yearEstablished.isNotEmpty)
            NgoInfoRow(
              icon: Icons.event_outlined,
              label: 'Year established',
              value: record.yearEstablished,
            ),
          for (final doc in record.documents)
            NgoInfoRow(
              icon: Icons.description_outlined,
              label: doc.type.label,
              value: '${doc.fileName} · ${NgoStrings.documentNotUploaded}',
            ),
        ],
      ),
    );
  }
}

/// Picks a document type and a file name. No file system access in the
/// prototype: the name is typed, and the document is marked "not
/// uploaded".
class _AddDocumentDialog extends StatefulWidget {
  const _AddDocumentDialog();

  @override
  State<_AddDocumentDialog> createState() => _AddDocumentDialogState();
}

class _AddDocumentDialogState extends State<_AddDocumentDialog> {
  VerificationDocumentType _type =
      VerificationDocumentType.registrationCertificate;
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter the file name.');
      return;
    }
    if (!RegExp(r'\.(pdf|jpe?g|png)$', caseSensitive: false).hasMatch(name)) {
      setState(() => _error = 'Use a PDF, JPG or PNG file name.');
      return;
    }
    Navigator.pop(
      context,
      VerificationDocument(
        fileName: name,
        type: _type,
        selectedAt: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(NgoStrings.addDocument),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<VerificationDocumentType>(
              initialValue: _type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Document type'),
              items: [
                for (final t in VerificationDocumentType.values)
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            const SizedBox(height: DonorSpace.md),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: 'File name',
                hintText: 'e.g. registration.pdf',
                errorText: _error,
              ),
            ),
            const SizedBox(height: DonorSpace.sm),
            const Text(
              NgoStrings.documentsPrototypeNote,
              style: TextStyle(color: DonorColors.muted, fontSize: 12.5),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
    );
  }
}
