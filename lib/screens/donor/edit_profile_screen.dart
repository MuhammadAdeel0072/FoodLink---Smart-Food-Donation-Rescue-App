import 'package:flutter/material.dart';

import '../../core/theme/donor_theme.dart';
import '../../state/donor_state.dart';
import '../../widgets/donor/donor_components.dart';

/// Edit donor profile (SRS FR-06).
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, DonorState? state}) : _state = state;

  final DonorState? _state;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;

  DonorState get _state => widget._state ?? DonorState.instance;

  @override
  void initState() {
    super.initState();
    final donor = _state.currentDonor;
    _nameController = TextEditingController(text: donor?.name ?? '');
    _phoneController = TextEditingController(text: donor?.phone ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _save() {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    try {
      _state.auth.updateProfile(
        name: _nameController.text,
        phone: _phoneController.text,
      );
      _state.refresh();
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      showDonorSnack(context, '${e.message}', error: true);
    } on StateError catch (e) {
      showDonorSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final donor = _state.currentDonor;
    return DonorTheme(
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit Profile')),
        bottomNavigationBar: DonorBottomBar(
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _save,
              child: const Text('Save Profile'),
            ),
          ),
        ),
        body: Form(
          key: _formKey,
          child: DonorBody(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                DonorSpace.page,
                DonorSpace.sm,
                DonorSpace.page,
                DonorSpace.xxxl,
              ),
              children: [
                Text(
                  'Keep your details up to date so approved NGOs can reach '
                  'you about pickups.',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: DonorColors.muted),
                ),
                const SizedBox(height: DonorSpace.xl),
                TextFormField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  decoration: const InputDecoration(
                    labelText: 'Full name or organisation',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? 'Please enter your full name.'
                      : null,
                ),
                const SizedBox(height: DonorSpace.lg),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  onFieldSubmitted: (_) => _save(),
                  decoration: const InputDecoration(
                    labelText: 'Phone',
                    hintText: 'e.g. 0300-1234567',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: DonorSpace.lg),
                TextFormField(
                  initialValue: donor?.email ?? '',
                  enabled: false,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    helperText: 'Email cannot be changed in this prototype.',
                    prefixIcon: Icon(Icons.email_outlined),
                    suffixIcon: Icon(Icons.lock_outline_rounded, size: 18),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
