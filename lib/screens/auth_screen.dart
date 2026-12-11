import 'package:flutter/material.dart';

import '../core/strings/account_strings.dart';
import '../core/theme/donor_theme.dart';
import '../core/utils/validators.dart';
import '../models/user_role.dart';
import '../repositories/auth_repository.dart';
import '../state/donor_state.dart';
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
/// registration sends a verification email (the banner above the
/// dashboard offers a resend), and "Forgot password?" on the login
/// form opens the reset flow.
///
/// There is no demo shortcut here (Phase C): the sample accounts are
/// reached only through the separate, labelled Demo preview on the
/// welcome screen.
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

  static const List<String> donorTypes = AccountWorkflow.donorTypes;
  String _donorType = 'Household';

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
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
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
  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_submitting) return;
    setState(() {
      _serverError = null;
      _submitting = true;
    });
    if (!_formKey.currentState!.validate()) {
      setState(() => _submitting = false);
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
          donorType: _donorType,
        );
      } else {
        await _state.auth.login(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
      if (!mounted) return;
    } on AccountFieldError catch (e) {
      // Shown beside the field; every entered value is kept.
      if (!mounted) return;
      setState(() => _serverError = e);
    } on ArgumentError catch (e) {
      _showError('${e.message}');
    } on StateError catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError(
        widget.isSignup
            ? AccountStrings.registrationFailed
            : AccountStrings.loginFailed,
      );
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
    final theme = DonorTheme.data.textTheme;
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
                      Align(
                        alignment: Alignment.centerLeft,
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
                            Icons.volunteer_activism_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: DonorSpace.xl),
                      Text(
                        signup ? 'Create your account' : 'Welcome back',
                        style: theme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        signup
                            ? 'Join FoodLink as a ${widget.role}.'
                            : 'Log in with the email you registered. You will '
                                  'go to the dashboard for your account type.',
                        style: theme.bodyLarge?.copyWith(
                          color: DonorColors.muted,
                        ),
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
                            ],
                            const SizedBox(height: DonorSpace.lg),
                            if (signup) ...[
                              TextFormField(
                                key: const ValueKey('signup-name-field'),
                                controller: _nameController,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                maxLength: Validators.maxNameLength,
                                forceErrorText: _serverErrorFor(
                                  AccountField.name,
                                ),
                                onChanged: (_) =>
                                    _clearServerError(AccountField.name),
                                decoration: InputDecoration(
                                  labelText: _isNgoSignup
                                      ? 'Organisation name'
                                      : 'Full name or organisation',
                                  prefixIcon: const Icon(Icons.person_outline),
                                  counterText: '',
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
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [
                                  AutofillHints.telephoneNumber,
                                ],
                                forceErrorText: _serverErrorFor(
                                  AccountField.phone,
                                ),
                                onChanged: (_) =>
                                    _clearServerError(AccountField.phone),
                                decoration: InputDecoration(
                                  // An NGO needs a contact phone for
                                  // pickup coordination (FR-01, FR-20).
                                  labelText: _isNgoSignup
                                      ? 'Organisation phone'
                                      : 'Phone (optional)',
                                  hintText: 'e.g. 0300-1234567',
                                  prefixIcon: const Icon(Icons.phone_outlined),
                                ),
                                validator: _isNgoSignup
                                    ? Validators.validatePhoneNumber
                                    : Validators.validateOptionalPhone,
                              ),
                              const SizedBox(height: DonorSpace.lg),
                              if (widget.role == 'Donor') ...[
                                const _Label('Donor type'),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final type in donorTypes)
                                      ChoiceChip(
                                        selected: type == _donorType,
                                        onSelected: (_) =>
                                            setState(() => _donorType = type),
                                        label: Text(type),
                                        side: BorderSide(
                                          color: type == _donorType
                                              ? DonorColors.primary
                                              : DonorColors.line,
                                        ),
                                        labelStyle: theme.labelLarge?.copyWith(
                                          fontSize: 14,
                                          color: type == _donorType
                                              ? DonorColors.primaryDark
                                              : DonorColors.ink,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: DonorSpace.lg),
                              ],
                            ],
                            TextFormField(
                              key: const ValueKey('auth-email-field'),
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              forceErrorText: _serverErrorFor(
                                AccountField.email,
                              ),
                              onChanged: (_) =>
                                  _clearServerError(AccountField.email),
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: Validators.validateEmail,
                            ),
                            const SizedBox(height: DonorSpace.lg),
                            TextFormField(
                              key: const ValueKey('auth-password-field'),
                              controller: _passwordController,
                              obscureText: !_showPassword,
                              forceErrorText: _serverErrorFor(
                                AccountField.password,
                              ),
                              onChanged: (_) =>
                                  _clearServerError(AccountField.password),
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
                                    : null,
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
                                obscureText: !_showConfirm,
                                textInputAction: TextInputAction.done,
                                decoration: InputDecoration(
                                  labelText: 'Confirm password',
                                  prefixIcon: const Icon(Icons.lock_outline),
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
                              Align(
                                alignment: Alignment.centerRight,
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
                      if (!signup)
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'New to FoodLink?',
                              style: TextStyle(color: DonorColors.muted),
                            ),
                            TextButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const RoleSelectionScreen(),
                                ),
                              ),
                              child: const Text('Create an account'),
                            ),
                          ],
                        ),
                      const SizedBox(height: DonorSpace.lg),
                      const Text(
                        AccountStrings.prototypeAuthNote,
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
