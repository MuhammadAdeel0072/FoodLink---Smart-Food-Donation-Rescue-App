import 'package:flutter/material.dart';

import '../repositories/local_auth_repository.dart';
import '../state/donor_state.dart';
import 'dashboard_screen.dart';

/// Authentication screen (shared entry point, SRS FR-01 / FR-02).
///
/// Donor role: real LOCAL prototype authentication via
/// [LocalAuthRepository] — register / login against the in-memory
/// sample users, with validation and error feedback. This is clearly
/// separated from future Firebase Authentication; no Firebase code
/// is used here.
///
/// NGO / Admin roles: unchanged demo preview flow, exactly as
/// before — "View Demo" opens the role dashboard without checking
/// an account. Their real authentication is their collaborators'
/// responsibility and is not touched here.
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

  DonorState get _state => DonorState.instance;

  @override
  void initState() {
    super.initState();
    selectedRole = widget.role;
    _nameController = TextEditingController();
    _phoneController = TextEditingController();
    _emailController = TextEditingController();
    _passwordController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _isDonorFlow =>
      widget.isSignup ? widget.role == 'Donor' : selectedRole == 'Donor';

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

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    // NGO / Admin keep the old demo behaviour.
    if (!_isDonorFlow) {
      _goToDashboard(widget.isSignup ? widget.role : selectedRole);
      return;
    }
    try {
      if (widget.isSignup) {
        _state.auth.register(
          name: _nameController.text,
          email: _emailController.text,
          phone: _phoneController.text,
          password: _passwordController.text,
        );
      } else {
        _state.auth.login(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
    } on ArgumentError catch (e) {
      _showError(e.message);
      return;
    }
    _goToDashboard('Donor');
  }

  void _viewDemo() {
    if (_isDonorFlow) {
      _state.auth.loginAsSampleDonor();
      _goToDashboard('Donor');
    } else {
      _goToDashboard(widget.isSignup ? widget.role : selectedRole);
    }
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
                      ],
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          if (value == null ||
                              !InMemoryLocalAuthRepository.isValidEmail(
                                value,
                              )) {
                            return 'Please enter a valid email address.';
                          }
                          return null;
                        },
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
                          if (widget.isSignup && value.length < 6) {
                            return 'Password must be at least 6 characters.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 24),
                      // Only the Donor flow has a real submit action.
                      // NGO / Admin keep the old single "View Demo"
                      // button below: at HEAD their screen had exactly
                      // one "View Demo" button and the AppBar title
                      // "Log In", and the existing navigation test
                      // expects exactly one of each.
                      if (_isDonorFlow)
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
                Text(
                  _isDonorFlow
                      ? 'Local prototype only. Sample donor: adeel@foodlink.demo / demo1234. No data leaves the device.'
                      : 'Demo only. No account is checked or created.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
