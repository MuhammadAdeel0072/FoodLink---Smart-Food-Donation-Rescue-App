import 'package:flutter/material.dart';

import '../../core/strings/donor_strings.dart';
import '../../core/theme/donor_theme.dart';
import '../../core/utils/donor_format.dart';
import '../../models/notification_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';
import 'donation_details_screen.dart';
import 'request_details_screen.dart';

/// In-app notifications for the signed-in donor (SRS FR-55, FR-57).
/// Tapping a notification marks it read and opens the related request
/// or donation; "Mark all read" clears the unread badge.
///
/// The NGO module reuses this screen with its own [targetFor], so both
/// roles share one notification list, unread styling and empty state.
class DonorNotificationsScreen extends StatelessWidget {
  const DonorNotificationsScreen({
    super.key,
    this.state,
    this.targetFor,
    this.showBack = true,
  });

  final DonorState? state;

  /// Where tapping a notification leads. Defaults to the Donor screens.
  final Widget? Function(DonorState state, NotificationModel n)? targetFor;

  /// False when the screen is a bottom-navigation tab.
  final bool showBack;

  DonorState get _state => state ?? DonorState.instance;

  void _open(BuildContext context, NotificationModel n) {
    final s = _state;
    if (!n.isRead) s.markNotificationRead(n.id);
    Widget? target;
    if (targetFor != null) {
      target = targetFor!(s, n);
    } else if (n.relatedRequestId.isNotEmpty &&
        s.requestRepository.getById(n.relatedRequestId) != null) {
      target = RequestDetailsScreen(requestId: n.relatedRequestId, state: s);
    } else if (n.relatedDonationId.isNotEmpty &&
        s.donationRepository.getById(n.relatedDonationId) != null) {
      target = DonationDetailsScreen(donationId: n.relatedDonationId, state: s);
    }
    if (target == null) return;
    final page = target;
    Navigator.push(context, DonorPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: s,
        builder: (context, _) {
          final items = s.myNotifications;
          final unread = s.unreadNotificationCount;
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: showBack,
              title: const Text(DonorStrings.notificationsTitle),
              actions: [
                if (unread > 0)
                  TextButton(
                    onPressed: s.markAllNotificationsRead,
                    child: const Text(DonorStrings.notificationsMarkAll),
                  ),
                const SizedBox(width: 6),
              ],
            ),
            body: DonorBody(
              child: items.isEmpty
                  ? const Center(
                      child: DonorEmptyState(
                        icon: Icons.notifications_none_rounded,
                        title: DonorStrings.notificationsEmptyTitle,
                        message: DonorStrings.notificationsEmptyMessage,
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        DonorSpace.page,
                        DonorSpace.sm,
                        DonorSpace.page,
                        DonorSpace.xxxl,
                      ),
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: DonorSpace.sm),
                      itemBuilder: (context, i) => _NotificationTile(
                        notification: items[i],
                        onTap: () => _open(context, items[i]),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

(IconData, Color) _notificationStyle(String type) {
  switch (type) {
    case 'requestReceived':
      return (Icons.mark_email_unread_outlined, DonorColors.accentInk);
    case 'requestCancelled':
      return (Icons.do_not_disturb_on_outlined, DonorColors.neutral);
    case 'donationCollected':
      return (Icons.local_shipping_outlined, DonorColors.violet);
    case 'donationDelivered':
      return (Icons.volunteer_activism_outlined, DonorColors.teal);
    case 'donationRemoved':
    case 'pickupCancelled':
    case 'requestRejected':
    case 'collectionRefused':
      return (Icons.remove_circle_outline, DonorColors.danger);
    case 'requestApproved':
    case 'pickupConfirmed':
    case 'rescheduleAccepted':
      return (Icons.event_available_rounded, DonorColors.primary);
    case 'pickupUpdated':
    case 'rescheduleProposed':
    case 'rescheduleDeclined':
      return (Icons.update_rounded, DonorColors.accentInk);
    case 'noShowReported':
      return (Icons.person_off_outlined, DonorColors.danger);
    case 'requestExpired':
    case 'donationExpired':
      return (Icons.timer_off_outlined, DonorColors.neutral);
    case 'verificationDecision':
      return (Icons.verified_user_outlined, DonorColors.info);
    default:
      return (Icons.notifications_outlined, DonorColors.primary);
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onTap});

  final NotificationModel notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final (icon, color) = _notificationStyle(notification.type);
    final unread = !notification.isRead;
    return Semantics(
      label: unread ? DonorStrings.notificationUnread : null,
      child: DonorCard(
        onTap: onTap,
        color: unread ? DonorColors.primarySoft : DonorColors.surface,
        shadow: unread,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: DonorSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          notification.title,
                          style: theme.titleSmall?.copyWith(
                            fontWeight: unread
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      if (unread)
                        Container(
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: DonorColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(notification.body, style: theme.bodyMedium),
                  const SizedBox(height: 4),
                  Text(
                    DonorFormat.relative(notification.createdAt),
                    style: theme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bell button with an unread badge for the dashboard app bar. The badge
/// scales in when the first unread notification arrives (instant under
/// reduced motion).
class DonorNotificationBell extends StatelessWidget {
  const DonorNotificationBell({
    super.key,
    required this.unread,
    required this.onPressed,
  });

  final int unread;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: unread == 0
          ? DonorStrings.notificationsTooltip
          : DonorStrings.notificationsUnreadTooltip(unread),
      onPressed: onPressed,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(
            unread == 0
                ? Icons.notifications_none_rounded
                : Icons.notifications_rounded,
          ),
          Positioned(
            right: -6,
            top: -4,
            child: AnimatedScale(
              scale: unread == 0 ? 0 : 1,
              duration: DonorMotion.duration(context, DonorMotion.standard),
              curve: DonorMotion.overshoot,
              child: DonorCountBadge(
                count: unread,
                color: DonorColors.danger,
                textColor: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
