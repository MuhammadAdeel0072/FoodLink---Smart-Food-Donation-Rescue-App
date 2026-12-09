import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_chip.dart';

/// Admin profile: view the signed-in administrator's details, edit
/// name and phone, and log out.
class AdminProfileScreen extends StatefulWidget {
  const AdminProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<AdminProfileScreen> createState() => _AdminProfileScreenState();
}

class _AdminProfileScreenState extends State<AdminProfileScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    final admin = _state.currentDonor;
    _nameController = TextEditingController(text: admin?.name ?? '');
    _phoneController = TextEditingController(text: admin?.phone ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _save(DonorState state) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    try {
      state.updateAdminProfile(
        name: _nameController.text.trim(),
        phone: _phoneController.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated.')),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } on ArgumentError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message.toString())),
      );
    }
  }

  Future<void> _logOut(DonorState state) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Log out?',
      message: 'You will be signed out of the administrator account.',
      confirmLabel: 'Log Out',
    );
    if (!confirmed) return;
    if (!mounted) return;
    state.auth.logout();
    Navigator.popUntil(context, (route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final admin = state.currentDonor;
        if (admin == null || admin.role != 'Admin') {
          return Scaffold(
            appBar: AppBar(title: const Text('Admin Profile')),
            body: const EmptyState(
              icon: Icons.admin_panel_settings_outlined,
              title: 'No administrator is signed in.',
              message:
                  'Please sign in with an administrator account to view this screen.',
            ),
          );
        }
        final initial = admin.name.isNotEmpty
            ? admin.name[0].toUpperCase()
            : '?';
        return Scaffold(
          appBar: AppBar(title: const Text('Admin Profile')),
          body: Center(
            child: SizedBox(
              width: 600,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 36,
                            backgroundColor: const Color(0xFFE7F4ED),
                            foregroundColor: const Color(0xFF16845B),
                            child: Text(
                              initial,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            admin.name,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            admin.email,
                            style: const TextStyle(color: Colors.black54),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              const StatusChip(
                                label: 'Admin',
                                color: Color(0xFF16845B),
                              ),
                              StatusChip(
                                label: admin.status.label,
                                color: admin.status == AccountStatus.active
                                    ? const Color(0xFF16845B)
                                    : const Color(0xFFB91C1C),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Edit Profile',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _nameController,
                          decoration: const InputDecoration(
                            labelText: 'Full name',
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Please enter your full name.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _phoneController,
                          decoration: const InputDecoration(
                            labelText: 'Phone',
                          ),
                          keyboardType: TextInputType.phone,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _save(state),
                      child: const Text('Save Changes'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB91C1C),
                      ),
                      onPressed: () => _logOut(state),
                      child: const Text('Log Out'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
