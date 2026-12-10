import 'package:flutter/material.dart';

import '../../core/strings/admin_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/audit_log_model.dart';
import '../../models/issue_report_model.dart';
import '../../models/user_model.dart';
import '../donor/donor_components.dart';

/// Standard Admin page: Warm Rescue theme, app bar, centred scrolling
/// content that rebuilds whenever the shared [state] changes. Content is
/// built eagerly: prototype lists are small and in memory. Firestore-
/// backed lists will need pagination (NFR-05).
class AdminPage extends StatelessWidget {
  const AdminPage({
    super.key,
    required this.state,
    required this.title,
    required this.builder,
    this.actions,
    this.showBack = true,
  });

  final Listenable state;
  final String title;
  final List<Widget> Function(BuildContext context) builder;
  final List<Widget> Function(BuildContext context)? actions;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: showBack,
            title: Text(title),
            actions: actions?.call(context),
          ),
          body: DonorBody(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                DonorSpace.page,
                DonorSpace.lg,
                DonorSpace.page,
                DonorSpace.xxxl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: builder(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal single-choice filter chips.
class AdminFilterChips<T> extends StatelessWidget {
  const AdminFilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> options;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final o in options)
            Padding(
              padding: const EdgeInsets.only(right: DonorSpace.sm),
              child: ChoiceChip(
                label: Text(labelOf(o)),
                selected: o == selected,
                onSelected: (_) => onSelected(o),
              ),
            ),
        ],
      ),
    );
  }
}

/// Runs an administrator action and shows the outcome. Success is shown
/// only after the state call returns without error (SRS FR-41).
bool runAdminAction(
  BuildContext context,
  VoidCallback action, {
  required String success,
}) {
  try {
    action();
    showDonorSnack(context, success);
    return true;
  } on StateError catch (e) {
    showDonorSnack(context, e.message, error: true);
  } on ArgumentError catch (e) {
    showDonorSnack(context, '${e.message}', error: true);
  }
  return false;
}

/// Asks for the mandatory reason of an administrator decision.
Future<String?> askAdminReason(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String fieldLabel = 'Reason',
  List<String> suggestions = const [],
  bool destructive = true,
  IconData? icon,
}) {
  return showDonorReasonDialog(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    cancelLabel: 'Cancel',
    fieldLabel: fieldLabel,
    reasonRequired: true,
    missingReasonText: AdminStrings.reasonMissing,
    suggestions: suggestions,
    destructive: destructive,
    icon: icon,
  );
}

/// Chip style for an NGO verification state (label + icon, never colour
/// alone, SRS §11.1).
DonorStatusStyle verificationStyle(NgoVerificationStatus s) {
  switch (s) {
    case NgoVerificationStatus.notSubmitted:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.neutral,
        background: DonorColors.neutralSoft,
        icon: Icons.edit_note_rounded,
        description: '',
      );
    case NgoVerificationStatus.pending:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.warning,
        background: DonorColors.warningSoft,
        icon: Icons.hourglass_top_rounded,
        description: '',
      );
    case NgoVerificationStatus.verified:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.primary,
        background: DonorColors.primarySoft,
        icon: Icons.verified_rounded,
        description: '',
      );
    case NgoVerificationStatus.rejected:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.danger,
        background: DonorColors.dangerSoft,
        icon: Icons.cancel_outlined,
        description: '',
      );
    case NgoVerificationStatus.suspended:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.neutral,
        background: DonorColors.neutralSoft,
        icon: Icons.block_outlined,
        description: '',
      );
  }
}

/// Chip style for an issue report state.
DonorStatusStyle issueStyle(IssueStatus s) {
  switch (s) {
    case IssueStatus.open:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.warning,
        background: DonorColors.warningSoft,
        icon: Icons.flag_outlined,
        description: '',
      );
    case IssueStatus.inReview:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.info,
        background: DonorColors.infoSoft,
        icon: Icons.manage_search_rounded,
        description: '',
      );
    case IssueStatus.resolved:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.primary,
        background: DonorColors.primarySoft,
        icon: Icons.task_alt_rounded,
        description: '',
      );
    case IssueStatus.dismissed:
      return DonorStatusStyle(
        label: s.label,
        foreground: DonorColors.neutral,
        background: DonorColors.neutralSoft,
        icon: Icons.do_not_disturb_on_outlined,
        description: '',
      );
  }
}

/// Readable name for an audit action code, e.g. `accountSuspended` →
/// "Account suspended".
String auditActionLabel(String action) {
  if (action.isEmpty) return '';
  final spaced = action.replaceAllMapped(
    RegExp(r'([a-z])([A-Z])'),
    (m) => '${m[1]} ${m[2]!.toLowerCase()}',
  );
  return spaced[0].toUpperCase() + spaced.substring(1);
}

/// One audit entry: who did what to which record, when, and why.
class AuditEntryTile extends StatelessWidget {
  const AuditEntryTile({super.key, required this.entry});

  final AuditLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final transition = entry.fromState.isEmpty && entry.toState.isEmpty
        ? ''
        : entry.fromState.isEmpty
        ? '→ ${entry.toState}'
        : entry.fromState == entry.toState
        // Same state before and after: an outcome, not a transition.
        ? '${entry.toState} (unchanged)'
        : '${entry.fromState} → ${entry.toState}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DonorSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: entry.isAdminAction
                  ? DonorColors.violetSoft
                  : DonorColors.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              entry.isAdminAction
                  ? Icons.admin_panel_settings_outlined
                  : Icons.swap_horiz_rounded,
              size: 18,
              color: entry.isAdminAction
                  ? DonorColors.violet
                  : DonorColors.primary,
            ),
          ),
          const SizedBox(width: DonorSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(auditActionLabel(entry.action), style: theme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  '${entry.targetType.label} · ${entry.targetLabel}',
                  style: theme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (transition.isNotEmpty)
                  Text(transition, style: theme.bodySmall),
                if (entry.reason.isNotEmpty)
                  Text(
                    'Reason: ${entry.reason}',
                    style: theme.bodySmall?.copyWith(color: DonorColors.ink),
                  ),
                const SizedBox(height: 2),
                Text(
                  '${entry.actorName} (${entry.actorRole}) · '
                  '${DonorFormat.dateTime(entry.timestamp)}',
                  style: theme.bodySmall?.copyWith(color: DonorColors.subtle),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A tappable management row used on the Admin dashboard and More tab.
class AdminLinkRow extends StatelessWidget {
  const AdminLinkRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.count = 0,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Shown as a badge when greater than zero.
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: count > 0 ? '$title, $count waiting' : title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DonorSpace.lg,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: DonorColors.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: DonorColors.primary, size: 20),
                  ),
                  const SizedBox(width: DonorSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: DonorColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 13,
                            color: DonorColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (count > 0) ...[
                    DonorCountBadge(count: count),
                    const SizedBox(width: DonorSpace.sm),
                  ],
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: DonorColors.subtle,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
