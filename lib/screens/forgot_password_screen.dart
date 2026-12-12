import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../core/utils/validators.dart';
import '../repositories/auth_repository.dart';
import '../state/donor_state.dart';
import '../widgets/common/auth_header.dart';

/// Forgot-password flow (Phase 3, FR-03): enter the registered email,
/// send a reset email, show the confirmation state.
///
/// The confirmation message is identical whether or not the email is
/// registered (FR-09): the repository swallows the unknown-email case,
/// and this screen never distinguishes the two — it shows the same
/// confirmation either way.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.state});

  /// Injected in tests; the app uses [DonorState.instance].
  final DonorState? state;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  final _emailFocus = FocusNode();

  AccountFieldError? _serverError;
  bool _sending = false;
  bool _sent = false;

  /// After the first send attempt, edits revalidate so a shown
  /// error clears as soon as the address is fixed.
  bool _submitAttempted = false;

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _send() async {
    // No blanket unfocus: a failed send keeps/refocuses the email
    // field so the user can keep editing; focus drops only on
    // success, when the confirmation state replaces the form.
    if (_sending) return;
    setState(() {
      _serverError = null;
      _sending = true;
    });
    _submitAttempted = true;
    if (!_formKey.currentState!.validate()) {
      setState(() => _sending = false);
      _emailFocus.requestFocus();
      return;
    }
    try {
      await _state.auth.sendPasswordResetEmail(_emailController.text);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      setState(() => _sent = true);
    } on AccountFieldError catch (e) {
      if (!mounted) return;
      setState(() => _serverError = e);
      _emailFocus.requestFocus();
    } on ArgumentError catch (e) {
      _showError('${e.message}');
    } catch (_) {
      _showError('The reset email could not be sent. Please try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text(AccountStrings.resetPasswordTitle)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              DonorSpace.page,
              DonorSpace.sm,
              DonorSpace.page,
              DonorSpace.xxxl,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AuthHeader(
                      title: AccountStrings.resetPasswordTitle,
                      subtitle: AccountStrings.resetPasswordBody,
                    ),
                    const SizedBox(height: DonorSpace.xxl),
                    if (_sent) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: DonorColors.primarySoft,
                          borderRadius: BorderRadius.circular(
                            DonorRadius.inner,
                          ),
                        ),
                        child: const Text(AccountStrings.resetEmailSent),
                      ),
                      const SizedBox(height: DonorSpace.xl),
                      OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Back to log in'),
                      ),
                    ] else ...[
                      Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const ValueKey('reset-email-field'),
                              controller: _emailController,
                              focusNode: _emailFocus,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.email],
                              forceErrorText:
                                  _serverError?.field == AccountField.email
                                  ? _serverError!.message
                                  : null,
                              onChanged: (_) {
                                if (_serverError?.field == AccountField.email) {
                                  setState(() => _serverError = null);
                                }
                                if (_submitAttempted) {
                                  _formKey.currentState?.validate();
                                }
                              },
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                                // Reserved helper line: no layout
                                // shift when the error appears.
                                helperText: ' ',
                                errorMaxLines: 2,
                              ),
                              validator: Validators.validateEmail,
                              onFieldSubmitted: (_) => _send(),
                            ),
                            const SizedBox(height: DonorSpace.xl),
                            FilledButton(
                              onPressed: _sending ? null : _send,
                              child: Text(
                                _sending
                                    ? 'Sending…'
                                    : AccountStrings.sendResetEmail,
                              ),
                            ),
                            const SizedBox(height: DonorSpace.sm),
                            Center(
                              child: TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Back to log in'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
