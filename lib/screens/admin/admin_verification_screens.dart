import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/local_attachment.dart';
import '../../models/ngo_verification_model.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/admin/admin_widgets.dart';
import '../../widgets/donor/attachment_widgets.dart';
import '../../widgets/donor/donor_components.dart';

/// NGO verification queue (SRS FR-23, FR-64, FR-65, §11.4). Pending
/// submissions first (oldest first); other states can be filtered.
class AdminVerificationQueueScreen extends StatefulWidget {
  const AdminVerificationQueueScreen({super.key, this.state});

  final DonorState? state;

  @override
  State<AdminVerificationQueueScreen> createState() =>
      _AdminVerificationQueueScreenState();
}

class _AdminVerificationQueueScreenState
    extends State<AdminVerificationQueueScreen> {
  NgoVerificationStatus? _filter = NgoVerificationStatus.pending;
  String _query = '';

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  Widget build(BuildContext context) {
    final s = _state;
    return AdminPage(
      state: s,
      title: AdminStrings.verificationQueue,
      builder: (context) {
        // FR-64: name search and status filter apply together.
        final list = s.searchVerifications(status: _filter, query: _query);
        final searching = _query.trim().isNotEmpty;
        return [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search NGOs',
              prefixIcon: Icon(Icons.search_rounded),
              hintText: AdminStrings.verificationSearchHint,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: DonorSpace.md),
          AdminFilterChips<NgoVerificationStatus?>(
            options: const [
              NgoVerificationStatus.pending,
              NgoVerificationStatus.verified,
              NgoVerificationStatus.rejected,
              NgoVerificationStatus.suspended,
              NgoVerificationStatus.notSubmitted,
              null,
            ],
            selected: _filter,
            labelOf: (v) {
              if (v == null) return 'All NGOs';
              final n = s.ngosByVerification(v).length;
              return '${v.label} ($n)';
            },
            onSelected: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: DonorSpace.lg),
          if (list.isEmpty && searching)
            const DonorEmptyState(
              icon: Icons.search_off_rounded,
              title: AdminStrings.verificationNoMatchTitle,
              message: AdminStrings.verificationNoMatchBody,
            )
          else if (list.isEmpty)
            DonorEmptyState(
              icon: Icons.verified_user_outlined,
              title: _filter == NgoVerificationStatus.pending
                  ? 'No verifications waiting'
                  : 'No NGOs here',
              message: _filter == NgoVerificationStatus.pending
                  ? 'New NGO submissions appear here for review.'
                  : 'No organisation is in this verification state.',
            )
          else
            for (final ngo in list)
              Padding(
                padding: const EdgeInsets.only(bottom: DonorSpace.md),
                child: _NgoVerificationCard(state: s, ngo: ngo),
              ),
        ];
      },
    );
  }
}

class _NgoVerificationCard extends StatelessWidget {
  const _NgoVerificationCard({required this.state, required this.ngo});

  final DonorState state;
  final UserModel ngo;

  @override
  Widget build(BuildContext context) {
    final record = state.verificationFor(ngo.id);
    final theme = Theme.of(context).textTheme;
    return DonorCard(
      onTap: () => Navigator.push(
        context,
        DonorPageRoute(
          builder: (_) =>
              AdminVerificationReviewScreen(ngoId: ngo.id, state: state),
        ),
      ),
      child: Row(
        children: [
          InitialsAvatar(name: ngo.name, size: 44),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ngo.name, style: theme.titleMedium),
                const SizedBox(height: 4),
                DonorStatusChip(
                  style: verificationStyle(ngo.verificationStatus),
                  dense: true,
                ),
                if (record?.submittedAt != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Submitted ${DonorFormat.relative(record!.submittedAt!)}'
                    '${record.submissionCount > 1 ? ' · resubmission ${record.submissionCount}' : ''}',
                    style: theme.bodySmall,
                  ),
                ] else if (ngo.verificationIsDemo)
                  Text('Sample data (demo)', style: theme.bodySmall),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: DonorColors.subtle),
        ],
      ),
    );
  }
}

/// Review of one NGO: organisation profile, submitted registration
/// details and documents, last decision, history, and the decision
/// actions allowed from the current state (SRS FR-23, FR-65, TC-19).
class AdminVerificationReviewScreen extends StatelessWidget {
  const AdminVerificationReviewScreen({
    super.key,
    required this.ngoId,
    this.state,
  });

  final String ngoId;
  final DonorState? state;

  @override
  Widget build(BuildContext context) {
    final s = state ?? DonorState.instance;
    return AdminPage(
      state: s,
      title: 'Verification review',
      builder: (context) {
        final ngo = s.userById(ngoId);
        if (ngo == null || ngo.role != 'NGO') {
          return const [
            DonorEmptyState(
              icon: Icons.business_outlined,
              title: 'NGO not found',
              message: 'This organisation no longer exists.',
            ),
          ];
        }
        final record = s.verificationFor(ngo.id);
        final status = ngo.verificationStatus;
        final theme = Theme.of(context).textTheme;
        return [
          DonorCard(
            child: Row(
              children: [
                InitialsAvatar(name: ngo.name, size: 52),
                const SizedBox(width: DonorSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ngo.name, style: theme.titleLarge),
                      const SizedBox(height: 6),
                      DonorStatusChip(style: verificationStyle(status)),
                      if (ngo.verificationIsDemo)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Sample data: not a real review (demo).',
                            style: theme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: DonorSpace.xl),
          const DonorSectionHeader(title: 'Organisation profile'),
          DonorCard(
            child: Column(
              children: [
                _row(Icons.person_outline, 'Contact person', ngo.contactPerson),
                _row(Icons.email_outlined, 'Official email', ngo.officialEmail),
                _row(Icons.phone_outlined, 'Phone', ngo.phone),
                _row(
                  Icons.home_work_outlined,
                  'Organisation address',
                  ngo.organizationAddress,
                ),
                _row(Icons.place_outlined, 'General area', ngo.workingArea),
                _row(Icons.map_outlined, 'Service area', ngo.serviceArea),
                _row(
                  Icons.description_outlined,
                  'Description',
                  ngo.ngoDescription,
                ),
              ],
            ),
          ),
          const SizedBox(height: DonorSpace.xl),
          const DonorSectionHeader(title: 'Submitted information'),
          if (record == null || record.submittedAt == null)
            const DonorNotice(
              tone: DonorTone.neutral,
              message: 'This NGO has not submitted verification information.',
            )
          else ...[
            DonorCard(
              child: Column(
                children: [
                  _row(
                    Icons.numbers_rounded,
                    'Registration number',
                    record.registrationNumber,
                  ),
                  _row(
                    Icons.account_balance_outlined,
                    'Registered with',
                    record.registeringAuthority,
                  ),
                  _row(
                    Icons.event_outlined,
                    'Year established',
                    record.yearEstablished,
                  ),
                  _row(Icons.notes_rounded, 'Notes', record.notes),
                  _row(
                    Icons.schedule_rounded,
                    'Submitted',
                    DonorFormat.dateTime(record.submittedAt!),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DonorSpace.lg),
            const DonorSectionHeader(title: 'Documents'),
            DonorCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final d in record.documents) _DocumentRow(document: d),
                  if (record.documents.isEmpty)
                    Text('No documents listed.', style: theme.bodySmall),
                  const SizedBox(height: DonorSpace.sm),
                  const DonorMetaLine(
                    icon: Icons.lock_outline_rounded,
                    text: AdminStrings.documentsNote,
                  ),
                ],
              ),
            ),
          ],
          if (record?.reviewedAt != null) ...[
            const SizedBox(height: DonorSpace.xl),
            const DonorSectionHeader(title: 'Latest decision'),
            DonorCard(
              child: Column(
                children: [
                  _row(
                    Icons.admin_panel_settings_outlined,
                    'Reviewer',
                    record!.reviewerName,
                  ),
                  _row(
                    Icons.schedule_rounded,
                    'Decided',
                    DonorFormat.dateTime(record.reviewedAt!),
                  ),
                  _row(Icons.comment_outlined, 'Reason', record.decisionReason),
                ],
              ),
            ),
          ],
          const SizedBox(height: DonorSpace.xl),
          const DonorSectionHeader(title: 'Verification history'),
          _History(state: s, ngoId: ngo.id),
          const SizedBox(height: DonorSpace.xl),
          ..._actions(context, s, ngo),
        ];
      },
    );
  }

  Widget _row(IconData icon, String label, String value) => DonorInfoRow(
    icon: icon,
    label: label,
    value: value.trim().isEmpty ? 'Not provided' : value,
  );

  List<Widget> _actions(BuildContext context, DonorState s, UserModel ngo) {
    final status = ngo.verificationStatus;
    final buttons = <Widget>[];
    if (status == NgoVerificationStatus.pending) {
      buttons.addAll([
        FilledButton.icon(
          icon: const Icon(Icons.verified_rounded),
          label: const Text('Approve verification'),
          onPressed: () => _approve(context, s, ngo),
        ),
        const SizedBox(height: DonorSpace.md),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: DonorColors.danger),
          icon: const Icon(Icons.cancel_outlined),
          label: const Text('Reject with reason'),
          onPressed: () => _decide(
            context,
            s,
            ngo,
            NgoVerificationStatus.rejected,
            title: 'Reject verification?',
            message:
                '${ngo.name} will see this reason and can correct and '
                'resubmit. They cannot request donations meanwhile.',
            confirm: 'Reject',
            suggestions: AdminStrings.rejectSuggestions,
            success: 'Verification rejected.',
          ),
        ),
      ]);
    } else if (status == NgoVerificationStatus.verified) {
      buttons.add(
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: DonorColors.danger),
          icon: const Icon(Icons.block_outlined),
          label: const Text('Suspend verification'),
          onPressed: () => _decide(
            context,
            s,
            ngo,
            NgoVerificationStatus.suspended,
            title: 'Suspend verification?',
            message:
                '${ngo.name} will not be able to request donations until the '
                'verification is reinstated.',
            confirm: 'Suspend',
            suggestions: AdminStrings.suspendSuggestions,
            success: 'Verification suspended.',
          ),
        ),
      );
    } else if (status == NgoVerificationStatus.suspended) {
      buttons.add(
        FilledButton.icon(
          icon: const Icon(Icons.restart_alt_rounded),
          label: const Text('Reinstate verification'),
          onPressed: () => _decide(
            context,
            s,
            ngo,
            NgoVerificationStatus.verified,
            title: 'Reinstate verification?',
            message: '${ngo.name} will be able to request donations again.',
            confirm: 'Reinstate',
            suggestions: AdminStrings.reactivateSuggestions,
            success: 'Verification reinstated.',
            destructive: false,
          ),
        ),
      );
    } else {
      buttons.add(
        DonorNotice(
          tone: DonorTone.neutral,
          message: status == NgoVerificationStatus.rejected
              ? 'Waiting for the NGO to correct and resubmit.'
              : 'Nothing to review until the NGO submits its information.',
        ),
      );
    }
    return [
      ...buttons,
      const SizedBox(height: DonorSpace.lg),
      const DonorMetaLine(
        icon: Icons.info_outline,
        text: AdminStrings.provisioningNote,
      ),
    ];
  }

  Future<void> _approve(
    BuildContext context,
    DonorState s,
    UserModel ngo,
  ) async {
    final ok = await showDonorConfirmDialog(
      context,
      title: 'Approve verification?',
      message:
          '${ngo.name} will be shown to donors as a verified NGO and can '
          'request donations. Your name and the time are recorded.',
      confirmLabel: 'Approve',
    );
    if (!ok || !context.mounted) return;
    runAdminAction(
      context,
      () => s.reviewNgoVerification(
        ngo.id,
        decision: NgoVerificationStatus.verified,
      ),
      success: 'Verification approved.',
    );
  }

  Future<void> _decide(
    BuildContext context,
    DonorState s,
    UserModel ngo,
    NgoVerificationStatus decision, {
    required String title,
    required String message,
    required String confirm,
    required List<String> suggestions,
    required String success,
    bool destructive = true,
  }) async {
    final reason = await askAdminReason(
      context,
      title: title,
      message: message,
      confirmLabel: confirm,
      suggestions: suggestions,
      destructive: destructive,
    );
    if (reason == null || !context.mounted) return;
    runAdminAction(
      context,
      () => s.reviewNgoVerification(ngo.id, decision: decision, reason: reason),
      success: success,
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({required this.document});

  final VerificationDocument document;

  void _view(BuildContext context) {
    final file = document.file!;
    showDialog<void>(
      context: context,
      builder: (dialog) => Dialog(
        insetPadding: const EdgeInsets.all(DonorSpace.lg),
        child: Padding(
          padding: const EdgeInsets.all(DonorSpace.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                document.fileName,
                style: Theme.of(dialog).textTheme.titleMedium,
              ),
              const SizedBox(height: DonorSpace.sm),
              LayoutBuilder(
                builder: (_, box) =>
                    LocalPhoto(attachment: file, size: box.maxWidth),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final file = document.file;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (file != null && file.type.isImage)
            // FR-23: the reviewer inspects image documents in place.
            Semantics(
              button: true,
              label: AdminStrings.viewDocument(document.fileName),
              excludeSemantics: true,
              child: InkWell(
                onTap: () => _view(context),
                child: LocalPhoto(attachment: file, size: 56),
              ),
            )
          else
            Icon(
              file == null
                  ? Icons.error_outline
                  : Icons.picture_as_pdf_outlined,
              color: file == null ? DonorColors.danger : DonorColors.muted,
            ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(document.type.label),
                Text(
                  [
                    document.fileName,
                    if (file != null) ...[file.type.label, file.sizeText],
                    DonorFormat.dateTime(document.selectedAt),
                  ].join(' · '),
                  style: theme.bodySmall,
                ),
                if (file == null)
                  Text(
                    AdminStrings.documentMissingFile,
                    style: theme.bodySmall?.copyWith(color: DonorColors.danger),
                  )
                else if (!file.type.isImage)
                  Text(AdminStrings.pdfNoPreview, style: theme.bodySmall),
                if (file != null && file.type.isImage)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => _view(context),
                    child: Text(AdminStrings.viewDocument(document.fileName)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.state, required this.ngoId});

  final DonorState state;
  final String ngoId;

  @override
  Widget build(BuildContext context) {
    final entries = state.verificationHistory(ngoId);
    if (entries.isEmpty) {
      return const DonorNotice(
        tone: DonorTone.neutral,
        message: 'No verification events recorded in this session.',
      );
    }
    return DonorCard(
      child: Column(
        children: [for (final e in entries) AuditEntryTile(entry: e)],
      ),
    );
  }
}
