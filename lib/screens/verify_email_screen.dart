import 'dart:async';

import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../state/donor_state.dart';

/// Full-screen email-verification gate (FR-03).
///
/// The auth gate shows this INSTEAD of any dashboard while the
/// signed-in account's email is unverified — Donor, NGO and Admin
/// alike. There is no dismiss action and no dashboard underneath:
/// Back cannot reveal one (the gate is the home route and
/// [PopScope] refuses the pop), and reopening the app lands here
/// again because the gate re-reads the session's verification flag.
///
/// Actions:
/// * **Resend** — sends another verification email through
///   [AuthRepository.sendEmailVerification]. Success is only claimed
///   after the send actually succeeds; failures (throttling,
///   invalid address, no connection) show the repository's mapped
///   message. A short cooldown after each successful send (and
///   after a throttling failure) keeps repeated taps from tripping
///   Firebase's own rate limit.
/// * **"I've verified — check again"** — reloads the Auth user
///   ([AuthRepository.refreshCurrentUser] reloads before reading
///   `emailVerified`); if verified, the gate's stream routes to the
///   dashboard, otherwise a still-pending notice shows.
/// * **Sign out** — ends the session and returns to sign-in, for
///   someone who registered with the wrong email.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({
    super.key,
    required this.state,
    required this.email,
    this.initialNotice,
  });

  final DonorState state;

  /// The signed-in account's email, shown so the user knows which
  /// inbox to check.
  final String email;

  /// Shown on arrival when registration's verification send failed,
  /// so a failed send is never silently presented as sent.
  final String? initialNotice;

  /// Resend cooldown after a successful send (or a throttling
  /// failure). Firebase throttles verification emails itself; this
  /// keeps the button honest instead of letting taps fail.
  static const Duration resendCooldown = Duration(seconds: 30);

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _sending = false;
  bool _refreshing = false;
  bool _signingOut = false;
  String? _notice;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  bool get _busy => _sending || _refreshing || _signingOut;
  bool get _coolingDown => _cooldownSeconds > 0;

  @override
  void initState() {
    super.initState();
    _notice = widget.initialNotice;
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(
      () => _cooldownSeconds = VerifyEmailScreen.resendCooldown.inSeconds,
    );
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _cooldownSeconds -= 1;
        if (_cooldownSeconds <= 0) {
          _cooldownSeconds = 0;
          _cooldownTimer?.cancel();
          _cooldownTimer = null;
        }
      });
    });
  }

  Future<void> _resend() async {
    if (_busy || _coolingDown) return;
    setState(() {
      _sending = true;
      _notice = null;
    });
    try {
      await widget.state.auth.sendEmailVerification();
      if (!mounted) return;
      // Only claimed now that the send has actually succeeded.
      setState(() => _notice = AccountStrings.verificationEmailSent);
      _startCooldown();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _notice = '${e.message}');
      // Throttled by Firebase: cool down locally too, so the next
      // tap is not another doomed send.
      if ('${e.message}'.contains('Too many')) _startCooldown();
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() => _notice = e.message);
      if (e.message.contains('Too many')) _startCooldown();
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
      // refreshCurrentUser reloads the Auth user before reading
      // emailVerified; a verified result emits on the gate's stream
      // and this screen is replaced by the dashboard.
      final updated = await widget.state.auth.refreshCurrentUser();
      if (!mounted) return;
      setState(() {
        _notice = updated?.emailVerified == true
            ? AccountStrings.emailVerifiedMessage
            : AccountStrings.verificationStillPending;
      });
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
            'Could not check your verification status. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() {
      _signingOut = true;
      _notice = null;
    });
    try {
      await widget.state.signOut();
      // The gate routes to Welcome; nothing else to do here.
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _notice = 'You could not be signed out. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = DonorTheme.data.textTheme;
    return PopScope(
      // No bypass: Back must not reveal a dashboard (there is none
      // underneath — the gate shows this screen as home — and the
      // pop is refused so the session is never left half-routed).
      canPop: false,
      child: DonorTheme(
        child: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                DonorSpace.page,
                DonorSpace.xxxl,
                DonorSpace.page,
                DonorSpace.xxxl,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.center,
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                DonorColors.primary,
                                DonorColors.secondary,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.mark_email_unread_outlined,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: DonorSpace.xl),
                      Text(
                        AccountStrings.verifyEmailTitle,
                        style: theme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        AccountStrings.verifyEmailBody,
                        style: theme.bodyLarge?.copyWith(
                          color: DonorColors.muted,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (widget.email.isNotEmpty) ...[
                        const SizedBox(height: DonorSpace.lg),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: DonorColors.primarySoft,
                            borderRadius: BorderRadius.circular(
                              DonorRadius.inner,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.email_outlined,
                                color: DonorColors.primary,
                              ),
                              const SizedBox(width: DonorSpace.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      AccountStrings.verifyEmailSentTo,
                                      style: TextStyle(
                                        color: DonorColors.muted,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      widget.email,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: DonorColors.primaryDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_notice != null) ...[
                        const SizedBox(height: DonorSpace.lg),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: DonorColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(
                              DonorRadius.inner,
                            ),
                            border: Border.all(color: DonorColors.line),
                          ),
                          child: Text(_notice!),
                        ),
                      ],
                      const SizedBox(height: DonorSpace.xxl),
                      FilledButton(
                        onPressed: _busy ? null : _checkAgain,
                        child: Text(
                          _refreshing
                              ? 'Checking…'
                              : AccountStrings.verificationCheckAgain,
                        ),
                      ),
                      const SizedBox(height: DonorSpace.md),
                      OutlinedButton(
                        onPressed: (_busy || _coolingDown) ? null : _resend,
                        child: Text(
                          _sending
                              ? 'Sending…'
                              : _coolingDown
                              ? '${AccountStrings.verificationResendCooldown} '
                                    '${_cooldownSeconds}s'
                              : AccountStrings.resendVerification,
                        ),
                      ),
                      const SizedBox(height: DonorSpace.sm),
                      TextButton(
                        onPressed: _busy ? null : _signOut,
                        child: Text(_signingOut ? 'Signing out…' : 'Sign out'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
