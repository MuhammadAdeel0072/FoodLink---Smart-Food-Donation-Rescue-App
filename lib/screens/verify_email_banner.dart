import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../state/donor_state.dart';

/// Dismissible "verify your email" banner (Phase 3, FR-03), shown by
/// the auth gate above the dashboard while the signed-in user is
/// unverified.
///
/// It never blocks: the dashboard below stays fully usable — only NGO
/// pickup requests are gated on verification (see
/// `ngoRequestBlockedReason`). Resend and "check again" act through
/// [AuthRepository]: resend sends another verification email, and
/// "check again" reloads the user from Firebase, so the banner
/// disappears as soon as the email is verified, with no re-login.
/// Dismissal lasts for the life of this widget; a fresh sign-in shows
/// it again.
class VerifyEmailBanner extends StatefulWidget {
  const VerifyEmailBanner({super.key, required this.state});

  final DonorState state;

  @override
  State<VerifyEmailBanner> createState() => _VerifyEmailBannerState();
}

class _VerifyEmailBannerState extends State<VerifyEmailBanner> {
  bool _dismissed = false;
  bool _sending = false;
  bool _refreshing = false;
  String? _notice;

  bool get _busy => _sending || _refreshing;

  Future<void> _resend() async {
    if (_busy) return;
    setState(() {
      _sending = true;
      _notice = null;
    });
    try {
      await widget.state.auth.sendEmailVerification();
      if (!mounted) return;
      setState(() => _notice = AccountStrings.verificationEmailSent);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _notice = '${e.message}');
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() => _notice = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _notice =
            'The verification email could not be sent. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _checkAgain() async {
    if (_busy) return;
    setState(() {
      _refreshing = true;
      _notice = null;
    });
    try {
      final updated = await widget.state.auth.refreshCurrentUser();
      if (!mounted) return;
      setState(() {
        _notice = updated?.emailVerified == true
            ? AccountStrings.emailVerifiedMessage
            : AccountStrings.verificationStillPending;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _notice =
            'Could not check your verification status. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      color: DonorColors.primarySoft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.mark_email_unread_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  AccountStrings.verifyEmailTitle,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  AccountStrings.verifyEmailBody,
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : _resend,
                      child: Text(
                        _sending
                            ? 'Sending…'
                            : AccountStrings.resendVerification,
                      ),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _checkAgain,
                      child: Text(
                        _refreshing
                            ? 'Checking…'
                            : AccountStrings.verificationCheckAgain,
                      ),
                    ),
                  ],
                ),
                if (_notice != null) ...[
                  const SizedBox(height: 8),
                  Text(_notice!, style: const TextStyle(fontSize: 13)),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _dismissed = true),
          ),
        ],
      ),
    );
  }
}
