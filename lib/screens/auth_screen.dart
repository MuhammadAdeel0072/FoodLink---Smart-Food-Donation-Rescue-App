import 'package:flutter/material.dart';

import '../core/utils/validators.dart';
import '../models/user_role.dart';
import '../state/donor_state.dart';
import 'dashboard_screen.dart';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.isSignup ? 'Sign Up' : 'Log In')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: SizedBox(
            width: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CircleAvatar(
                  radius: 28,
                  backgroundColor: Color(0xFFE7F4ED),
                  foregroundColor: Color(0xFF16845B),
                  child: Icon(Icons.volunteer_activism),
                ),
                const SizedBox(height: 20),
                Text(
                  widget.isSignup ? 'Create your account' : 'Welcome back',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.isSignup
                      ? 'Join FoodLink as a ${widget.role}.'
                      : 'Sign in to your FoodLink dashboard.',
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 24),
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.isSignup)
                        Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.badge_outlined,
                              color: Color(0xFF16845B),
                            ),
                            title: const Text('Account type'),
                            subtitle: Text(widget.role),
                          ),
                        )
                      else
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: selectedRole,
                          decoration: const InputDecoration(labelText: 'Role'),
                          items: [
                            for (final role in ['Donor', 'NGO', 'Admin'])
                              DropdownMenuItem(value: role, child: Text(role)),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => selectedRole = value);
                            }
                          },
                        ),
                      const SizedBox(height: 16),
                      if (widget.isSignup) ...[
                        TextFormField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Full name',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? 'Please enter your full name.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Phone',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (widget.role == 'Donor') ...[
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _donorType,
                            decoration: const InputDecoration(
                              labelText: 'Donor type',
                            ),
                            items: [
                              for (final type in donorTypes)
                                DropdownMenuItem(
                                  value: type,
                                  child: Text(type),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _donorType = value);
                              }
                            },
                          ),
                          const SizedBox(height: 16),
                        ],
                      ],
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: Validators.validateEmail,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please enter your password.';
                          }
                          if (widget.isSignup) {
                            return Validators.validatePasswordMin(
                              value,
                              _formUserRole == UserRole.donor ? 6 : 8,
                            );
                          }
                          return null;
                        },
                      ),
                      if (widget.isSignup) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _confirmPasswordController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Confirm password',
                            prefixIcon: Icon(Icons.lock_outline),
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
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          value: _agreed,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text(
                            'I agree to share only safe, usable food and '
                            'follow the pickup guidance.',
                            style: TextStyle(fontSize: 14),
                          ),
                          onChanged: (value) {
                            setState(() => _agreed = value ?? false);
                          },
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _submit,
                        child: Text(
                          widget.isSignup ? 'Create Account' : 'Log In',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _viewDemo,
                  child: const Text('View Demo'),
                ),
                const SizedBox(height: 16),
                // Demo accounts (local prototype only). Tap one to fill
                // the form with its credentials.
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Demo accounts — tap to fill',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: () => _fillDemo(
                            'adeel@foodlink.demo',
                            'demo1234',
                            'Donor',
                          ),
                          child: const Text(
                            'Donor: adeel@foodlink.demo / demo1234',
                          ),
                        ),
                        TextButton(
                          onPressed: () => _fillDemo(
                            'iqtedarNGO@gmail.com',
                            'Pass1234',
                            'NGO',
                          ),
                          child: const Text(
                            'NGO: iqtedarNGO@gmail.com / Pass1234',
                          ),
                        ),
                        TextButton(
                          onPressed: () => _fillDemo(
                            'admin@gmail.com',
                            'Admin@12345',
                            'Admin',
                          ),
                          child: const Text(
                            'Admin: admin@gmail.com / Admin@12345',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Local prototype only. No data leaves the device.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
