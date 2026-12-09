import 'package:flutter/material.dart';

import '../core/theme/donor_theme.dart';
import '../core/utils/validators.dart';
import '../models/user_role.dart';
import '../state/donor_state.dart';
import 'dashboard_screen.dart';
import 'role_selection_screen.dart';

/// Authentication screen (shared entry point, SRS FR-01 / FR-02).
///
/// Real LOCAL prototype authentication via [LocalAuthRepository] for
/// all three roles — Donor, NGO and Admin register / log in against
/// the in-memory sample users, with validation and error feedback.
/// This is clearly separated from future Firebase Authentication; no
/// Firebase code is used here.
///
/// Demo accounts (local prototype only, plain-text passwords in
/// memory — NEVER do this in production):
///   Donor  adeel@foodlink.demo   / demo1234
///   NGO    iqtedarNGO@gmail.com  / Pass1234
///   Admin  admin@gmail.com       / Admin@12345
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.role = 'Donor', this.isSignup = false});

  final String role;
  final bool isSignup;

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

  // Donor types from the original signup screen (Phase 1 lists are
  // canonical for food categories/units; donor types were not part
  // of Phase 1 and are restored here as a small constant).
  static const List<String> donorTypes = <String>[
    'Household',
    'Restaurant',
    'Bakery',
    'Supermarket',
  ];
  String _donorType = 'Household';
  bool _agreed = false;
  bool _showPassword = false;
  bool _showConfirm = false;

  DonorState get _state => DonorState.instance;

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

  void _goToDashboard(String role) {
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => DashboardScreen(role: role)),
      (route) => route.isFirst,
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _fillDemo(String email, String password, String role) {
    setState(() {
      _emailController.text = email;
      _passwordController.text = password;
      selectedRole = role;
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (widget.isSignup && !_agreed) {
      _showError(
        'Please agree to the usage guidance before creating your account.',
      );
      return;
    }
    try {
      if (widget.isSignup) {
        final user = _state.auth.register(
          name: _nameController.text,
          email: _emailController.text,
          phone: _phoneController.text,
          password: _passwordController.text,
          role: _formUserRole,
          donorType: _donorType,
        );
        _goToDashboard(user.role);
      } else {
        final user = _state.auth.login(
          email: _emailController.text,
          password: _passwordController.text,
        );
        _goToDashboard(user.role);
      }
    } on ArgumentError catch (e) {
      _showError(e.message);
      return;
    } on StateError catch (e) {
      _showError(e.message);
      return;
    }
  }

  void _viewDemo() {
    switch (_formRole) {
      case 'NGO':
        _state.auth.loginAsSampleNgo();
      case 'Admin':
        _state.auth.loginAsSampleAdmin();
      case 'Donor':
      default:
        _state.auth.loginAsSampleDonor();
    }
    _goToDashboard(_formRole);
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
                            : 'Log in to manage your donations and pickup '
                                  'requests.',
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
                            if (signup)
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
                              )
                            else ...[
                              const _Label('I am a'),
                              SegmentedButton<String>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: 'Donor',
                                    label: Text('Donor'),
                                  ),
                                  ButtonSegment(
                                    value: 'NGO',
                                    label: Text('NGO'),
                                  ),
                                  ButtonSegment(
                                    value: 'Admin',
                                    label: Text('Admin'),
                                  ),
                                ],
                                selected: {selectedRole},
                                onSelectionChanged: (value) =>
                                    setState(() => selectedRole = value.first),
                              ),
                            ],
                            const SizedBox(height: DonorSpace.lg),
                            if (signup) ...[
                              TextFormField(
                                controller: _nameController,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                decoration: const InputDecoration(
                                  labelText: 'Full name or organisation',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Please enter your full name.'
                                    : null,
                              ),
                              const SizedBox(height: DonorSpace.lg),
                              TextFormField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [
                                  AutofillHints.telephoneNumber,
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Phone (optional)',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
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
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: Validators.validateEmail,
                            ),
                            const SizedBox(height: DonorSpace.lg),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: !_showPassword,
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
                                    ? 'At least '
                                          '${_formUserRole == UserRole.donor ? 6 : 8}'
                                          ' characters.'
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
                                  return Validators.validatePasswordMin(
                                    value,
                                    _formUserRole == UserRole.donor ? 6 : 8,
                                  );
                                }
                                return null;
                              },
                            ),
                            if (signup) ...[
                              const SizedBox(height: DonorSpace.lg),
                              TextFormField(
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
                              onPressed: _submit,
                              child: Text(signup ? 'Create Account' : 'Log In'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: DonorSpace.md),
                      OutlinedButton.icon(
                        onPressed: _viewDemo,
                        icon: const Icon(Icons.play_circle_outline_rounded),
                        label: const Text('View Demo'),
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
                      const SizedBox(height: DonorSpace.sm),
                      // Demo accounts (local prototype only). Tap one to
                      // fill the form with its credentials.
                      Container(
                        decoration: BoxDecoration(
                          color: DonorColors.surface,
                          borderRadius: BorderRadius.circular(
                            DonorRadius.inner,
                          ),
                          border: Border.all(color: DonorColors.line),
                        ),
                        child: Theme(
                          data: DonorTheme.data.copyWith(
                            dividerColor: Colors.transparent,
                          ),
                          child: ExpansionTile(
                            shape: const Border(),
                            leading: const Icon(
                              Icons.key_outlined,
                              color: DonorColors.primary,
                            ),
                            title: const Text(
                              'Demo accounts',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: const Text(
                              'Tap one to fill the form',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: DonorColors.muted,
                              ),
                            ),
                            childrenPadding: const EdgeInsets.only(bottom: 8),
                            children: [
                              _DemoAccount(
                                role: 'Donor',
                                email: 'adeel@foodlink.demo',
                                password: 'demo1234',
                                onTap: () => _fillDemo(
                                  'adeel@foodlink.demo',
                                  'demo1234',
                                  'Donor',
                                ),
                              ),
                              _DemoAccount(
                                role: 'NGO',
                                email: 'iqtedarNGO@gmail.com',
                                password: 'Pass1234',
                                onTap: () => _fillDemo(
                                  'iqtedarNGO@gmail.com',
                                  'Pass1234',
                                  'NGO',
                                ),
                              ),
                              _DemoAccount(
                                role: 'Admin',
                                email: 'admin@gmail.com',
                                password: 'Admin@12345',
                                onTap: () => _fillDemo(
                                  'admin@gmail.com',
                                  'Admin@12345',
                                  'Admin',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: DonorSpace.lg),
                      const Text(
                        'Local prototype only. No data leaves the device.',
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

class _DemoAccount extends StatelessWidget {
  const _DemoAccount({
    required this.role,
    required this.email,
    required this.password,
    required this.onTap,
  });

  final String role;
  final String email;
  final String password;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      onTap: onTap,
      title: Text(
        '$role demo',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        '$email · $password',
        style: const TextStyle(fontSize: 12.5, color: DonorColors.muted),
      ),
      trailing: const Icon(
        Icons.north_west_rounded,
        size: 18,
        color: DonorColors.subtle,
      ),
    );
  }
}
