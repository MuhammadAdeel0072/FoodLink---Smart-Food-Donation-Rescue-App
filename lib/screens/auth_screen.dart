import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../core/utils/validators.dart';
import '../models/user_role.dart';
import '../repositories/auth_repository.dart';
import '../state/donor_state.dart';
import '../widgets/common/auth_header.dart';
import '../widgets/donor_type_selector.dart';
import 'forgot_password_screen.dart';
import 'role_selection_screen.dart';

/// Authentication screen (shared entry point, SRS FR-01 / FR-02).
///
/// Firebase Authentication via [AuthRepository]: Donors and NGOs
/// register; every role logs in. Validation runs in the form (for
/// messages beside each field) and again in the repository, whose
/// field errors are shown beside the same field (FR-09). Credentials
/// live only in Firebase Auth — no password is stored in the app.
/// Email verification and password reset are Phase 3 (FR-03):
/// registration sends a verification email and the auth gate holds
/// the account on the verification screen (with resend) until the
/// email is verified; "Forgot password?" on the login form opens
/// the reset flow.
///
/// There is no demo shortcut anywhere in the app (DEC-18, Phase 5):
/// every session comes from a real account.
class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.role = 'Donor',
    this.isSignup = false,
    this.state,
  });

  final String role;
  final bool isSignup;

  /// Injected in tests; the app uses [DonorState.instance].
  final DonorState? state;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  late String selectedRole;
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;
  late final TextEditingController _confirmPasswordController;

  // One focus node per field: a failed submit refocuses the field
  // that carries the error instead of dropping focus entirely
  // (the old blanket unfocus left the keyboard closed with no way
  // to keep editing). Fields are never disabled; only the submit
  // button is, while a submit is in flight.
  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();

  /// True once the confirm field has been edited (or a submit was
  /// attempted): from then on its match state is shown live, so a
  /// mismatch error appears/clears as either password field is
  /// edited instead of going stale until the next submit.
  bool _confirmTouched = false;

  /// True after the first submit attempt: from then on every edit
  /// revalidates the form, so a shown error clears as soon as the
  /// field is fixed instead of lingering until the next submit.
  bool _submitAttempted = false;

  void _revalidateIfAttempted() {
    if (_submitAttempted) _formKey.currentState?.validate();
  }

  /// Phase 3 dynamic donor types: the selected configured category,
  /// or null for "Other" (free text in [_otherTypeController], stored
  /// as entered). Starts on the first built-in default; when the
  /// Admin-managed config loads, an untouched selection follows it.
  String? _donorType = AccountWorkflow.donorTypes.first;
  bool _donorTypeTouched = false;
  final TextEditingController _otherTypeController = TextEditingController();

  String get _effectiveDonorType =>
      _donorType ?? _otherTypeController.text.trim();

  /// A registration error from the repository, shown beside its field.
  AccountFieldError? _serverError;

  /// True while a sign-in or registration is in flight: the submit
  /// button is disabled so the form cannot be submitted twice.
  bool _submitting = false;
  bool _agreed = false;
  bool _showPassword = false;
  bool _showConfirm = false;

  DonorState get _state => widget.state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    selectedRole = widget.role;
    _nameController = TextEditingController();
    _phoneController = TextEditingController();
    _emailController = TextEditingController();
    _passwordController = TextEditingController();
    _confirmPasswordController = TextEditingController();
    if (widget.isSignup && widget.role == 'Donor') {
      // Public read (pre-auth); absent/unreadable config falls back
      // to the built-in defaults inside the state, so registration
      // never waits on or fails because of config.
      _state.loadDonorTypeConfig().then((config) {
        if (!mounted || _donorTypeTouched) return;
        final options = config.activeNames;
        if (_donorType != null && !options.contains(_donorType)) {
          setState(() => _donorType = options.isEmpty ? null : options.first);
        } else {
          setState(() {});
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _otherTypeController.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  /// The role this form acts for: fixed on signup, chosen in the
  /// dropdown on login.
  String get _formRole => widget.isSignup ? widget.role : selectedRole;

  UserRole get _formUserRole {
    switch (_formRole) {
      case 'NGO':
        return UserRole.ngo;
      case 'Admin':
        return UserRole.admin;
      case 'Donor':
      default:
        return UserRole.donor;
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  String? _serverErrorFor(AccountField field) =>
      _serverError?.field == field ? _serverError!.message : null;

  void _clearServerError(AccountField field) {
    if (_serverError?.field == field) setState(() => _serverError = null);
  }

  bool get _isNgoSignup => widget.isSignup && widget.role == 'NGO';

  int get _minPassword => _formUserRole == UserRole.ngo
      ? Validators.ngoMinPassword
      : Validators.donorMinPassword;

  /// On success the auth gate routes to the dashboard: the sign-in (or
  /// registration) fires `authStateChanges`, the gate resolves the role
  /// and shows the dashboard. This screen never pushes a dashboard
  /// itself — pushing one would stack a second dashboard above the
  /// gate's and leave Welcome underneath it (the old back-button leak).
  FocusNode _focusFor(AccountField field) {
    switch (field) {
      case AccountField.name:
        return _nameFocus;
      case AccountField.phone:
        return _phoneFocus;
      case AccountField.email:
        return _emailFocus;
      case AccountField.password:
        return _passwordFocus;
    }
  }

  /// Focuses the first field whose validator currently fails, so a
  /// rejected submit lands the user on the field to fix. Confirm is
  /// checked last (it depends on the password field's value).
  void _focusFirstInvalid() {
    final signup = widget.isSignup;
    bool invalid(String? error) => error != null;
    if (signup &&
        invalid(
          Validators.validateAccountName(
            _nameController.text,
            label: _isNgoSignup ? 'organisation name' : 'full name',
          ),
        )) {
      _nameFocus.requestFocus();
    } else if (signup &&
        invalid(
          _isNgoSignup
              ? Validators.validatePhoneNumber(_phoneController.text)
              : Validators.validateOptionalPhone(_phoneController.text),
        )) {
      _phoneFocus.requestFocus();
    } else if (invalid(Validators.validateEmail(_emailController.text))) {
      _emailFocus.requestFocus();
    } else if (_passwordController.text.isEmpty ||
        (signup &&
            invalid(
              Validators.validateNewPassword(
                _passwordController.text,
                _minPassword,
              ),
            ))) {
      _passwordFocus.requestFocus();
    } else if (signup) {
      _confirmFocus.requestFocus();
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _serverError = null;
      _submitting = true;
    });
    if (widget.isSignup) _confirmTouched = true;
    _submitAttempted = true;
    if (!_formKey.currentState!.validate()) {
      setState(() => _submitting = false);
      _focusFirstInvalid();
      return;
    }
    if (widget.isSignup && !_agreed) {
      _showError(
        'Please agree to the usage guidance before creating your account.',
      );
      setState(() => _submitting = false);
      return;
    }
    try {
      if (widget.isSignup) {
        await _state.auth.register(
          name: _nameController.text,
          email: _emailController.text,
          phone: _phoneController.text,
          password: _passwordController.text,
          role: _formUserRole,
          donorType: _effectiveDonorType,
        );
      } else {
        await _state.auth.login(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
      if (!mounted) return;
      // Success only: drop focus as the gate swaps this screen for
      // the dashboard (or the verification screen).
      FocusScope.of(context).unfocus();
    } on AccountFieldError catch (e) {
      // Shown beside the field; every entered value is kept and
      // focus returns to that field so editing can continue.
      if (!mounted) return;
      setState(() => _serverError = e);
      _focusFor(e.field).requestFocus();
    } on ArgumentError catch (e) {
      if (mounted) _showError('${e.message}');
    } on StateError catch (e) {
      if (mounted) _showError(e.message);
    } catch (_) {
      if (mounted) {
        _showError(
          widget.isSignup
              ? AccountStrings.registrationFailed
              : AccountStrings.loginFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  static IconData _roleIcon(String role) {
    if (role == 'Donor') return Icons.restaurant_rounded;
    if (role == 'NGO') return Icons.favorite_outline_rounded;
    return Icons.admin_panel_settings_outlined;
  }

  Widget _passwordToggle(bool visible, VoidCallback onPressed) {
    return IconButton(
      tooltip: visible ? 'Hide password' : 'Show password',
      icon: Icon(
        visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      ),
      onPressed: onPressed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final signup = widget.isSignup;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: Text(signup ? 'Sign Up' : 'Log In')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              DonorSpace.page,
              DonorSpace.sm,
              DonorSpace.page,
              DonorSpace.xxxl,
            ),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AuthHeader(
                        title: signup ? 'Create your account' : 'Welcome back',
                        subtitle: signup
                            ? 'Join FoodLink as a ${widget.role}.'
                            : 'Log in with the email you registered. You will '
                                  'go to the dashboard for your account type.',
                      ),
                      const SizedBox(height: DonorSpace.xxl),
                      Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (signup) ...[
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
                                    Icon(
                                      _roleIcon(widget.role),
                                      color: DonorColors.primary,
                                    ),
                                    const SizedBox(width: DonorSpace.md),
                                    const Expanded(
                                      child: Text(
                                        'Account type',
                                        style: TextStyle(
                                          color: DonorColors.muted,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: DonorSpace.sm),
                                    Text(
                                      widget.role,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: DonorColors.primaryDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: DonorSpace.lg),
                            ],
                            if (signup) ...[
                              TextFormField(
                                key: const ValueKey('signup-name-field'),
                                controller: _nameController,
                                focusNode: _nameFocus,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                maxLength: Validators.maxNameLength,
                                forceErrorText: _serverErrorFor(
                                  AccountField.name,
                                ),
                                onChanged: (_) {
                                  _clearServerError(AccountField.name);
                                  _revalidateIfAttempted();
                                },
                                decoration: InputDecoration(
                                  labelText: _isNgoSignup
                                      ? 'Organisation name'
                                      : 'Full name or organisation',
                                  prefixIcon: const Icon(Icons.person_outline),
                                  counterText: '',
                                  // Reserved helper line: an error
                                  // appearing/clearing never shifts
                                  // the fields below it.
                                  helperText: ' ',
                                  errorMaxLines: 2,
                                ),
                                validator: (value) =>
                                    Validators.validateAccountName(
                                      value,
                                      label: _isNgoSignup
                                          ? 'organisation name'
                                          : 'full name',
                                    ),
                              ),
                              const SizedBox(height: DonorSpace.lg),
                              TextFormField(
                                key: const ValueKey('signup-phone-field'),
                                controller: _phoneController,
                                focusNode: _phoneFocus,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [
                                  AutofillHints.telephoneNumber,
                                ],
                                forceErrorText: _serverErrorFor(
                                  AccountField.phone,
                                ),
                                onChanged: (_) {
                                  _clearServerError(AccountField.phone);
                                  _revalidateIfAttempted();
                                },
                                decoration: InputDecoration(
                                  // An NGO needs a contact phone for
                                  // pickup coordination (FR-01, FR-20).
                                  labelText: _isNgoSignup
                                      ? 'Organisation phone'
                                      : 'Phone (optional)',
                                  hintText: 'e.g. 0300-1234567',
                                  prefixIcon: const Icon(Icons.phone_outlined),
                                  helperText: ' ',
                                  errorMaxLines: 2,
                                ),
                                validator: _isNgoSignup
                                    ? Validators.validatePhoneNumber
                                    : Validators.validateOptionalPhone,
                              ),
                              const SizedBox(height: DonorSpace.lg),
                              if (widget.role == 'Donor') ...[
                                const _Label(AccountStrings.donorTypeLabel),
                                DonorTypeSelector(
                                  options: _state.donorTypeConfig.activeNames,
                                  selected: _donorType,
                                  otherController: _otherTypeController,
                                  onSelected: (type) => setState(() {
                                    _donorType = type;
                                    _donorTypeTouched = true;
                                  }),
                                  onOtherChanged: () =>
                                      _donorTypeTouched = true,
                                ),
                                const SizedBox(height: DonorSpace.lg),
                              ],
                            ],
                            TextFormField(
                              key: const ValueKey('auth-email-field'),
                              controller: _emailController,
                              focusNode: _emailFocus,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              forceErrorText: _serverErrorFor(
                                AccountField.email,
                              ),
                              onChanged: (_) {
                                _clearServerError(AccountField.email);
                                _revalidateIfAttempted();
                              },
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                                helperText: ' ',
                                errorMaxLines: 2,
                              ),
                              validator: Validators.validateEmail,
                            ),
                            const SizedBox(height: DonorSpace.lg),
                            TextFormField(
                              key: const ValueKey('auth-password-field'),
                              controller: _passwordController,
                              focusNode: _passwordFocus,
                              obscureText: !_showPassword,
                              autovalidateMode: signup
                                  ? AutovalidateMode.onUserInteraction
                                  : AutovalidateMode.disabled,
                              forceErrorText: _serverErrorFor(
                                AccountField.password,
                              ),
                              onChanged: (_) {
                                _clearServerError(AccountField.password);
                                // Keep the confirm field's match
                                // state current as the password is
                                // edited (once confirm is touched).
                                if (signup && _confirmTouched) {
                                  setState(() {});
                                }
                                _revalidateIfAttempted();
                              },
                              textInputAction: signup
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              autofillHints: [
                                signup
                                    ? AutofillHints.newPassword
                                    : AutofillHints.password,
                              ],
                              onFieldSubmitted: signup
                                  ? null
                                  : (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                helperText: signup
                                    ? 'At least $_minPassword characters, '
                                          'with a letter and a number.'
                                    : ' ',
                                errorMaxLines: 2,
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: _passwordToggle(
                                  _showPassword,
                                  () => setState(
                                    () => _showPassword = !_showPassword,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter your password.';
                                }
                                if (signup) {
                                  return Validators.validateNewPassword(
                                    value,
                                    _minPassword,
                                  );
                                }
                                return null;
                              },
                            ),
                            if (signup) ...[
                              const SizedBox(height: DonorSpace.lg),
                              TextFormField(
                                key: const ValueKey('signup-confirm-field'),
                                controller: _confirmPasswordController,
                                focusNode: _confirmFocus,
                                obscureText: !_showConfirm,
                                textInputAction: TextInputAction.done,
                                autofillHints: const [
                                  AutofillHints.newPassword,
                                ],
                                autovalidateMode:
                                    AutovalidateMode.onUserInteraction,
                                // Live match state once touched: a
                                // password edit that breaks (or
                                // restores) the match updates this
                                // error immediately.
                                forceErrorText:
                                    _confirmTouched &&
                                        _confirmPasswordController
                                            .text
                                            .isNotEmpty &&
                                        _confirmPasswordController.text !=
                                            _passwordController.text
                                    ? 'Passwords do not match. '
                                          'Please re-enter them.'
                                    : null,
                                onChanged: (_) {
                                  if (!_confirmTouched) {
                                    setState(() => _confirmTouched = true);
                                  }
                                  _revalidateIfAttempted();
                                },
                                decoration: InputDecoration(
                                  labelText: 'Confirm password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  helperText: ' ',
                                  errorMaxLines: 2,
                                  suffixIcon: _passwordToggle(
                                    _showConfirm,
                                    () => setState(
                                      () => _showConfirm = !_showConfirm,
                                    ),
                                  ),
                                ),
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Please confirm your password.';
                                  }
                                  if (value != _passwordController.text) {
                                    return 'Passwords do not match. '
                                        'Please re-enter them.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: DonorSpace.sm),
                              CheckboxListTile(
                                value: _agreed,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: const Text(
                                  'I agree to share only safe, usable food and '
                                  'follow the pickup guidance.',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: DonorColors.ink,
                                  ),
                                ),
                                onChanged: (value) {
                                  setState(() => _agreed = value ?? false);
                                },
                              ),
                            ],
                            const SizedBox(height: DonorSpace.xl),
                            FilledButton(
                              onPressed: _submitting ? null : _submit,
                              child: Text(signup ? 'Create Account' : 'Log In'),
                            ),
                            if (!signup) ...[
                              const SizedBox(height: DonorSpace.sm),
                              Center(
                                child: TextButton(
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ForgotPasswordScreen(
                                        state: widget.state,
                                      ),
                                    ),
                                  ),
                                  child: const Text(
                                    AccountStrings.forgotPassword,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: DonorSpace.lg),
                      if (signup)
                        AuthBottomLink(
                          prompt: 'Already have an account?',
                          linkLabel: 'Sign in',
                          // Replace, never push: bouncing between log in
                          // and sign up must not grow the stack.
                          onPressed: () => Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AuthScreen(
                                role: widget.role,
                                state: widget.state,
                              ),
                            ),
                          ),
                        )
                      else
                        AuthBottomLink(
                          prompt: 'New to FoodLink?',
                          linkLabel: 'Create an account',
                          onPressed: () => Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  RoleSelectionScreen(state: widget.state),
                            ),
                          ),
                        ),
                      const SizedBox(height: DonorSpace.lg),
                      const Text(
                        AccountStrings.authNote,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: DonorColors.muted,
                          fontSize: 12.5,
                        ),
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

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DonorSpace.sm, left: 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: DonorColors.muted,
        ),
      ),
    );
  }
}
