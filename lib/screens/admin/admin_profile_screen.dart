import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../core/utils/validators.dart';
import '../../models/user_model.dart';
import '../../state/donor_state.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/donor/donor_components.dart';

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
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated.')));
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } on ArgumentError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message.toString())));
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
    // The auth gate listens to auth-state changes and returns to the
    // welcome screen — no navigation happens here.
    await state.auth.logout();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return DonorTheme(
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final admin = state.currentDonor;
          if (admin == null || admin.role != 'Admin') {
            return Scaffold(
              appBar: AppBar(title: const Text('Admin Profile')),
              body: const DonorBody(
                child: Padding(
                  padding: EdgeInsets.all(DonorSpace.page),
                  child: DonorCard(
                    child: DonorEmptyState(
                      icon: Icons.admin_panel_settings_outlined,
                      title: 'No administrator is signed in.',
                      message: 'Please sign in with an administrator account to view this screen.',
                    ),
                  ),
                ),
              ),
            );
          }
          final theme = Theme.of(context).textTheme;
          return Scaffold(
            appBar: AppBar(title: const Text('Admin Profile')),
            body: DonorBody(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DonorSpace.page,
                  DonorSpace.lg,
                  DonorSpace.page,
                  DonorSpace.xxxl,
                ),
                children: [
                  DonorCard(
                    child: Column(
                      children: [
                        InitialsAvatar(name: admin.name, size: 72),
                        const SizedBox(height: DonorSpace.lg),
                        Text(
                          admin.name,
                          textAlign: TextAlign.center,
                          style: theme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          admin.email,
                          textAlign: TextAlign.center,
                          style: theme.bodySmall,
                        ),
                        const SizedBox(height: DonorSpace.md),
                        Wrap(
                          spacing: DonorSpace.sm,
                          runSpacing: DonorSpace.sm,
                          alignment: WrapAlignment.center,
                          children: [
                            DonorStatusChip(
                              style: const DonorStatusStyle(
                                label: 'Admin',
                                foreground: DonorColors.primary,
                                background: DonorColors.primarySoft,
                                icon: Icons.admin_panel_settings_outlined,
                                description: '',
                              ),
                              dense: true,
                            ),
                            DonorStatusChip(
                              style: DonorStatusStyle(
                                label: admin.status.label,
                                foreground: admin.status == AccountStatus.active
                                    ? DonorColors.primary
                                    : DonorColors.danger,
                                background: admin.status == AccountStatus.active
                                    ? DonorColors.primarySoft
                                    : DonorColors.dangerSoft,
                                icon: admin.status == AccountStatus.active
                                    ? Icons.check_circle_outline
                                    : Icons.block_outlined,
                                description: '',
                              ),
                              dense: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.xxl),
                  const DonorSectionHeader(title: 'Edit Profile'),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _nameController,
                          decoration: const InputDecoration(
                            labelText: 'Full name',
                          ),
                          validator: (value) => Validators.validateAccountName(
                            value,
                            label: 'full name',
                          ),
                        ),
                        const SizedBox(height: DonorSpace.md),
                        TextFormField(
                          controller: _phoneController,
                          decoration: const InputDecoration(
                            labelText: 'Phone (optional)',
                          ),
                          keyboardType: TextInputType.phone,
                          validator: Validators.validateOptionalPhone,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DonorSpace.xl),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _save(state),
                      child: const Text('Save Changes'),
                    ),
                  ),
                  const SizedBox(height: DonorSpace.md),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DonorColors.danger,
                      ),
                      onPressed: () => _logOut(state),
                      child: const Text('Log Out'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
